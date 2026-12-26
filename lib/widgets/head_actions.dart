import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/desk.dart';

/// Something to do in the head of a page: a picture and its word.
class HeadAction {
  const HeadAction({
    this.key,
    required this.icon,
    required this.word,
    this.tooltip,
    this.color,
    this.onTap,
    this.choices = const [],
  }) : assert(onTap != null || choices.length > 0);

  final Key? key;
  final IconData icon;

  /// One word, or two short ones.
  final String word;

  /// The same in a whole sentence, for a mouse and for who cannot see.
  final String? tooltip;

  /// Of the picture. Null for the usual one.
  final Color? color;
  final VoidCallback? onTap;

  /// Asks which of these, instead of [onTap].
  final List<(String, VoidCallback)> choices;
}

/// The buttons in the head of a page, each with its word.
///
/// The head of the counter was a pig, a note and a clock, and nobody who came new
/// could know them. A phone has the word under the picture. Where there is no room
/// for that, on a very small phone or with big letters, they are behind three dots
/// as a list.
class HeadActions extends StatelessWidget {
  const HeadActions(this.actions, {super.key});

  final List<HeadAction> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    if (Desk.of(context)) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final one in actions) _opens(one, _beside(context, one)),
        ],
      );
    }
    final room = MediaQuery.sizeOf(context).width;
    // The arrow, the title and Chiku need about 200.
    if (scale > 1.2 || room - 200 < actions.length * 56) return _dots(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [for (final one in actions) _opens(one, _under(context, one))],
    );
  }

  Widget _opens(HeadAction one, Widget Function(VoidCallback?) button) {
    if (one.choices.isEmpty) return button(one.onTap);
    return PopupMenuButton<VoidCallback>(
      key: one.key,
      tooltip: one.tooltip ?? one.word,
      onSelected: (go) => go(),
      itemBuilder: (_) => [
        for (final (words, go) in one.choices)
          PopupMenuItem(value: go, child: Text(words)),
      ],
      child: IgnorePointer(child: button(() {})),
    );
  }

  Widget Function(VoidCallback?) _beside(
    BuildContext context,
    HeadAction one,
  ) =>
      (onTap) => Tooltip(
        message: one.tooltip ?? '',
        child: TextButton.icon(
          key: one.choices.isEmpty ? one.key : null,
          style: TextButton.styleFrom(
            foregroundColor: AppTheme.textPri(context),
            iconColor: one.color ?? AppTheme.textSec(context),
          ),
          onPressed: onTap,
          icon: Icon(one.icon, size: 20),
          label: Text(one.word),
        ),
      );

  Widget Function(VoidCallback?) _under(BuildContext context, HeadAction one) =>
      (onTap) => Semantics(
        button: true,
        label: one.tooltip ?? one.word,
        excludeSemantics: true,
        onTap: onTap,
        child: InkResponse(
          key: one.choices.isEmpty ? one.key : null,
          onTap: onTap,
          radius: 32,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56, minHeight: 48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  one.icon,
                  size: 24,
                  color: one.color ?? AppTheme.textPri(context),
                ),
                const SizedBox(height: 1),
                Text(
                  one.word,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.15,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _dots(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'More',
    onSelected: (go) => go(),
    itemBuilder: (_) => [
      for (final one in actions)
        if (one.choices.isEmpty)
          PopupMenuItem(
            key: one.key,
            value: one.onTap,
            child: Row(
              children: [
                Icon(
                  one.icon,
                  size: 20,
                  color: one.color ?? AppTheme.textSec(context),
                ),
                const SizedBox(width: 12),
                Flexible(child: Text(one.word)),
              ],
            ),
          )
        else
          for (final (words, go) in one.choices)
            PopupMenuItem(value: go, child: Text(words)),
    ],
  );
}
