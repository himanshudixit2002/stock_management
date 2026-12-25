import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/role_model.dart';
import '../models/user_model.dart';
import '../utils/parse_helpers.dart';
import '../utils/person_key.dart';
import 'people_service.dart';
import 'side_accounts.dart';

/// A key as the owner sees it: whose it is, its number, and its digits.
class HelperKey {
  const HelperKey({
    required this.uid,
    required this.number,
    required this.digits,
    required this.name,
  });

  final String uid;
  final String number;
  final String digits;
  final String name;
}

/// A key on its way back to the owner.
class ReturnedKey {
  const ReturnedKey._(
    this._keys,
    this._uid,
    this._number,
    this._digits,
    this._hasTag,
  );

  final KeyService _keys;
  final String _uid;
  final String _number;
  final String _digits;
  final bool _hasTag;

  /// All that was written down for it, and the account's own record: it was
  /// made for this shop and is of no use without it.
  void deleteIn(WriteBatch batch) {
    batch
      ..delete(_keys._key(_uid))
      ..delete(_keys._db.collection('users').doc(_uid));
    // One that is already gone cannot be deleted: the rules look at it.
    if (_hasTag) batch.delete(_keys._tag(_number));
  }

  /// The account itself. It opens nothing any more, so it does not matter much
  /// when it has to stay.
  Future<void> forgetAccount() async {
    if (_digits.isEmpty) return;
    try {
      await _keys.accounts.delete(
        address: PersonKey.addressOf(_number),
        password: PersonKey.passwordOf(_number, _digits),
      );
    } catch (_) {}
  }
}

/// What hangs on a key, for whoever holds it and has not opened the door yet.
class KeyTag {
  const KeyTag({required this.number, required this.shop, required this.name});

  final String number;
  final String shop;
  final String name;
}

/// Keys for the people of one shop. See [PersonKey] for what a key is.
///
/// The digits lie in `companies/{id}/keys/{uid}`, where only the owner and a
/// second owner can read them: helpers forget them, and have no mailbox to get
/// new ones in. The tag with the names lies in `keyTags/{number}`, which anybody
/// can read who has the number.
class KeyService {
  KeyService({
    required this.companyId,
    this.shop = '',
    this.byUid = '',
    this.byName = '',
    FirebaseFirestore? firestore,
    this.accounts = const SideAccounts(),
  }) : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;
  final SideAccounts accounts;
  final String companyId;
  final String shop;
  final String byUid;
  final String byName;

  DocumentReference<Map<String, dynamic>> get _company =>
      _db.collection('companies').doc(companyId);
  DocumentReference<Map<String, dynamic>> _key(String uid) =>
      _company.collection('keys').doc(uid);
  DocumentReference<Map<String, dynamic>> _tag(String number) =>
      _db.collection('keyTags').doc(number);

  /// Makes a key for [name], with the role [roleId]. [newRole] is that role when
  /// the shop does not have it yet.
  Future<HelperKey> give({
    required String name,
    required String roleId,
    String roleName = '',
    RoleModel? newRole,
  }) async {
    final number = PersonKey.newNumber();
    final digits = PersonKey.newDigits();
    final uid = await accounts.create(
      address: PersonKey.addressOf(number),
      password: PersonKey.passwordOf(number, digits),
      write: (uid) async {
        final now = DateTime.now();
        final batch = _db.batch();
        final field = RoleModel.userRoleFieldForRoleId(roleId);
        if (newRole != null) {
          batch.set(_company.collection('roles').doc(roleId), newRole.toMap());
        }
        batch
          ..set(
            _db.collection('users').doc(uid),
            UserModel(
              uid: uid,
              name: name,
              email: PersonKey.addressOf(number),
              role: field,
              roleId: roleId,
              companyId: companyId,
              companyName: shop,
              createdAt: now,
              permissions: const {},
              companyMemberships: [
                CompanyMembership(
                  companyId: companyId,
                  companyName: shop,
                  role: field,
                  roleId: roleId,
                ),
              ],
            ).toMap(),
          )
          ..set(_company.collection('members').doc(uid), {
            'uid': uid,
            'role': field,
            'roleId': roleId,
            'email': PersonKey.addressOf(number),
            'name': name,
            'joinedAt': Timestamp.fromDate(now),
          })
          ..set(_key(uid), {
            'number': number,
            'digits': digits,
            'name': name,
            'givenBy': byUid,
            'givenByName': byName,
            'givenAt': FieldValue.serverTimestamp(),
          })
          ..set(_tag(number), {
            'companyId': companyId,
            'shop': shop,
            'name': name,
          });
        _logIn(batch, 'key_added', uid, name, {
          'job': roleName.isEmpty ? roleId : roleName,
        });
        await batch.commit();
      },
    );
    return HelperKey(uid: uid, number: number, digits: digits, name: name);
  }

  /// The key of [uid], or null when they came in with an email.
  Future<HelperKey?> of(String uid) async {
    final data = (await _key(uid).get()).data();
    if (data == null) return null;
    final number = safeString(data['number']);
    var digits = safeString(data['digits']);
    if (data['nextDigits'] case final String next) {
      // The last change broke off halfway. Shown are the ones that fit.
      if (await _fit(number, next)) digits = next;
      await _key(
        uid,
      ).update({'digits': digits, 'nextDigits': FieldValue.delete()});
    }
    return HelperKey(
      uid: uid,
      number: number,
      digits: digits,
      name: safeString(data['name']),
    );
  }

  Future<bool> _fit(String number, String digits) => accounts.fits(
    address: PersonKey.addressOf(number),
    password: PersonKey.passwordOf(number, digits),
  );

  /// New digits. The old ones open nothing any more, and a phone that is signed
  /// in with them has to ask for the new ones.
  ///
  /// The new digits are written down before the lock is changed: when the
  /// internet goes in between, the next try finds out which of the two fit.
  Future<HelperKey> changeDigits(HelperKey key) async {
    final stored = (await _key(key.uid).get()).data();
    if (stored == null) {
      throw const PeopleException('This key was taken back.');
    }
    final number = safeString(stored['number']);
    final digits = PersonKey.newDigits();
    final known = {
      safeString(stored['digits']),
      if (stored['nextDigits'] case final String next) next,
    };
    await _key(key.uid).update({'nextDigits': digits});

    var changed = false;
    for (final old in known) {
      changed = await accounts.changePassword(
        address: PersonKey.addressOf(number),
        from: PersonKey.passwordOf(number, old),
        to: PersonKey.passwordOf(number, digits),
      );
      if (changed) break;
    }
    if (!changed) {
      throw const PeopleException(
        'The digits of this key cannot be changed any more. Take the key back '
        'and give a new one.',
      );
    }
    final batch = _db.batch()
      ..update(_key(key.uid), {
        'digits': digits,
        'nextDigits': FieldValue.delete(),
        'changedAt': FieldValue.serverTimestamp(),
      });
    _logIn(batch, 'digits_updated', key.uid, key.name, const {});
    await batch.commit();
    return HelperKey(
      uid: key.uid,
      number: number,
      digits: digits,
      name: key.name,
    );
  }

  /// The key that somebody with the account [email] has to give back, with what
  /// is known of it. Null for a real email: that account is theirs.
  Future<ReturnedKey?> toTakeBack(String uid, String email) async {
    final number = PersonKey.numberOf(email);
    if (number == null) return null;
    var digits = '';
    try {
      digits = safeString((await _key(uid).get()).data()?['digits']);
    } catch (_) {
      // Only an owner can read them. The key goes without.
    }
    var hasTag = false;
    try {
      hasTag = (await _tag(number).get()).exists;
    } catch (_) {}
    return ReturnedKey._(this, uid, number, digits, hasTag);
  }

  /// What hangs on the key [number], or null when no such key opens anything.
  static Future<KeyTag?> tagOf(
    String number, {
    FirebaseFirestore? firestore,
  }) async {
    final data =
        (await (firestore ?? FirebaseFirestore.instance)
                .collection('keyTags')
                .doc(number)
                .get())
            .data();
    if (data == null) return null;
    return KeyTag(
      number: number,
      shop: safeString(data['shop']),
      name: safeString(data['name']),
    );
  }

  /// Takes the tags of every key of a shop down, before the shop is deleted. They
  /// do not lie under it.
  static Future<void> dropTags(
    String companyId, {
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? FirebaseFirestore.instance;
    try {
      final keys = await db
          .collection('companies')
          .doc(companyId)
          .collection('keys')
          .get();
      for (final key in keys.docs) {
        final number = safeString(key.data()['number']);
        if (number.isNotEmpty) {
          await db.collection('keyTags').doc(number).delete();
        }
      }
    } catch (_) {
      // A tag alone opens nothing.
    }
  }

  void _logIn(
    WriteBatch batch,
    String action,
    String uid,
    String name,
    Map<String, dynamic> changes,
  ) {
    if (byUid.isEmpty) return;
    final ref = _company.collection('auditLogs').doc();
    batch.set(
      ref,
      AuditLogModel(
        id: ref.id,
        action: action,
        entityType: 'Person',
        entityId: uid,
        entityName: name,
        userId: byUid,
        userName: byName,
        changes: changes,
        timestamp: DateTime.now(),
      ).toMap(),
    );
  }
}
