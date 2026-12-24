import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/connectivity_provider.dart';
import '../utils/dialogs.dart';
import '../utils/web_device.dart';

/// Asks before signing out, and asks once more when that would lose something.
///
/// In a browser the shop's data goes at sign-out, and changes that were never
/// sent go with it. On a phone they stay and are sent later, so [hasUnsent] is
/// always false there.
Future<bool> confirmSignOut(
  BuildContext context, {
  String title = 'Log out',
  String message = 'Log out?',
  String confirmLabel = 'Log out',
  bool askFirst = true,
  Future<bool> Function({required bool online}) hasUnsent =
      WebDevice.hasUnsentChanges,
}) async {
  if (askFirst) {
    final sure = await showConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      icon: Icons.logout_rounded,
    );
    if (!sure) return false;
  }
  final online = context.read<ConnectivityProvider>().isOnline;
  final unsent = hasUnsent(online: online);
  // Usually known at once. A change still on its way gets a few seconds, and
  // the person is told what the wait is for.
  final known = await unsent
      .then((_) => true)
      .timeout(const Duration(milliseconds: 400), onTimeout: () => false);
  if (!known && context.mounted) {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) {
        unsent.whenComplete(() {
          if (dialog.mounted) Navigator.of(dialog).pop();
        });
        return const PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                SizedBox(width: 16),
                Expanded(child: Text('Sending your last changes…')),
              ],
            ),
          ),
        );
      },
    );
  }
  if (!await unsent) return true;
  if (!context.mounted) return false;
  return showConfirmDialog(
    context,
    title: 'Some changes are not sent yet',
    message:
        'They are only on this computer. If you log out now, they are lost. '
        'To keep them, stay and check the internet.',
    confirmLabel: 'Lose them and log out',
    cancelLabel: 'Stay',
    icon: Icons.cloud_off_rounded,
  );
}
