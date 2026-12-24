import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/motion.dart';
import '../config/theme.dart';

/// A short shower of paper over the whole screen, for a small win.
///
/// It never blocks a tap and is gone in a second. With reduced motion there is
/// only the tick in the hand.
void showBurst(BuildContext context) {
  HapticFeedback.mediumImpact();
  if (reduceMotion(context)) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final colors = AppTheme.chartRamp(context);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Burst(
      colors: colors,
      onDone: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _Burst extends StatefulWidget {
  const _Burst({required this.colors, required this.onDone});

  final List<Color> colors;
  final VoidCallback onDone;

  @override
  State<_Burst> createState() => _BurstState();
}

class _BurstState extends State<_Burst> with SingleTickerProviderStateMixin {
  late final AnimationController _run =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 1100),
        )
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone();
        })
        ..forward();

  late final List<_Paper> _papers = () {
    final random = math.Random();
    return List.generate(46, (i) {
      final angle = -math.pi / 2 + (random.nextDouble() - 0.5) * 2.4;
      return _Paper(
        color: widget.colors[i % widget.colors.length],
        speed:
            Offset(math.cos(angle), math.sin(angle)) *
            (0.55 + random.nextDouble() * 0.75),
        spin: (random.nextDouble() - 0.5) * 14,
        size: 6 + random.nextDouble() * 6,
      );
    });
  }();

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _BurstPainter(_papers, _run),
        ),
      ),
    ),
  );
}

class _Paper {
  const _Paper({
    required this.color,
    required this.speed,
    required this.spin,
    required this.size,
  });

  final Color color;
  final Offset speed;
  final double spin;
  final double size;
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.papers, this.run) : super(repaint: run);

  final List<_Paper> papers;
  final Animation<double> run;

  @override
  void paint(Canvas canvas, Size size) {
    final t = run.value;
    final from = Offset(size.width / 2, size.height * 0.55);
    final reach = math.min(size.width, size.height) * 0.75;
    final fade = t < 0.65 ? 1.0 : 1 - (t - 0.65) / 0.35;
    for (final p in papers) {
      final slow = 1 - math.pow(1 - t, 2.2).toDouble();
      final at =
          from + p.speed * reach * slow + Offset(0, size.height * 0.45 * t * t);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(p.spin * t)
        ..drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: p.size,
            height: p.size * 0.6,
          ),
          Paint()..color = p.color.withValues(alpha: fade.clamp(0, 1)),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => false;
}
