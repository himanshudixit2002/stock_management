import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../widgets/brand/toy_elephant.dart';

/// What Nova is doing, shown on her face.
enum NovaMood {
  /// Waiting. She blinks now and then.
  idle,

  /// Ear out and rings around her, growing with [NovaOrb.soundLevel].
  listening,

  /// Looking up, trunk swaying, while she reads the stock or asks the model.
  thinking,

  /// Trunk up and moving with the words.
  speaking,

  /// Trunk up, eyes smiling, after something worked.
  happy,

  /// Something failed: ear down, on red.
  oops,
}

/// Nova's face: the elephant of the logo, close up, on a round peacock tile.
///
/// She was a glowing purple ball, like every other assistant. An elephant is
/// who the shop already knows from the app's icon, and it never forgets.
///
/// Works from an 18dp badge up to the 160dp voice screen. She blinks only where
/// she is the subject ([showAura]); beside a text she keeps still, so that a
/// page with her on it costs no battery.
class NovaOrb extends StatefulWidget {
  const NovaOrb({
    super.key,
    this.size = 48,
    this.mood = NovaMood.idle,
    this.soundLevel = 0,
    this.mouth,
    this.showAura = true,
  });

  final double size;
  final NovaMood mood;

  /// Normalized mic amplitude in `[0, 1]` used in [NovaMood.listening].
  final double soundLevel;

  /// How loud her own voice is right now, 0 to 1, in [NovaMood.speaking]. Her
  /// trunk moves with it. Where that is not known it sways by itself.
  final double? mouth;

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
        !reduce &&
        (widget.mood != NovaMood.idle ||
            (widget.showAura && widget.size >= 38));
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
    final reduce = reduceMotion(context);
    final ground = switch (widget.mood) {
      NovaMood.happy => AppTheme.leaf,
      NovaMood.oops => const Color(0xFFA32C47),
      _ => AppTheme.peacock,
    };

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          // The mic's level arrives in jumps, so it is evened out.
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: ground),
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 260),
            builder: (context, ground, _) => TweenAnimationBuilder<double>(
              tween: Tween(
                end: reduce
                    ? 0.0
                    : (widget.mouth ?? widget.soundLevel).clamp(0.0, 1.0),
              ),
              // A mouth is quicker than the level of a mic.
              duration: reduce
                  ? Duration.zero
                  : Duration(milliseconds: widget.mouth == null ? 110 : 70),
              builder: (context, sound, _) => AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => CustomPaint(
                  painter: _NovaPainter(
                    phase: _controller.value,
                    mood: widget.mood,
                    sound: sound,
                    talks: widget.mouth != null,
                    ground: ground ?? AppTheme.peacock,
                    rings: widget.showAura,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NovaPainter extends CustomPainter {
  const _NovaPainter({
    required this.phase,
    required this.mood,
    required this.sound,
    required this.talks,
    required this.ground,
    required this.rings,
  });

  final double phase;
  final NovaMood mood;
  final double sound;

  /// [sound] is her own voice.
  final bool talks;
  final Color ground;
  final bool rings;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final angle = phase * 2 * math.pi;
    final radius = outer * (rings ? .76 : 1);

    if (rings && (mood == NovaMood.listening || mood == NovaMood.speaking)) {
      for (var i = 0; i < 2; i++) {
        final wave = (phase * 2 + i * .5) % 1.0;
        canvas.drawCircle(
          center,
          radius + (outer - radius) * wave * (.55 + sound * .45),
          Paint()..color = AppTheme.marigold.withValues(alpha: (1 - wave) * .5),
        );
      }
    }

    canvas
      ..save()
      ..clipPath(
        Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      )
      ..drawCircle(center, radius, Paint()..color = ground)
      // The part of the logo to look at: head, ear and trunk.
      ..translate(center.dx, center.dy)
      ..scale(radius / 156)
      ..translate(-322, -268);

    final sway = math.sin(angle * 2);
    paintElephantBody(
      canvas,
      wheels: false,
      smile: mood == NovaMood.happy,
      trunk: switch (mood) {
        NovaMood.happy => 1,
        NovaMood.speaking when talks => .22 + .72 * sound,
        NovaMood.speaking => .5 + .4 * math.sin(angle * 6).abs(),
        NovaMood.thinking => .28 + .22 * sway,
        NovaMood.listening => .15 + sound * .3,
        _ => 0,
      },
      ear: switch (mood) {
        NovaMood.listening => .3 + sound * .25,
        NovaMood.oops => -.16,
        NovaMood.speaking when talks => .1 * sound,
        NovaMood.speaking => .06 * math.sin(angle * 6),
        _ => 0,
      },
      look: mood == NovaMood.thinking ? sway : 0,
      eye: switch (mood) {
        NovaMood.idle when phase > .88 && phase < .93 => .1,
        NovaMood.oops => .5,
        _ => 1,
      },
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_NovaPainter old) =>
      old.phase != phase ||
      old.mood != mood ||
      old.sound != sound ||
      old.talks != talks ||
      old.ground != ground ||
      old.rings != rings;
}
