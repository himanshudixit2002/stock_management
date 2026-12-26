import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/feedback_model.dart';
import '../../providers/platform_news_provider.dart';
import '../../utils/date_formats.dart';
import '../../widgets/animations.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/record_card.dart';

/// What somebody wrote to the people behind the app, and what they answered.
/// Nothing at all for whoever never wrote.
class YourLetters extends StatefulWidget {
  const YourLetters({super.key});

  @override
  State<YourLetters> createState() => _YourLettersState();
}

class _YourLettersState extends State<YourLetters> {
  static const _few = 3;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final news = context.watch<PlatformNewsProvider?>();
    final letters = news?.letters ?? const <ShopFeedback>[];
    if (letters.isEmpty) return const SizedBox.shrink();
    if (news!.newAnswers > 0) {
      // They are on the page now.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) news.answersSeen();
      });
    }
    // An answer is what somebody comes back for.
    final sorted = [
      for (final letter in letters)
        if (letter.isAnswered) letter,
      for (final letter in letters)
        if (!letter.isAnswered) letter,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const SectionHeader(title: 'What you wrote to us'),
        const SizedBox(height: 4),
        for (final letter in _all ? sorted : sorted.take(_few))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _Letter(letter),
          ),
        if (!_all && sorted.length > _few)
          TextButton(
            onPressed: () => setState(() => _all = true),
            child: Text('All ${sorted.length}'),
          ),
      ],
    );
  }
}

class _Letter extends StatelessWidget {
  const _Letter(this.letter);

  final ShopFeedback letter;

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(
      fontSize: 12.5,
      height: 1.4,
      color: AppTheme.textTer(context),
    );
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  letter.createdAt == null
                      ? 'Just now'
                      : AppDates.day.format(letter.createdAt!),
                  style: quiet,
                ),
              ),
              letter.isAnswered
                  ? const StatusBadge('Answered', color: AppTheme.successColor)
                  : letter.done
                  ? const StatusBadge('Read', color: AppTheme.infoColor)
                  : StatusBadge('Sent', color: AppTheme.textSec(context)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            letter.message,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.45,
              color: AppTheme.textPri(context),
            ),
          ),
          if (letter.isAnswered) ...[
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.primaryTint(context),
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        'Our answer',
                        if (letter.repliedAt case final at?)
                          AppDates.day.format(at),
                      ].join(', '),
                      style: quiet,
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      letter.reply,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.45,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
