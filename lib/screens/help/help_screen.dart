import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../providers/auth_provider.dart';
import '../../services/feedback_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/url_helper.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/nova_says.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/show_sheet.dart';
import '../../config/app_navigation.dart';
import '../settings/settings_page_shell.dart';
import 'open_answers.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static const _faqItems = <_FaqItem>[
    _FaqItem(
      question: 'How do I add a product?',
      answer:
          'Go to Products and press the + button. Then choose what is easiest: '
          'a video of your shelves, a photo of a supplier bill, an Excel file, '
          'or type it in.',
    ),
    _FaqItem(
      question: 'How do I add many products fast?',
      answer:
          'Press + in Products and choose "Add products by video". Show your '
          'shelves and say the price and how many: "Parle-G, 10 rupees, 2 '
          'dozen". I make the list, and you check it before it is saved.',
    ),
    _FaqItem(
      question: 'What can I ask Nova?',
      answer:
          'Ask in Hindi, English or Hinglish, in your own words. Like: "Aaj '
          'kitni bikri hui?", "What is low?", "Who owes me money?" or "Add 20 '
          'Maggi". She asks you before she changes anything.',
    ),
    _FaqItem(
      question: 'How do I add or remove stock?',
      answer:
          'Use Stock In when goods come. Use Stock Out when goods are sold '
          'or sent. The app saves who did it, when and how many.',
    ),
    _FaqItem(
      question: 'How do I transfer stock?',
      answer:
          'Open Transfer from Home. Choose the product, from where, to where '
          'and how many. Both places are updated.',
    ),
    _FaqItem(
      question: 'Can I import products from Excel?',
      answer:
          'Yes. Go to Settings > Import, export and tools, and choose "Import '
          'from Excel". First download our file, fill it, then upload it.',
    ),
    _FaqItem(
      question: 'How do I add my staff?',
      answer:
          'Only admins can do this. Go to Settings > Staff, customers and '
          'suppliers > User management to add people, change roles or remove '
          'someone. You can choose what each person can do.',
    ),
    _FaqItem(
      question: 'How do batches work?',
      answer:
          'Batches help you follow expiry dates. Open Batches and choose '
          'Add batch. Write the batch number, the expiry date and how many. '
          'The app tells you before a batch expires.',
    ),
    _FaqItem(
      question: 'How do invoices and payments work?',
      answer:
          'Open Billing to make invoices, save payments and see who still '
          'has to pay. You can change a draft invoice. An admin can set the '
          'invoice number and tax in Settings > Bills and GST.',
    ),
    _FaqItem(
      question:
          'What is the difference between scanning to find a product and '
          'scanning to save a barcode?',
      answer:
          'When you search or do stock work, scanning finds the product. '
          'When you add or change a product, scanning saves the barcode on '
          'it. You can also type the code. On a computer, type it, or use a '
          'USB scanner.',
    ),
    _FaqItem(
      question: 'How does search work?',
      answer:
          'Use search on Home to find products and features. You can also '
          'type stock:low for low stock, stock:out for finished stock, or '
          'cat: and a category name.',
    ),
    _FaqItem(
      question: 'Can I change the Home screen?',
      answer:
          'Yes. Go to Settings > Look and home screen and choose "Change '
          'Home". Choose what to show and what to hide. It changes only for '
          'you.',
    ),
    _FaqItem(
      question: 'Why can I not find a menu?',
      answer:
          'Admins manage people and roles in Settings. A role decides what a '
          'person can see and do. If you cannot find a menu, ask an admin.',
    ),
  ];

  static const _steps = [
    (
      'Add your products',
      'Make a video of your shelves, or type them in.',
      AppTheme.peacock,
    ),
    (
      'Set up locations',
      'Shop, godown or shelf. Add them in Settings.',
      AppTheme.leaf,
    ),
    (
      'Add your stock in and stock out',
      'Use Stock In when goods come and Stock Out when they go.',
      AppTheme.marigoldDeep,
    ),
    (
      'See how you are doing',
      'Open Reports, or just ask Nova.',
      AppTheme.indigoColor,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    final start = [
      const NovaSays(
        title: 'New here?',
        text: 'Do these four things, and your shop is ready.',
      ),
      const SizedBox(height: 12),
      FadeSlideIn(child: _buildQuickStartSection(context)),
    ];
    final stuck = [
      const SectionHeader(title: 'Still stuck?'),
      const SizedBox(height: 4),
      _buildContactSection(context),
    ];
    const asked = SectionHeader(title: 'What shops ask most');

    return PageScaffold(
      maxWidth: settingsWidth,
      appBar: AppBar(title: const Text('Help & Support')),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: FormSides.fitsIn(context)
            ? FormSides(
                maxWidth: settingsWidth,
                sideWidth: 360,
                main: [
                  asked,
                  const SizedBox(height: 4),
                  OpenAnswers([
                    for (final item in _faqItems) (item.question, item.answer),
                  ]),
                ],
                side: [...start, const SizedBox(height: 16), ...stuck],
              )
            : Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Responsive.formMaxWidth(context),
                  ),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
                    physics: Responsive.scrollPhysics(context),
                    children: [
                      ...start,
                      const SizedBox(height: 16),
                      asked,
                      const SizedBox(height: 4),
                      FadeSlideIn(index: 1, child: _buildFaqSection(context)),
                      const SizedBox(height: 16),
                      ...stuck,
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildQuickStartSection(BuildContext context) {
    return GlassPanel(
      useContentVariant: true,
      child: Column(
        children: [
          for (final (i, (title, subtitle, paint)) in _steps.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 68),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  LetterBlock('${i + 1}', size: 40, paint: paint),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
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
            for (final (i, item) in _faqItems.indexed) ...[
              if (i > 0) const Divider(height: 1),
              _FaqTile(item: item),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildContactSection(BuildContext context) {
    return RowPanel(
      children: [
        AppListRow(
          icon: Icons.headset_mic_rounded,
          title: 'Contact support',
          subtitle: 'Get help from our team',
          index: 2,
          onTap: () => context.pushAppRoute(AppRoutes.support),
        ),
        AppListRow(
          icon: Icons.chat_bubble_rounded,
          accent: AppTheme.successColor,
          title: 'Send feedback',
          subtitle: 'Tell us what to build or fix next',
          index: 3,
          onTap: () => showFeedbackSheet(context),
        ),
      ],
    );
  }
}

/// Opens a compact in-app feedback sheet. Submissions are stored per company in
/// Firestore via [FeedbackService]; if that write fails (e.g. rules not yet
/// deployed) the user is offered an email fallback so feedback is never lost.
Future<void> showFeedbackSheet(BuildContext context) {
  return showSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: Responsive.sheetConstraints(context),
    builder: (_) => const _FeedbackSheet(),
  );
}

class _FeedbackSheet extends StatefulWidget {
  const _FeedbackSheet();

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  final TextEditingController _controller = TextEditingController();
  final FeedbackService _service = FeedbackService();

  /// What is sent, and the words for it.
  static const _categories = {
    'General': 'Something to say',
    'Bug': 'Something is wrong',
    'Feature request': 'I wish for something',
  };
  String _category = 'General';
  bool _submitting = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final message = _controller.text.trim();
    if (message.isEmpty) {
      showErrorSnackBar(context, 'Write something first.');
      return;
    }
    final user = context.read<AuthProvider>().currentUser;
    setState(() => _submitting = true);
    try {
      await _service.submit(
        companyId: user?.companyId ?? '',
        message: message,
        category: _category,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
        userEmail: user?.email ?? '',
      );
      if (!mounted) return;
      showSuccessSnackBar(context, 'Thanks! Your feedback was sent.');
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      // Firestore unavailable (e.g. offline / rules not deployed): fall back to
      // email so the feedback still reaches the team.
      final subject = Uri.encodeComponent('App feedback ($_category)');
      final body = Uri.encodeComponent(message);
      await openUrl(
        context,
        'mailto:support@smartshelfkart.com?subject=$subject&body=$body',
      );
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SlideUpSheet(
        title: 'Send feedback',
        child: SafeArea(
          top: false,
          // With the keyboard open there is no room for all of it.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final MapEntry(key: kind, value: words)
                        in _categories.entries)
                      ChoiceChip(
                        label: Text(words),
                        selected: _category == kind,
                        onSelected: _submitting
                            ? null
                            : (_) => setState(() => _category = kind),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  enabled: !_submitting,
                  maxLines: 4,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Tell us what is good, or what we can do better…',
                  ),
                ),
                const SizedBox(height: 8),
                ShimmerButton(
                  label: _submitting ? 'Sending…' : 'Send feedback',
                  icon: Icons.send_rounded,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FaqItem {
  final String question;
  final String answer;
  const _FaqItem({required this.question, required this.answer});
}

class _FaqTile extends StatelessWidget {
  final _FaqItem item;
  const _FaqTile({required this.item});

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(item.question),
    expandedAlignment: Alignment.centerLeft,
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    children: [
      Text(
        item.answer,
        style: TextStyle(
          fontSize: 14,
          height: 1.5,
          color: AppTheme.textSec(context),
        ),
      ),
    ],
  );
}
