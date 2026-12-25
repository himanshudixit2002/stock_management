import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../config/dev_emulators.dart';

/// Other people's accounts, made and changed from the owner's device.
///
/// Everything here happens on an Auth instance of its own, so whoever is signed
/// in stays signed in. Creating an account on the app's own instance signed the
/// session in as the new person, and every page that was open lost its data.
class SideAccounts {
  const SideAccounts();

  static const _appName = 'staff-provisioning';

  /// Made once and kept: Auth instances are cached by app name, so an app
  /// deleted and re-created under the same name would get the old instance back.
  /// On the web it keeps no session in the browser's storage.
  Future<FirebaseAuth> _auth() async {
    for (final app in Firebase.apps) {
      if (app.name == _appName) return FirebaseAuth.instanceFor(app: app);
    }
    final app = await Firebase.initializeApp(
      name: _appName,
      options: Firebase.app().options,
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    if (DevEmulators.enabled) {
      await auth.useAuthEmulator(DevEmulators.host, DevEmulators.authPort);
    }
    if (kIsWeb) await auth.setPersistence(Persistence.NONE);
    return auth;
  }

  /// Makes an account and runs [write] with its uid, which puts it into the
  /// shop. When that fails the account goes again: it would belong nowhere, and
  /// its address could not be used a second time.
  Future<String> create({
    required String address,
    required String password,
    required Future<void> Function(String uid) write,
  }) async {
    final auth = await _auth();
    try {
      final made = await auth.createUserWithEmailAndPassword(
        email: address,
        password: password,
      );
      final user = made.user!;
      try {
        await write(user.uid);
      } catch (_) {
        try {
          await user.delete();
        } catch (_) {}
        rethrow;
      }
      return user.uid;
    } finally {
      await _close(auth);
    }
  }

  /// Whether [password] is the one of [address]. Throws when nobody can tell.
  Future<bool> fits({required String address, required String password}) =>
      _as(address, password, (_) async {});

  /// Answers false when [from] is not the password any more.
  Future<bool> changePassword({
    required String address,
    required String from,
    required String to,
  }) => _as(address, from, (user) => user.updatePassword(to));

  /// Answers false when [password] is not the password any more. Then the
  /// account stays, and belongs nowhere.
  Future<bool> delete({required String address, required String password}) =>
      _as(address, password, (user) => user.delete());

  Future<bool> _as(
    String address,
    String password,
    Future<void> Function(User user) action,
  ) async {
    final auth = await _auth();
    try {
      final signedIn = await auth.signInWithEmailAndPassword(
        email: address,
        password: password,
      );
      await action(signedIn.user!);
      return true;
    } on FirebaseAuthException catch (e) {
      if (isWrongPassword(e)) return false;
      rethrow;
    } finally {
      await _close(auth);
    }
  }

  static Future<void> _close(FirebaseAuth auth) async {
    try {
      await auth.signOut();
    } catch (_) {}
  }

  static bool isWrongPassword(FirebaseAuthException e) => const {
    'wrong-password',
    'invalid-credential',
    'invalid-login-credentials',
    'user-not-found',
    'user-mismatch',
  }.contains(e.code);
}
