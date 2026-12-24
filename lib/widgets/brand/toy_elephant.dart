import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import 'toy_pen.dart';
import 'toys.dart';

/// What the elephant carries.
enum ElephantLoad {
  /// The closed box of the logo.
  box,

  /// An open crate, with [ToyElephant.goods] standing in it.
  crate,
}

/// The wooden elephant of the logo, the same one everywhere in the app.
///
/// Give it a new [rolled] and its wheels turn that far as it moves; give it
/// more [goods] and they drop into its crate, with a small nod. It does not
/// fidget: it moves when something happened.
class ToyElephant extends StatefulWidget {
  const ToyElephant({
    super.key,
    this.width = 200,
    this.load = ElephantLoad.box,
    this.goods = const [],
    this.rolled = 0,
    this.happy = false,
    this.eyesShut = false,
  });

  final double width;
  final ElephantLoad load;

  /// Ids from [toys]. The crate is small: the last six are drawn.
  final List<String> goods;

  /// How far it has come, in its own widths.
  final double rolled;

  /// Trunk up.
  final bool happy;

  /// It looks away while a password is typed.
  final bool eyesShut;

  /// Height for a given [width].
  static double heightFor(double width) => width * _view.height / _view.width;

  static const Rect _view = Rect.fromLTRB(46, 40, 474, 424);

  @override
  State<ToyElephant> createState() => _ToyElephantState();
}

class _ToyElephantState extends State<ToyElephant>
    with SingleTickerProviderStateMixin {
  late final AnimationController _nod = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );

  @override
  void didUpdateWidget(ToyElephant old) {
    super.didUpdateWidget(old);
    if (widget.goods.length > old.goods.length && !reduceMotion(context)) {
      _nod.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _nod.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: widget.happy ? 1 : 0),
      duration: reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (context, trunk, _) => AnimatedBuilder(
        animation: _nod,
        builder: (context, _) => CustomPaint(
          size: Size(widget.width, ToyElephant.heightFor(widget.width)),
          painter: _ElephantPainter(
            load: widget.load,
            goods: widget.goods,
            turn: widget.rolled * ToyElephant._view.width / _wheelRadius,
            trunk: trunk,
            nod: _nod.value,
            eyesShut: widget.eyesShut,
          ),
        ),
      ),
    ),
  );
}

/// Something is loading: the elephant is on its way, wheels turning, the road
/// passing under it. With reduced motion it stands.
class RollingElephant extends StatefulWidget {
  const RollingElephant({super.key, this.width = 140, this.onScene = true});

  final double width;

  /// It stands on teal and not on a page.
  final bool onScene;

  @override
  State<RollingElephant> createState() => _RollingElephantState();
}

class _RollingElephantState extends State<RollingElephant>
    with SingleTickerProviderStateMixin {
  late final AnimationController _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _run.stop();
    } else if (!_run.isAnimating) {
      _run.repeat();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // One turn of a wheel, in widths of the elephant.
    final turn = 2 * math.pi * _wheelRadius / ToyElephant._view.width;
    final road = widget.onScene
        ? AppTheme.peacockLit
        : AppTheme.dividerStrongC(context);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _run,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ToyElephant(width: widget.width, rolled: _run.value * turn),
            CustomPaint(
              size: Size(widget.width * 1.35, 5),
              painter: _RoadPainter(_run.value, road),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dashes going by, fading out at both ends.
class _RoadPainter extends CustomPainter {
  const _RoadPainter(this.at, this.color);

  final double at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / 5;
    for (var i = -1; i < 6; i++) {
      final x = (i + 1 - at) * step;
      final fade = 1 - ((x + step * .3) / size.width * 2 - 1).abs();
      if (fade <= 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, step * .6, size.height),
          const Radius.circular(3),
        ),
        Paint()..color = color.withValues(alpha: fade.clamp(0, 1)),
      );
    }
  }

  @override
  bool shouldRepaint(_RoadPainter old) => old.at != at || old.color != color;
}

const double _wheelRadius = 44;

class _ElephantPainter extends CustomPainter {
  const _ElephantPainter({
    required this.load,
    required this.goods,
    required this.turn,
    required this.trunk,
    required this.nod,
    required this.eyesShut,
  });

  final ElephantLoad load;
  final List<String> goods;
  final double turn;
  final double trunk;
  final double nod;
  final bool eyesShut;

  @override
  void paint(Canvas canvas, Size size) {
    const view = ToyElephant._view;
    canvas
      ..scale(size.width / view.width)
      ..translate(-view.left, -view.top);

    // A nod: pressed down by the weight, then up again. The wheels stay put.
    final press = math.sin(nod * math.pi * 2) * (1 - nod);
    canvas
      ..save()
      ..translate(170, 422)
      ..scale(1 + press * .05, 1 - press * .08)
      ..translate(-170, -422);
    if (load == ElephantLoad.box) {
      _paintBox(ToyPen(canvas));
    } else {
      _paintCrate(canvas);
    }
    paintElephantBody(canvas, trunk: trunk, eye: eyesShut ? 0 : 1);
    canvas.restore();

    for (final x in const [132.0, 291.0]) {
      canvas
        ..save()
        ..translate(x, 378)
        ..rotate(turn);
      ToyPen(canvas)
        ..dot(0, 0, _wheelRadius, AppTheme.cream)
        ..dot(0, 0, 14, AppTheme.peacock)
        ..dot(0, -28, 6, AppTheme.marigoldDeep)
        ..dot(0, 28, 6, AppTheme.marigoldDeep);
      canvas.restore();
    }
  }

  void _paintBox(ToyPen pen) => pen
    ..path(
      'M120 92h108a14 14 0 0 1 14 14v84H106v-84a14 14 0 0 1 14-14z',
      AppTheme.cream,
    )
    ..path('M162 92h24v40l-12-9-12 9z', AppTheme.marigoldDeep);

  void _paintCrate(Canvas canvas) {
    final pen = ToyPen(canvas)..rect(84, 118, 172, 64, AppTheme.creamShade);
    final shown = goods.length > 6 ? goods.sublist(goods.length - 6) : goods;
    for (final (i, id) in shown.indexed) {
      final toy = toys[id];
      if (toy == null) continue;
      final front = i > 2;
      // The newest one falls the last bit of the way.
      final fall = i == shown.length - 1
          ? (1 - Curves.easeOutCubic.transform(nod)) * 46
          : 0.0;
      final k = math.min(.62, 74 / toy.height);
      canvas
        ..save()
        ..translate(
          92 + (i % 3) * 50 + (front ? 18 : 0),
          (front ? 166 : 150) - toy.height * k - fall,
        )
        ..scale(k);
      toy.draw(ToyPen(canvas));
      canvas.restore();
    }
    pen
      ..path(
        'M78 140h184v40a10 10 0 0 1-10 10H88a10 10 0 0 1-10-10z',
        AppTheme.cream,
      )
      ..line('M80 162h180', AppTheme.creamShade, 5);
  }

  @override
  bool shouldRepaint(_ElephantPainter old) =>
      old.turn != turn ||
      old.trunk != trunk ||
      old.nod != nod ||
      old.eyesShut != eyesShut ||
      old.load != load ||
      old.goods.length != goods.length;
}

/// The body without wheels, in the logo's own 512 grid.
///
/// [trunk] lifts the trunk (0 hangs, 1 is up), [ear] swings the ear in radians,
/// [eye] opens the eye (0 shut), and [smile] turns it into an arc.
void paintElephantBody(
  Canvas canvas, {
  double trunk = 0,
  double ear = 0,
  double eye = 1,
  double look = 0,
  bool smile = false,
  bool wheels = true,
}) {
  final pen = ToyPen(canvas);
  final lift = trunk.clamp(0.0, 1.3);
  final up = 22 + 74 * lift;
  pen.line(
    'M359 266v76a39 39 0 0 0 78 0v${(-up).toStringAsFixed(1)}',
    AppTheme.marigold,
    46,
  );

  // In a portrait there are no wheels, and the body goes on below the frame.
  canvas.drawPath(
    wheels
        ? _bodyWithHoles ??= _cutHoles(toyPath(_body))
        : toyPath('M58 520V268a94 94 0 0 1 94-94h134a96 96 0 0 1 96 96v250z'),
    Paint()..color = AppTheme.marigold,
  );

  // The ear hangs from the top of the head.
  canvas
    ..save()
    ..translate(243, 174)
    ..rotate(ear)
    ..translate(-243, -174);
  pen.path(
    'M200 174h86v62a70 70 0 0 1-70 70 16 16 0 0 1-16-16z',
    AppTheme.marigoldDeep,
  );
  canvas.restore();

  if (smile) {
    pen.line('M314 252a15 15 0 0 1 28 0', AppTheme.toyInk, 9);
  } else {
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(328 + look * 7, 248),
        width: 28,
        height: math.max(6, 28 * eye),
      ),
      Paint()..color = AppTheme.toyInk,
    );
  }
}

const _body =
    'M58 364V268a94 94 0 0 1 94-94h134a96 96 0 0 1 96 96v108H72a14 14 0 0 1-14-14z';

Path? _bodyWithHoles;

Path _cutHoles(Path body) {
  final holes = Path()
    ..addOval(Rect.fromCircle(center: const Offset(132, 378), radius: 56))
    ..addOval(Rect.fromCircle(center: const Offset(291, 378), radius: 56));
  return Path.combine(PathOperation.difference, body, holes);
}
