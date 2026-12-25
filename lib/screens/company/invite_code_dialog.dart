import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/person_key.dart';
import '../../utils/whatsapp_share.dart';

/// Makes a code for one more person and shows it. It is for somebody who has an
/// account already, and brings along what they will do. [ownPassword] is asked for
/// before when that opens the owner's own things.
Future<void> showInviteCode(
  BuildContext context, {
  String roleId = RoleModel.staffRoleId,
  String roleName = '',
  RoleModel? newRole,
  String? ownPassword,
}) async {
  final auth = context.read<AuthProvider>();
  final shop = auth.currentUser?.companyName ?? '';
  final code = await auth.generateInviteCode(
    roleId: roleId,
    newRole: newRole,
    ownPassword: ownPassword,
  );
  if (!context.mounted) return;
  if (code == null) {
    showErrorSnackBar(context, auth.errorMessage ?? 'Could not make a code.');
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _InviteCodeDialog(code: code, shop: shop, job: roleName),
  );
}

/// What the person gets on WhatsApp.
String inviteText({required String code, required String shop}) =>
    'Come into ${shop.isEmpty ? 'our shop' : shop}. Tap this link and sign in '
    'with your account:\n${JoinLink.of(code)}\n\nOr open Settings, "Your '
    'shops", "Join another shop" and type $code. It works for 7 days.';

class _InviteCodeDialog extends StatelessWidget {
  const _InviteCodeDialog({
    required this.code,
    required this.shop,
    required this.job,
  });

  final String code;
  final String shop;
  final String job;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 440),
      title: Text(job.isEmpty ? 'An invite' : 'An invite: $job'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'For one person who has an account already. They tap the link you '
            'send, or type this code under "Your shops". It works for 7 days.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 18),
          Material(
            color: AppTheme.well(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            child: Tooltip(
              message: 'Copy the code',
              child: InkWell(
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: code));
                  showSuccessSnackBar(context, 'Code copied');
                },
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  // Smaller letters rather than half a code.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Text(
                          code,
                          style: AppTheme.display(
                            28,
                            color: AppTheme.primary(context),
                          ).copyWith(letterSpacing: 6),
                        ),
                        const SizedBox(width: 12),
                        Icon(
                          Icons.copy_rounded,
                          size: 20,
                          color: AppTheme.primary(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: () => WhatsAppShare.shareText(
            phone: '',
            message: inviteText(code: code, shop: shop),
          ),
          child: const Text('Send on WhatsApp'),
        ),
      ],
    );
  }
}
