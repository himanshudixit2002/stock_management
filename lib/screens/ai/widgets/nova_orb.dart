import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';

/// Expressive state for the living [NovaOrb] companion.
enum NovaMood {
  /// Gentle breathing drift while waiting.
  idle,

  /// Expanding reactive halo rings responding to microphone [NovaOrb.soundLevel].
  listening,

  /// Orbiting plasma sweep while Nova reads live stock or calls the model.
  thinking,

  /// Lively harmonic wave pulses while Nova speaks back aloud.
  speaking,

  /// Playful bounce shimmer with smiling arcs after a win or confirmation.
  happy,

  /// Calm amber/coral alert state when a request or mic capture fails.
  oops,
}

/// Custom-painted living AI companion orb for Nova.
///
/// Scales cleanly from a 18dp status badge up to a 160dp voice-stage hero.
/// Above 38dp it renders two expressive blinking eyes that mirror [mood];
/// below that threshold it simplifies to a luminous core with orbiting shimmer
/// so it stays razor-sharp at small sizes.
class NovaOrb extends StatefulWidget {
  const NovaOrb({
    super.key,
    this.size = 48,
    this.mood = NovaMood.idle,
    this.soundLevel = 0,
    this.showAura = true,
  });

  final double size;
  final NovaMood mood;

  /// Normalized mic amplitude in `[0, 1]` used in [NovaMood.listening].
  final double soundLevel;

  final bool showAura;

  @override
  State<NovaOrb> createState() => _NovaOrbState();
}

class _NovaOrbState extends State<NovaOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );

  bool _tickerActive = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(NovaOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood) _syncTicker();
  }

  void _syncTicker() {
    final reduce = reduceMotion(context);
    final shouldAnimate =
        !reduce && (widget.size >= 38 || widget.mood != NovaMood.idle);
    if (!shouldAnimate) {
      if (_tickerActive) {
        _controller.stop();
        _tickerActive = false;
      }
      _controller.value = 0.25;
      return;
    }
    if (!_tickerActive) {
      _controller.repeat();
      _tickerActive = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.isDark(context);
    final reduce = reduceMotion(context);
    final palette = _OrbPalette.forMood(context, widget.mood, dark: dark);
    final effectiveSound = reduce ? 0.0 : widget.soundLevel.clamp(0.0, 1.0);

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          // Her colour follows her mood rather than snapping to it, and the
          // mic's level, which arrives in jumps, is evened out.
          child: TweenAnimationBuilder<_OrbPalette>(
            tween: _PaletteTween(end: palette),
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 260),
            builder: (context, palette, _) => TweenAnimationBuilder<double>(
              tween: Tween(end: effectiveSound),
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 110),
              builder: (context, effectiveSound, _) => AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = _controller.value;
                  final angle = t * 2 * math.pi;
                  final bob = widget.size >= 48 && !reduce
                      ? math.sin(angle * 2) *
                            (widget.mood == NovaMood.speaking ? 2.4 : 1.4)
                      : 0.0;

                  return Transform.translate(
                    offset: Offset(0, bob),
                    child: CustomPaint(
                      painter: _NovaOrbPainter(
                        phase: t,
                        mood: widget.mood,
                        soundLevel: effectiveSound,
                        palette: palette,
                        showAura: widget.showAura,
                        dark: dark,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PaletteTween extends Tween<_OrbPalette> {
  _PaletteTween({super.end});

  @override
  _OrbPalette lerp(double t) => _OrbPalette.lerp(begin!, end!, t);
}

class _OrbPalette {
  const _OrbPalette({
    required this.coreA,
    required this.coreB,
    required this.coreC,
    required this.glow,
    required this.rim,
  });

  final Color coreA;
  final Color coreB;
  final Color coreC;
  final Color glow;
  final Color rim;

  static _OrbPalette lerp(_OrbPalette a, _OrbPalette b, double t) =>
      _OrbPalette(
        coreA: Color.lerp(a.coreA, b.coreA, t)!,
        coreB: Color.lerp(a.coreB, b.coreB, t)!,
        coreC: Color.lerp(a.coreC, b.coreC, t)!,
        glow: Color.lerp(a.glow, b.glow, t)!,
        rim: Color.lerp(a.rim, b.rim, t)!,
      );

  @override
  bool operator ==(Object other) =>
      other is _OrbPalette &&
      other.coreA == coreA &&
      other.coreB == coreB &&
      other.coreC == coreC &&
      other.glow == glow &&
      other.rim == rim;

  @override
  int get hashCode => Object.hash(coreA, coreB, coreC, glow, rim);

  static _OrbPalette forMood(
    BuildContext context,
    NovaMood mood, {
    required bool dark,
  }) {
    final primary = AppTheme.primary(context);
    final accent = AppTheme.accent(context);
    final violet = AppTheme.violet(context);
    final success = AppTheme.success(context);
    final danger = AppTheme.danger(context);

    return switch (mood) {
      NovaMood.listening => _OrbPalette(
        coreA: const Color(0xFF06B6D4),
        coreB: violet,
        coreC: const Color(0xFF38BDF8),
        glow: const Color(0xFF22D3EE),
        rim: Colors.white.withValues(alpha: dark ? 0.65 : 0.85),
      ),
      NovaMood.thinking => _OrbPalette(
        coreA: violet,
        coreB: accent,
        coreC: primary,
        glow: violet,
        rim: Colors.white.withValues(alpha: dark ? 0.55 : 0.80),
      ),
      NovaMood.speaking => _OrbPalette(
        coreA: const Color(0xFF22D3EE),
        coreB: success,
        coreC: accent,
        glow: const Color(0xFF22D3EE),
        rim: Colors.white.withValues(alpha: dark ? 0.72 : 0.90),
      ),
      NovaMood.happy => _OrbPalette(
        coreA: success,
        coreB: const Color(0xFF22D3EE),
        coreC: accent,
        glow: success,
        rim: Colors.white.withValues(alpha: 0.85),
      ),
      NovaMood.oops => _OrbPalette(
        coreA: AppTheme.warning(context),
        coreB: danger,
        coreC: violet,
        glow: danger,
        rim: Colors.white.withValues(alpha: 0.65),
      ),
      NovaMood.idle => _OrbPalette(
        coreA: const Color(0xFF0E7490),
        coreB: const Color(0xFF0284C7),
        coreC: dark ? const Color(0xFF8B5CF6) : const Color(0xFF6D28D9),
        glow: primary,
        rim: Colors.white.withValues(alpha: dark ? 0.48 : 0.72),
      ),
    };
  }
}

class _NovaOrbPainter extends CustomPainter {
  _NovaOrbPainter({
    required this.phase,
    required this.mood,
    required this.soundLevel,
    required this.palette,
    required this.showAura,
    required this.dark,
  });

  final double phase;
  final NovaMood mood;
  final double soundLevel;
  final _OrbPalette palette;
  final bool showAura;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final shortest = size.shortestSide;
    final angle = phase * 2 * math.pi;
    final breathe = 0.5 + 0.5 * math.sin(angle);
    final sphereScale = switch (mood) {
      NovaMood.listening => 0.64 + soundLevel * 0.08 + breathe * 0.02,
      NovaMood.speaking => 0.66 + math.sin(angle * 4).abs() * 0.045,
      NovaMood.happy => 0.68 + math.sin(angle * 2).abs() * 0.03,
      _ => showAura ? 0.68 + breathe * 0.02 : 0.88,
    };
    final radius = shortest * 0.5 * sphereScale;

    if (showAura) {
      _paintAura(canvas, center, shortest * 0.5, radius, angle, breathe);
    }

    _paintSphere(canvas, center, radius, angle);

    if (mood == NovaMood.thinking ||
        (mood == NovaMood.listening && shortest >= 36)) {
      _paintOrbitRing(canvas, center, radius, angle);
    }

    if (shortest >= 38) {
      _paintFace(canvas, center, radius, phase, angle);
    } else {
      _paintMiniSpark(canvas, center, radius, angle);
    }
  }

  void _paintAura(
    Canvas canvas,
    Offset center,
    double outer,
    double radius,
    double angle,
    double breathe,
  ) {
    final auraAlpha = switch (mood) {
      NovaMood.listening => 0.28 + soundLevel * 0.22,
      NovaMood.speaking => 0.26 + 0.14 * math.sin(angle * 4).abs(),
      NovaMood.thinking => 0.24 + 0.10 * breathe,
      _ => dark ? 0.24 + 0.08 * breathe : 0.18 + 0.06 * breathe,
    };

    final auraPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          palette.glow.withValues(alpha: auraAlpha),
          palette.coreB.withValues(alpha: auraAlpha * 0.35),
          palette.glow.withValues(alpha: 0),
        ],
        stops: const [0.32, 0.72, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: outer));
    canvas.drawCircle(center, outer, auraPaint);

    if (mood == NovaMood.listening || mood == NovaMood.speaking) {
      final pulseCount = mood == NovaMood.listening ? 2 : 1;
      for (var i = 0; i < pulseCount; i++) {
        final wave = (phase * 2 + i * 0.5) % 1.0;
        final ringRadius =
            radius + (outer - radius) * wave * (0.65 + soundLevel * 0.35);
        final ringPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.6 - wave * 0.9).clamp(0.6, 2.0)
          ..color = palette.glow.withValues(alpha: (1 - wave) * 0.55);
        canvas.drawCircle(center, ringRadius, ringPaint);
      }
    }
  }

  void _paintSphere(Canvas canvas, Offset center, double radius, double angle) {
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Rich rotating fluid gradient core.
    final corePaint = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: [palette.coreA, palette.coreB, palette.coreC, palette.coreA],
        transform: GradientRotation(
          angle * (mood == NovaMood.thinking ? 2 : 1),
        ),
      ).createShader(rect);
    canvas.drawCircle(center, radius, corePaint);

    // Inner depth veil so the face sits over a velvety luminous orb.
    final depthPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.32, -0.36),
        radius: 1.05,
        colors: [
          Colors.white.withValues(alpha: 0.38),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.24),
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(rect);
    canvas.drawCircle(center, radius, depthPaint);

    // Specular rim stroke.
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (radius * 0.06).clamp(0.9, 2.2)
      ..color = palette.rim.withValues(alpha: 0.52);
    canvas.drawCircle(center, radius - rimPaint.strokeWidth * 0.5, rimPaint);
  }

  void _paintOrbitRing(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
  ) {
    final ringRect = Rect.fromCircle(center: center, radius: radius * 1.18);
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (radius * 0.075).clamp(1.4, 3.4)
      ..color = Colors.white.withValues(
        alpha: mood == NovaMood.thinking ? 0.78 : 0.45,
      );
    canvas.drawArc(ringRect, angle * 2.2, math.pi * 0.72, false, arcPaint);

    // Orbiting bright spark dot.
    final dotAngle = angle * 2.2 + math.pi * 0.72;
    final dotPos = Offset(
      center.dx + math.cos(dotAngle) * radius * 1.18,
      center.dy + math.sin(dotAngle) * radius * 1.18,
    );
    canvas.drawCircle(
      dotPos,
      (radius * 0.07).clamp(1.6, 4.0),
      Paint()..color = Colors.white,
    );
  }

  void _paintFace(
    Canvas canvas,
    Offset center,
    double radius,
    double phase,
    double angle,
  ) {
    final eyeSpacing = radius * 0.34;
    final eyeOffsetY = mood == NovaMood.thinking
        ? -radius * 0.08
        : mood == NovaMood.listening
        ? -radius * 0.05
        : -radius * 0.02;
    final lookX = mood == NovaMood.thinking
        ? math.sin(angle * 2) * radius * 0.09
        : 0.0;
    final eyeY = center.dy + eyeOffsetY;

    // Gentle blink once per cycle (~8% of the loop).
    final isBlinking = mood == NovaMood.idle && (phase > 0.88 && phase < 0.94);

    final eyePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.96)
      ..style = PaintingStyle.fill
      ..strokeCap = StrokeCap.round;

    final leftCenter = Offset(center.dx - eyeSpacing + lookX, eyeY);
    final rightCenter = Offset(center.dx + eyeSpacing + lookX, eyeY);

    if (mood == NovaMood.happy) {
      final stroke = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (radius * 0.11).clamp(1.8, 5.2);
      for (final c in [leftCenter, rightCenter]) {
        canvas.drawArc(
          Rect.fromCenter(
            center: c,
            width: radius * 0.28,
            height: radius * 0.22,
          ),
          math.pi,
          math.pi,
          false,
          stroke,
        );
      }
      return;
    }

    if (mood == NovaMood.speaking) {
      // Three playful voice-bar glyphs inside the orb when speaking.
      final barW = (radius * 0.12).clamp(2.2, 6.2);
      for (var i = -1; i <= 1; i++) {
        final wave = 0.45 + 0.55 * math.sin(angle * 6 + i * 1.1).abs();
        final barH = radius * (i == 0 ? 0.48 : 0.34) * wave;
        final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(center.dx + i * radius * 0.24, center.dy),
            width: barW,
            height: barH.clamp(barW, radius * 0.56),
          ),
          Radius.circular(barW),
        );
        canvas.drawRRect(rect, eyePaint);
      }
      return;
    }

    final eyeW = (radius * (mood == NovaMood.oops ? 0.18 : 0.15)).clamp(
      2.0,
      9.0,
    );
    final baseH = switch (mood) {
      NovaMood.listening => radius * (0.28 + soundLevel * 0.16),
      NovaMood.oops => radius * 0.22,
      _ => radius * 0.27,
    };
    final eyeH = isBlinking ? eyeW * 0.45 : baseH;

    for (final c in [leftCenter, rightCenter]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: eyeW, height: eyeH),
          Radius.circular(eyeW),
        ),
        eyePaint,
      );
    }
  }

  void _paintMiniSpark(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
  ) {
    final s = radius * 0.44;
    final rot = mood == NovaMood.thinking ? angle * 2 : 0.0;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rot);
    final path = Path()
      ..moveTo(0, -s)
      ..quadraticBezierTo(s * 0.18, -s * 0.18, s, 0)
      ..quadraticBezierTo(s * 0.18, s * 0.18, 0, s)
      ..quadraticBezierTo(-s * 0.18, s * 0.18, -s, 0)
      ..quadraticBezierTo(-s * 0.18, -s * 0.18, 0, -s)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = Colors.white.withValues(alpha: 0.96),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_NovaOrbPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.mood != mood ||
      oldDelegate.soundLevel != soundLevel ||
      oldDelegate.dark != dark ||
      oldDelegate.showAura != showAura ||
      oldDelegate.palette.coreA != palette.coreA ||
      oldDelegate.palette.coreB != palette.coreB ||
      oldDelegate.palette.glow != palette.glow;
}
