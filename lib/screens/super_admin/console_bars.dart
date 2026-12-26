import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';

/// One bar: how much, what stands under it, and what it says when it is
/// pointed at.
class ConsoleBar {
  const ConsoleBar({required this.value, required this.tip, this.label = ''});

  final int value;

  /// "15 to 21 Dec: 3 companies".
  final String tip;

  /// Under the bar. Empty for most: a name under each could not be read.
  final String label;
}

/// How something went over time: thin bars on one line, all in one colour.
///
/// Only the highest one and the last one carry their number. The others say it
/// when they are pointed at or tapped, and to a screen reader.
class ConsoleBars extends StatelessWidget {
  const ConsoleBars(this.bars, {super.key, this.height = 150});

  final List<ConsoleBar> bars;
  final double height;

  @override
  Widget build(BuildContext context) {
    final most = bars.fold(0, (most, bar) => math.max(most, bar.value));
    final highest = bars.indexWhere((b) => b.value == most);
    final letters = MediaQuery.textScalerOf(context);
    final quiet = TextStyle(
      fontSize: 11.5,
      height: 1.2,
      color: AppTheme.textTer(context),
    );
    final numberRoom = letters.scale(18);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, bar) in bars.indexed)
                Expanded(
                  child: Semantics(
                    label: bar.tip,
                    excludeSemantics: true,
                    child: Tooltip(
                      message: bar.tip,
                      triggerMode: TooltipTriggerMode.tap,
                      preferBelow: false,
                      child: _Bar(
                        // The scale never says that one is a lot.
                        share: bar.value / math.max(most, 4),
                        room: height - numberRoom - 1,
                        number:
                            bar.value > 0 &&
                                (i == highest || i == bars.length - 1)
                            ? '${bar.value}'
                            : null,
                        numberRoom: numberRoom,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(height: 1, color: AppTheme.dividerStrongC(context)),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: SizedBox(
            height: letters.scale(16),
            child: LayoutBuilder(
              builder: (context, box) {
                final step = box.maxWidth / math.max(1, bars.length);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final (i, bar) in bars.indexed)
                      if (bar.label.isNotEmpty)
                        Positioned(
                          left: i * step,
                          child: Text(bar.label, style: quiet),
                        ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.share,
    required this.room,
    required this.number,
    required this.numberRoom,
  });

  final double share;
  final double room;
  final String? number;
  final double numberRoom;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      if (number case final number?)
        SizedBox(
          height: numberRoom,
          child: Text(
            number,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: AppTheme.tabular,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: share),
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, share, _) => FractionallySizedBox(
          widthFactor: .62,
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 24),
              height: math.max(0, room * share),
              decoration: BoxDecoration(
                color: AppTheme.primary(context),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
