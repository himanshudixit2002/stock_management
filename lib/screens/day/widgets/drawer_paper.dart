import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/money_move_model.dart';
import '../../../services/cash_gap.dart';
import '../../../utils/currency.dart';

/// The paints of a slip of paper. The same by day and by night: paper stays
/// paper.
abstract final class SlipPaint {
  static const paper = Color(0xFFFFFAEC);
  static const rule = Color(0xFFCBDCE6);
  static const ink = Color(0xFF1F2933);
  static const quiet = Color(0xFF52606D);
  static const pen = Color(0xFF1D3F8C);
  static const right = Color(0xFF12734B);
  static const apart = Color(0xFF9A4605);
}

/// What should lie in the drawer, as somebody writes it on a slip in the
/// evening: what was in it, what came, what went, and the sum under a line.
///
/// Only for after the count. Whoever has read it before does not count any more.
class DrawerPaper extends StatelessWidget {
  const DrawerPaper({
    super.key,
    required this.symbol,
    required this.lines,
    required this.shouldBe,
    this.start,
    this.startLabel = 'At the start',
    this.counted,
    this.onLine,
  });

  final String symbol;

  /// What was in it at the last count, or null when nobody knows.
  final double? start;
  final String startLabel;
  final List<DrawerLine> lines;

  /// Null at the very first count: then there is no sum to hold it against.
  final double? shouldBe;
  final double? counted;

  /// Shows what a line is made of. Lines of a drawer closed long ago have only
  /// their sum, and cannot be opened.
  final void Function(DrawerLine line)? onLine;

  @override
  Widget build(BuildContext context) {
    final gap = counted == null || shouldBe == null
        ? null
        : ((counted! - shouldBe!) * 100).roundToDouble() / 100;
    // Room for the arrows at the end, only where one of the lines has one. The
    // sum of the drawer and what is short end where the amounts do.
    final opens = onLine != null && lines.any((line) => line.moves.isNotEmpty);
    return TornPaper(
      padding: EdgeInsets.fromLTRB(18, 14, opens ? 12 : 18, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (start case final start?)
            _PaperRow(startLabel, Money.short(symbol, start), arrows: opens),
          for (final line in lines)
            _PaperRow(
              line.label,
              '${line.amount < 0 ? '−' : '+'}'
              '${Money.short(symbol, line.amount.abs())}',
              count: line.count,
              out: line.amount < 0,
              arrows: opens,
              onTap: onLine == null || line.moves.isEmpty
                  ? null
                  : () => onLine!(line),
            ),
          if (shouldBe case final shouldBe?)
            _PaperRow(
              'There should be',
              Money.short(symbol, shouldBe),
              sum: true,
              arrows: opens,
            ),
          if (counted case final counted?)
            _PaperRow(
              'You counted',
              Money.short(symbol, counted),
              sum: true,
              arrows: opens,
            ),
          if (gap != null) ...[
            Padding(
              padding: EdgeInsets.only(top: 12, right: opens ? 28 : 0),
              child: Align(
                alignment: Alignment.centerRight,
                child: isRight(gap)
                    ? const RightStamp()
                    : Text(
                        gapWords(symbol, gap),
                        textAlign: TextAlign.right,
                        style: AppTheme.display(20, color: SlipPaint.apart),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A slip torn off a pad, to write on.
class TornPaper extends StatelessWidget {
  const TornPaper({super.key, required this.child, required this.padding});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ClipPath(
    clipper: const _TornEdge(),
    child: Material(
      color: SlipPaint.paper,
      // Inside of the paper: a Material begins with the letters of the theme, and
      // at night those are pale.
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: SlipPaint.ink),
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

/// `₹10 short`, `₹10 too much`. It says what is, and blames nobody.
String gapWords(String symbol, double gap) =>
    '${Money.short(symbol, gap.abs())} ${gap < 0 ? 'short' : 'too much'}';

class _PaperRow extends StatelessWidget {
  const _PaperRow(
    this.label,
    this.amount, {
    this.count = 0,
    this.out = false,
    this.sum = false,
    this.arrows = false,
    this.onTap,
  });

  final String label;
  final String amount;

  /// How many payments it is made of.
  final int count;
  final bool out;
  final bool sum;

  /// Whether this paper has lines that can be opened.
  final bool arrows;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: EdgeInsets.fromLTRB(0, 8, arrows ? 6 : 0, 7),
      decoration: BoxDecoration(
        border: Border(
          top: sum
              ? const BorderSide(color: SlipPaint.ink, width: 1.4)
              : BorderSide.none,
          bottom: sum
              ? BorderSide.none
              : const BorderSide(color: SlipPaint.rule),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: label,
                children: [
                  if (count > 1)
                    TextSpan(
                      text: '  $count times',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: SlipPaint.quiet,
                      ),
                    ),
                ],
              ),
              style: TextStyle(
                fontSize: sum ? 15 : 15,
                height: 1.3,
                fontWeight: sum ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .44,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                amount,
                maxLines: 1,
                style: AppTheme.display(
                  sum ? 20 : 17,
                  height: 1.2,
                  color: sum || out ? SlipPaint.ink : SlipPaint.pen,
                ),
              ),
            ),
          ),
          if (arrows)
            SizedBox(
              width: 22,
              child: onTap == null
                  ? null
                  : const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: SlipPaint.quiet,
                    ),
            ),
        ],
      ),
    );
    return MergeSemantics(
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}

/// A rubber stamp for a drawer that is right. It comes down once.
class RightStamp extends StatelessWidget {
  const RightStamp({super.key, this.label = 'Right'});

  final String label;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: reduceMotion(context) ? 1 : 1.7, end: 1),
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeInCubic,
    builder: (context, size, child) => Opacity(
      opacity: (2.4 - size * 1.4).clamp(0, 1),
      child: Transform.scale(scale: size, child: child),
    ),
    child: Transform.rotate(
      angle: -.09,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        decoration: BoxDecoration(
          border: Border.all(color: SlipPaint.right, width: 2.6),
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        ),
        child: Text(
          label,
          style: AppTheme.display(20, color: SlipPaint.right, height: 1.25),
        ),
      ),
    ),
  );
}

/// Torn off a pad.
class _TornEdge extends CustomClipper<Path> {
  const _TornEdge();

  @override
  Path getClip(Size size) {
    const tooth = 9.0, deep = 5.0;
    const round = Radius.circular(AppTheme.radiusSM);
    final teeth = math.max(1, (size.width / tooth).round());
    final step = size.width / teeth;
    final path = Path()
      ..moveTo(0, size.height - deep)
      ..lineTo(0, round.y)
      ..arcToPoint(Offset(round.x, 0), radius: round)
      ..lineTo(size.width - round.x, 0)
      ..arcToPoint(Offset(size.width, round.y), radius: round)
      ..lineTo(size.width, size.height - deep);
    for (var i = 0; i < teeth; i++) {
      final x = size.width - i * step;
      path
        ..lineTo(x - step / 2, size.height)
        ..lineTo(x - step, size.height - deep);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_TornEdge old) => false;
}
