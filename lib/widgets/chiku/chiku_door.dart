import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'chiku.dart';
import 'chiku_drawing.dart';

/// Chiku's round door. He looks out of it; when he is out, a peanut hangs there.
///
/// He looks where the finger goes down. Between two blinks nothing is drawn, and
/// when nobody has touched the screen for a while nothing moves at all, so a phone
/// lying on the counter spends nothing on him.
class ChikuDoor extends StatefulWidget {
  const ChikuDoor({
    super.key,
    this.size = 40,
    this.onTap,
    this.label = 'Show me how',
    this.chance,
  });

  /// There is one Chiku. While he is out on the page, no door shows him.
  static final ValueNotifier<bool> out = ValueNotifier(false);

  final double size;
  final VoidCallback? onTap;
  final String label;
  final double Function()? chance;

  @override
  State<ChikuDoor> createState() => ChikuDoorState();
}

@visibleForTesting
class ChikuDoorState extends State<ChikuDoor>
    with SingleTickerProviderStateMixin {
  late final Chiku chiku = Chiku(whims: false, chance: widget.chance)
    ..still = true
    ..onGround = false;
  late final Ticker _ticker = createTicker(_tick);
  Timer? _nap;
  Duration _last = Duration.zero;
  bool _moves = true;
  double _awakeFor = _awake, _lookFor = 0;

  static const _awake = 40.0;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moves = !MediaQuery.disableAnimationsOf(context);
    _moves ? _wake() : _rest();
  }

  void _touched(PointerEvent e) {
    if (e is! PointerDownEvent ||
        !_moves ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    chiku.look = box.globalToLocal(e.position);
    _lookFor = 1.2;
    _awakeFor = _awake;
    _wake();
  }

  void _wake() {
    if (!mounted || !_moves || _ticker.isActive) return;
    _nap?.cancel();
    _last = Duration.zero;
    _ticker.start();
  }

  void _rest() {
    _nap?.cancel();
    if (_ticker.isActive) _ticker.stop();
  }

  void _tick(Duration now) {
    final gone = now - _last;
    _last = now;
    // The first tick after a rest brings no time with it.
    if (gone == Duration.zero) return;
    final seconds = gone.inMicroseconds / 1e6;
    chiku.step(seconds);
    _pass(seconds);
    if (!chiku.resting) return;
    _rest();
    if (_awakeFor <= 0) return;
    final nap = math.min(
      chiku.restsFor,
      _lookFor > 0 ? _lookFor : double.infinity,
    );
    _nap = Timer(Duration(microseconds: (nap * 1e6).ceil()), () {
      chiku.slept(nap);
      _pass(nap);
      _wake();
    });
  }

  void _pass(double seconds) {
    _awakeFor -= seconds;
    if (_lookFor <= 0) return;
    _lookFor -= seconds;
    if (_lookFor <= 0) chiku.look = null;
  }

  /// A small greeting, only when the person does something.
  void greet(Move move) {
    chiku.play(move);
    _awakeFor = _awake;
    _wake();
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    _nap?.cancel();
    _ticker.dispose();
    chiku.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.size / 2;
    chiku
      ..size = (r - 2.5) / 61
      ..at = Offset(r, r + r * .22 + 112 * (r - 2.5) / 61);
    return Semantics(
      button: true,
      label: widget.label,
      child: InkResponse(
        onTap: widget.onTap,
        radius: r + 6,
        child: SizedBox.square(
          dimension: widget.size,
          child: RepaintBoundary(
            child: ValueListenableBuilder(
              valueListenable: ChikuDoor.out,
              builder: (context, out, _) =>
                  CustomPaint(painter: _DoorPainter(chiku, out: out)),
            ),
          ),
        ),
      ),
    );
  }
}

class _DoorPainter extends CustomPainter {
  _DoorPainter(this.chiku, {required this.out}) : super(repaint: chiku);

  final Chiku chiku;
  final bool out;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2, middle = Offset(r, r), pen = ChikuPen(canvas);
    pen
      ..oval(r, r + .6, r, r, const Color(0xFFB97B3D))
      ..oval(r, r, r - .6, r - .6, const Color(0xFFE3B878))
      ..oval(
        r,
        r,
        r - 2.8,
        r - 2.8,
        out ? const Color(0xFF5A3216) : const Color(0xFFF6E3C4),
      );
    if (out) {
      pen.peanut(r, r, -.3, r / 26);
      return;
    }
    canvas
      ..save()
      ..clipPath(
        Path()..addOval(Rect.fromCircle(center: middle, radius: r - 2.8)),
      );
    chiku.paint(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DoorPainter old) => old.out != out || old.chiku != chiku;
}
