import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../utils/date_formats.dart';
import '../stock_moves.dart';
import 'dashboard_panel.dart';

/// What came in stands on a line, what went out hangs from it.
class MovedPanel extends StatefulWidget {
  const MovedPanel({super.key, required this.bars, this.loading = false});

  /// The oldest first, see [MovedBar.of].
  final List<MovedBar> bars;
  final bool loading;

  @override
  State<MovedPanel> createState() => _MovedPanelState();
}

class _MovedPanelState extends State<MovedPanel> {
  /// The bar being touched. Its counts stand above in place of the totals, so
  /// nobody has to read a height off an axis.
  int? _at;

  @override
  void didUpdateWidget(MovedPanel old) {
    super.didUpdateWidget(old);
    if (old.bars.length != widget.bars.length) _at = null;
  }

  int _barAt(double x, double width) =>
      (x / width * widget.bars.length).floor().clamp(0, widget.bars.length - 1);

  void _show(int? at) {
    if (at == _at) return;
    if (at != null) HapticFeedback.selectionClick();
    setState(() => _at = at);
  }

  @override
  Widget build(BuildContext context) {
    final bars = widget.bars;
    final total = MovedBar.total(bars);
    final at = total.isEmpty ? null : _at;
    final shown = at == null ? total : bars[at];
    final quiet = DashboardPanel.quiet(context);
    return DashboardPanel(
      title: 'Came in and went out',
      hint: total.isEmpty
          ? Text(total.name, style: quiet)
          : Stack(
              children: [
                // Keeps its room while a day is named instead, so that the bars
                // do not jump under the finger.
                Visibility.maintain(
                  visible: at == null,
                  child: Text(
                    '${total.name}. Touch a bar to see one '
                    '${bars.last.isDay ? 'day' : 'week'}.',
                    style: quiet,
                  ),
                ),
                if (at != null)
                  Text(
                    shown.name,
                    style: quiet.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
              ],
            ),
      child: total.isEmpty
          ? DashboardPanel.nothing(
              context,
              'Nothing came in or went out in these days.',
              loading: widget.loading,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    for (final (count, words, color) in [
                      (shown.came, 'came in', AppTheme.leaf),
                      (shown.went, 'went out', AppTheme.primary(context)),
                      (shown.damaged, 'damaged', AppTheme.rani),
                    ])
                      Expanded(
                        child: _Fact(count: count, words: words, color: color),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _chart(context, at),
              ],
            ),
    );
  }

  Widget _chart(BuildContext context, int? at) {
    final bars = widget.bars;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25);
    return Semantics(
      label: [
        for (final bar in bars)
          if (!bar.isEmpty) '${bar.name}: ${bar.words}',
      ].join('. '),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return MouseRegion(
            onHover: (e) => _show(_barAt(e.localPosition.dx, width)),
            onExit: (_) => _show(null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (e) {
                // A mouse shows a bar by standing on it.
                if (e.kind == PointerDeviceKind.mouse) return;
                final bar = _barAt(e.localPosition.dx, width);
                _show(bar == _at ? null : bar);
              },
              onHorizontalDragUpdate: (e) =>
                  _show(_barAt(e.localPosition.dx, width)),
              child: TweenAnimationBuilder<double>(
                key: ValueKey(bars.length),
                tween: Tween(begin: 0, end: 1),
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                builder: (context, grown, _) => CustomPaint(
                  size: Size(
                    width,
                    (width < 480 ? 150 : 170) + _MovedPainter.labels(scaler),
                  ),
                  painter: _MovedPainter(
                    bars: bars,
                    at: at,
                    grown: grown,
                    scaler: scaler,
                    went: AppTheme.primary(context),
                    line: AppTheme.dividerStrongC(context),
                    chosen: AppTheme.well(context),
                    ink: AppTheme.textPri(context),
                    quiet: AppTheme.textTer(context),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// "163", and under it "went out" beside a dab of its bars' paint.
class _Fact extends StatelessWidget {
  const _Fact({required this.count, required this.words, required this.color});

  final int count;
  final String words;
  final Color color;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            countFormat(context)(count),
            style: AppTheme.display(
              24,
              height: 1.17,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                words,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _MovedPainter extends CustomPainter {
  const _MovedPainter({
    required this.bars,
    required this.at,
    required this.grown,
    required this.scaler,
    required this.went,
    required this.line,
    required this.chosen,
    required this.ink,
    required this.quiet,
  });

  final List<MovedBar> bars;
  final int? at;

  /// From 0 to 1 while the bars grow out of the line.
  final double grown;
  final TextScaler scaler;
  final Color went;
  final Color line;
  final Color chosen;
  final Color ink;
  final Color quiet;

  static const double _space = 1.5;

  /// How much of the height the words under the bars take.
  static double labels(TextScaler scaler) => 8 + scaler.scale(12) * 1.35;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height - labels(scaler);
    final up = bars.fold(0, (most, b) => math.max(most, b.came));
    final down = bars.fold(0, (most, b) => math.max(most, b.went + b.damaged));
    // One measure for both ways: bars of the same length are the same count.
    final unit = (height - 16) / math.max(1, up + down);
    final middle = 6 + up * unit;
    final slot = size.width / bars.length;
    final width = math.min(24.0, slot * (bars.length > 14 ? .68 : .56));

    if (at case final at?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(slot * at + .5, 0, slot - 1, height),
          Radius.circular(math.min(8, slot / 3)),
        ),
        Paint()..color = chosen,
      );
    }
    // Even one piece among thousands is seen.
    double long(int count) =>
        count <= 0 ? 0 : math.max(3, count * unit) * grown;
    final round = Radius.circular(math.min(4, width * .3));
    for (final (i, bar) in bars.indexed) {
      final left = slot * i + (slot - width) / 2;
      void draw(
        double top,
        double tall,
        Color color, {
        Radius above = Radius.zero,
        Radius below = Radius.zero,
      }) {
        if (tall <= 0) return;
        canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            left,
            top,
            left + width,
            top + tall,
            topLeft: above,
            topRight: above,
            bottomLeft: below,
            bottomRight: below,
          ),
          Paint()
            ..color = at == null || at == i
                ? color
                : color.withValues(alpha: .35),
        );
      }

      final (came, gone, broken) = (
        long(bar.came),
        long(bar.went),
        long(bar.damaged),
      );
      final under = middle + _space;
      draw(middle - _space - came, came, AppTheme.leaf, above: round);
      draw(under, gone, went, below: broken > 0 ? Radius.zero : round);
      draw(
        gone > 0 ? under + gone + 2 : under,
        broken,
        AppTheme.rani,
        below: round,
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, middle - .75, size.width, 1.5),
      Paint()..color = line,
    );
    _paintLabels(canvas, size, height, slot);
  }

  /// As many as can be read, at even distances from today backwards.
  void _paintLabels(Canvas canvas, Size size, double height, double slot) {
    TextPainter write(int i, {required bool strong}) => TextPainter(
      text: TextSpan(
        text: _label(i),
        style: TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontSize: 12,
          height: 1.35,
          fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          color: strong ? ink : quiet,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();

    // Measured in the bold one, or they would move when a bar is touched.
    double widthOf(int i) {
      final label = write(i, strong: true);
      final width = label.width;
      label.dispose();
      return width;
    }

    final last = bars.length - 1;
    final widths = [for (var i = 0; i <= last; i++) widthOf(i)];
    double leftOf(int i) => (slot * (i + .5) - widths[i] / 2).clamp(
      0.0,
      math.max<double>(0, size.width - widths[i]),
    );
    final between = bars.length <= 7 ? 3 : 14;
    bool collide(int step) {
      for (var i = last; i >= step; i -= step) {
        final before = i - step;
        if (leftOf(before) + widths[before] + between > leftOf(i)) return true;
      }
      return false;
    }

    var step = 1;
    while (step < last && collide(step)) {
      step++;
    }
    for (var i = last; i >= 0; i -= step) {
      final label = write(i, strong: i == (at ?? last));
      label
        ..paint(
          canvas,
          Offset(leftOf(i) + (widths[i] - label.width) / 2, height + 8),
        )
        ..dispose();
    }
  }

  String _label(int i) {
    final bar = bars[i];
    if (bar.isDay && i == bars.length - 1) return 'Today';
    return AppDates.of(
      bar.isDay && bars.length <= 7 ? 'EEE' : 'd MMM',
    ).format(bar.first);
  }

  @override
  bool shouldRepaint(_MovedPainter old) =>
      old.bars != bars ||
      old.at != at ||
      old.grown != grown ||
      old.scaler != scaler ||
      old.went != went;
}
