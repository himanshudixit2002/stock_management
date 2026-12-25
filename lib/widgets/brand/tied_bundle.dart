import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import 'toy_pen.dart';

/// Papers between two red covers, tied with a string, and a slip on it that says
/// what they are. As a shop keeps what it has written down.
///
/// Tied when a list is in the shop, open when it was taken back. The string goes
/// around it once, when [tied] turns true.
class TiedBundle extends StatefulWidget {
  const TiedBundle({super.key, this.width = 56, this.tied = true, this.ties});

  final double width;
  final bool tied;

  /// Shows the string going around, also when it is tied from the start.
  final bool? ties;

  static double heightFor(double width) => width * _h / _w;
  static const double _w = 132;
  static const double _h = 112;

  @override
  State<TiedBundle> createState() => _TiedBundleState();
}

class _TiedBundleState extends State<TiedBundle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _string = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    value: widget.tied && !(widget.ties ?? false) ? 1 : 0,
  );
  bool _began = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_began) return;
    _began = true;
    if (widget.tied && _string.value == 0) _tie();
  }

  void _tie() {
    if (reduceMotion(context)) {
      _string.value = 1;
    } else {
      _string.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(TiedBundle old) {
    super.didUpdateWidget(old);
    if (widget.tied == old.tied) return;
    if (widget.tied) {
      _tie();
    } else if (reduceMotion(context)) {
      _string.value = 0;
    } else {
      _string.reverse();
    }
  }

  @override
  void dispose() {
    _string.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedBuilder(
      animation: _string,
      builder: (context, _) => CustomPaint(
        size: Size(widget.width, TiedBundle.heightFor(widget.width)),
        painter: _BundlePainter(_string.value),
      ),
    ),
  );
}

class _BundlePainter extends CustomPainter {
  const _BundlePainter(this.tie);

  /// 0 is open, 1 is tied.
  final double tie;

  static const _cover = AppTheme.rani;
  static const _coverFoot = Color(0xFFA9254A);
  static const _string = AppTheme.cream;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / TiedBundle._w);
    final pen = ToyPen(canvas);
    // Untied, the papers lie a little apart.
    final apart = (1 - tie) * 4;
    pen
      ..rect(4, 92, 124, 16, _coverFoot, 7)
      ..rect(4, 89, 124, 15, _cover, 7)
      ..rect(10, 74 - apart, 112, 15, AppTheme.cream, 4)
      ..rect(13, 61 - apart * 2, 107, 14, AppTheme.creamShade, 4)
      ..rect(9, 47 - apart * 3, 113, 15, AppTheme.cream, 4)
      ..line(
        'M20 ${82 - apart}h92M22 ${55 - apart * 3}h88',
        AppTheme.creamShade,
        2.4,
      );
    final top = 31 - apart * 4;
    pen
      ..rect(4, top + 3, 124, 16, _coverFoot, 7)
      ..rect(4, top, 124, 16, _cover, 7);

    // The string comes up at both sides of the middle.
    final up = Curves.easeInOut.transform((tie / .55).clamp(0.0, 1.0));
    if (up > 0) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTWH(0, 108 - 84 * up, TiedBundle._w, 84 * up + 4));
      pen.line('M54 30V106', _string, 5);
      canvas.restore();
    }
    // Then the bow.
    final bow = Curves.easeOutBack.transform(((tie - .55) / .45).clamp(0, 1));
    if (bow > 0) {
      canvas
        ..save()
        ..translate(54, 30)
        ..scale(bow);
      pen
        ..line('M0 0C-6-22-34-28-34-14S-14 2 0 0', _string, 5)
        ..line('M0 0C6-22 34-28 34-14S14 2 0 0', _string, 5)
        ..line('M0 0C-6 8-16 12-20 20M0 0C5 9 12 11 15 20', _string, 4.4)
        ..dot(0, 0, 5.4, _string);
      canvas.restore();
      // The slip hangs from the string.
      canvas
        ..save()
        ..translate(70, 44)
        ..rotate(.14 * bow)
        ..scale(math.min(1, bow));
      pen
        ..line('M-14-12L6 2', _string, 2.6)
        ..rect(0, 0, 46, 32, const Color(0xFFFFFFFF), 5)
        ..dot(7, 7, 2.6, AppTheme.creamShade)
        ..line('M15 11h22M9 20h28', AppTheme.sky, 3.2);
      canvas.restore();
    } else if (tie == 0) {
      pen.line(
        'M12 110C30 100 40 112 58 107S92 100 118 109',
        AppTheme.creamShade,
        4.4,
      );
    }
  }

  @override
  bool shouldRepaint(_BundlePainter old) => old.tie != tie;
}

/// The page of a notebook with a list on it: a red line down the side, a line for
/// each thing.
class ListPaper extends StatelessWidget {
  const ListPaper({super.key, this.width = 96, this.lines = 5});

  final double width;
  final int lines;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(width, width * 128 / 100),
      painter: _PaperPainter(lines),
    ),
  );
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.lines);

  final int lines;

  static const _paints = [
    AppTheme.leaf,
    AppTheme.rani,
    AppTheme.sky,
    AppTheme.marigoldDeep,
    AppTheme.violetColor,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final pen = ToyPen(canvas)
      ..rect(3, 4, 97, 124, AppTheme.creamShade, 7)
      ..rect(0, 0, 97, 124, AppTheme.cream, 7)
      ..line('M24 8V118', AppTheme.rani.withValues(alpha: .55), 1.8);
    for (var i = 0; i < 6; i++) {
      final y = 20.0 + i * 18;
      pen.line('M6 ${y + 7}H91', AppTheme.creamShade, 1.4);
      if (i >= lines) continue;
      pen
        ..rect(9, y - 6, 9, 9, _paints[i % _paints.length], 2.6)
        ..line(
          'M31 ${y}h${(18 + (i * 13) % 21).toDouble()}',
          AppTheme.toyInk,
          4.2,
        )
        ..line('M75 ${y}h11', AppTheme.peacockLit, 4.2);
    }
  }

  @override
  bool shouldRepaint(_PaperPainter old) => old.lines != lines;
}
