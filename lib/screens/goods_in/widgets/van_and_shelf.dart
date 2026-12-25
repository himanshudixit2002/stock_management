import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/brand/toy_pen.dart';
import '../../../widgets/brand/toys.dart';

/// Something that stands on the shelf: which line it is, and its toy.
typedef OnShelf = ({String id, String? toy, String letter, Color paint});

/// The tempo at the door, and the shelf that fills while somebody counts.
///
/// One toy for each thing on the list, the last one nearest to the tempo. It
/// drops there when it was counted, so a person whose eyes are on the cart hears
/// and sees that it is down. Nothing waits for it.
class VanAndShelf extends StatefulWidget {
  const VanAndShelf({
    super.key,
    required this.things,
    this.letter = '',
    this.load = 0,
    this.leaving = false,
    this.height = 112,
  });

  /// The last one first.
  final List<OnShelf> things;

  /// The first letter of who came. The tray is bare while nobody has said.
  final String letter;

  /// Boxes left on the tray, at most three.
  final int load;

  /// All of it is in, so the tempo drives off.
  final bool leaving;
  final double height;

  @override
  State<VanAndShelf> createState() => _VanAndShelfState();
}

class _VanAndShelfState extends State<VanAndShelf>
    with TickerProviderStateMixin {
  late final AnimationController _drop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  late final AnimationController _drive = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.leaving) _drive.value = 1;
  }

  @override
  void didUpdateWidget(VanAndShelf old) {
    super.didUpdateWidget(old);
    final quiet = reduceMotion(context);
    final first = widget.things.firstOrNull?.id;
    final isNew =
        first != null &&
        first != old.things.firstOrNull?.id &&
        !old.things.any((t) => t.id == first);
    if (isNew && !quiet) _drop.forward(from: 0);
    if (widget.leaving && !old.leaving) {
      quiet ? _drive.value = 1 : _drive.forward(from: 0);
    } else if (!widget.leaving && old.leaving) {
      _drive.value = 0;
    }
  }

  @override
  void dispose() {
    _drop.dispose();
    _drive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      child: ColoredBox(
        color: AppTheme.peacock,
        child: SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, box) => AnimatedBuilder(
              animation: Listenable.merge([_drop, _drive]),
              builder: (context, _) => _scene(box.maxWidth),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _scene(double width) {
    final height = widget.height;
    // Everything is drawn for a height of 112 and grows with it.
    final k = height / 112;
    const floor = 14.0;
    final vanWidth = 112 * k;
    final board = height - (floor + 10) * k;
    final away = Curves.easeInCubic.transform(_drive.value);
    // The shelf starts right behind the tempo, and is as wide as the wall when it
    // has gone.
    final from = lerpDouble(vanWidth + 22 * k, 12 * k, away)!;
    final place = 46 * k;
    final fits = math.max(1, (width - from - 12 * k) ~/ place);
    final things = widget.things;
    final more = things.length > fits ? things.length - (fits - 1) : 0;
    final shown = more > 0 ? fits - 1 : things.length;
    final t = _drop.value;

    final toys = <Widget>[];
    for (var i = shown - 1; i >= 0; i--) {
      final arriving = i == 0 && t < 1;
      // The others make room for it.
      final slot = arriving ? 0.0 : i - (t < 1 ? 1 - _ease(t) : 0.0);
      final toy = _Thing(things[i], height: 54 * k, width: place - 6 * k);
      final x = from + place * slot + 3 * k;
      if (!arriving) {
        toys.add(Positioned(left: x, bottom: height - board, child: toy));
        continue;
      }
      // Out of the tray in a bow, and a little squash when it lands.
      final fly = math.min(1.0, t / .8);
      final fall = Curves.easeInQuad.transform(fly);
      final land = t < .8 ? 0.0 : math.sin((t - .8) / .2 * math.pi);
      toys.add(
        Positioned(
          left: lerpDouble(vanWidth * .55, x, fly),
          bottom:
              lerpDouble(34 * k, height - board, fall)! +
              math.sin(fly * math.pi) * 34 * k,
          child: Transform.rotate(
            angle: math.sin(fly * math.pi) * .22,
            child: Transform.scale(
              scaleY: 1 - land * .14,
              scaleX: 1 + land * .08,
              alignment: Alignment.bottomCenter,
              child: toy,
            ),
          ),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: floor * k,
          child: const ColoredBox(color: AppTheme.sceneFloor),
        ),
        // The board, from wall to wall.
        Positioned(
          left: from - 8 * k,
          right: 0,
          top: board,
          height: 6 * k,
          child: const ColoredBox(color: AppTheme.peacockLit),
        ),
        Positioned(
          left: from - 8 * k,
          right: 0,
          top: board + 6 * k,
          height: 4 * k,
          child: const ColoredBox(color: AppTheme.peacockDeep),
        ),
        ...toys,
        if (more > 0)
          Positioned(
            left: from + place * (fits - 1) + 4 * k,
            bottom: height - board + 6 * k,
            child: Text(
              '+$more',
              textScaler: TextScaler.noScaling,
              style: AppTheme.display(20 * k, color: AppTheme.cream),
            ),
          ),
        Positioned(
          left: 10 * k - away * (vanWidth + 40 * k),
          bottom: 6 * k,
          child: _Tempo(
            letter: widget.letter,
            load: widget.leaving ? 0 : widget.load,
            height: 78 * k,
          ),
        ),
      ],
    );
  }

  static double _ease(double t) => Curves.easeOutCubic.transform(t);
}

class _Thing extends StatelessWidget {
  const _Thing(this.thing, {required this.height, required this.width});

  final OnShelf thing;
  final double height;
  final double width;

  @override
  Widget build(BuildContext context) {
    final toy = toys[thing.toy];
    if (toy == null) {
      return SizedBox(
        width: width,
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: LetterBlock(
            thing.letter,
            size: math.min(width, height) * .8,
            paint: thing.paint,
          ),
        ),
      );
    }
    // The size all toys share, as long as it fits its place.
    final scale = math.min(height / 138, width / toy.width);
    return SizedBox(
      width: width,
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: ToyView(thing.toy!, height: toy.height * scale),
      ),
    );
  }
}

/// The little three-wheeled carrier that brings the goods to every shop. It
/// stands with its tray to the shelf.
class _Tempo extends StatelessWidget {
  const _Tempo({
    required this.letter,
    required this.load,
    required this.height,
  });

  final String letter;
  final int load;
  final double height;

  static const double _w = 150;
  static const double _h = 104;

  @override
  Widget build(BuildContext context) {
    final k = height / _h;
    final name = letter.trim();
    return SizedBox(
      width: _w * k,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          CustomPaint(
            size: Size(_w * k, height),
            painter: _TempoPainter(load.clamp(0, 3)),
          ),
          if (name.isNotEmpty)
            Positioned(
              left: 88 * k,
              top: 50 * k,
              width: 30 * k,
              height: 30 * k,
              child: Center(
                child: Text(
                  name.characters.first.toUpperCase(),
                  textScaler: TextScaler.noScaling,
                  style: AppTheme.display(
                    20 * k,
                    color: AppTheme.toyInk,
                    height: 1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TempoPainter extends CustomPainter {
  const _TempoPainter(this.load);

  final int load;

  static const _body = AppTheme.rani;
  static const _shadow = Color(0xFFA9254A);
  static const _tray = AppTheme.sky;
  static const _rail = Color(0xFF4AA7C4);
  static const _tyre = Color(0xFF04222B);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / _Tempo._h);
    final p = ToyPen(canvas);
    // What is still on it, behind the side of the tray.
    const boxes = [(72.0, 30.0), (100.0, 26.0), (84.0, 8.0)];
    for (final (x, y) in boxes.take(load)) {
      p.rect(x, y, 26, 22, const Color(0xFFD9A15B), 2);
      p.rect(x + 10, y, 6, 22, const Color(0xFFC4833A));
    }
    // Chassis, then the tray with its rail.
    p.rect(20, 80, 124, 8, _tyre, 3);
    p.rect(62, 44, 84, 38, _tray, 5);
    p.rect(62, 44, 84, 8, _rail, 4);
    p.rect(62, 74, 84, 8, _rail, 4);
    p.dot(103, 65, 15, AppTheme.cream);
    // The cabin leans forward, with a big window.
    p.path('M4 82V56C4 34 16 20 36 20h18a8 8 0 0 1 8 8v54z', _body);
    p.path('M4 66h58v16H4z', _shadow);
    p.path('M14 52c2-14 10-22 22-22h6v22z', AppTheme.cream);
    p.rect(47, 30, 9, 22, AppTheme.cream, 2);
    p.rect(14, 14, 50, 8, _shadow, 4);
    p.dot(11, 73, 4.5, AppTheme.cream);
    // Three wheels; one of the two at the back is behind the other.
    p.dot(26, 91, 13, _tyre);
    p.dot(26, 91, 5, AppTheme.creamShade);
    p.dot(118, 91, 13, _tyre);
    p.dot(118, 91, 5, AppTheme.creamShade);
  }

  @override
  bool shouldRepaint(_TempoPainter old) => old.load != load;
}
