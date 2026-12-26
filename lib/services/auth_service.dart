import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:cloud_firestore/cloud_firestore.dart';
import '../config/feature_map.dart';
import '../models/user_model.dart';
import '../models/workspace_member_model.dart';
import 'key_service.dart';
import 'member_removal_service.dart';
import 'membership_access.dart';
import 'people_service.dart';
import 'platform_api.dart';
import 'platform_news_service.dart';
import 'promo_service.dart';
import 'rag_api_service.dart';
import 'shop_code_service.dart';
import 'side_accounts.dart';
import '../models/role_model.dart';
import '../utils/parse_helpers.dart';
import '../utils/person_key.dart';
import '../utils/signup_defaults.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  late final MemberRemovalService _members = MemberRemovalService(
    firestore: _firestore,
  );

  User? get currentUser => _auth.currentUser;

  /// Who somebody is says the name of their record. The `uid` in it is a copy,
  /// and one without it was nobody to the rest of the app.
  static UserModel _personFrom(DocumentSnapshot<Map<String, dynamic>> doc) =>
      UserModel.fromMap({...doc.data()!, 'uid': doc.id});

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
    DocumentReference<Map<String, dynamic>>? invite,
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
      final step = _firestore.batch()
        ..set(ref, {
          'uid': uid,
          'role': role,
          'roleId': roleId,
          'email': email,
          'name': name,
          if (joinCode.isNotEmpty) 'joinCode': joinCode,
          'joinedAt': Timestamp.now(),
        }, SetOptions(merge: true));
      // An invite is for one person. It lets nobody in after this.
      if (invite != null) {
        step.update(invite, {
          'usedBy': uid,
          'usedAt': FieldValue.serverTimestamp(),
        });
      }
      await step.commit();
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
      final code = ShopCodeService.random();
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
    throw Exception('Could not make a shop code. Try again.');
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
      throw Exception('Only the owner can make the first shop code.');
    }
    final name = (data['companyName'] as String?)?.trim() ?? '';
    return _allocatePermanentJoinCode(companyId, name);
  }

  /// A new code for the shop. The old one lets nobody in any more.
  Future<String> regeneratePermanentJoinCode(String companyId) =>
      ShopCodeService(firestore: _firestore).change(companyId);

  /// Fetches [permanentJoinCode] from company docs the user may need for the switcher UI.
  Future<Map<String, String>> getPermanentJoinCodesForCompanies(
    Iterable<String> companyIds,
  ) async {
    final meta = await getCompanySwitcherMeta(companyIds, '');
    return meta.joinCodes;
  }

  /// What the owner of [companyId] is called. Empty when nobody can tell.
  ///
  /// The member doc, not the owner's own record: that one can only be read
  /// while the owner has this shop open.
  Future<String> ownerNameOf(String companyId) async {
    try {
      final company = _firestore.collection('companies').doc(companyId);
      final uid = (await company.get()).data()?['adminUid'];
      if (uid is! String || uid.isEmpty) return '';
      final member = await company.collection('members').doc(uid).get();
      return (member.data()?['name'] as String?)?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Join codes + which companies the user created (for generating first code / regenerate UX).
  Future<({Map<String, String> joinCodes, Set<String> creatorCompanyIds})>
  getCompanySwitcherMeta(Iterable<String> companyIds, String uid) async {
    final joinCodes = <String, String>{};
    final creatorCompanyIds = <String>{};
    final ids = companyIds.toSet().where((id) => id.isNotEmpty).toList();
    // Independent document reads — fetched together so the company switcher
    // opens in one round trip instead of one per membership. One that this person
    // is not in any more is passed over.
    final docs = await Future.wait(
      ids.map((id) async {
        try {
          return await _firestore.collection('companies').doc(id).get();
        } on FirebaseException catch (e) {
          if (e.code != 'permission-denied') rethrow;
          return null;
        }
      }),
    );
    for (var i = 0; i < ids.length; i++) {
      final doc = docs[i];
      if (doc == null || !doc.exists) continue;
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

  /// The plan map a brand-new workspace is created with: what the platform
  /// gives new companies today, which is MAX until it says something else. The
  /// security rules let nobody write another one.
  ///
  /// Throws, in words for whoever is there, when nobody can sign up right now.
  /// That has to be known before an account is made: without a company it was of
  /// no use, and its email was taken.
  ///
  /// The note names the founding-member offer while that is running. Its cap is
  /// advisory — nothing counts signups atomically — so passing it only changes
  /// the note, never the tier. Best-effort: a promo read must never be able to
  /// fail a registration.
  Future<Map<String, dynamic>> _signupPlan() async {
    final platform = await PlatformNewsService(
      firestore: _firestore,
    ).fetchConfig();
    if (!platform.signupsOpen) {
      throw Exception(
        platform.signupsNote.isEmpty
            ? 'New shops cannot be opened right now. Please try again later.'
            : platform.signupsNote,
      );
    }
    var note = '';
    try {
      final promo = await PromoService().fetch();
      if (promo != null && promo.enabled && !promo.isFull) {
        note = 'One of the first ${promo.capCount} businesses';
      }
    } catch (_) {
      // No promo, or unreadable: fall through to a plain MAX grant.
    }
    return platform.startingPlan(note: note).toMap();
  }

  /// The settings a workspace starts with. Everything else falls back to its
  /// default when absent.
  ///
  /// Specialised modules start hidden so a new owner is not met with every
  /// feature at once (see [FeatureMap.hiddenForNewWorkspaces]); each can be
  /// switched on from Workspace features.
  static Map<String, dynamic> newWorkspaceSettings() => {
    'hiddenFeatures': FeatureMap.hiddenForNewWorkspaces.toList()..sort(),
    // Shops from before keep what they have.
    'billing': {
      // A bill of 116.82 is paid with 117, and the 18 paise stayed open.
      'enableRoundOff': true,
      // An order beside every bill is for the few who check goods against orders.
      // For the others it filled the list of customer orders with every sale.
      'autoCreateSalesOrderForStandaloneSales': false,
      'autoCreatePurchaseOrderForStandaloneBills': false,
    },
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
      final plan = await _signupPlan();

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
          'plan': plan,
          'settings': newWorkspaceSettings(),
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
            // The rules let a company go only once its owner's role is there:
            // that stays behind, and the id is not given out again.
            await _seedDefaultRoles(companyDoc.id);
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

  /// Makes sure it is the owner who holds the phone, not a helper who found it
  /// open. The session stays as it is.
  Future<void> confirmOwner(String password) async {
    final owner = _auth.currentUser;
    final email = owner?.email ?? '';
    if (owner == null || email.isEmpty) {
      throw Exception('Sign in again first.');
    }
    try {
      await owner.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: password),
      );
    } on FirebaseAuthException catch (e) {
      if (!SideAccounts.isWrongPassword(e)) rethrow;
      throw Exception('Your password was not accepted. Nothing was changed.');
    }
  }

  /// Register a staff user under an existing company.
  ///
  /// The account is created on a separate Auth instance ([SideAccounts]), so the
  /// admin's session never changes.
  ///
  /// [adminPassword] confirms it is the admin at the keyboard.
  Future<UserModel?> registerStaff({
    required String name,
    required String email,
    required String password,
    required String companyId,
    required String companyName,
    required String adminPassword,
    String roleId = '',
    RoleModel? newRole,
  }) async {
    await confirmOwner(adminPassword);
    final effectiveRoleId = roleId.isEmpty ? RoleModel.staffRoleId : roleId;
    await _makeRole(companyId, newRole);
    final roleField = RoleModel.userRoleFieldForRoleId(effectiveRoleId);
    UserModel? staffUser;
    await const SideAccounts().create(
      address: email,
      password: password,
      write: (uid) async {
        final made = staffUser = UserModel(
          uid: uid,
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
        // Written by the admin, on the app's own instance: a self-create may
        // not claim a privileged role (that is the escalation the rules close),
        // and the admin provisioning the account is the one entitled to set it.
        await _firestore.collection('users').doc(uid).set(made.toMap());
        await _ensureMemberDoc(
          companyId: companyId,
          uid: uid,
          role: made.role,
          roleId: made.roleId,
          email: made.email,
          name: made.name,
        );
      },
    );
    return staffUser;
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
        if (kept.exists) return _personFrom(kept);
      } catch (_) {
        // Not on this device.
      }
    }
    try {
      final doc = await _firestore.collection('users').doc(uid).get();
      if (doc.exists) {
        return _personFrom(doc);
      }
      return null;
    } catch (e) {
      rethrow;
    }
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
        .map((snapshot) => snapshot.docs.map(_personFrom).toList());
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
      password: PersonKey.secretOf(user.email!, password),
    );
    await user.reauthenticateWithCredential(credential);
    // The server wants to see that the password was given just now.
    await user.getIdToken(true);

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
        final name = entry.value.isEmpty ? 'a shop' : entry.value;
        throw Exception(
          'You own $name, and other people still work in it. Remove them under '
          'People first. If you delete your account, their shop is deleted too.',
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
    'khata',
    'receipts',
    'imports',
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
    'keys',
    'removedMembers',
    'auditLogs',
    'priceHistory',
    'roles',
    'members',
  ];

  /// Collections under the documents of those. Deleting a document leaves them:
  /// the parts of a list that was brought would go on holding buying prices.
  static const Map<String, List<String>> _nestedCollections = {
    'imports': ['parts'],
  };

  /// Deletes a workspace [uid] owns and nobody else uses: all of it, on the
  /// server. Without the server the app does what it can.
  Future<void> _deleteCompanyData(String companyId, String uid) async {
    try {
      await PlatformApi().leave(companyId);
    } on PlatformException catch (e) {
      debugPrint('The shop is deleted from here: ${e.code}');
      await _deleteWhatRulesAllow(companyId, uid);
    }
  }

  /// Each collection is cleared as far as the rules allow and the rest is
  /// left behind, unreachable once the company doc is gone. This used to stop
  /// at the first refusal (audit logs, price history and the built-in roles
  /// cannot be deleted from the app), after the products, categories and
  /// transactions were already gone: the inventory was wiped and the account
  /// survived, with a raw error. The member doc goes last, because the
  /// deletes before it depend on it.
  Future<void> _deleteWhatRulesAllow(String companyId, String uid) async {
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
    await KeyService.dropTags(companyId, firestore: _firestore);

    for (final sub in _companyCollections) {
      try {
        QuerySnapshot snapshot;
        do {
          snapshot = await companyRef.collection(sub).limit(400).get();
          final docs = snapshot.docs
              .where((d) => !(sub == 'members' && d.id == uid))
              .toList();
          if (docs.isEmpty) break;
          for (final below in _nestedCollections[sub] ?? const <String>[]) {
            for (final doc in docs) {
              await _drain(doc.reference.collection(below));
            }
          }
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
      // Only with its owner's role in it, see [register].
      await ensureRolesSeeded(companyId);
      await companyRef.delete();
    } catch (_) {}
    try {
      await companyRef.collection('members').doc(uid).delete();
    } catch (_) {}
  }

  Future<void> _drain(CollectionReference all) async {
    QuerySnapshot snapshot;
    do {
      snapshot = await all.limit(400).get();
      if (snapshot.docs.isEmpty) return;
      final batch = _firestore.batch();
      for (final doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } while (snapshot.docs.length == 400);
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
  Future<bool> removeMember({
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
    final plan = await _signupPlan();
    final companyDoc = await _firestore.collection('companies').add({
      'companyName': companyName,
      'adminUid': uid,
      'createdAt': Timestamp.now(),
      'plan': plan,
      'settings': newWorkspaceSettings(),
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
            'You were taken out of $companyName, so it is not in your list now. '
            'Ask the owner there for a new invite.',
          );
        }
        throw Exception(
          'You are not in $companyName yet. Ask the owner for the shop code.',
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

  /// A job of `ShopRooms` gets its role when the first person is given it.
  Future<void> _makeRole(String companyId, RoleModel? role) async {
    if (role == null) return;
    await _firestore
        .collection('companies')
        .doc(companyId)
        .collection('roles')
        .doc(role.id)
        .set(role.toMap());
  }

  Future<String> generateInviteCode({
    required String companyId,
    required String companyName,
    String roleId = RoleModel.staffRoleId,
    RoleModel? newRole,
  }) async {
    final code = ShopCodeService.random();
    await _makeRole(companyId, newRole);

    await _firestore
        .collection('companies')
        .doc(companyId)
        .collection('invites')
        .doc(code)
        .set({
          'code': code,
          'companyId': companyId,
          'companyName': companyName,
          // What they will be. The rules let them in with this and nothing
          // else, and never as an admin.
          'roleId': roleId,
          'role': RoleModel.userRoleFieldForRoleId(roleId),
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

  /// The name of the shop that [code] lets one into. Empty when that is not
  /// known.
  Future<String> shopOfCode(String code) async {
    try {
      final entry = await _firestore
          .collection('joinCodeIndex')
          .doc(code)
          .get();
      return safeString(entry.data()?['companyName']);
    } catch (_) {
      return '';
    }
  }

  static Map<String, dynamic> _newRecordOf(User? user) {
    final email = user?.email ?? '';
    final name = (user?.displayName ?? '').trim();
    return UserModel(
      uid: user?.uid ?? '',
      name: name.isEmpty ? email.split('@').first : name,
      email: email,
      role: 'staff',
      companyId: '',
      createdAt: DateTime.now(),
      // Their job says what they may do. The rules take nothing else from
      // somebody who writes their own record.
      permissions: const {},
    ).toMap();
  }

  /// A new record for whoever is signed in and has none: the database was
  /// emptied, or an older app deleted it. They are then in no shop, and open or
  /// join one. They used to be turned away here for good, for the email could
  /// not sign up again either.
  ///
  /// Null for a key, which belongs to one shop and opens nothing without it, and
  /// for an account that is gone or was stopped: a pass that was given out before
  /// is good for a while longer, so it is renewed first.
  Future<UserModel?> startOver() async {
    final user = _auth.currentUser;
    if (user == null || PersonKey.isKey(user.email ?? '')) return null;
    await user.getIdToken(true);
    final record = _newRecordOf(user);
    await _firestore.collection('users').doc(user.uid).set(record);
    return UserModel.fromMap(record);
  }

  /// When this session began, by the sign-in service's own clock.
  DateTime? get signedInAt => _auth.currentUser?.metadata.lastSignInTime;

  /// Asks for a mail that proves whose mailbox this is.
  Future<void> sendProofMail() async =>
      _auth.currentUser?.sendEmailVerification();

  /// Whether the mailbox is proved by now. Asks anew, for the link was pressed
  /// somewhere else.
  Future<bool> hasProvedMailbox() async {
    await _auth.currentUser?.reload();
    final proved = _auth.currentUser?.emailVerified ?? false;
    if (proved) await _auth.currentUser?.getIdToken(true);
    return proved;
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
    // The shop's own code lets in as Staff, an invite as what it says.
    var job = ('staff', RoleModel.staffRoleId);
    DocumentReference<Map<String, dynamic>>? invite;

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
      final found = inviteQuery.docs.first.data();
      final expiresAt = (found['expiresAt'] as Timestamp?)?.toDate();
      if (expiresAt != null && DateTime.now().isAfter(expiresAt)) {
        throw Exception('This invite is too old. Ask the owner for a new one.');
      }
      companyId = found['companyId'] as String;
      companyName = found['companyName'] as String? ?? '';
    } else {
      final indexSnap = await _firestore
          .collection('joinCodeIndex')
          .doc(normalized)
          .get();
      if (!indexSnap.exists) {
        throw Exception(
          'Wrong code. Ask the owner of that shop for a new one.',
        );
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
        invite = inviteDoc.reference;
        final invited = inviteDoc.data()!;
        // Not for whoever used it themselves: the internet went away half-way,
        // and they try again.
        if (!['', null, uid].contains(invited['usedBy'])) {
          throw Exception(
            'Somebody came in with this invite already. Ask the owner for one '
            'of your own.',
          );
        }
        if (invited['roleId'] case final String id
            when id.isNotEmpty && !RoleModel.fullIds.contains(id)) {
          job = (RoleModel.userRoleFieldForRoleId(id), id);
        }
        final expiresAt = (invited['expiresAt'] as Timestamp?)?.toDate();
        if (expiresAt != null && DateTime.now().isAfter(expiresAt)) {
          throw Exception(
            'This invite is too old. Ask the owner for a new one.',
          );
        }
      }
    }

    final userRef = _firestore.collection('users').doc(uid);
    final userDoc = await userRef.get();
    // An older build deleted the record of whoever was taken out of their only
    // shop. An invite makes them a new one: there was no other way back in.
    final data = userDoc.data() ?? _newRecordOf(_auth.currentUser);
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
          'You are already in ${companyName.isEmpty ? 'this shop' : companyName}.',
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
      role: job.$1,
      roleId: job.$2,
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
      invite: invite,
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
      await (userDoc.exists
          ? userRef.update(update)
          : userRef.set({...data, ...update}));
      RagApiService.clearSession();
    } on FirebaseException catch (e) {
      // The rules refused the member doc above (the code is not live, or this
      // account was removed from the workspace), so the switch is refused
      // too. _ensureMemberDoc swallows its own failure, so this is where it
      // surfaces.
      if (e.code != 'permission-denied') rethrow;
      if (await _members.wasRemovedFrom(companyId: companyId, uid: uid)) {
        throw Exception(
          'You were taken out of $companyName. Ask the owner there for a new '
          'invite.',
        );
      }
      throw Exception(
        'This code did not let you into $companyName. Ask the owner for a new '
        'one.',
      );
    }

    final name = (data['name'] ?? '') as String;
    await PeopleService(
      companyId: companyId,
      byUid: uid,
      byName: name,
      firestore: _firestore,
    ).tellJoined(uid: uid, name: name, invited: invite != null);
    return membership;
  }

  Future<void> leaveCompany({
    required String uid,
    required CompanyMembership membership,
  }) async {
    final ref = _firestore.collection('users').doc(uid);
    final snap = await ref.get();
    if (!snap.exists) {
      throw Exception('Your account did not load. Try again.');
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
      throw Exception('You are not in ${membership.companyName}.');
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
          return 'This password is too easy. Use 6 letters or numbers, or more.';
        case 'email-already-in-use':
          return 'This email already has an account. Sign in instead.';
        case 'invalid-email':
          return 'This email does not look right.';
        case 'user-not-found':
          return 'No account has this email.';
        case 'wrong-password':
          return 'The password is wrong. Try again.';
        case 'user-disabled':
          return 'This account was stopped. Ask support.';
        case 'network-request-failed':
          return 'No internet. Check it, then try again.';
        case 'too-many-requests':
          return 'You tried too many times. Wait a few minutes and try again.';
        case 'invalid-credential':
          return 'The email or the password is wrong. Try again.';
        default:
          return 'Something went wrong. Try again.';
      }
    }
    return error.toString();
  }
}
