import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../config/dev_emulators.dart';
import '../config/feature_map.dart';
import '../models/company_plan_model.dart';
import '../models/user_model.dart';
import '../models/workspace_member_model.dart';
import 'member_removal_service.dart';
import 'membership_access.dart';
import 'promo_service.dart';
import 'rag_api_service.dart';
import '../models/role_model.dart';
import '../utils/signup_defaults.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  late final MemberRemovalService _members = MemberRemovalService(
    firestore: _firestore,
  );

  static const _joinCodeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  User? get currentUser => _auth.currentUser;

  String _randomJoinCode() {
    final rng = Random.secure();
    return List.generate(
      6,
      (_) => _joinCodeChars[rng.nextInt(_joinCodeChars.length)],
    ).join();
  }

  /// Records the user in `companies/{companyId}/members/{uid}` — the
  /// server-verifiable record of who belongs to a workspace.
  ///
  /// Membership is otherwise only asserted by `companyMemberships` on the
  /// user's own doc, which the client writes about itself and which the
  /// security rules then trust. A member doc cannot be forged that way: the
  /// rules require [joinCode] to actually resolve to this company, or the
  /// caller to be the workspace creator.
  ///
  /// Best-effort on purpose: nothing reads member docs yet (see the CUTOVER
  /// note in firestore.rules), so a failure here must not block sign-in. Once
  /// the migration has run and belongsToCompany() reads members, this becomes
  /// load-bearing and should start throwing.
  Future<void> _ensureMemberDoc({
    required String companyId,
    required String uid,
    required String role,
    required String roleId,
    String joinCode = '',
    String email = '',
    String name = '',
  }) async {
    if (companyId.isEmpty || uid.isEmpty) return;
    try {
      final ref = _firestore
          .collection('companies')
          .doc(companyId)
          .collection('members')
          .doc(uid);
      // Creates only. An existing member doc holds the role the workspace
      // granted, and only its admins may change that; rewriting it from the
      // account's own cached role was refused, or worse, undid a role change.
      if ((await ref.get()).exists) return;
      await ref.set({
        'uid': uid,
        'role': role,
        'roleId': roleId,
        'email': email,
        'name': name,
        if (joinCode.isNotEmpty) 'joinCode': joinCode,
        'joinedAt': Timestamp.now(),
      }, SetOptions(merge: true));
    } catch (e) {
      // Deliberately swallowed — see the doc comment above.
    }
  }

  /// Allocates [joinCodeIndex] doc and sets [permanentJoinCode] on the company.
  Future<String> _allocatePermanentJoinCode(
    String companyId,
    String companyName,
  ) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      final code = _randomJoinCode();
      final indexRef = _firestore.collection('joinCodeIndex').doc(code);
      try {
        await _firestore.runTransaction((txn) async {
          final snap = await txn.get(indexRef);
          if (snap.exists) {
            throw StateError('collision');
          }
          txn.set(indexRef, {
            'companyId': companyId,
            'companyName': companyName,
            'createdAt': FieldValue.serverTimestamp(),
          });
        });
      } catch (e) {
        // A collision is the only reason to try another code. Anything else
        // (permission denied, offline) will fail identically 40 more times, so
        // surface it instead of burning attempts and reporting the wrong cause.
        if (e is StateError && e.message == 'collision') {
          continue;
        }
        rethrow;
      }
      try {
        await _firestore.collection('companies').doc(companyId).update({
          'permanentJoinCode': code,
        });
        return code;
      } catch (e) {
        try {
          await indexRef.delete();
        } catch (_) {}
        rethrow;
      }
    }
    throw Exception('Could not make a company code. Try again.');
  }

  /// Ensures the company has a permanent join code (for existing tenants). Creator only.
  Future<String?> ensurePermanentJoinCodeForCompany({
    required String companyId,
    required String uid,
  }) async {
    final companyRef = _firestore.collection('companies').doc(companyId);
    final snap = await companyRef.get();
    if (!snap.exists) return null;
    final data = snap.data()!;
    final existing = (data['permanentJoinCode'] as String?)?.trim() ?? '';
    if (existing.isNotEmpty) return existing;
    final adminUid = data['adminUid'] as String? ?? '';
    if (adminUid != uid) {
      throw Exception('Only the company creator can make the first join code.');
    }
    final name = (data['companyName'] as String?)?.trim() ?? '';
    return _allocatePermanentJoinCode(companyId, name);
  }

  /// Regenerates permanent code (invalidates old index entry). Admin only on client.
  Future<String> regeneratePermanentJoinCode({
    required String companyId,
    required String companyName,
  }) async {
    final companyRef = _firestore.collection('companies').doc(companyId);
    final snap = await companyRef.get();
    if (!snap.exists) throw Exception('Company not found');
    final old = (snap.data()!['permanentJoinCode'] as String?)?.trim() ?? '';
    if (old.isNotEmpty) {
      await _firestore.collection('joinCodeIndex').doc(old).delete();
    }
    await companyRef.update({'permanentJoinCode': FieldValue.delete()});
    return _allocatePermanentJoinCode(companyId, companyName);
  }

  /// Fetches [permanentJoinCode] from company docs the user may need for the switcher UI.
  Future<Map<String, String>> getPermanentJoinCodesForCompanies(
    Iterable<String> companyIds,
  ) async {
    final meta = await getCompanySwitcherMeta(companyIds, '');
    return meta.joinCodes;
  }

  /// Join codes + which companies the user created (for generating first code / regenerate UX).
  Future<({Map<String, String> joinCodes, Set<String> creatorCompanyIds})>
  getCompanySwitcherMeta(Iterable<String> companyIds, String uid) async {
    final joinCodes = <String, String>{};
    final creatorCompanyIds = <String>{};
    final ids = companyIds.toSet().where((id) => id.isNotEmpty).toList();
    // Independent document reads — fetched together so the company switcher
    // opens in one round trip instead of one per membership.
    final docs = await Future.wait(
      ids.map((id) => _firestore.collection('companies').doc(id).get()),
    );
    for (var i = 0; i < ids.length; i++) {
      final doc = docs[i];
      if (!doc.exists) continue;
      final id = ids[i];
      final data = doc.data()!;
      final code = (data['permanentJoinCode'] as String?)?.trim() ?? '';
      if (code.isNotEmpty) joinCodes[id] = code;
      if (uid.isNotEmpty && (data['adminUid'] as String? ?? '') == uid) {
        creatorCompanyIds.add(id);
      }
    }
    return (joinCodes: joinCodes, creatorCompanyIds: creatorCompanyIds);
  }

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// The plan map a brand-new workspace is created with.
  ///
  /// This changes nothing about what a signup *gets*: a company doc with no
  /// `plan` field already falls back to [PlanCatalog.defaultId], which is MAX,
  /// and the security rules permit a self-signup to write `planId == 'max'` and
  /// nothing else. Writing it explicitly makes the grant visible in the console
  /// and attributes it to the founding-member offer while that is running.
  ///
  /// The cap is advisory — nothing counts signups atomically — so passing it
  /// only changes the note, never the tier. Best-effort throughout: a promo
  /// read must never be able to fail a registration.
  Future<Map<String, dynamic>> _signupPlan() async {
    var note = '';
    try {
      final promo = await PromoService().fetch();
      if (promo != null && promo.enabled && !promo.isFull) {
        note = 'One of the first ${promo.capCount} businesses';
      }
    } catch (_) {
      // No promo, or unreadable: fall through to a plain MAX grant.
    }
    return CompanyPlan(
      planId: PlanCatalog.maxId,
      startedAt: DateTime.now(),
      note: note,
    ).toMap();
  }

  /// The settings a workspace starts with. Only the module list: everything
  /// else falls back to its default when absent.
  ///
  /// Specialised modules start hidden so a new owner is not met with every
  /// feature at once (see [FeatureMap.hiddenForNewWorkspaces]); each can be
  /// switched on from Workspace features.
  static Map<String, dynamic> _newWorkspaceSettings() => {
    'hiddenFeatures': FeatureMap.hiddenForNewWorkspaces.toList()..sort(),
  };

  /// Register a new admin user: creates Firebase Auth account, a company doc,
  /// seeds default roles, and creates a user doc with the Owner role.
  Future<UserModel?> register({
    required String name,
    required String email,
    required String password,
    required String companyName,
    required String phone,
  }) async {
    try {
      // Signup may omit name / business name / phone. Fill stable defaults so
      // the company and user docs stay valid for older readers.
      final resolvedName = signupDisplayName(email: email, name: name);
      final resolvedCompany = signupCompanyName(companyName);
      final resolvedPhone = phone.trim();

      final UserCredential result = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (result.user != null) {
        final companyDoc = await _firestore.collection('companies').add({
          'companyName': resolvedCompany,
          'phone': resolvedPhone,
          'adminUid': result.user!.uid,
          'createdAt': Timestamp.now(),
          'plan': await _signupPlan(),
          'settings': _newWorkspaceSettings(),
        });

        // Best effort. The code only matters for inviting people, and the
        // company switcher allocates one on demand via
        // ensurePermanentJoinCodeForCompany. Failing signup over it stranded
        // the account: the company existed, the user doc did not, and the
        // email could not be reused.
        try {
          await _allocatePermanentJoinCode(companyDoc.id, resolvedCompany);
        } catch (_) {}

        final membership = CompanyMembership(
          companyId: companyDoc.id,
          companyName: resolvedCompany,
          role: 'admin',
          roleId: RoleModel.ownerRoleId,
        );

        final userModel = UserModel(
          uid: result.user!.uid,
          name: resolvedName,
          email: email,
          role: 'admin',
          roleId: RoleModel.ownerRoleId,
          companyId: companyDoc.id,
          companyName: resolvedCompany,
          phone: resolvedPhone,
          createdAt: DateTime.now(),
          // The per-user permissions map is for OVERRIDES. Omitting it makes
          // UserModel fall back to defaultPermissions, which writes a populated
          // map — and a self-created user doc may not carry permission grants,
          // so the write is rejected and signup dies after the company exists.
          // An owner needs no overrides anyway: effectivePermissions returns
          // allTrue() for an admin, and the owner role doc carries the rest.
          permissions: const {},
          companyMemberships: [membership],
        );

        // The user doc is what makes the account usable: without it
        // getUserData returns null, the app treats the session as signed out,
        // and the email cannot be re-registered. If it fails, take the empty
        // company back down so a retry starts clean instead of accumulating
        // orphans.
        try {
          await _firestore
              .collection('users')
              .doc(result.user!.uid)
              .set(userModel.toMap());
        } catch (e) {
          try {
            await _firestore
                .collection('companies')
                .doc(companyDoc.id)
                .delete();
          } catch (_) {}
          rethrow;
        }

        await _ensureMemberDoc(
          companyId: companyDoc.id,
          uid: result.user!.uid,
          role: 'admin',
          roleId: RoleModel.ownerRoleId,
          email: email,
          name: resolvedName,
        );

        // Roles are seeded last and are recoverable, so a failure here must
        // not strand the account either.
        try {
          await _seedDefaultRoles(companyDoc.id);
        } catch (_) {}

        return userModel;
      }
      return null;
    } catch (e) {
      rethrow;
    }
  }

  /// Register a staff user under an existing company.
  ///
  /// The account is created on a separate Auth instance ([_provisioningAuth]),
  /// so the admin's session never changes. Creating it on the app's own
  /// instance signed the session in as the new account until the admin was
  /// signed back in, and every Firestore listener open at that moment was
  /// re-sent as an account with no user doc, refused, and closed for good:
  /// stock, orders, invoices and notifications stopped updating until a
  /// restart.
  ///
  /// [adminPassword] confirms it is the admin at the keyboard. It is checked
  /// by reauthenticating, which leaves the session as it is.
  Future<UserModel?> registerStaff({
    required String name,
    required String email,
    required String password,
    required String companyId,
    required String companyName,
    required String adminPassword,
    String roleId = '',
  }) async {
    final admin = _auth.currentUser;
    final adminEmail = admin?.email ?? '';
    if (admin == null || adminEmail.isEmpty) {
      throw Exception('Sign in again to add staff.');
    }
    try {
      await admin.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: adminEmail,
          password: adminPassword,
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (const {
        'wrong-password',
        'invalid-credential',
        'invalid-login-credentials',
        'user-mismatch',
      }.contains(e.code)) {
        throw Exception(
          'Your password was not accepted. No account was created.',
        );
      }
      rethrow;
    }

    final effectiveRoleId = roleId.isEmpty ? RoleModel.staffRoleId : roleId;
    final provisioning = await _provisioningAuth();
    final result = await provisioning.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    final newUser = result.user;
    if (newUser == null) return null;

    try {
      final roleField = RoleModel.userRoleFieldForRoleId(effectiveRoleId);
      final staffUser = UserModel(
        uid: newUser.uid,
        name: name,
        email: email,
        role: roleField,
        roleId: effectiveRoleId,
        companyId: companyId,
        companyName: companyName,
        createdAt: DateTime.now(),
        permissions: const {},
        companyMemberships: [
          CompanyMembership(
            companyId: companyId,
            companyName: companyName,
            role: roleField,
            roleId: effectiveRoleId,
          ),
        ],
      );

      // Written by the admin, on the app's own instance: a self-create may not
      // claim a privileged role (that is the escalation the rules close), and
      // the admin provisioning the account is the one entitled to set it.
      await _firestore
          .collection('users')
          .doc(staffUser.uid)
          .set(staffUser.toMap());
      await _ensureMemberDoc(
        companyId: companyId,
        uid: staffUser.uid,
        role: staffUser.role,
        roleId: staffUser.roleId,
        email: staffUser.email,
        name: staffUser.name,
      );
      return staffUser;
    } catch (_) {
      // Not left behind as a login that belongs to no workspace, which would
      // also keep the email from being used again.
      try {
        await newUser.delete();
      } catch (_) {}
      rethrow;
    } finally {
      try {
        await provisioning.signOut();
      } catch (_) {}
    }
  }

  static const _provisioningAppName = 'staff-provisioning';

  /// An Auth instance of its own, for creating other people's accounts.
  ///
  /// Created once and kept: Auth instances are cached by app name, so an app
  /// deleted and re-created under the same name would get the old instance
  /// back. On web it keeps no session in browser storage.
  Future<FirebaseAuth> _provisioningAuth() async {
    for (final app in Firebase.apps) {
      if (app.name == _provisioningAppName) {
        return FirebaseAuth.instanceFor(app: app);
      }
    }
    final app = await Firebase.initializeApp(
      name: _provisioningAppName,
      options: Firebase.app().options,
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    if (DevEmulators.enabled) {
      await auth.useAuthEmulator(DevEmulators.host, DevEmulators.authPort);
    }
    if (kIsWeb) await auth.setPersistence(Persistence.NONE);
    return auth;
  }

  Future<UserModel?> login({
    required String email,
    required String password,
  }) async {
    try {
      final UserCredential result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (result.user != null) {
        return await getUserData(result.user!.uid);
      }
      return null;
    } catch (e) {
      rethrow;
    }
  }

  /// [keptFirst] takes the copy on this device when there is one, so a start
  /// without internet does not wait for the server. The caller watches the
  /// document as well, which brings anything newer.
  Future<UserModel?> getUserData(String uid, {bool keptFirst = false}) async {
    if (keptFirst) {
      try {
        final kept = await _firestore
            .collection('users')
            .doc(uid)
            .get(const GetOptions(source: Source.cache));
        if (kept.exists) return UserModel.fromMap(kept.data()!);
      } catch (_) {
        // Not on this device.
      }
    }
    try {
      final doc = await _firestore.collection('users').doc(uid).get();
      if (doc.exists) {
        return UserModel.fromMap(doc.data()!);
      }
      return null;
    } catch (e) {
      rethrow;
    }
  }

  Future<void> updateUserRole(String uid, String newRole) async {
    await _firestore.collection('users').doc(uid).update({'role': newRole});
  }

  /// Updates `roleId`, derived `role`, and matching `companyMemberships` entry.
  /// Gives [uid] the role [roleId] in [companyId], the workspace the admin is
  /// managing.
  ///
  /// The member doc is written first: it is the record the rules check a role
  /// against when the member later switches back into this workspace. This
  /// used to change the user doc alone, and only for whichever workspace the
  /// member happened to be active in, so a demotion did not stick (the member
  /// could restore the old role from the unchanged member doc) and a
  /// promotion locked them out of switching back ("not recorded as a member").
  Future<void> updateUserRoleAssignment(
    String uid,
    String roleId, {
    required String companyId,
  }) async {
    final roleField = RoleModel.userRoleFieldForRoleId(roleId);
    await _firestore
        .collection('companies')
        .doc(companyId)
        .collection('members')
        .doc(uid)
        .set({
          'uid': uid,
          'role': roleField,
          'roleId': roleId,
        }, SetOptions(merge: true));

    final ref = _firestore.collection('users').doc(uid);
    final snap = await ref.get();
    if (!snap.exists) {
      throw Exception('That account no longer exists.');
    }
    final data = snap.data()!;
    // Someone active in another workspace keeps that workspace's role on
    // their user doc; this one applies when they switch back (switchCompany
    // reads the member doc), and an admin here may not write their doc.
    if ((data['companyId'] ?? '') != companyId) return;

    final rawList = data['companyMemberships'];
    final List<Map<String, dynamic>> updatedMemberships = [];
    if (rawList is List) {
      for (final e in rawList) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        if (m['companyId']?.toString() == companyId) {
          m['role'] = roleField;
          m['roleId'] = roleId;
        }
        updatedMemberships.add(m);
      }
    }

    final update = <String, dynamic>{'role': roleField, 'roleId': roleId};
    if (updatedMemberships.isNotEmpty) {
      update['companyMemberships'] = updatedMemberships;
    }
    await ref.update(update);
  }

  /// Sets [uid]'s per-user overrides, scoped to [companyId] (the workspace
  /// whose admin is setting them). See overridesApplyTo in firestore.rules.
  Future<void> updateUserPermissions(
    String uid,
    Map<String, bool> perms, {
    required String companyId,
  }) async {
    await _firestore.collection('users').doc(uid).update({
      'permissions': perms,
      'permissionsCompanyId': companyId,
    });
  }

  /// Ties overrides written before scoping to the workspace the account is
  /// leaving, as part of the update that moves it. Otherwise, once it is in
  /// two workspaces, they would stop counting in the one that granted them.
  static Map<String, dynamic> _pinLegacyOverrides(Map<String, dynamic> data) {
    final perms = data['permissions'];
    final scope = (data['permissionsCompanyId'] ?? '') as String;
    final current = (data['companyId'] ?? '') as String;
    if (scope.isNotEmpty || current.isEmpty) return const {};
    if (perms is! Map || perms.isEmpty) return const {};
    return {'permissionsCompanyId': current};
  }

  Stream<List<UserModel>> getAllUsers({required String companyId}) {
    return _firestore
        .collection('users')
        .where('companyId', isEqualTo: companyId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => UserModel.fromMap(doc.data()))
              .toList(),
        );
  }

  Future<void> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } catch (e) {
      rethrow;
    }
  }

  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    try {
      final user = _auth.currentUser;
      if (user == null || user.email == null) {
        throw FirebaseAuthException(
          code: 'user-not-found',
          message: 'Nobody is signed in now.',
        );
      }

      final credential = EmailAuthProvider.credential(
        email: user.email!,
        password: currentPassword,
      );
      await user.reauthenticateWithCredential(credential);
      await user.updatePassword(newPassword);
    } catch (e) {
      rethrow;
    }
  }

  Future<void> updateProfile({
    required String uid,
    String? name,
    String? phone,
  }) async {
    final updates = <String, dynamic>{};
    if (name != null) updates['name'] = name;
    if (phone != null) updates['phone'] = phone;
    if (updates.isNotEmpty) {
      await _firestore.collection('users').doc(uid).update(updates);
    }
  }

  /// Gives the workspace [companyId] its real name.
  ///
  /// The name is copied onto the owner's user doc and membership, which is
  /// where the app reads it from, so both change together or not at all.
  Future<void> renameWorkspace({
    required String uid,
    required String companyId,
    required String name,
    required List<CompanyMembership> memberships,
  }) async {
    final batch = _firestore.batch()
      ..update(_firestore.collection('companies').doc(companyId), {
        'companyName': name,
      })
      ..update(_firestore.collection('users').doc(uid), {
        'companyName': name,
        if (memberships.isNotEmpty)
          'companyMemberships': [for (final m in memberships) m.toMap()],
      });
    await batch.commit();
  }

  Future<void> deleteAccount(String password) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'Nobody is signed in now.',
      );
    }

    final credential = EmailAuthProvider.credential(
      email: user.email!,
      password: password,
    );
    await user.reauthenticateWithCredential(credential);

    final userData = await getUserData(user.uid);
    if (userData == null) {
      throw Exception('User data not found.');
    }
    final uid = user.uid;

    final workspaces = <String>{
      userData.companyId,
      for (final m in userData.companyMemberships) m.companyId,
    }..remove('');

    // Only workspaces this account owns are deleted with it. This used to
    // decide by counting accounts with role 'admin' active in the workspace,
    // so a promoted admin could delete a workspace they did not own, and
    // admins active elsewhere were not counted.
    final owned = <String, String>{};
    for (final companyId in workspaces) {
      try {
        final company = await _firestore
            .collection('companies')
            .doc(companyId)
            .get();
        final data = company.data();
        if (data?['adminUid'] == uid) {
          owned[companyId] = (data?['companyName'] as String?) ?? '';
        }
      } on FirebaseException {
        // Not readable: not ours to delete.
      }
    }

    // Checked for every owned workspace before anything is deleted. A
    // workspace other people still use is theirs too: this used to delete it,
    // and their user docs with it.
    for (final entry in owned.entries) {
      if (await _hasOtherMembers(entry.key, uid)) {
        final name = entry.value.isEmpty ? 'a business' : entry.value;
        throw Exception(
          'You own $name, and other people still use it. Remove them in Users '
          'first. If you delete your account, their business is deleted too.',
        );
      }
    }

    for (final companyId in owned.keys) {
      await _deleteCompanyData(companyId, uid);
    }
    for (final companyId in workspaces.difference(owned.keys.toSet())) {
      await _dropMemberDoc(companyId: companyId, uid: uid);
    }

    await _firestore.collection('users').doc(uid).delete();
    await user.delete();
  }

  /// Whether anyone but [uid] belongs to [companyId]: a member doc, or a user
  /// doc active there (accounts from before member docs existed).
  Future<bool> _hasOtherMembers(String companyId, String uid) async {
    final members = await _firestore
        .collection('companies')
        .doc(companyId)
        .collection('members')
        .limit(5)
        .get();
    if (members.docs.any((d) => d.id != uid)) return true;
    final users = await _firestore
        .collection('users')
        .where('companyId', isEqualTo: companyId)
        .limit(5)
        .get();
    return users.docs.any((d) => d.id != uid);
  }

  /// Every collection a workspace keeps under its company doc.
  static const List<String> _companyCollections = [
    'products',
    'categories',
    'transactions',
    'vendors',
    'purchaseOrders',
    'salesOrders',
    'returns',
    'customers',
    'batches',
    'stockTakes',
    'stockHolds',
    'notifications',
    'warehouseZones',
    'invoices',
    'billingSequences',
    'boms',
    'serials',
    'transferOrders',
    'requisitions',
    'recurringInvoices',
    'priceLists',
    'landedCosts',
    'quotations',
    'shipments',
    'expenses',
    'registerSessions',
    'commissionPlans',
    'budgets',
    'serviceJobs',
    'jobWorkOrders',
    'feedback',
    'invites',
    'removedMembers',
    'auditLogs',
    'priceHistory',
    'roles',
    'members',
  ];

  /// Deletes a workspace [uid] owns and nobody else uses.
  ///
  /// Each collection is cleared as far as the rules allow and the rest is
  /// left behind, unreachable once the company doc is gone. This used to stop
  /// at the first refusal (audit logs, price history and the built-in roles
  /// cannot be deleted from the app), after the products, categories and
  /// transactions were already gone: the inventory was wiped and the account
  /// survived, with a raw error. The member doc goes last, because the
  /// deletes before it depend on it.
  Future<void> _deleteCompanyData(String companyId, String uid) async {
    // The rules admit deletes in the workspace the account is active in. If
    // it cannot switch there, the workspace is left as it is rather than the
    // whole deletion stopping halfway.
    try {
      await switchCompany(
        uid: uid,
        companyId: companyId,
        companyName: '',
        role: 'admin',
        roleId: RoleModel.ownerRoleId,
      );
    } catch (_) {
      return;
    }
    final companyRef = _firestore.collection('companies').doc(companyId);
    try {
      final code =
          ((await companyRef.get()).data()?['permanentJoinCode'] as String?)
              ?.trim() ??
          '';
      if (code.isNotEmpty) {
        await _firestore.collection('joinCodeIndex').doc(code).delete();
      }
    } catch (_) {}

    for (final sub in _companyCollections) {
      try {
        QuerySnapshot snapshot;
        do {
          snapshot = await companyRef.collection(sub).limit(400).get();
          final docs = snapshot.docs
              .where((d) => !(sub == 'members' && d.id == uid))
              .toList();
          if (docs.isEmpty) break;
          final batch = _firestore.batch();
          for (final doc in docs) {
            batch.delete(doc.reference);
          }
          await batch.commit();
        } while (snapshot.docs.length == 400);
      } catch (_) {
        // Refused (or one refused document sank the batch): leave the rest of
        // this collection and carry on.
      }
    }

    try {
      await companyRef.delete();
    } catch (_) {}
    try {
      await companyRef.collection('members').doc(uid).delete();
    } catch (_) {}
  }

  /// Removes [uid] from [companyId] without touching their other workspaces.
  ///
  /// This used to delete the person's user doc outright. That doc holds every
  /// workspace they belong to, so removing someone from one workspace cost
  /// them all of them, including any they owned, and left a login that could
  /// neither be used nor re-registered. See [MemberRemovalService.removeMember]
  /// for what happens now.
  ///
  /// The Firebase Auth account survives either way. Deleting another user's
  /// account needs the Admin SDK and cannot be done from the client.
  Future<void> removeMember({
    required String companyId,
    required String uid,
    String removedByUid = '',
    String name = '',
    String email = '',
  }) {
    return _members.removeMember(
      companyId: companyId,
      uid: uid,
      removedByUid: removedByUid,
      name: name,
      email: email,
    );
  }

  /// Live view of [uid]'s own user doc. The session watches it to notice being
  /// removed from its workspace while the app is open.
  Stream<DocumentSnapshot<Map<String, dynamic>>> watchUserDoc(String uid) {
    return _firestore.collection('users').doc(uid).snapshots();
  }

  /// Everyone holding a member doc in [companyId].
  Stream<List<WorkspaceMember>> watchMembers(String companyId) {
    return _members.watchMembers(companyId);
  }

  Future<bool> wasRemovedFrom({
    required String companyId,
    required String uid,
  }) {
    return _members.wasRemovedFrom(companyId: companyId, uid: uid);
  }

  Future<CompanyMembership> createNewCompany({
    required String uid,
    required String companyName,
  }) async {
    final companyDoc = await _firestore.collection('companies').add({
      'companyName': companyName,
      'adminUid': uid,
      'createdAt': Timestamp.now(),
      'settings': _newWorkspaceSettings(),
    });

    await _seedDefaultRoles(companyDoc.id);
    await _allocatePermanentJoinCode(companyDoc.id, companyName);

    final membership = CompanyMembership(
      companyId: companyDoc.id,
      companyName: companyName,
      role: 'admin',
      roleId: RoleModel.ownerRoleId,
    );

    final userDoc = await _firestore.collection('users').doc(uid).get();
    final data = userDoc.data() ?? {};
    final existing =
        (data['companyMemberships'] as List?)?.cast<Map<String, dynamic>>() ??
        [];

    // The member doc has to exist before the user doc moves to the new
    // workspace, because the rules only let an account switch into a
    // workspace it holds a member doc for. Written afterwards, as it used to
    // be, the switch was refused unless the account happened to administer its
    // current workspace, and the new workspace was left behind empty. That
    // covered everyone in the workspace-less state, where creating a workspace
    // is one of the three ways forward.
    await _ensureMemberDoc(
      companyId: companyDoc.id,
      uid: uid,
      role: 'admin',
      roleId: RoleModel.ownerRoleId,
      email: data['email']?.toString() ?? '',
      name: data['name']?.toString() ?? '',
    );

    if (existing.isEmpty) {
      final currentId = (data['companyId'] ?? '') as String;
      final currentName = (data['companyName'] ?? '') as String;
      final currentRole = (data['role'] ?? 'admin') as String;
      final currentRoleId = (data['roleId'] ?? '') as String;
      final currentMembership = CompanyMembership(
        companyId: currentId,
        companyName: currentName,
        role: currentRole,
        roleId: currentRoleId,
      );
      await _firestore.collection('users').doc(uid).update({
        'companyMemberships': [
          // A workspace-less account has no current membership to carry over.
          // Writing one anyway put a nameless entry in the company switcher.
          if (currentId.isNotEmpty) currentMembership.toMap(),
          membership.toMap(),
        ],
        'companyId': companyDoc.id,
        'companyName': companyName,
        'role': 'admin',
        'roleId': RoleModel.ownerRoleId,
        ..._pinLegacyOverrides(data),
      });
    } else {
      await _firestore.collection('users').doc(uid).update({
        'companyMemberships': FieldValue.arrayUnion([membership.toMap()]),
        'companyId': companyDoc.id,
        'companyName': companyName,
        'role': 'admin',
        'roleId': RoleModel.ownerRoleId,
        ..._pinLegacyOverrides(data),
      });
    }

    RagApiService.clearSession();
    return membership;
  }

  Future<void> switchCompany({
    required String uid,
    required String companyId,
    required String companyName,
    required String role,
    String roleId = '',
  }) async {
    // The role comes from the member doc, which only the workspace's admins
    // can change, rather than from the account's own cached list. After an
    // admin changed someone's role the cache was stale, and the rules (which
    // compare against the member doc) refused the switch.
    final granted = await _grantedRole(companyId: companyId, uid: uid);
    if (granted != null) (role, roleId) = granted;

    // Switching now requires a server-verified member doc for the target
    // workspace (see selfUserUpdateDoesNotEscalate in firestore.rules).
    // Memberships that predate member docs have none, so try to create one
    // first: the rules accept this for a workspace the user actually created,
    // which self-heals every owner without waiting for the backfill. Staff on
    // older memberships still need scripts/migrate_members.js to have run.
    await _ensureMemberDoc(
      companyId: companyId,
      uid: uid,
      role: role,
      roleId: roleId,
    );

    try {
      final ref = _firestore.collection('users').doc(uid);
      final data = (await ref.get()).data() ?? const {};
      // Keep the switcher's cached entry in step with what was granted.
      final memberships = [
        for (final m in (data['companyMemberships'] as List?) ?? const [])
          if (m is Map)
            m['companyId'] == companyId
                ? {
                    ...Map<String, dynamic>.from(m),
                    'role': role,
                    'roleId': roleId,
                  }
                : Map<String, dynamic>.from(m),
      ];
      await ref.update({
        'companyId': companyId,
        'companyName': companyName,
        'role': role,
        'roleId': roleId,
        if (memberships.isNotEmpty) 'companyMemberships': memberships,
        ..._pinLegacyOverrides(data),
      });
      RagApiService.clearSession();
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        if (await _members.wasRemovedFrom(companyId: companyId, uid: uid)) {
          // The entry is self-written and now points at a workspace that will
          // never let them back in, so drop it rather than offer it forever.
          await _forgetMembership(uid, companyId);
          throw Exception(
            'You were removed from $companyName, so it is not in your list now. Ask an '
            'admin there for a new invite.',
          );
        }
        throw Exception(
          'You are not a member of $companyName yet. Ask an admin for the join code.',
        );
      }
      rethrow;
    }
  }

  /// The role [uid]'s member doc in [companyId] records, or null if there is
  /// no member doc or it cannot be read.
  Future<(String, String)?> _grantedRole({
    required String companyId,
    required String uid,
  }) async {
    try {
      final member =
          (await _firestore
                  .collection('companies')
                  .doc(companyId)
                  .collection('members')
                  .doc(uid)
                  .get())
              .data();
      if (member == null) return null;
      final role = member['role'] as String? ?? '';
      final roleId = member['roleId'] as String? ?? '';
      if (role.isEmpty) return null;
      return (role, roleId);
    } catch (_) {
      return null;
    }
  }

  /// Drops [companyId] from the account's own membership list. Best-effort:
  /// it only tidies the company switcher.
  Future<void> _forgetMembership(String uid, String companyId) async {
    try {
      final ref = _firestore.collection('users').doc(uid);
      final data = (await ref.get()).data();
      if (data == null) return;
      await ref.update({
        'companyMemberships': MembershipAccess.membershipsWithout(
          data,
          companyId,
        ),
      });
    } catch (_) {}
  }

  Future<String> generateInviteCode({
    required String companyId,
    required String companyName,
  }) async {
    final rng = Random.secure();
    final code = List.generate(
      6,
      (_) => _joinCodeChars[rng.nextInt(_joinCodeChars.length)],
    ).join();

    await _firestore
        .collection('companies')
        .doc(companyId)
        .collection('invites')
        .doc(code)
        .set({
          'code': code,
          'companyId': companyId,
          'companyName': companyName,
          // Server time, because the rules compare it with the time a member
          // was removed: only an invite issued after the removal re-admits them.
          'createdAt': FieldValue.serverTimestamp(),
          'expiresAt': Timestamp.fromDate(
            DateTime.now().add(const Duration(days: 7)),
          ),
        });

    // Publish to the shared code index so joinCompany can resolve this without
    // a collectionGroup query (which has no rule and always denies). The index
    // holds only the company id and name — the invite doc above remains the
    // source of truth for expiry, and joinCompany re-reads it to enforce that.
    // Best-effort: an admin who cannot write the index still produced a valid
    // invite, and failing the whole call would be worse than a code that only
    // resolves once the index write succeeds.
    try {
      await _firestore.collection('joinCodeIndex').doc(code).set({
        'companyId': companyId,
        'companyName': companyName,
      });
    } catch (_) {}

    return code;
  }

  Future<CompanyMembership> joinCompany({
    required String uid,
    required String inviteCode,
  }) async {
    final normalized = inviteCode.trim().toUpperCase();
    if (normalized.length < 6) {
      throw Exception('Enter a 6-character code.');
    }

    String companyId;
    String companyName;

    // Best-effort only. There is no collection-group rule for `invites` — and
    // one cannot be written safely, since rules cannot constrain a query, so
    // `allow list` here would let anyone enumerate every workspace's codes.
    // This therefore throws permission-denied today. It used to do so
    // *unguarded*, which aborted the method before the joinCodeIndex lookup
    // below and made every join fail, valid codes included. Both code kinds are
    // published to joinCodeIndex now, so the fallback is the real path; this
    // stays only so an environment that does grant the query keeps its
    // single-read shortcut.
    QuerySnapshot<Map<String, dynamic>>? inviteQuery;
    try {
      inviteQuery = await _firestore
          .collectionGroup('invites')
          .where('code', isEqualTo: normalized)
          .limit(1)
          .get();
    } catch (_) {
      inviteQuery = null;
    }

    if (inviteQuery != null && inviteQuery.docs.isNotEmpty) {
      final invite = inviteQuery.docs.first.data();
      final expiresAt = (invite['expiresAt'] as Timestamp?)?.toDate();
      if (expiresAt != null && DateTime.now().isAfter(expiresAt)) {
        throw Exception(
          'This invite code is too old. Ask the admin for a new one.',
        );
      }
      companyId = invite['companyId'] as String;
      companyName = invite['companyName'] as String? ?? '';
    } else {
      final indexSnap = await _firestore
          .collection('joinCodeIndex')
          .doc(normalized)
          .get();
      if (!indexSnap.exists) {
        throw Exception('Wrong code. Use the company code or a new invite.');
      }
      final idx = indexSnap.data()!;
      companyId = idx['companyId'] as String;
      companyName = idx['companyName'] as String? ?? '';
      // The company document is not read here: someone joining is not a
      // member yet, so the rules refuse it, and reading it made every join by
      // code fail with a permission error. Whether the code is the current
      // permanent code or a live invite is checked by the rules when the
      // member doc is written (joinCodeAdmits). The invite doc, which anyone
      // signed in may read by id, is read only to explain an expired invite.
      final inviteDoc = await _firestore
          .collection('companies')
          .doc(companyId)
          .collection('invites')
          .doc(normalized)
          .get();
      if (inviteDoc.exists) {
        final expiresAt = (inviteDoc.data()?['expiresAt'] as Timestamp?)
            ?.toDate();
        if (expiresAt != null && DateTime.now().isAfter(expiresAt)) {
          throw Exception(
            'This invite code is too old. Ask the admin for a new one.',
          );
        }
      }
    }

    final userDoc = await _firestore.collection('users').doc(uid).get();
    final data = userDoc.data() ?? {};
    final existing =
        (data['companyMemberships'] as List?)?.cast<Map<String, dynamic>>() ??
        [];

    // Already a member: a code for your own workspace used to re-add you as
    // Staff, overwriting your member doc (an owner demoted themselves) and
    // adding a second entry to the company switcher.
    final mine = existing
        .map(CompanyMembership.fromMap)
        .where((m) => m.companyId == companyId)
        .firstOrNull;
    if (mine != null || data['companyId'] == companyId) {
      if (data['companyId'] == companyId) {
        throw Exception(
          'You are already in ${companyName.isEmpty ? 'this business' : companyName}.',
        );
      }
      await switchCompany(
        uid: uid,
        companyId: companyId,
        companyName: mine!.companyName.isEmpty ? companyName : mine.companyName,
        role: mine.role,
        roleId: mine.roleId,
      );
      return mine;
    }

    var membership = CompanyMembership(
      companyId: companyId,
      companyName: companyName,
      role: 'staff',
      roleId: RoleModel.staffRoleId,
    );

    // Record the server-verifiable membership. The code is passed through so
    // the rules can confirm it really maps to this company — unlike
    // companyMemberships below, which the client asserts about itself.
    await _ensureMemberDoc(
      companyId: companyId,
      uid: uid,
      role: membership.role,
      roleId: membership.roleId,
      joinCode: normalized,
      email: (data['email'] ?? '') as String,
      name: (data['name'] ?? '') as String,
    );
    // A member doc that already existed keeps the role it records, and the
    // rules compare the user doc against it.
    final granted = await _grantedRole(companyId: companyId, uid: uid);
    if (granted != null) {
      membership = CompanyMembership(
        companyId: companyId,
        companyName: companyName,
        role: granted.$1,
        roleId: granted.$2,
      );
    }

    final Map<String, dynamic> update;
    if (existing.isEmpty) {
      final currentId = (data['companyId'] ?? '') as String;
      final currentName = (data['companyName'] ?? '') as String;
      final currentRole = (data['role'] ?? 'admin') as String;
      final currentRoleId = (data['roleId'] ?? '') as String;
      final currentMembership = CompanyMembership(
        companyId: currentId,
        companyName: currentName,
        role: currentRole,
        roleId: currentRoleId,
      );
      update = {
        'companyMemberships': [
          // A workspace-less account has no current membership to carry over.
          // Writing one anyway put a nameless entry in the company switcher.
          if (currentId.isNotEmpty) currentMembership.toMap(),
          membership.toMap(),
        ],
        'companyId': companyId,
        'companyName': companyName,
        'role': membership.role,
        'roleId': membership.roleId,
        ..._pinLegacyOverrides(data),
      };
    } else {
      update = {
        'companyMemberships': FieldValue.arrayUnion([membership.toMap()]),
        'companyId': companyId,
        'companyName': companyName,
        'role': membership.role,
        'roleId': membership.roleId,
        ..._pinLegacyOverrides(data),
      };
    }

    try {
      await _firestore.collection('users').doc(uid).update(update);
      RagApiService.clearSession();
    } on FirebaseException catch (e) {
      // The rules refused the member doc above (the code is not live, or this
      // account was removed from the workspace), so the switch is refused
      // too. _ensureMemberDoc swallows its own failure, so this is where it
      // surfaces.
      if (e.code != 'permission-denied') rethrow;
      if (await _members.wasRemovedFrom(companyId: companyId, uid: uid)) {
        throw Exception(
          'You were removed from $companyName. Ask an admin there for a new invite code.',
        );
      }
      throw Exception(
        'This code could not add you to $companyName. Ask an admin for a new '
        'code.',
      );
    }

    return membership;
  }

  Future<void> leaveCompany({
    required String uid,
    required CompanyMembership membership,
  }) async {
    final ref = _firestore.collection('users').doc(uid);
    final snap = await ref.get();
    if (!snap.exists) {
      throw Exception('Your account could not be loaded. Please try again.');
    }

    // The owner cannot leave: the workspace would be left with nobody able to
    // manage it, and the rules refuse the member doc deletion anyway.
    try {
      final company = await _firestore
          .collection('companies')
          .doc(membership.companyId)
          .get();
      if (company.data()?['adminUid'] == uid) {
        throw Exception(
          'You own ${membership.companyName}, so you cannot leave it.',
        );
      }
    } on FirebaseException {
      // Unreadable: carry on, and let the rules decide.
    }

    final data = snap.data()!;
    final activeCompanyId = (data['companyId'] ?? '') as String;
    final rawList = data['companyMemberships'];
    final list = <Map<String, dynamic>>[];
    if (rawList is List) {
      for (final e in rawList) {
        if (e is Map) list.add(Map<String, dynamic>.from(e));
      }
    }

    Map<String, dynamic>? storedEntry;
    for (final m in list) {
      if ((m['companyId']?.toString() ?? '') == membership.companyId) {
        storedEntry = m;
        break;
      }
    }

    if (storedEntry == null) {
      if (list.isEmpty &&
          activeCompanyId.isNotEmpty &&
          activeCompanyId == membership.companyId) {
        await ref.update({
          'companyMemberships': <Map<String, dynamic>>[],
          'companyId': '',
          'companyName': '',
          'role': 'staff',
          'roleId': RoleModel.staffRoleId,
        });
        await _dropMemberDoc(companyId: membership.companyId, uid: uid);
        return;
      }
      throw Exception('You are not a member of ${membership.companyName}.');
    }

    final remaining = List<Map<String, dynamic>>.from(list);
    final removeIdx = remaining.indexWhere((m) => identical(m, storedEntry));
    if (removeIdx >= 0) remaining.removeAt(removeIdx);

    final updates = <String, dynamic>{
      'companyMemberships': FieldValue.arrayRemove([storedEntry]),
    };

    if (activeCompanyId == membership.companyId) {
      if (remaining.isNotEmpty) {
        final next = remaining.first;
        updates['companyId'] = next['companyId'] ?? '';
        updates['companyName'] = next['companyName'] ?? '';
        updates['role'] = next['role'] ?? 'staff';
        updates['roleId'] = next['roleId'] ?? '';
      } else {
        updates['companyId'] = '';
        updates['companyName'] = '';
        updates['role'] = 'staff';
        updates['roleId'] = RoleModel.staffRoleId;
      }
    }

    await ref.update(updates);
    RagApiService.clearSession();
    await _dropMemberDoc(companyId: membership.companyId, uid: uid);
  }

  /// Deletes the leaver's member doc, which is what the rules treat as access.
  /// Leaving used to edit the user doc only, so the leaver kept access and
  /// could switch straight back in. Best effort: the user doc has already
  /// changed, and an older ruleset refuses the deletion.
  Future<void> _dropMemberDoc({
    required String companyId,
    required String uid,
  }) async {
    try {
      await _firestore
          .collection('companies')
          .doc(companyId)
          .collection('members')
          .doc(uid)
          .delete();
    } catch (_) {}
  }

  Future<void> logout() async {
    try {
      await _auth.signOut();
    } finally {
      RagApiService.clearSession();
    }
  }

  /// Seed default system roles into a company's roles sub-collection.
  Future<void> _seedDefaultRoles(String companyId) async {
    final batch = _firestore.batch();
    for (final role in RoleModel.defaultRoles(companyId)) {
      final ref = _firestore
          .collection('companies')
          .doc(companyId)
          .collection('roles')
          .doc(role.id);
      batch.set(ref, role.toMap());
    }
    await batch.commit();
  }

  /// Seed default roles for an existing company if they don't exist yet.
  Future<void> ensureRolesSeeded(String companyId) async {
    final snapshot = await _firestore
        .collection('companies')
        .doc(companyId)
        .collection('roles')
        .limit(1)
        .get();
    if (snapshot.docs.isEmpty) {
      await _seedDefaultRoles(companyId);
    }
  }

  /// Migrate a legacy user (no roleId) to the new RBAC system.
  Future<void> migrateUserToRbac(String uid, String companyId) async {
    final doc = await _firestore.collection('users').doc(uid).get();
    if (!doc.exists) return;
    final data = doc.data()!;

    final currentRoleId = safeStringOrNull(data['roleId']);
    if (currentRoleId != null && currentRoleId.isNotEmpty) return;

    final role = (data['role'] ?? 'staff') as String;
    final String newRoleId;
    switch (role) {
      case 'admin':
        newRoleId = RoleModel.ownerRoleId;
      case 'manager':
        newRoleId = RoleModel.managerRoleId;
      case 'viewer':
        newRoleId = RoleModel.viewerRoleId;
      default:
        newRoleId = RoleModel.staffRoleId;
    }

    try {
      await _firestore.collection('users').doc(uid).update({
        'roleId': newRoleId,
      });
    } on FirebaseException catch (e) {
      // Best-effort. This is a *self*-update of roleId, and the security rules
      // only accept one that matches the workspace's member document (or comes
      // from the workspace's creator) — because roleId is what resolves a
      // user's permissions, so a self-asserted one is a privilege escalation.
      //
      // A legacy account promoted to admin by someone else therefore gets
      // denied here, and it must not take sign-in down with it: without a
      // roleId the user still works off their `role` and any per-user
      // permission overrides, which is exactly how they worked before RBAC. An
      // admin can set the role properly from User Management.
      if (e.code != 'permission-denied') rethrow;
    }
  }

  static String? safeStringOrNull(dynamic v) {
    if (v == null) return null;
    if (v is String) return v.isEmpty ? null : v;
    return v.toString();
  }

  static String getErrorMessage(dynamic error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'weak-password':
          return 'The password is too weak. Please use at least 6 characters.';
        case 'email-already-in-use':
          return 'An account already exists with this email.';
        case 'invalid-email':
          return 'Please enter a valid email address.';
        case 'user-not-found':
          return 'No account found with this email.';
        case 'wrong-password':
          return 'Incorrect password. Please try again.';
        case 'user-disabled':
          return 'This account has been disabled.';
        case 'too-many-requests':
          return 'You tried too many times. Please try again later.';
        case 'invalid-credential':
          return 'Invalid email or password. Please try again.';
        default:
          return 'Something went wrong. Please try again.';
      }
    }
    return error.toString();
  }
}
