import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/key_service.dart';
import '../../services/keys_on_device.dart';
import '../../utils/dialogs.dart';
import '../../utils/person_key.dart';
import '../../widgets/confirm_sign_out.dart';

/// What the link brought along that this visit began with: the number of a key, the
/// code of an invite into a shop, or an invitation to open one. Each is used once.
class OpenedLink {
  OpenedLink._();

  static String? _keyNumber = _keyIn(kIsWeb ? Uri.base : null);
  static String? _joinCode = _codeIn(kIsWeb ? Uri.base : null);
  static String? _invitation = _invitationIn(kIsWeb ? Uri.base : null);

  static String? _keyIn(Uri? link) =>
      PersonKey.read(link?.queryParameters['key'] ?? '');

  static String? _codeIn(Uri? link) {
    final code = (link?.queryParameters['join'] ?? '').trim().toUpperCase();
    return RegExp(r'^[A-Z0-9]{6,32}$').hasMatch(code) ? code : null;
  }

  static String? _invitationIn(Uri? link) =>
      InvitationCode.read(link?.queryParameters['invite'] ?? '');

  @visibleForTesting
  static void begin(Uri link) {
    _keyNumber = _keyIn(link);
    _joinCode = _codeIn(link);
    _invitation = _invitationIn(link);
  }

  static String? takeKey() {
    final number = _keyNumber;
    _keyNumber = null;
    return number;
  }

  static String? takeJoin() {
    final code = _joinCode;
    _joinCode = null;
    return code;
  }

  static bool get hasJoin => _joinCode != null;

  /// The code of an invitation to open a shop here. It stays until a shop is open:
  /// whoever looks around first, and comes back to the sign-up, still has it.
  static String? get invitation => _invitation;

  static void invitationUsed() => _invitation = null;

  /// Somebody is signed in and opened a link. [context] is the app's own.
  static Future<void> follow(
    BuildContext context, {
    Future<KeyTag?> Function(String number) tagOf = KeyService.tagOf,
  }) async {
    final number = takeKey();
    if (number != null) await _otherKey(context, number, tagOf);
    if (!context.mounted) return;
    final code = takeJoin();
    if (code != null) await _join(context, code);
  }

  /// The key of somebody else, on a device that is signed in: the computer at the
  /// counter, as a rule.
  static Future<void> _otherKey(
    BuildContext context,
    String number,
    Future<KeyTag?> Function(String number) tagOf,
  ) async {
    final auth = context.read<AuthProvider>();
    final me = auth.currentUser;
    if (me == null || PersonKey.numberOf(me.email) == number) return;
    KeyTag? tag;
    try {
      tag = await tagOf(number);
    } catch (_) {}
    if (tag == null || !context.mounted) return;
    final leave = await showConfirmDialog(
      context,
      title: 'The key of ${tag.name}',
      message:
          '${me.name} is signed in here now. Log out, so that ${tag.name} can '
          'use the key?',
      confirmLabel: 'Log out',
      cancelLabel: 'Stay ${me.name}',
      icon: Icons.vpn_key_rounded,
      iconColor: Theme.of(context).colorScheme.primary,
    );
    if (!leave || !context.mounted) return;
    if (!await confirmSignOut(context, askFirst: false)) return;
    // The first page knows it then: a browser starts again when one logs out.
    await KeysOnDevice.remember(tag);
    await auth.logout();
  }

  static Future<void> _join(BuildContext context, String code) async {
    final auth = context.read<AuthProvider>();
    final shop = await auth.shopOfCode(code);
    if (!context.mounted) return;
    final name = shop.isEmpty ? 'the shop' : shop;
    final come = await showConfirmDialog(
      context,
      title: 'Come into $name?',
      message:
          'You were invited. Your other shops stay as they are, and you can '
          'change between them under "Your shops".',
      confirmLabel: 'Come in',
      cancelLabel: 'Not now',
      icon: Icons.storefront_rounded,
      iconColor: Theme.of(context).colorScheme.primary,
    );
    if (!come || !context.mounted) return;
    final joined = await auth.joinCompany(code);
    if (!context.mounted) return;
    if (joined) {
      showSuccessSnackBar(context, 'You are in $name');
    } else {
      showErrorSnackBar(
        context,
        auth.errorMessage ?? 'That did not work. Ask for a new invite.',
      );
      auth.clearError();
    }
  }
}
