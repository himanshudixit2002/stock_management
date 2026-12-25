import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/permissions.dart';
import '../models/app_notification_model.dart';
import '../models/audit_log_model.dart';
import '../models/role_model.dart';
import '../models/user_model.dart';
import '../utils/error_helpers.dart';
import '../utils/parse_helpers.dart';
import 'notification_engine.dart';

/// Something about people that cannot be done, in words for the owner.
class PeopleException implements UserFacingException {
  const PeopleException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Who may do what in one shop. Each change is one step, or nothing.
///
/// What somebody may do lies in three places: the role, the member doc (which
/// the rules trust when the person comes back from another shop) and the
/// person's own record (which the rules read at every step). They used to be
/// written one after the other, so a step that was refused left them saying
/// different things.
///
/// Somebody who may do more or less than a role says gets a role of their own
/// ([RoleModel.isOwnKey]). Special rights used to lie on the person's own
/// record, which has room for one shop only: setting them here took away what
/// another shop had set.
class PeopleService {
  PeopleService({
    required this.companyId,
    this.byUid = '',
    this.byName = '',
    FirebaseFirestore? firestore,
  }) : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;
  final String companyId;

  /// Who does it, for the log.
  final String byUid;
  final String byName;

  static const int _peopleAtOnce = 200;

  DocumentReference<Map<String, dynamic>> get _company {
    if (companyId.trim().isEmpty) throw StateError('No shop is open.');
    return _db.collection('companies').doc(companyId);
  }

  CollectionReference<Map<String, dynamic>> get _roles =>
      _company.collection('roles');
  CollectionReference<Map<String, dynamic>> get _members =>
      _company.collection('members');
  CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection('users');

  /// Changes what one person may do. [changes] holds only the rights that were
  /// switched, so what somebody else changed in the meantime stays.
  Future<void> changeRights({
    required String uid,
    required String name,
    required Map<String, bool> changes,
  }) async {
    if (changes.isEmpty) return;
    final readable = await _userIsHere(uid);
    await _db.runTransaction((txn) async {
      final person = await _read(txn, uid, readable: readable);
      if (person.isFull) {
        throw const PeopleException(
          'A second owner can do everything. Give them another job first.',
        );
      }
      final ownRef = _roles.doc(RoleModel.ownKeyId(uid));
      final now = DateTime.now();
      final roleSnap = person.roleId.isEmpty
          ? null
          : await txn.get(_roles.doc(person.roleId));
      if (person.roleId == ownRef.id && roleSnap!.exists) {
        // Rights an older app still wrote on the person's own record would win
        // over the role.
        final onRecord = person.specialHere.keys.toSet().intersection(
          changes.keys.toSet(),
        );
        txn.update(ownRef, {
          for (final MapEntry(:key, :value) in changes.entries)
            'permissions.$key': value,
          'name': name,
          'updatedAt': Timestamp.fromDate(now),
        });
        if (onRecord.isNotEmpty) {
          txn.update(_users.doc(uid), {
            for (final key in onRecord) 'permissions.$key': FieldValue.delete(),
          });
        }
      } else {
        final job = roleSnap?.data();
        final rights = {
          ...AppPermissions.allFalse(),
          if (job != null)
            ...RoleModel.fromMap(job, id: person.roleId).permissions,
        };
        final before = person.specialHere.isEmpty
            ? rights
            : AppPermissions.withSpecial(rights, person.specialHere);
        txn.set(
          ownRef,
          RoleModel(
            id: ownRef.id,
            name: name,
            permissions: {...before, ...changes},
            companyId: companyId,
            createdAt: now,
            updatedAt: now,
            personUid: uid,
            basedOn: person.roleId == ownRef.id ? '' : person.roleId,
          ).toMap(),
        );
        _giveIn(txn, person, ownRef.id);
      }
      _logIn(
        txn,
        action: 'rights_updated',
        kind: 'Person',
        id: uid,
        name: name,
        changes: _inWords(changes),
      );
    });
  }

  /// Gives somebody the role [roleId], with [special] different from it.
  /// Special rights they had before are gone unless they are in [special].
  Future<void> giveJob({
    required String uid,
    required String name,
    required String roleId,
    String roleName = '',
    RoleModel? newRole,
    Map<String, bool> special = const {},
  }) async {
    final readable = await _userIsHere(uid);
    final ownRef = _roles.doc(RoleModel.ownKeyId(uid));
    await _db.runTransaction((txn) async {
      final person = await _read(txn, uid, readable: readable);
      final hadOwn = person.roleId == ownRef.id;
      var newId = roleId;
      if (special.isNotEmpty && !RoleModel.fullIds.contains(roleId)) {
        final job =
            newRole?.toMap() ?? (await txn.get(_roles.doc(roleId))).data();
        final now = DateTime.now();
        newId = ownRef.id;
        txn.set(
          ownRef,
          RoleModel(
            id: ownRef.id,
            name: name,
            permissions: {
              ...AppPermissions.allFalse(),
              if (job != null)
                ...RoleModel.fromMap(job, id: roleId).permissions,
              ...special,
            },
            companyId: companyId,
            createdAt: now,
            updatedAt: now,
            personUid: uid,
            basedOn: roleId,
          ).toMap(),
        );
      } else if (hadOwn) {
        txn.delete(ownRef);
      }
      if (newRole != null) txn.set(_roles.doc(roleId), newRole.toMap());
      _giveIn(txn, person, newId);
      _logIn(
        txn,
        action: 'role_updated',
        kind: 'Person',
        id: uid,
        name: name,
        changes: {
          'role': roleName.isEmpty ? roleId : roleName,
          ..._inWords(special),
        },
      );
    });
  }

  /// Changes a role that several people can have, only in what was changed.
  Future<void> changeRole({
    required String roleId,
    required String name,
    String? newName,
    String? description,
    Map<String, bool> changes = const {},
  }) async {
    if (RoleModel.fullIds.contains(roleId) && changes.isNotEmpty) {
      throw const PeopleException('This role can always do everything.');
    }
    final ref = _roles.doc(roleId);
    await _db.runTransaction((txn) async {
      final stored = (await txn.get(ref)).data()?['permissions'];
      txn.update(ref, {
        'name': ?newName,
        'description': ?description,
        for (final MapEntry(:key, :value) in changes.entries)
          'permissions.$key': value,
        // A role from before that right follows two others (see costsIn). Once
        // it is changed by hand it has to say so itself, or switching "change
        // products" on would show the buying prices without a word.
        if (changes.isNotEmpty &&
            !changes.containsKey(AppPermissions.viewCosts) &&
            stored is Map &&
            stored[AppPermissions.viewCosts] is! bool)
          'permissions.${AppPermissions.viewCosts}': AppPermissions.costsIn(
            stored,
          ),
        'updatedAt': Timestamp.now(),
      });
      _logIn(
        txn,
        action: 'role_updated',
        kind: 'Role',
        id: roleId,
        name: newName ?? name,
        changes: _inWords(changes),
      );
    });
  }

  /// Everybody in the shop whose role is [roleId]: uid and name.
  Future<Map<String, String>> peopleWith(String roleId) async {
    final found = <String, String>{};
    final members = await _members.where('roleId', isEqualTo: roleId).get();
    for (final doc in members.docs) {
      final name = safeString(doc.data()['name']).trim();
      found[doc.id] = name.isEmpty
          ? safeString(doc.data()['email']).trim()
          : name;
    }
    // People from before member docs, and names that were changed since.
    final users = await _users
        .where('companyId', isEqualTo: companyId)
        .where('roleId', isEqualTo: roleId)
        .get();
    for (final doc in users.docs) {
      final data = doc.data();
      final name = safeString(data['name']).trim();
      found[doc.id] = name.isEmpty ? safeString(data['email']) : name;
    }
    return found;
  }

  /// Deletes a role and gives everybody who had it [moveTo] instead. Without
  /// the second they were left with nothing, on an empty app.
  Future<void> deleteRole({
    required String roleId,
    required String name,
    required String moveTo,
  }) async {
    if (roleId == moveTo) throw StateError('Move them to another role.');
    final people = await peopleWith(roleId);
    final uids = people.keys.toList();
    for (var from = 0; from < uids.length; from += _peopleAtOnce) {
      final batch = _db.batch();
      for (final uid in uids.skip(from).take(_peopleAtOnce)) {
        _giveIn(batch, await _readOnce(uid), moveTo);
      }
      await batch.commit();
    }
    final batch = _db.batch()..delete(_roles.doc(roleId));
    _logIn(
      batch,
      action: 'role_deleted',
      kind: 'Role',
      id: roleId,
      name: name,
      changes: {if (people.isNotEmpty) 'people': people.values.join(', ')},
    );
    await batch.commit();
  }

  /// Tells the shop that [name] came in with a code. The owner heard nothing of
  /// it, and a code goes from hand to hand. Written by the newcomer, so it must
  /// never stop them from coming in.
  Future<void> tellJoined({
    required String uid,
    required String name,
    bool invited = false,
  }) async {
    final who = name.trim().isEmpty ? 'Somebody new' : name.trim();
    try {
      final now = DateTime.now();
      final batch = _db.batch()
        ..set(
          _company.collection('notifications').doc(),
          AppNotificationModel(
            id: '',
            type: AlertType.personJoined,
            title: '$who joined your shop',
            message: invited
                ? 'They used your invite. Tap to see what they can do.'
                : 'They came in with the shop code. Look at what they can do, or '
                      'remove them if you do not know them.',
            entityType: 'person',
            entityId: uid,
            severity: invited ? AlertSeverity.info : AlertSeverity.warning,
            timestamp: now,
          ).toMap(),
        );
      _logIn(
        batch,
        action: 'person_joined',
        kind: 'Person',
        id: uid,
        name: who,
      );
      await batch.commit();
    } catch (_) {
      // The shop learns it from the list of people.
    }
  }

  // ---------------------------------------------------------------------------

  /// Whether the record of [uid] can be read here, which is so only while this
  /// is the shop they have open.
  Future<bool> _userIsHere(String uid) async {
    try {
      final data = (await _users.doc(uid).get()).data();
      return data != null && safeString(data['companyId']) == companyId;
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      return false;
    }
  }

  Future<_Person> _read(
    Transaction txn,
    String uid, {
    required bool readable,
  }) async => _Person.of(
    uid,
    companyId,
    member: (await txn.get(_members.doc(uid))).data(),
    user: readable ? (await txn.get(_users.doc(uid))).data() : null,
  );

  Future<_Person> _readOnce(String uid) async => _Person.of(
    uid,
    companyId,
    member: (await _members.doc(uid).get()).data(),
    user: await _userIsHere(uid) ? (await _users.doc(uid).get()).data() : null,
  );

  /// Writes the new role wherever it lies. The special rights this shop had set
  /// go: they were for the role before.
  void _giveIn(Object writer, _Person person, String roleId) {
    final field = RoleModel.userRoleFieldForRoleId(roleId);
    _set(writer, _members.doc(person.uid), {
      'uid': person.uid,
      'role': field,
      'roleId': roleId,
    });
    final user = person.user;
    if (user == null) return;
    final memberships = [
      for (final m in (user['companyMemberships'] as List?) ?? const [])
        if (m is Map)
          {
            ...Map<String, dynamic>.from(m),
            if (m['companyId'] == companyId) ...{
              'role': field,
              'roleId': roleId,
            },
          },
    ];
    _update(writer, _users.doc(person.uid), {
      'role': field,
      'roleId': roleId,
      if (memberships.isNotEmpty) 'companyMemberships': memberships,
      for (final key in person.specialHere.keys)
        'permissions.$key': FieldValue.delete(),
    });
  }

  void _logIn(
    Object writer, {
    required String action,
    required String kind,
    required String id,
    required String name,
    Map<String, dynamic> changes = const {},
  }) {
    if (byUid.isEmpty) return;
    final ref = _company.collection('auditLogs').doc();
    _set(
      writer,
      ref,
      AuditLogModel(
        id: ref.id,
        action: action,
        entityType: kind,
        entityId: id,
        entityName: name,
        userId: byUid,
        userName: byName,
        changes: changes,
        timestamp: DateTime.now(),
      ).toMap(),
      merge: false,
    );
  }

  static void _set(
    Object writer,
    DocumentReference<Map<String, dynamic>> ref,
    Map<String, dynamic> data, {
    bool merge = true,
  }) {
    final options = merge ? SetOptions(merge: true) : null;
    switch (writer) {
      case Transaction():
        writer.set(ref, data, options);
      case WriteBatch():
        writer.set(ref, data, options);
    }
  }

  static void _update(
    Object writer,
    DocumentReference<Map<String, dynamic>> ref,
    Map<String, dynamic> data,
  ) {
    switch (writer) {
      case Transaction():
        writer.update(ref, data);
      case WriteBatch():
        writer.update(ref, data);
    }
  }

  /// "Stock In, Stock Out", for the log.
  static Map<String, dynamic> _inWords(Map<String, bool> changes) {
    String names(bool on) => [
      for (final e in changes.entries)
        if (e.value == on) AppPermissions.labelFor(e.key),
    ].join(', ');
    final allowed = names(true), stopped = names(false);
    return {
      if (allowed.isNotEmpty) 'allowed': allowed,
      if (stopped.isNotEmpty) 'stopped': stopped,
    };
  }
}

/// What the shop has written down about one person.
class _Person {
  const _Person({
    required this.uid,
    required this.roleId,
    required this.role,
    required this.specialHere,
    this.user,
  });

  factory _Person.of(
    String uid,
    String companyId, {
    Map<String, dynamic>? member,
    Map<String, dynamic>? user,
  }) {
    final account = user == null ? null : UserModel.fromMap(user);
    return _Person(
      uid: uid,
      roleId: safeString(user?['roleId'] ?? member?['roleId']),
      role: safeString(user?['role'] ?? member?['role']),
      specialHere: user?['permissions'] is Map && account!.overridesApply
          ? account.permissions
          : const {},
      user: user,
    );
  }

  final String uid;
  final String roleId;
  final String role;

  /// Special rights on their record that count in this shop.
  final Map<String, bool> specialHere;

  /// Their own record, or null while they have another shop open: then only the
  /// member doc is written, and they get the role when they come back.
  final Map<String, dynamic>? user;

  bool get isFull => role == 'admin' || role == 'owner';
}
