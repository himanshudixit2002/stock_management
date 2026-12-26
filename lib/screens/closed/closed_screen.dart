import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/company_model.dart';
import '../../models/platform_config_model.dart';
import '../../providers/platform_news_provider.dart';
import '../../utils/url_helper.dart';
import '../../utils/whatsapp_share.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_elephant.dart';

/// A page in the place of the app, for when it cannot be used: what is the
/// matter, what to do about it, and how to reach somebody.
///
/// It takes the place of Home. Whatever was open further in would lie over it,
/// and somebody would go on typing what cannot be saved any more. So that is
/// closed when this comes up.
class ClosedScreen extends StatefulWidget {
  const ClosedScreen({
    super.key,
    required this.title,
    required this.text,
    this.next,
    this.others = const [],
    this.helps = true,
  });

  final String title;
  final String text;

  /// The one thing to do about it.
  final Widget? next;

  /// Other ways on: another shop, signing out.
  final List<Widget> others;

  /// Whether to say how support is reached.
  final bool helps;

  @override
  State<ClosedScreen> createState() => _ClosedScreenState();
}

class _ClosedScreenState extends State<ClosedScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final here = ModalRoute.of(context);
      if (here == null || here.isCurrent) return;
      Navigator.of(context).popUntil((route) => route == here);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ToyElephant(width: 150, eyesShut: true),
                const SizedBox(height: 22),
                Semantics(
                  header: true,
                  child: Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: AppTheme.display(
                      26,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
                if (widget.next case final next?) ...[
                  const SizedBox(height: 24),
                  next,
                ],
                if (widget.helps) ...[
                  const SizedBox(height: 22),
                  const ReachSupport(),
                ],
                if (widget.others.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: widget.others,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The ways to reach support, as the platform has set them: an email, and a
/// number for WhatsApp and calls when there is one.
class ReachSupport extends StatelessWidget {
  const ReachSupport({super.key, this.about = ''});

  /// What the email is about, already written into it.
  final String about;

  @override
  Widget build(BuildContext context) {
    final support =
        Provider.of<PlatformNewsProvider?>(context)?.config ??
        const PlatformConfig();
    final phone = support.supportPhone;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [
        if (phone.isNotEmpty) ...[
          OutlinedButton.icon(
            onPressed: () => openUrl(
              context,
              '${WhatsAppShare.buildUri(phone: phone, message: about)}',
            ),
            icon: const Icon(Icons.chat_rounded, size: 20),
            label: const Text('WhatsApp'),
          ),
          OutlinedButton.icon(
            onPressed: () => openUrl(context, 'tel:$phone'),
            icon: const Icon(Icons.call_rounded, size: 20),
            label: const Text('Call'),
          ),
        ],
        OutlinedButton.icon(
          onPressed: () => openUrl(
            context,
            '${Uri(scheme: 'mailto', path: support.supportEmail, query: about.isEmpty ? null : 'subject=${Uri.encodeComponent(about)}')}',
          ),
          icon: const Icon(Icons.mail_rounded, size: 20),
          label: const Text('Write an email'),
        ),
      ],
    );
  }
}

/// The company that is open was stopped or deleted by the platform.
class CompanyClosedScreen extends StatelessWidget {
  const CompanyClosedScreen({
    super.key,
    required this.status,
    required this.note,
    required this.onSignOut,
    this.onOtherShops,
  });

  final CompanyStatus status;
  final String note;
  final VoidCallback onSignOut;

  /// For somebody who is in another one too. They could only sign out here.
  final VoidCallback? onOtherShops;

  @override
  Widget build(BuildContext context) {
    final stopped = status == CompanyStatus.suspended;
    return ClosedScreen(
      title: stopped ? 'Business stopped' : 'Business not available',
      text: note.isNotEmpty
          ? note
          : stopped
          ? 'This business is stopped, so you cannot save anything new. Your '
                'data is still there. Ask support.'
          : 'This business is not available any more. Ask support.',
      next: onOtherShops == null
          ? null
          : ShimmerButton(
              label: 'Open another shop',
              icon: Icons.storefront_rounded,
              onPressed: onOtherShops,
            ),
      others: [
        TextButton.icon(
          onPressed: onSignOut,
          icon: const Icon(Icons.logout_rounded, size: 20),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}

/// The platform is being worked on, and the app is closed for everybody.
class PausedScreen extends StatelessWidget {
  const PausedScreen({super.key, required this.note, required this.onSignOut});

  final String note;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => ClosedScreen(
    title: 'Back in a moment',
    text: note.isNotEmpty
        ? note
        : 'We are working on the app. Your data is safe. This page opens your '
              'shop by itself when we are done.',
    others: [
      TextButton.icon(
        onPressed: onSignOut,
        icon: const Icon(Icons.logout_rounded, size: 20),
        label: const Text('Sign out'),
      ),
    ],
  );
}

/// This app is older than the oldest that still works.
class TooOldScreen extends StatelessWidget {
  const TooOldScreen({super.key});

  static const store =
      'https://play.google.com/store/apps/details'
      '?id=com.stockmanager.stock_management';

  @override
  Widget build(BuildContext context) => ClosedScreen(
    title: 'Update the app',
    text:
        'This version is too old and does not work any more. The new one is in '
        'the Play Store. Your data stays as it is.',
    next: ShimmerButton(
      label: 'Open the Play Store',
      icon: Icons.system_update_rounded,
      onPressed: () => openUrl(context, store),
    ),
  );
}
