import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/platform_config_model.dart';
import '../../providers/platform_news_provider.dart';
import '../../utils/responsive.dart';
import '../../utils/url_helper.dart';
import '../../utils/whatsapp_share.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/nova_says.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../help/open_answers.dart';
import '../settings/settings_page_shell.dart';
import 'legal_widgets.dart';

class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final contact = [
      const NovaSays(
        title: 'We are here to help',
        text: 'Ask us, tell us what is wrong, or what you wish for.',
      ),
      const SizedBox(height: 12),
      FadeSlideIn(index: 1, child: _buildContactSection(context)),
    ];
    const asked = SectionHeader(title: 'What people ask');
    return PageScaffold(
      maxWidth: settingsWidth,
      appBar: AppBar(title: const Text('Support')),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: FormSides.fitsIn(context)
            ? FormSides(
                maxWidth: settingsWidth,
                sideWidth: 360,
                main: const [
                  asked,
                  SizedBox(height: 4),
                  OpenAnswers(_faqItems),
                ],
                side: [
                  ...contact,
                  const SizedBox(height: 24),
                  legalFooter(context),
                ],
              )
            : Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Responsive.formMaxWidth(context),
                  ),
                  child: ListView(
                    padding: EdgeInsets.symmetric(
                      horizontal: Responsive.horizontalPadding(context),
                      vertical: 12,
                    ),
                    physics: Responsive.scrollPhysics(context),
                    children: [
                      ...contact,
                      const SizedBox(height: 16),
                      asked,
                      const SizedBox(height: 4),
                      FadeSlideIn(index: 2, child: _buildFaqSection(context)),
                      const SizedBox(height: 24),
                      FadeSlideIn(index: 3, child: legalFooter(context)),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildContactSection(BuildContext context) {
    // As the platform has set them. Without an answer, the usual address.
    final reach =
        context.watch<PlatformNewsProvider?>()?.config ??
        const PlatformConfig();
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(18),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            SelectableText(
              reach.supportEmail,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'We usually answer within 24 to 48 hours.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
            const SizedBox(height: 14),
            ShimmerButton(
              label: 'Write an email',
              icon: Icons.mail_rounded,
              fullWidth: false,
              onPressed: () => openUrl(context, 'mailto:${reach.supportEmail}'),
            ),
            if (reach.supportPhone.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => openUrl(
                      context,
                      '${WhatsAppShare.buildUri(phone: reach.supportPhone, message: '')}',
                    ),
                    icon: const Icon(Icons.chat_rounded, size: 20),
                    label: const Text('WhatsApp'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        openUrl(context, 'tel:${reach.supportPhone}'),
                    icon: const Icon(Icons.call_rounded, size: 20),
                    label: Text('Call ${reach.supportPhone}'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFaqSection(BuildContext context) {
    return GlassPanel(
      useContentVariant: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        child: Column(
          children: [
            for (final (i, (question, answer)) in _faqItems.indexed) ...[
              if (i > 0) const Divider(height: 1),
              ExpansionTile(
                title: Text(question),
                expandedAlignment: Alignment.centerLeft,
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Text(
                    answer,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static const _faqItems = <(String, String)>[
    (
      'How do I add a new product?',
      'Go to Products and press the + button. You can make a video of your '
          'shelves, take a photo of a supplier bill, bring your own list, or '
          'type it in.',
    ),
    (
      'Can I keep stock in more than one place?',
      'Yes. When stock comes or goes, say which place. Each product shows how '
          'much is in each place.',
    ),
    (
      'How do I move stock from one place to another?',
      'Open "Send to another place". Say from where, to where, and what goes. '
          'The other side opens the parcel and counts it.',
    ),
    (
      'Can I take my data out?',
      'Yes. Go to Settings > Lists and tools, and choose "Take your list out". '
          'You can save products, customers, suppliers, the bills of a month, '
          'or everything in one Excel file.',
    ),
    (
      'How do I bring in products from Excel?',
      'Go to Settings > Lists and tools, and choose "Bring your list". Choose '
          'your own file, as it is. You see everything before it is saved, and '
          'you can take it back later.',
    ),
    (
      'How do I delete my account?',
      'Go to Settings, press your name at the top, then "Delete account". Or '
          'write to us.',
    ),
    (
      'Is my data safe?',
      'Yes. We use Google Firebase to keep it and to sign you in. Your data is '
          'encrypted on its way and where it is kept.',
    ),
  ];
}
