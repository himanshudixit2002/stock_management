import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_elephant.dart';

/// One thing the assistant can do, offered before the conversation starts.
class ChatSuggestion {
  const ChatSuggestion(this.icon, this.title, this.prompt);
  final IconData icon;
  final String title;

  /// What is actually sent — kept separate from [title] so the card can read
  /// naturally while the query stays precise.
  final String prompt;
}

/// What she can do, the everyday questions first: [ChatEmptyState.first] of them
/// are seen at once. Nobody guesses that an app can be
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
    Icons.hourglass_bottom_rounded,
    'What is not selling?',
    "What stock hasn't sold in 60 days?",
  ),
  ChatSuggestion(
    Icons.query_stats_rounded,
    'What sells the most?',
    'Which products are my best sellers?',
  ),
  ChatSuggestion(
    Icons.event_busy_rounded,
    'What will expire soon?',
    'What stock is expiring in the next 30 days?',
  ),
  ChatSuggestion(
    Icons.add_box_outlined,
    'Add a new product',
    'I want to add a new product',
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

/// Before a conversation starts: the elephant, waiting to be asked, and a few
/// questions to begin with.
class ChatEmptyState extends StatefulWidget {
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

  /// How many questions stand here before "More questions". Ten at once were
  /// ten things to read before the first word could be typed.
  static const int first = 5;

  @override
  State<ChatEmptyState> createState() => _ChatEmptyStateState();
}

class _ChatEmptyStateState extends State<ChatEmptyState> {
  bool _all = false;

  static const _paints = [
    AppTheme.leaf,
    AppTheme.rani,
    AppTheme.marigoldDeep,
    AppTheme.infoColor,
    AppTheme.indigoColor,
  ];

  @override
  Widget build(BuildContext context) {
    final shown = _all
        ? chatSuggestions
        : chatSuggestions.take(ChatEmptyState.first).toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingLG),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScaleFadeIn(
            child: _Greeting(
              name: widget.name,
              onOpenVoice: widget.onOpenVoice,
            ),
          ),
          const SizedBox(height: AppTheme.spacingLG),
          FadeSlideIn(
            index: 1,
            child: RowPanel(
              children: [
                for (final (i, suggestion) in shown.indexed)
                  AppListRow(
                    icon: suggestion.icon,
                    accent: _paints[i % _paints.length],
                    title: suggestion.title,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.onPick(suggestion.prompt);
                    },
                  ),
              ],
            ),
          ),
          if (!_all)
            Align(
              child: TextButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() => _all = true);
                },
                child: const Text('More questions'),
              ),
            ),
        ],
      ),
    );
  }
}

/// The elephant on its own ground, as on Home and at the end of a sale.
class _Greeting extends StatelessWidget {
  const _Greeting({required this.name, required this.onOpenVoice});

  final String? name;
  final VoidCallback? onOpenVoice;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
    child: ColoredBox(
      color: AppTheme.peacock,
      child: LayoutBuilder(
        builder: (context, box) {
          final elephant = (box.maxWidth * .34).clamp(96.0, 170.0);
          return Stack(
            children: [
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 30,
                child: ColoredBox(color: AppTheme.sceneFloor),
              ),
              Positioned(
                right: 12,
                bottom: 11,
                child: ToyElephant(width: elephant, happy: true),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: ToyElephant.heightFor(elephant) + 34,
                  minWidth: double.infinity,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 18, elephant + 22, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        container: true,
                        header: true,
                        child: Text(
                          name == null ? 'Namaste ji!' : 'Namaste $name ji!',
                          style: AppTheme.display(24, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'I am Nova. Ask me about your shop in Hindi, English '
                        'or Hinglish.',
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.4,
                          color: AppTheme.sceneQuiet,
                        ),
                      ),
                      if (onOpenVoice != null) ...[
                        const SizedBox(height: 14),
                        ShimmerButton(
                          key: const Key('nova-talk'),
                          height: 46,
                          fullWidth: false,
                          icon: Icons.mic_rounded,
                          label: 'Talk to me',
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            onOpenVoice!();
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
