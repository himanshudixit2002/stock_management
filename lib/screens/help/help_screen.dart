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
          'a video of your shelves, a photo of a supplier bill, your own list, '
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
      question: 'Can I bring my list from Excel, Tally or WhatsApp?',
      answer:
          'Yes, as it is. Go to Settings > Lists and tools, and choose "Bring '
          'your list". Choose the file, or paste what you wrote. You see your '
          'shop with it before anything is saved, and you can take the whole '
          'list back later. Customers with their old khata come in the same '
          'way.',
    ),
    _FaqItem(
      question: 'A supplier brought goods. What do I do?',
      answer:
          'Open "Goods came in" and tap who came. What they usually bring is '
          'there already: tap it, or type how many came. What their bill says '
          'can be typed at the end, or later. You can take it all back. Use '
          '"Goods went out" when goods leave without a bill.',
    ),
    _FaqItem(
      question: 'How do I ask my suppliers for goods?',
      answer:
          'Open "To buy". There is one list for each supplier, made from what '
          'you really sell. Look at it, and send it on WhatsApp with one tap.',
    ),
    _FaqItem(
      question: 'Who owes me money?',
      answer:
          'Open "Who owes". Each customer has a khata: what you gave, what you '
          'got, and what is left. Tap "Take money" and type one amount. It pays '
          'the oldest bills by itself.',
    ),
    _FaqItem(
      question: 'How do I keep something for a customer?',
      answer:
          'Open "Kept aside" and tap "Keep something". Write whose it is, till '
          'when, and what they gave. At the counter the app says that it is '
          'kept. When they come, tap "Make the bill".',
    ),
    _FaqItem(
      question: 'How do I send goods to my godown or my other shop?',
      answer:
          'Open "Send to another place". Put the goods in the parcel and send '
          'it. The other side opens it and counts. In the morning Home says '
          'what the shop needs from the godown.',
    ),
    _FaqItem(
      question: 'How do I close the day?',
      answer:
          'In the evening Home says "Close the day". Count the money in the '
          'drawer and type it. Then you see how much there should be, and you '
          'can send the day on WhatsApp.',
    ),
    _FaqItem(
      question: 'I made a mistake. Can I put it back?',
      answer:
          'Mostly yes. After saving, "Undo" stays for a few seconds. Later: new '
          'prices are in "What was changed", a list in "Bring your list", and a '
          'delivery is taken back on its own page.',
    ),
    _FaqItem(
      question: 'How do I add my staff?',
      answer:
          'Open Settings > People and tap "Give a key". Write the name and '
          'choose what they will do. Send them the link on WhatsApp and tell '
          'them the six digits yourself. To change what somebody may do, tap '
          'their name. There you also take the key back.',
    ),
    _FaqItem(
      question: 'How do batches work?',
      answer:
          'Batches help you follow expiry dates. Open "Batches and expiry" and '
          'choose Add batch. Write the batch number, the expiry date and how many. '
          'The app tells you before a batch expires.',
    ),
    _FaqItem(
      question: 'How do I make a bill?',
      answer:
          'At the counter: open "Fast POS", tap what they take, then "Pay". For '
          'a bill with GST and address: open Billing and tap "New bill". You are '
          'asked if it is paid, later, or a part. The bill number and GST are in '
          'Settings > Bills and GST.',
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
          'You see what the owner opened for you. If something is missing, ask '
          'them. The owner can also hide things nobody needs, in Settings > '
          'What the app shows.',
    ),
  ];

  static const _steps = [
    (
      'Add your products',
      'Make a video of your shelves, or type them in.',
      AppTheme.peacock,
    ),
    (
      'Say where your goods lie',
      'Shop, godown or shelf. Add them in Settings.',
      AppTheme.leaf,
    ),
    (
      'Write down what comes and what goes',
      '"Goods came in" when they come, "Goods went out" when they go without a bill.',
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
