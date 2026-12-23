import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../widgets/animations.dart';
import 'nova_orb.dart';

/// One thing the assistant can do, offered before the conversation starts.
class ChatSuggestion {
  const ChatSuggestion(this.icon, this.title, this.prompt);
  final IconData icon;
  final String title;

  /// What is actually sent — kept separate from [title] so the card can read
  /// naturally while the query stays precise.
  final String prompt;
}

/// What she can do, the everyday questions first. Nobody guesses that an app can be
/// asked for the day's sale, so what is new to people has to be said here.
const chatSuggestions = <ChatSuggestion>[
  ChatSuggestion(
    Icons.currency_rupee_rounded,
    'Aaj kitni bikri hui?',
    'Aaj kitni bikri hui?',
  ),
  ChatSuggestion(
    Icons.trending_down_rounded,
    'Kya khatam ho raha hai?',
    'kya khatam ho raha hai',
  ),
  ChatSuggestion(
    Icons.payments_outlined,
    'Who owes me money?',
    'Which customers are late to pay?',
  ),
  ChatSuggestion(
    Icons.shopping_cart_checkout_rounded,
    'What should I order?',
    'What should I reorder, and how much?',
  ),
  ChatSuggestion(
    Icons.query_stats_rounded,
    'What sells the most?',
    'Which products are my best sellers?',
  ),
  ChatSuggestion(
    Icons.hourglass_bottom_rounded,
    'What is not selling?',
    "What stock hasn't sold in 60 days?",
  ),
  ChatSuggestion(
    Icons.add_box_outlined,
    'Add a new product',
    'I want to add a new product',
  ),
  ChatSuggestion(
    Icons.event_busy_rounded,
    'What will expire soon?',
    'What stock is expiring in the next 30 days?',
  ),
  ChatSuggestion(
    Icons.layers_rounded,
    'Top up everything low',
    'Restock all low stock items back to their minimum',
  ),
  ChatSuggestion(
    Icons.trending_up_rounded,
    'How can I earn more?',
    'How do I grow my business?',
  ),
];

/// Playful companion greeting shown before a conversation starts.
///
/// Features the living [NovaOrb], a quick-launch Voice pill, and a compact
/// responsive 2-column grid of starter cards so users feel invited to type or
/// talk right away.
class ChatEmptyState extends StatelessWidget {
  const ChatEmptyState({
    super.key,
    required this.onPick,
    this.onOpenVoice,
    this.name,
  });

  /// Who Nova is greeting, if she knows.
  final String? name;

  final ValueChanged<String> onPick;
  final VoidCallback? onOpenVoice;

  Color _accentForIndex(BuildContext context, int index) {
    return switch (index % 4) {
      0 => AppTheme.primary(context),
      1 => AppTheme.violet(context),
      2 => AppTheme.accent(context),
      _ => AppTheme.success(context),
    };
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primary(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final useTwoCols = constraints.maxWidth >= 360 && textScale <= 1.25;
        const gap = AppTheme.spacingSM;
        final tileWidth = useTwoCols
            ? (constraints.maxWidth - gap) / 2
            : constraints.maxWidth;

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingLG),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Playful living hero header
              ScaleFadeIn(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const NovaOrb(size: 68, mood: NovaMood.idle),
                    const SizedBox(width: AppTheme.spacingMD),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              name == null
                                  ? 'Namaste ji!'
                                  : 'Namaste $name ji!',
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            "I'm Nova, your dukaan ki saathi. Hindi, English "
                            'or Hinglish, say it your way. Half a sentence is '
                            "fine too, I'll ask for the rest.",
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppTheme.textSec(context),
                                  height: 1.4,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (onOpenVoice != null) ...[
                const SizedBox(height: AppTheme.spacingMD),
                FadeSlideIn(
                  index: 1,
                  child: Material(
                    color: AppTheme.tint(context, accent),
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        onOpenVoice!();
                      },
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusPill,
                          ),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.30),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.graphic_eq_rounded,
                              size: 18,
                              color: accent,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Talk to Nova · or hold mic below',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: AppTheme.textPri(context),
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppTheme.spacingLG),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (var i = 0; i < chatSuggestions.length; i++)
                    FadeSlideIn(
                      index: i + 2,
                      child: SizedBox(
                        width: tileWidth,
                        child: _StarterCard(
                          suggestion: chatSuggestions[i],
                          color: _accentForIndex(context, i),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            onPick(chatSuggestions[i].prompt);
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StarterCard extends StatelessWidget {
  const _StarterCard({
    required this.suggestion,
    required this.color,
    required this.onTap,
  });

  final ChatSuggestion suggestion;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.card(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTheme.spacingMD,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            border: Border.all(color: AppTheme.dividerC(context)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.tint(context, color),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                ),
                child: Icon(suggestion.icon, size: 17, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  suggestion.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTheme.textPri(context),
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
