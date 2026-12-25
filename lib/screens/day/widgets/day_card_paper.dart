import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import 'drawer_paper.dart';

/// The day on a card: what one shows at home and sends to the family. Large
/// enough to be read at arm's length, and nothing on it that is not for others.
class DayCardPaper extends StatelessWidget {
  const DayCardPaper({
    super.key,
    required this.day,
    required this.lines,
    this.isRight = false,
  });

  /// `Friday, 25 December`.
  final String day;

  /// From `dayCard`. The first is the sale and stands out.
  final List<String> lines;

  /// The drawer was right: it gets its stamp.
  final bool isRight;

  @override
  Widget build(BuildContext context) => TornPaper(
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 26),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          day,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: SlipPaint.quiet,
          ),
        ),
        const SizedBox(height: 6),
        for (final (i, line) in lines.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: i == lines.length - 1
                ? null
                : const BoxDecoration(
                    border: Border(bottom: BorderSide(color: SlipPaint.rule)),
                  ),
            child: Text(
              line,
              style: i == 0
                  ? AppTheme.display(23, color: SlipPaint.ink, height: 1.2)
                  : const TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: SlipPaint.ink,
                    ),
            ),
          ),
        if (isRight)
          const Align(alignment: Alignment.centerRight, child: RightStamp()),
      ],
    ),
  );
}
