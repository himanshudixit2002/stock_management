import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../guide/guide_book.dart';
import '../../models/platform_config_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/platform_news_provider.dart';
import '../../services/feedback_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/url_helper.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/guide/guide_layer.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/show_sheet.dart';
import '../../config/app_navigation.dart';
import '../settings/settings_page_shell.dart';
import 'your_letters.dart';

/// Chiku on top, who knows the app, and the people behind it below.
///
/// There was a list of questions here, and four steps for somebody new. Chiku knows
/// all of that, and shows it where it is.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  /// What shops ask most, and no page answers. He has words for each.
  static const asked = [
    'answer.undo',
    'answer.offline',
    'answer.printer',
    'answer.backup',
    'answer.nova',
    'answer.menu',
  ];

  @override
  Widget build(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    // While he is switched off there are the people.
    final chiku = [
      if (GuideLayer.of(context) != null) ...[
        FadeSlideIn(child: _askCard(context)),
        const SizedBox(height: 16),
        const SectionHeader(title: 'What shops ask most'),
        const SizedBox(height: 4),
        _questions(context),
      ],
    ];
    final people = [
      SectionHeader(title: chiku.isEmpty ? 'Write to us' : 'Still stuck?'),
      const SizedBox(height: 4),
      _buildContactSection(context),
      const YourLetters(),
    ];

    return PageScaffold(
      maxWidth: settingsWidth,
      appBar: AppBar(title: const Text('Help and support')),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: chiku.isNotEmpty && FormSides.fitsIn(context)
            ? FormSides(
                maxWidth: settingsWidth,
                sideWidth: 360,
                main: chiku,
                side: people,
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
                      ...chiku,
                      if (chiku.isNotEmpty) const SizedBox(height: 16),
                      ...people,
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _askCard(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Ask Chiku',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Say what happened. He takes you there and shows you how it works.',
          style: TextStyle(
            fontSize: 15,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 50),
            backgroundColor: AppTheme.marigold,
            foregroundColor: AppTheme.toyInk,
          ),
          onPressed: () => GuideLayer.of(context)?.call(),
          child: const Text('What happened?'),
        ),
      ],
    ),
  );

  Widget _questions(BuildContext context) => RowPanel(
    children: [
      for (final (i, id) in asked.indexed)
        if (GuideBook.byId(id) case final topic?)
          AppListRow(
            icon: Icons.question_answer_rounded,
            title: topic.name,
            index: i,
            onTap: () => GuideLayer.of(context)?.call(topic),
          ),
    ],
  );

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
///
/// [wish] is what somebody has said already, for something the app does not have.
Future<void> showFeedbackSheet(BuildContext context, {String wish = ''}) {
  return showSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: Responsive.sheetConstraints(context),
    builder: (_) => _FeedbackSheet(wish),
  );
}

class _FeedbackSheet extends StatefulWidget {
  const _FeedbackSheet(this.wish);

  final String wish;

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  late final _controller = TextEditingController(text: widget.wish);
  final FeedbackService _service = FeedbackService();

  /// What is sent, and the words for it.
  static const _categories = {
    'General': 'Something to say',
    'Bug': 'Something is wrong',
    'Feature request': 'I wish for something',
  };
  late String _category = widget.wish.isEmpty ? 'General' : 'Feature request';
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
      showSuccessSnackBar(context, 'Thanks! The answer comes to this page.');
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      // Firestore unavailable (e.g. offline / rules not deployed): fall back to
      // email so the feedback still reaches the team.
      final to =
          context.read<PlatformNewsProvider?>()?.config.supportEmail ??
          PlatformConfig.usualEmail;
      final subject = Uri.encodeComponent('App feedback ($_category)');
      final body = Uri.encodeComponent(message);
      await openUrl(context, 'mailto:$to?subject=$subject&body=$body');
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
