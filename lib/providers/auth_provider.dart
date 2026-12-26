import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../config/permissions.dart';
import '../models/role_model.dart';
import '../models/user_model.dart';
import '../models/workspace_member_model.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/key_service.dart';
import '../services/keys_on_device.dart';
import '../services/membership_access.dart';
import '../services/people_service.dart';
import '../services/side_accounts.dart';
import '../providers/role_provider.dart';
import '../utils/error_helpers.dart';
import '../utils/person_key.dart';
import '../utils/web_device.dart';

/// What came of removing somebody.
enum Removal {
  failed,
  done,

  /// They are out, but the shop's code is still the one they know.
  codeStillOld,
}

/// What came of adding somebody.
enum Hiring {
  failed,
  done,

  /// The email has an account already. They can come in with it, by an invite.
  hasAccount,
}

class AuthProvider extends ChangeNotifier {
  final AuthService _authService = AuthService();

  UserModel? _currentUser;
  bool _isLoading = false;
  String? _errorMessage;
  bool _sessionExpired = false;

  /// True while [logout] or [deleteAccount] runs. Firebase may report the
  /// sign-out before they have cleared the user, and the auth listener then
  /// took the user's own sign-out for an expired session.
  bool _signingOut = false;

  /// They are on their way out, and may be taking their shop along: that it is
  /// gone then is no news to them.
  bool get isLeaving => _signingOut;

  RoleProvider? _roleProvider;
  StreamSubscription<User?>? _authStateSub;

  /// Live view of the signed-in account's own user doc. See [_watchUserDoc].
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userDocSub;
  String? _userDocSubUid;
  int _userDocWatchFailures = 0;

  /// Why the session just lost access, for the UI to tell the user.
  String? _accessNotice;
  int _accessNoticeEpoch = 0;

  /// A stand-in user used while a platform admin inspects a workspace.
  ///
  /// Null in every ordinary session.
  UserModel? _inspectionUser;

  /// The user the rest of the app should behave as.
  ///
  /// During a workspace inspection this is a synthetic, view-only user bound to
  /// the inspected workspace, so every screen loads that tenant's data with its
  /// mutating controls gated off. [signedInUser] remains the real account.
  UserModel? get currentUser => _inspectionUser ?? _currentUser;

  /// The account actually signed in, ignoring any inspection override.
  UserModel? get signedInUser => _currentUser;

  bool get isInspecting => _inspectionUser != null;

  /// Whether a platform admin works in the company they are in, with every
  /// right. The database lets them because of a door that names the company; see
  /// `SuperAdminService.enterCompany`.
  bool get isWorkingInside => _inspectionUser != null && _worksInside;
  bool _worksInside = false;

  /// Only looks at somebody else's company: nothing can be changed.
  bool get isOnlyLooking => _inspectionUser != null && !_worksInside;

  /// What support is called in a company's own log, and on what it writes there.
  static const String supportName = 'SmartShelfKart support';

  /// Gives the shop somebody works inside another name. It stands on the records
  /// of everybody there, which only the server can change.
  Future<void> Function(String name)? _renameInside;

  /// Rebinds this session to [companyId]: as a read-only observer, or with
  /// [work] as somebody who may do everything there.
  void beginInspection({
    required String companyId,
    required String companyName,
    bool work = false,
    Future<void> Function(String name)? rename,
  }) {
    final real = _currentUser;
    if (real == null) return;
    _worksInside = work;
    _renameInside = rename;
    _inspectionUser = real.copyWith(
      companyId: companyId,
      companyName: companyName,
      companyMemberships: const [],
      name: work ? supportName : null,
      // Not 'admin'/'owner' for somebody who only looks:
      // UserModel.effectivePermissions short-circuits to allTrue() for those,
      // which would hand the inspector every write control in the UI.
      role: work ? 'admin' : 'viewer',
      roleId: work ? RoleModel.adminRoleId : '',
      permissions: work ? const {} : AppPermissions.viewOnly(),
    );
    // Set directly so a later role-stream emission cannot resolve this
    // synthetic user against the inspected tenant's role documents.
    if (!work) _inspectionUser!.resolvedPermissions = AppPermissions.viewOnly();
    notifyListeners();
  }

  void endInspection() {
    if (_inspectionUser == null) return;
    _clearInspection();
    notifyListeners();
  }

  /// Drops any inspection override without notifying.
  ///
  /// For teardown paths (logout, session expiry, account deletion) that clear
  /// [_currentUser] and notify once themselves. Inspection used to be cleared
  /// *only* by the banner's "Return to console" button, so signing out mid-
  /// inspection left [_inspectionUser] set: [currentUser] then still returned a
  /// synthetic user carrying the inspected tenant's companyId and the previous
  /// admin's uid, and the next person to sign in on this instance had every
  /// provider bound to a workspace they had never touched.
  void _clearInspection() {
    _inspectionUser = null;
    _worksInside = false;
    _renameInside = null;
  }

  /// True (with an error surfaced) when a mutation was attempted mid-inspection.
  ///
  /// Guards the calls that act on the *real* account — opening, joining, leaving
  /// a shop — while the rest of the app is bound to the inspected one: they
  /// would quietly change the inspector's own workspaces.
  bool _refuseWhileInspecting() {
    if (!isInspecting) return false;
    _errorMessage =
        'You are inside another shop. Go back to the console first.';
    notifyListeners();
    return true;
  }

  /// The same for what changes the shop that is open. That is what somebody who
  /// works inside is there for.
  bool _refuseWhileLooking() => !isWorkingInside && _refuseWhileInspecting();

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isLoggedIn => _currentUser != null;
  // Follows [currentUser], not the real account: during an inspection the
  // synthetic user is a 'viewer', and reporting isAdmin from the real admin
  // account left admin-only controls on screen throughout a session the banner
  // was calling view-only.
  bool get isAdmin => currentUser?.isAdmin ?? false;
  bool get sessionExpired => _sessionExpired;

  /// Set when the session loses access underneath the user: an admin removed
  /// them from the workspace they were using, or their account record is gone.
  /// The app shell shows it; [accessNoticeEpoch] changes each time a new one is
  /// raised, so the shell can react once per notice.
  String? get accessNotice => _accessNotice;
  int get accessNoticeEpoch => _accessNoticeEpoch;

  /// Drops the notice once it has been shown. Does not notify: nothing needs to
  /// rebuild because a message was read.
  void clearAccessNotice() {
    _accessNotice = null;
  }

  void _raiseAccessNotice(String message) {
    _accessNotice = message;
    _accessNoticeEpoch++;
  }

  static String _lostAccessNotice(String companyName) => companyName.isEmpty
      ? 'You are not in your shop any more.'
      : 'You are not in $companyName any more.';

  static String _removedByAdminNotice(String companyName) => companyName.isEmpty
      ? 'You were taken out of this shop.'
      : 'You were taken out of $companyName.';

  static String _blockedNotice(UserModel user) => user.blockedNote.isEmpty
      ? 'This account was stopped. Ask support if you think that is a mistake.'
      : 'This account was stopped: ${user.blockedNote}';
  static const String _signedOutNotice =
      'You were signed out on every device. Sign in again.';

  static const String _noAccountRecordNotice =
      'You are in no shop now. If you work in one, ask the owner for a key or an '
      'invite.';

  /// Re-resolve when the roles stream emits (roles load after first frame).
  void _onRoleProviderChanged() {
    _resolveUserPermissions();
    notifyListeners();
  }

  /// Attach the RoleProvider so resolved permissions can be computed.
  void attachRoleProvider(RoleProvider roleProvider) {
    _roleProvider?.removeListener(_onRoleProviderChanged);
    _roleProvider = roleProvider;
    _roleProvider!.addListener(_onRoleProviderChanged);
    _resolveUserPermissions();
    notifyListeners();
  }

  void detachRoleProvider() {
    _roleProvider?.removeListener(_onRoleProviderChanged);
    _roleProvider = null;
  }

  @override
  void dispose() {
    _authStateSub?.cancel();
    _stopWatchingUserDoc();
    detachRoleProvider();
    super.dispose();
  }

  /// Watches the signed-in account's own user doc for as long as it is signed
  /// in.
  ///
  /// Nothing watched it before, so a person an admin removed kept their whole
  /// session. The rules refused every new read and write, but the app stayed
  /// on Home showing permission errors until it was restarted. Now a removal
  /// lands within moments. The account is detached from the workspace (see
  /// MembershipAccess.detachFields), the shell drops it into the workspace-less
  /// screen with an explanation, and an account whose doc was deleted outright
  /// (by an older build) is signed out with one.
  ///
  /// Other server-side changes are adopted too, such as a role or permission
  /// an admin changed, or a switch made on another device. The rules already
  /// apply those to every request, so the session catching up keeps what the
  /// app shows in line with what it is allowed to do.
  void _watchUserDoc() {
    final uid = _currentUser?.uid ?? '';
    if (uid.isEmpty) {
      _stopWatchingUserDoc();
      return;
    }
    if (_userDocSub != null && _userDocSubUid == uid) return;
    _stopWatchingUserDoc();
    _userDocSubUid = uid;
    late final StreamSubscription<DocumentSnapshot<Map<String, dynamic>>> sub;
    sub = _authService
        .watchUserDoc(uid)
        .listen(
          (snap) {
            _userDocWatchFailures = 0;
            _onUserDocSnapshot(snap);
          },
          // Firestore closes a listener that errors. The usual cause is the session
          // briefly belonging to another account (adding staff signs in as the new
          // account and back), which is not a removal. Forget this one. The auth
          // listener starts a fresh one when the session is back on this account,
          // or, if it already is, a retry below does.
          onError: (Object _) {
            if (!identical(_userDocSub, sub)) return;
            _userDocSub = null;
            _userDocSubUid = null;
            if (++_userDocWatchFailures > 5) return;
            Future<void>.delayed(const Duration(seconds: 2), () {
              if (_userDocSub == null &&
                  _currentUser?.uid == uid &&
                  _authService.currentUser?.uid == uid) {
                _watchUserDoc();
              }
            });
          },
        );
    _userDocSub = sub;
  }

  void _stopWatchingUserDoc() {
    _userDocSub?.cancel();
    _userDocSub = null;
    _userDocSubUid = null;
  }

  void _onUserDocSnapshot(DocumentSnapshot<Map<String, dynamic>> snap) {
    final before = _currentUser;
    if (before == null || snap.id != before.uid) return;
    // Our own writes echo back before the server has them, and a cached
    // snapshot can be older than what the session last read from the server.
    // Neither one is news.
    if (snap.metadata.hasPendingWrites || snap.metadata.isFromCache) return;
    final data = snap.data();
    final after = data == null ? null : {...data, 'uid': snap.id};
    final sentAway = after == null ? null : _whySentAway(after);
    if (sentAway != null) {
      unawaited(_endSession(sentAway));
      return;
    }
    switch (MembershipAccess.classify(before, after)) {
      case AccessChange.none:
        return;
      case AccessChange.accountRemoved:
        unawaited(_endSessionAfterRemoval(before.companyName));
      case AccessChange.removedFromWorkspace:
        _adoptServerUser(after!);
        final notice = _lostAccessNotice(before.companyName);
        _raiseAccessNotice(notice);
        notifyListeners();
        unawaited(_explainLostAccess(before, notice));
      case AccessChange.updated:
        _adoptServerUser(after!);
        notifyListeners();
    }
  }

  /// Sharpens [notice] once it is known that an admin removed the account,
  /// rather than the workspace being purged or the user leaving it elsewhere.
  Future<void> _explainLostAccess(UserModel before, String notice) async {
    final removed = await _authService.wasRemovedFrom(
      companyId: before.companyId,
      uid: before.uid,
    );
    if (!removed || _accessNotice != notice) return;
    _accessNotice = _removedByAdminNotice(before.companyName);
    notifyListeners();
  }

  void _adoptServerUser(Map<String, dynamic> data) {
    _currentUser = UserModel.fromMap(data);
    _resolveUserPermissions();
  }

  /// Why the platform ends this session, or null. Blocked, or signed out
  /// everywhere after this session began.
  String? _whySentAway(Map<String, dynamic> record) {
    final user = UserModel.fromMap(record);
    if (user.blocked) return _blockedNotice(user);
    final out = user.signedOutAt, began = _authService.signedInAt;
    // The two clocks are not the same one, and whoever has just signed in again
    // must not be sent away for it.
    return out != null &&
            began != null &&
            began.isBefore(out.subtract(const Duration(seconds: 5)))
        ? _signedOutNotice
        : null;
  }

  /// Signs out an account whose user doc is gone. Without that doc every rule
  /// refuses it, so there is nothing left to keep the session open for.
  Future<void> _endSessionAfterRemoval(String companyName) async {
    // The key was taken back, so the first page does not offer it any more.
    if (PersonKey.numberOf(_currentUser?.email ?? '') case final number?) {
      unawaited(KeysOnDevice.forget(number));
    }
    await _endSession(
      '${_lostAccessNotice(companyName)} If that is a mistake, ask the owner '
      'for a new key.',
    );
  }

  /// Signs out, with a word about why.
  Future<void> _endSession(String notice) async {
    _stopWatchingUserDoc();
    detachRoleProvider();
    _clearInspection();
    // Cleared before signing out so the auth listener does not also report an
    // expired session on top of the clearer notice below.
    _currentUser = null;
    _sessionExpired = false;
    _raiseAccessNotice(notice);
    notifyListeners();
    try {
      await _authService.logout();
    } catch (_) {}
  }

  String _ownerName = '';
  String _ownerAskedFor = '';

  /// Whom to turn to for what one may not do oneself: "Ask Ramesh". Say it
  /// wherever something is closed to a helper; "Ask your admin" named nobody.
  String get askOwner =>
      _ownerName.isEmpty ? 'Ask the owner' : 'Ask $_ownerName';

  /// Two small reads, once for each shop, and none for who may do everything.
  void _learnOwner() {
    final shop = _currentUser?.companyId ?? '';
    if (shop == _ownerAskedFor) return;
    _ownerAskedFor = shop;
    _ownerName = '';
    if (shop.isEmpty || _currentUser!.isAdmin) return;
    unawaited(() async {
      final name = await _authService.ownerNameOf(shop);
      if (name.isEmpty || shop != _ownerAskedFor) return;
      _ownerName = name;
      notifyListeners();
    }());
  }

  void _resolveUserPermissions() {
    if (_currentUser != null) _learnOwner();
    if (_currentUser == null || _roleProvider == null) return;
    final roleId = _currentUser!.roleId;
    if (roleId.isEmpty) {
      // Legacy user — do not keep RBAC overlay from a previous workspace
      _currentUser!.resolvedPermissions = null;
      return;
    }
    _currentUser!.resolvedPermissions = _roleProvider!.resolvePermissions(
      roleId: roleId,
      // Only overrides this workspace set; the rules ignore the rest.
      overrides: _currentUser!.overridesApply
          ? _currentUser!.permissions
          : null,
    );
  }

  /// Signed in, but the account could not be read: no internet, as a rule. Not
  /// a reason to sign out.
  bool get accountUnreachable => _accountUnreachable && _currentUser == null;
  bool _accountUnreachable = false;

  Future<void> initialize() async {
    _errorMessage = null;
    _sessionExpired = false;
    _accountUnreachable = false;
    final firebaseUser = _authService.currentUser;
    if (firebaseUser != null) {
      try {
        _currentUser = await _authService.getUserData(
          firebaseUser.uid,
          keptFirst: WebDevice.holdsShopData,
        );
        if (_currentUser == null) {
          // Signed in to Firebase, but the account record is gone. The shell
          // signs out next, unless they can begin again.
          _currentUser = await _startOver();
          if (_currentUser == null) _raiseAccessNotice(_noAccountRecordNotice);
        } else if (_currentUser!.blocked) {
          _raiseAccessNotice(_blockedNotice(_currentUser!));
          _currentUser = null;
        }
        _resolveUserPermissions();
      } catch (e) {
        _currentUser = null;
        _errorMessage = friendlyError(
          e,
          fallback: 'Could not load account data.',
        );
        _accountUnreachable =
            !(e is FirebaseException &&
                const {
                  'permission-denied',
                  'unauthenticated',
                }.contains(e.code));
      }
      _watchUserDoc();
      notifyListeners();
    }
    _listenAuthState();
  }

  /// See [AuthService.startOver]. Null too when it did not work: then it is as
  /// it always was, and they are told that they are in no shop.
  Future<UserModel?> _startOver() async {
    try {
      return await _authService.startOver();
    } catch (_) {
      return null;
    }
  }

  void _listenAuthState() {
    _authStateSub?.cancel();
    _authStateSub = _authService.authStateChanges.listen((firebaseUser) async {
      if (firebaseUser == null && _currentUser != null) {
        _sessionExpired = !_signingOut;
        _stopWatchingUserDoc();
        detachRoleProvider();
        _clearInspection();
        _currentUser = null;
        notifyListeners();
      } else if (firebaseUser != null && _currentUser == null && !_isLoading) {
        try {
          _currentUser = await _authService.getUserData(firebaseUser.uid);
          _resolveUserPermissions();
          _watchUserDoc();
          notifyListeners();
        } catch (_) {}
      } else if (firebaseUser != null &&
          firebaseUser.uid == _currentUser?.uid) {
        // Back on this account after the session briefly belonged to another
        // one, which closed the doc listener.
        _watchUserDoc();
      }
    });
  }

  Future<void> refreshCurrentUser() async {
    _errorMessage = null;
    final firebaseUser = _authService.currentUser;
    if (firebaseUser != null) {
      try {
        _currentUser = await _authService.getUserData(firebaseUser.uid);
        _resolveUserPermissions();
        _watchUserDoc();
        notifyListeners();
      } catch (e) {
        _errorMessage = friendlyError(
          e,
          fallback: 'Could not load your account again.',
        );
        notifyListeners();
      }
    }
  }

  Future<bool> register({
    required String name,
    required String email,
    required String password,
    required String companyName,
    required String phone,
    String invitation = '',
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _currentUser = await _authService.register(
        name: name,
        email: email,
        password: password,
        companyName: companyName,
        phone: phone,
        invitation: invitation,
      );
      _resolveUserPermissions();
      _watchUserDoc();
      _isLoading = false;
      notifyListeners();
      return _currentUser != null;
    } catch (e) {
      _errorMessage = e is FirebaseAuthException
          ? AuthService.getErrorMessage(e)
          : friendlyError(e, fallback: 'Your shop was not made. Try again.');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// The way in with a key: its number, and the six digits the owner told them.
  Future<bool> loginWithKey(KeyTag key, String digits) async {
    final ok = await login(
      email: PersonKey.addressOf(key.number),
      password: PersonKey.passwordOf(key.number, digits),
      inWords: (e) =>
          e is FirebaseAuthException && SideAccounts.isWrongPassword(e)
          ? 'These digits do not fit. Look again, or ask the owner to read them '
                'to you.'
          : AuthService.getErrorMessage(e),
    );
    if (!ok) return false;
    // As they are called now, which can be another name than on the old tag.
    await KeysOnDevice.remember(
      KeyTag(
        number: key.number,
        shop: _currentUser?.companyName ?? key.shop,
        name: _currentUser?.name ?? key.name,
      ),
    );
    return true;
  }

  /// Null when the invite let them in, else why not.
  Future<String?> _comeInFromNowhere(String code) async {
    final uid = _authService.currentUser?.uid;
    if (uid == null) return _noAccountRecordNotice;
    try {
      await _authService.joinCompany(uid: uid, inviteCode: code);
      _currentUser = await _authService.getUserData(uid);
      return _currentUser == null ? _noAccountRecordNotice : null;
    } catch (e) {
      return friendlyError(
        e,
        fallback: 'That invite did not work. Ask the owner for a new one.',
      );
    }
  }

  /// [takeInvite] gives the code of an invite that is waiting, for an account that
  /// is in no shop at all.
  Future<bool> login({
    required String email,
    required String password,
    String Function(Object error) inWords = AuthService.getErrorMessage,
    String? Function()? takeInvite,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _currentUser = await _authService.login(email: email, password: password);

      if (_currentUser case final user? when user.blocked) {
        _currentUser = null;
        await _authService.logout();
        _errorMessage = _blockedNotice(user);
      } else if (_currentUser == null) {
        final code = takeInvite?.call();
        final refused = code != null
            ? await _comeInFromNowhere(code)
            : (_currentUser = await _startOver()) == null
            ? _noAccountRecordNotice
            : null;
        if (refused != null) {
          await _authService.logout();
          _errorMessage = refused;
        }
      }
      if (_currentUser == null) {
        _isLoading = false;
        notifyListeners();
        return false;
      }

      _resolveUserPermissions();
      _watchUserDoc();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = inWords(e);
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> resetPassword(String email) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.resetPassword(email);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = AuthService.getErrorMessage(e);
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.changePassword(currentPassword, newPassword);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = AuthService.getErrorMessage(e);
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    _errorMessage = null;
    _sessionExpired = false;
    // Before signing out, so the listener does not report the sign-out itself
    // as a permission error.
    _stopWatchingUserDoc();
    _signingOut = true;
    try {
      await _authService.logout();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _signingOut = false;
    }
    detachRoleProvider();
    _clearInspection();
    _currentUser = null;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void clearSessionExpired() {
    _sessionExpired = false;
  }

  /// Everyone holding a member doc in the workspace on screen, including people
  /// currently active in another workspace, whom [getAllUsers] cannot see.
  Stream<List<WorkspaceMember>> getWorkspaceMembers() {
    return _authService.watchMembers(currentUser?.companyId ?? '');
  }

  Stream<List<UserModel>> getAllUsers() {
    // [currentUser], so User Management lists the workspace the rest of the app
    // is bound to. Reading the real account here meant that while inspecting
    // tenant B — banner, providers and all — this screen streamed tenant A's
    // users.
    final companyId = currentUser?.companyId ?? '';
    return _authService.getAllUsers(companyId: companyId);
  }

  /// One change about the people of the shop that is open. Returns whether it was
  /// saved; [errorMessage] says why not.
  ///
  /// Nothing is changed while a platform admin only looks at a shop.
  Future<bool> _changePeople(
    Future<void> Function(PeopleService people) change,
    String fallback,
  ) async {
    if (_isLoading || _refuseWhileLooking()) return false;
    final me = currentUser;
    if (me == null || me.companyId.isEmpty) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    var ok = false;
    try {
      await change(
        PeopleService(companyId: me.companyId, byUid: me.uid, byName: me.name),
      );
      ok = true;
    } catch (e) {
      _errorMessage = e is FirebaseAuthException
          ? AuthService.getErrorMessage(e)
          : friendlyError(e, fallback: fallback);
    }
    _isLoading = false;
    notifyListeners();
    return ok;
  }

  KeyService _keysOf(UserModel me) => KeyService(
    companyId: me.companyId,
    shop: me.companyName,
    byUid: me.uid,
    byName: me.name,
  );

  /// Makes a key for somebody new. [ownPassword] is asked for when it opens what
  /// is only the owner's: a helper could have found this phone unlocked.
  Future<HelperKey?> giveKey({
    required String name,
    required String roleId,
    String roleName = '',
    RoleModel? newRole,
    String? ownPassword,
  }) async {
    HelperKey? made;
    await _changePeople((_) async {
      await DatabaseService().ensureRoomForPerson();
      if (ownPassword != null) await _authService.confirmOwner(ownPassword);
      made = await _keysOf(
        currentUser!,
      ).give(name: name, roleId: roleId, roleName: roleName, newRole: newRole);
    }, 'The key was not made. Try again.');
    return made;
  }

  /// The key of [uid]: null in [key] when they came in with an email.
  Future<({HelperKey? key, bool loaded})> keyOf(String uid) async {
    final me = currentUser;
    if (me == null) return (key: null, loaded: false);
    try {
      return (key: await _keysOf(me).of(uid), loaded: true);
    } catch (_) {
      return (key: null, loaded: false);
    }
  }

  /// New digits for [key]. Null when they are as they were; [errorMessage] says
  /// why.
  Future<HelperKey?> newDigits(HelperKey key) async {
    HelperKey? changed;
    await _changePeople((_) async {
      changed = await _keysOf(currentUser!).changeDigits(key);
    }, 'The digits were not changed. Try again.');
    return changed;
  }

  /// Gives [uid] the role [roleId], with [special] different from it. [newRole] is
  /// that role when the shop does not have it yet.
  Future<bool> giveJob({
    required String uid,
    required String name,
    required String roleId,
    String roleName = '',
    RoleModel? newRole,
    Map<String, bool> special = const {},
    String? ownPassword,
  }) => _changePeople((people) async {
    if (ownPassword != null) await _authService.confirmOwner(ownPassword);
    await people.giveJob(
      uid: uid,
      name: name,
      roleId: roleId,
      roleName: roleName,
      newRole: newRole,
      special: special,
    );
  }, 'Could not change what they can do.');

  /// Changes what one person may do, only in [changes]. [ownPassword] is asked
  /// for when that opens the owner's own things.
  Future<bool> changeRights({
    required String uid,
    required String name,
    required Map<String, bool> changes,
    String? ownPassword,
  }) => _changePeople((people) async {
    if (ownPassword != null) await _authService.confirmOwner(ownPassword);
    await people.changeRights(uid: uid, name: name, changes: changes);
  }, 'Could not change what they can do.');

  /// Changes a role, only in what was changed.
  Future<bool> changeRole({
    required String roleId,
    required String name,
    String? newName,
    String? description,
    Map<String, bool> changes = const {},
    String? ownPassword,
  }) => _changePeople((people) async {
    if (ownPassword != null) await _authService.confirmOwner(ownPassword);
    await people.changeRole(
      roleId: roleId,
      name: name,
      newName: newName,
      description: description,
      changes: changes,
    );
  }, 'Could not change the job.');

  /// Deletes a role. Whoever has it gets [moveTo].
  Future<bool> deleteRole({
    required String roleId,
    required String name,
    required String moveTo,
  }) => _changePeople(
    (people) => people.deleteRole(roleId: roleId, name: name, moveTo: moveTo),
    'Could not delete the job.',
  );

  /// The names of everybody who has [roleId]. Null when they did not load.
  Future<List<String>?> peopleWith(String roleId) async {
    final companyId = currentUser?.companyId ?? '';
    if (companyId.isEmpty) return null;
    try {
      final people = await PeopleService(
        companyId: companyId,
      ).peopleWith(roleId);
      return people.values.toList();
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'The people did not load.');
      return null;
    }
  }

  Future<bool> updateProfile({String? name, String? phone}) async {
    if (_currentUser == null) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.updateProfile(
        uid: _currentUser!.uid,
        name: name,
        phone: phone,
      );
      _currentUser = _currentUser!.copyWith(
        name: name ?? _currentUser!.name,
        phone: phone ?? _currentUser!.phone,
      );
      _resolveUserPermissions();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = AuthService.getErrorMessage(e);
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Renames the active workspace. For a workspace that is still on its
  /// signup name; see [AuthService.renameWorkspace].
  Future<bool> renameWorkspace(String name) async {
    final trimmed = name.trim();
    if (isInspecting) return _renameTheOpenShop(trimmed);
    final user = _currentUser;
    if (user == null || trimmed.isEmpty) return false;
    if (trimmed == user.companyName) return true;
    final memberships = [
      for (final m in user.companyMemberships)
        m.companyId == user.companyId
            ? CompanyMembership(
                companyId: m.companyId,
                companyName: trimmed,
                role: m.role,
                roleId: m.roleId,
              )
            : m,
    ];
    try {
      await _authService.renameWorkspace(
        uid: user.uid,
        companyId: user.companyId,
        name: trimmed,
        memberships: memberships,
      );
      _currentUser = user.copyWith(
        companyName: trimmed,
        companyMemberships: memberships,
      );
      _resolveUserPermissions();
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = AuthService.getErrorMessage(e);
      notifyListeners();
      return false;
    }
  }

  Future<bool> _renameTheOpenShop(String name) async {
    final rename = _renameInside;
    if (_refuseWhileLooking() || rename == null || name.isEmpty) return false;
    try {
      await rename(name);
      _inspectionUser = _inspectionUser?.copyWith(companyName: name);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'The name was not changed.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteAccount(String password) async {
    if (_refuseWhileInspecting()) return false;
    _isLoading = true;
    _errorMessage = null;
    // The account deletes its own user doc on the way out. That is not a
    // removal to report, so stop listening first.
    _stopWatchingUserDoc();
    notifyListeners();

    _signingOut = true;
    try {
      await _authService.deleteAccount(password);
      detachRoleProvider();
      _clearInspection();
      _currentUser = null;
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = AuthService.getErrorMessage(e);
      _isLoading = false;
      _watchUserDoc();
      notifyListeners();
      return false;
    } finally {
      _signingOut = false;
    }
  }

  /// Removes [uid] from the workspace on screen, and only from it.
  Future<Removal> removeMember({
    required String uid,
    String name = '',
    String email = '',
  }) async {
    if (_isLoading) return Removal.failed;
    if (uid == _currentUser?.uid) {
      _errorMessage =
          'You cannot remove yourself. To leave this shop, open "Your shops".';
      notifyListeners();
      return Removal.failed;
    }
    _isLoading = true;
    notifyListeners();
    try {
      final locked = await _authService.removeMember(
        // The workspace on screen, so removing someone while inspecting revokes
        // them from the tenant being looked at rather than the inspector's own.
        companyId: currentUser?.companyId ?? '',
        uid: uid,
        removedByUid: _currentUser?.uid ?? '',
        name: name,
        email: email,
      );
      _isLoading = false;
      notifyListeners();
      return locked ? Removal.done : Removal.codeStillOld;
    } catch (e) {
      _errorMessage = friendlyError(e);
      _isLoading = false;
      notifyListeners();
      return Removal.failed;
    }
  }

  Future<CompanyMembership?> createNewCompany(
    String companyName, {
    String invitation = '',
  }) async {
    if (_currentUser == null) return null;
    if (_refuseWhileInspecting()) return null;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final membership = await _authService.createNewCompany(
        uid: _currentUser!.uid,
        companyName: companyName,
        invitation: invitation,
      );
      _accessNotice = null;
      await refreshCurrentUser();
      _isLoading = false;
      notifyListeners();
      return membership;
    } catch (e) {
      _errorMessage = friendlyError(e);
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  /// Switching, creating, joining and leaving all act on the real account, so
  /// each is refused mid-inspection: from the inspected workspace's own
  /// switcher they quietly changed the inspector's workspaces instead.
  Future<bool> switchCompany(CompanyMembership membership) async {
    if (_currentUser == null) return false;
    if (_refuseWhileInspecting()) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.switchCompany(
        uid: _currentUser!.uid,
        companyId: membership.companyId,
        companyName: membership.companyName,
        role: membership.role,
        roleId: membership.roleId,
      );
      _accessNotice = null;
      await refreshCurrentUser();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      // AuthService explains a refused switch in its own words (removed from
      // the workspace, or no member record yet); friendlyError keeps those.
      _errorMessage = friendlyError(e);
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// A mail that proves whose mailbox this is, and whether it did.
  Future<void> sendProofMail() => _authService.sendProofMail();
  Future<bool> hasProvedMailbox() => _authService.hasProvedMailbox();

  /// A code that lets one person in, with the role [roleId]. [newRole] is that
  /// role when the shop does not have it yet.
  Future<String?> generateInviteCode({
    String roleId = RoleModel.staffRoleId,
    RoleModel? newRole,
    String? ownPassword,
  }) async {
    final me = currentUser;
    if (me == null || _refuseWhileLooking()) return null;
    try {
      await DatabaseService().ensureRoomForPerson();
      if (ownPassword != null) await _authService.confirmOwner(ownPassword);
      return await _authService.generateInviteCode(
        companyId: me.companyId,
        companyName: me.companyName,
        roleId: roleId,
        newRole: newRole,
      );
    } catch (e) {
      _errorMessage = friendlyError(e);
      notifyListeners();
      return null;
    }
  }

  /// Backfill permanent join code for a workspace (creator only).
  Future<String?> ensurePermanentJoinCodeForCompany(String companyId) async {
    if (_currentUser == null) return null;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final code = await _authService.ensurePermanentJoinCodeForCompany(
        companyId: companyId,
        uid: _currentUser!.uid,
      );
      _isLoading = false;
      notifyListeners();
      return code;
    } catch (e) {
      _errorMessage = friendlyError(e);
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  Future<String?> regeneratePermanentJoinCode() async {
    final me = currentUser;
    if (me == null || _refuseWhileLooking()) return null;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final code = await _authService.regeneratePermanentJoinCode(me.companyId);
      _isLoading = false;
      notifyListeners();
      return code;
    } catch (e) {
      _errorMessage = friendlyError(e);
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  Future<Map<String, String>> getPermanentJoinCodesForSwitcher(
    Iterable<String> companyIds,
  ) {
    return _authService.getPermanentJoinCodesForCompanies(companyIds);
  }

  Future<({Map<String, String> joinCodes, Set<String> creatorCompanyIds})>
  getCompanySwitcherMeta(Iterable<String> companyIds) {
    return _authService.getCompanySwitcherMeta(
      companyIds,
      _currentUser?.uid ?? '',
    );
  }

  /// The name of the shop that [code] lets one into. Empty when that is not
  /// known.
  Future<String> shopOfCode(String code) => _authService.shopOfCode(code);

  Future<bool> joinCompany(String inviteCode) async {
    if (_currentUser == null) return false;
    if (_refuseWhileInspecting()) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.joinCompany(
        uid: _currentUser!.uid,
        inviteCode: inviteCode,
      );
      _accessNotice = null;
      await refreshCurrentUser();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      // Its own explanations as written; a Firestore or network failure as a
      // sentence instead of the raw "[cloud_firestore/...]" text.
      _errorMessage = friendlyError(
        e,
        fallback: 'That code did not work. Check it and try again.',
      );
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> leaveCompany(CompanyMembership membership) async {
    if (_currentUser == null) return false;
    if (_refuseWhileInspecting()) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.leaveCompany(
        uid: _currentUser!.uid,
        membership: membership,
      );
      await refreshCurrentUser();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e);
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<Hiring> addStaffUser({
    required String name,
    required String email,
    required String password,
    required String adminPassword,
    String roleId = '',
    RoleModel? newRole,
  }) async {
    if (_refuseWhileLooking()) return Hiring.failed;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await DatabaseService().ensureRoomForPerson();
      // The admin's own session is left alone (registerStaff creates the
      // account on an Auth instance of its own), so there is nothing to
      // restore afterwards, and a mistyped password ends nothing.
      final newUser = await _authService.registerStaff(
        name: name,
        email: email,
        password: password,
        companyId: currentUser?.companyId ?? '',
        companyName: currentUser?.companyName ?? '',
        adminPassword: adminPassword,
        roleId: roleId,
        newRole: newRole,
      );
      _isLoading = false;
      notifyListeners();
      return newUser != null ? Hiring.done : Hiring.failed;
    } catch (e) {
      final hasAccount =
          e is FirebaseAuthException && e.code == 'email-already-in-use';
      _errorMessage = hasAccount
          // Not "Sign in instead": this is read by the owner, not by them.
          ? 'This email already has an account, from here or from another '
                'shop. Send them an invite code. They come in with the account '
                'they have.'
          : e is FirebaseAuthException
          ? AuthService.getErrorMessage(e)
          : friendlyError(e, fallback: 'Could not create the staff account.');
      _isLoading = false;
      notifyListeners();
      return hasAccount ? Hiring.hasAccount : Hiring.failed;
    }
  }

  /// Ensure roles exist and migrate legacy user if needed.
  ///
  /// No-op while inspecting: this seeds role documents, and app.dart calls it
  /// during the inspection bind. Keyed off the real account it wrote into the
  /// *inspector's* workspace instead of the one on screen; keyed off the
  /// inspected one it would be a write from a session that is meant to be
  /// read-only. Neither is wanted, and a workspace being inspected has been
  /// used already, so its roles are already seeded.
  Future<void> ensureRbacReady() async {
    if (_currentUser == null || isInspecting) return;
    final companyId = _currentUser!.companyId;
    if (companyId.isEmpty) return;
    // Best-effort throughout. app.dart calls this during provider start-up
    // inside a try/catch that renders a permanent "Could not load this" screen,
    // so anything that throws here takes the whole session down. Both steps are
    // conveniences — seeding roles that an established workspace already has,
    // and backfilling a legacy roleId — and a member without the rights to
    // perform either still has a perfectly usable session.
    try {
      await _authService.ensureRolesSeeded(companyId);
    } catch (_) {}
    if (_currentUser!.roleId.isEmpty) {
      try {
        await _authService.migrateUserToRbac(_currentUser!.uid, companyId);
        await refreshCurrentUser();
      } catch (_) {}
    }
  }
}
