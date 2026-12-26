import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../services/platform_api.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';

/// The way into super admin for the one the platform belongs to.
///
/// Who runs it is a record in the database, and that can be emptied. Whose email
/// is named on the server becomes a super admin here, once they have proved that
/// the mailbox is theirs. In the console it stands for the one who may only look
/// there, and gives them all rights again. Everybody else sees nothing: the
/// server says no, and that is not worth a word.
class PlatformClaimCard extends StatefulWidget {
  const PlatformClaimCard({super.key});

  @override
  State<PlatformClaimCard> createState() => _PlatformClaimCardState();
}

class _PlatformClaimCardState extends State<PlatformClaimCard> {
  PlatformClaim _claim = PlatformClaim.no;
  bool _mailSent = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  Future<void> _ask() async {
    if (!mounted) return;
    final admin = context.read<SuperAdminProvider?>();
    if (admin == null) return;
    try {
      final standing = await admin.api.standing();
      if (!mounted) return;
      if (standing.admin && !admin.isSuperAdmin) {
        // Made one a moment ago, somewhere else.
        await admin.resolveAgain();
      } else {
        setState(() => _claim = standing.claim);
      }
    } catch (_) {
      // Without the server there is no way in, and nobody else need know.
    }
  }

  Future<void> _do(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on PlatformException catch (e) {
      if (mounted) showErrorSnackBar(context, e.message);
    } catch (_) {
      if (mounted) {
        showErrorSnackBar(context, 'That did not work. Try again in a minute.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendMail() => _do(() async {
    await context.read<AuthProvider>().sendProofMail();
    if (mounted) setState(() => _mailSent = true);
  });

  Future<void> _open() => _do(() async {
    final admin = context.read<SuperAdminProvider>();
    if (_claim == PlatformClaim.verify &&
        !await context.read<AuthProvider>().hasProvedMailbox()) {
      if (mounted) {
        showErrorSnackBar(
          context,
          'Not yet. Press the link in the mail, then come back here.',
        );
      }
      return;
    }
    await admin.api.claim();
    await admin.resolveAgain();
    if (mounted) setState(() => _claim = PlatformClaim.no);
  });

  @override
  Widget build(BuildContext context) {
    if (_claim == PlatformClaim.no) return const SizedBox.shrink();
    final ready = _claim == PlatformClaim.ready || _mailSent;
    final email = context.watch<AuthProvider>().currentUser?.email ?? '';
    // Already in, but only to look.
    final looks = context.watch<SuperAdminProvider?>()?.isSuperAdmin ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const ToyBlock(
                  icon: Icons.shield_rounded,
                  color: AppTheme.violetColor,
                  size: 44,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        looks
                            ? 'This platform belongs to you'
                            : 'You run this platform',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _claim == PlatformClaim.ready
                            ? looks
                                  ? 'Somebody has set you to only look. You can '
                                        'take all rights back.'
                                  : 'Open super admin: every company, every '
                                        'person, plans and settings.'
                            : _mailSent
                            ? 'We sent a mail to $email. Press the link in it, '
                                  'then come back here.'
                            : 'First show that the mailbox $email is yours. We '
                                  'send a mail with a link.',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ShimmerButton(
              label: _busy
                  ? 'One moment'
                  : _claim == PlatformClaim.ready
                  ? looks
                        ? 'Take all rights back'
                        : 'Open super admin'
                  : _mailSent
                  ? 'I pressed the link'
                  : 'Send the mail',
              icon: ready ? Icons.shield_rounded : Icons.mail_rounded,
              height: 50,
              onPressed: _busy
                  ? null
                  : ready
                  ? _open
                  : _sendMail,
            ),
            if (_mailSent && _claim == PlatformClaim.verify)
              TextButton(
                onPressed: _busy ? null : _sendMail,
                child: const Text('Send it once more'),
              ),
          ],
        ),
      ),
    );
  }
}
