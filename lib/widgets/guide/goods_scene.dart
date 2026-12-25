import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../brand/toy_pen.dart';
import '../brand/toy_tempo.dart';
import '../brand/toys.dart';
import '../chiku/chiku.dart';

/// Goods come in: the tempo brings boxes, Chiku carries them to the shelf, and
/// the number goes up by itself.
class GoodsScene extends StatefulWidget {
  const GoodsScene({
    super.key,
    required this.dress,
    required this.inStock,
    required this.onLine,
    required this.onEnd,
  });

  final Dress dress;

  /// "in stock", in the language he speaks.
  final String inStock;

  /// Which of the three sentences it is at.
  final ValueChanged<int> onLine;
  final VoidCallback onEnd;

  static const Size size = Size(320, 190);

  @override
  State<GoodsScene> createState() => _GoodsSceneState();
}

class _GoodsSceneState extends State<GoodsScene>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final _Play _play = _Play(widget.dress);
  Duration _last = Duration.zero;
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    if (reduceMotion(context)) {
      _play.last();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onLine(2);
        widget.onEnd();
      });
      return;
    }
    _ticker.start();
    unawaited(
      _play
          .run((line) {
            if (mounted) widget.onLine(line);
          })
          .then((_) {
            if (mounted) widget.onEnd();
          }),
    );
  }

  void _tick(Duration now) {
    final seconds = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (seconds > 0) _play.step(seconds);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: ColoredBox(
        color: AppTheme.peacock,
        child: AspectRatio(
          aspectRatio: GoodsScene.size.aspectRatio,
          child: RepaintBoundary(
            child: CustomPaint(painter: _Scene(_play, widget.inStock)),
          ),
        ),
      ),
    ),
  );
}

class _Play extends ChangeNotifier {
  _Play(Dress dress) {
    him.dress = dress;
  }

  static const floor = 160.0;

  final Chiku him = Chiku(
    at: const Offset(152, floor),
    size: .42,
    whims: false,
  );
  double van = -150, pop = 0, _t = 0;
  int boxes = 3, onShelf = 0, number = 28;
  bool carries = false;
  bool _gone = false;
  final List<(double, Completer<void>)> _waiting = [];

  Future<void> _after(double seconds) {
    final done = Completer<void>();
    _waiting.add((_t + seconds, done));
    return done.future;
  }

  void step(double seconds) {
    _t += seconds;
    pop = math.max(0, pop - seconds * 3);
    him.step(seconds);
    for (final wait in [..._waiting]) {
      if (_t < wait.$1) continue;
      _waiting.remove(wait);
      wait.$2.complete();
    }
    if (_t < 1.4) van = -150 + 154 * Curves.easeOutCubic.transform(_t / 1.4);
    notifyListeners();
  }

  Future<void> run(ValueChanged<int> line) async {
    await _after(1.3);
    him.play(Move.hop);
    await _after(.7);
    line(1);
    for (final now in const [35, 42, 48]) {
      await him.go(const [Leg(Offset(142, floor), Gait.run)], speed: 340);
      if (_gone) return;
      boxes--;
      carries = true;
      await him.go(const [Leg(Offset(206, floor), Gait.run)], speed: 260);
      if (_gone) return;
      carries = false;
      onShelf++;
      number = now;
      pop = 1;
    }
    line(2);
    await him.go(const [Leg(Offset(182, floor), Gait.hop, top: 16)]);
    if (_gone) return;
    him.play(Move.flip);
    await _after(1.9);
  }

  /// The last picture, for somebody who has turned movement off.
  void last() {
    van = 4;
    boxes = 0;
    onShelf = 3;
    number = 48;
    him.at = const Offset(182, floor);
    for (var i = 0; i < 30; i++) {
      him.step(.034);
    }
  }

  @override
  void dispose() {
    _gone = true;
    him
      ..halt()
      ..dispose();
    super.dispose();
  }
}

class _Scene extends CustomPainter {
  _Scene(this.play, this.inStock) : super(repaint: play);

  final _Play play;
  final String inStock;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / GoodsScene.size.width);
    const floor = _Play.floor;
    final pen = ToyPen(canvas)
      ..rect(0, floor, 320, 30, AppTheme.sceneFloor)
      // The shelf: two posts, two boards.
      ..rect(224, 62, 5, floor - 62, AppTheme.creamShade)
      ..rect(309, 62, 5, floor - 62, AppTheme.creamShade)
      ..rect(220, 100, 98, 6, AppTheme.cream)
      ..rect(220, floor, 98, 6, AppTheme.cream);
    const places = [
      (230.0, floor),
      (257.0, floor),
      (284.0, floor),
      (230.0, 100.0),
      (257.0, 100.0),
    ];
    for (final (x, y) in places.take(2 + play.onShelf)) {
      _chai(canvas, pen, x, y, .28);
    }
    _number(canvas);
    canvas
      ..save()
      ..translate(play.van, floor + 1 - toyTempo.height * .8)
      ..scale(.8);
    paintTempo(ToyPen(canvas), load: play.boxes);
    canvas.restore();
    play.him.paint(canvas);
    if (play.carries) {
      final him = play.him;
      final up = him.walking ? 34.0 : 66.0;
      _chai(canvas, pen, him.at.dx - 11 + him.flip * 13, him.at.dy - up, .26);
    }
  }

  static void _chai(Canvas canvas, ToyPen pen, double x, double y, double s) {
    final toy = toys['chai']!;
    canvas
      ..save()
      ..translate(x, y - toy.height * s)
      ..scale(s);
    toy.draw(pen);
    canvas.restore();
  }

  void _number(Canvas canvas) {
    canvas
      ..save()
      ..translate(268, 31)
      ..scale(1 + play.pop * .22);
    ToyPen(canvas).rect(-43, -23, 86, 46, Colors.white, 12);
    void words(String text, TextStyle style, double y) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      painter
        ..paint(canvas, Offset(-painter.width / 2, y))
        ..dispose();
    }

    words(
      '${play.number}',
      AppTheme.display(
        25,
        height: 1,
        color: play.number > 28 ? AppTheme.successColor : AppTheme.toyInk,
      ),
      -19,
    );
    words(
      inStock,
      const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 10,
        height: 1,
        color: AppTheme.textTertiary,
      ),
      8,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Scene old) => old.play != play || old.inStock != inStock;
}
