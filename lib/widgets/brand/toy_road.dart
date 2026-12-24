import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import 'toy_elephant.dart';
import 'toy_pen.dart';

/// The elephant on its way to the shop: a progress bar one can love.
///
/// How far it has rolled is how far things have come, what is in its crate has
/// really been done, and the stall at the end has the owner's own name on it.
class ToyRoad extends StatelessWidget {
  const ToyRoad({
    super.key,
    required this.progress,
    required this.name,
    required this.height,
    this.stops = 3,
    this.goods = const [],
    this.arrived = false,
    this.maxWidth = 760,
  });

  /// 0 at the start of the road, 1 at the shop.
  final double progress;
  final String name;
  final double height;

  /// Marks along the road, the first and the last included.
  final int stops;

  /// Ids from `toys`, what has been loaded so far.
  final List<String> goods;
  final bool arrived;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: ColoredBox(
      color: AppTheme.peacock,
      child: LayoutBuilder(
        builder: (context, box) {
          // On a wide window the road is still one you can see along.
          final width = math.min(box.maxWidth, maxWidth);
          final side = (box.maxWidth - width) / 2;
          final floor = height * .18;
          final stall = height * .76;
          final elephant = height * .58;
          final way = math.max(0.0, width - stall - elephant - 34);
          return Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: floor,
                child: const ColoredBox(color: AppTheme.sceneFloor),
              ),
              for (var i = 0; i < stops; i++)
                Positioned(
                  left: side + 16 + elephant / 2 + way * i / (stops - 1) - 5,
                  bottom: floor / 2 - 5,
                  child: _Stop(passed: progress >= i / (stops - 1) - .001),
                ),
              Positioned(
                right: side + 12,
                bottom: floor * .5,
                width: stall,
                height: stall,
                child: _Stall(name: name, open: arrived),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: -.5, end: progress.clamp(0, 1)),
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 1000),
                curve: Curves.easeInOutCubic,
                builder: (context, at, _) => Positioned(
                  left: side + 16 + way * at,
                  bottom: floor * .62,
                  child: ToyElephant(
                    width: elephant,
                    load: ElephantLoad.crate,
                    goods: goods,
                    rolled: way * at / elephant,
                    happy: arrived,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _Stop extends StatelessWidget {
  const _Stop({required this.passed});

  final bool passed;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 500),
    width: 10,
    height: 10,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: passed ? AppTheme.marigold : AppTheme.peacockLit,
    ),
  );
}

/// The owner's stall. Its shutter is down until setup is done.
class _Stall extends StatelessWidget {
  const _Stall({required this.name, required this.open});

  final String name;
  final bool open;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: open ? 1 : 0),
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 700),
    curve: Curves.easeInOutCubic,
    builder: (context, up, child) =>
        CustomPaint(painter: _StallPainter(up), child: child),
    child: Align(
      alignment: const Alignment(0, -.94),
      child: FractionallySizedBox(
        widthFactor: .86,
        heightFactor: .2,
        child: FittedBox(
          child: Text(
            name.trim().isEmpty ? 'Your shop' : name.trim(),
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: AppTheme.display(20, color: AppTheme.toyInk),
          ),
        ),
      ),
    ),
  );
}

class _StallPainter extends CustomPainter {
  const _StallPainter(this.up);

  /// How far the shutter is up.
  final double up;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    final pen = ToyPen(canvas)
      // Posts, and the dark inside.
      ..rect(8, 44, 104, 76, AppTheme.peacockDeep)
      // Something to sell.
      ..rect(22, 74, 16, 24, AppTheme.rani, 3)
      ..rect(43, 80, 22, 18, AppTheme.cream, 3)
      ..rect(70, 70, 13, 28, AppTheme.leaf, 3)
      ..rect(88, 82, 14, 16, AppTheme.marigold, 3);
    if (up < 1) {
      final h = 54 * (1 - up);
      pen.rect(14, 44, 92, h, AppTheme.creamShade);
      for (var y = 50.0; y < 44 + h - 3; y += 9) {
        pen.rect(14, y, 92, 2, const Color(0xFFCFBB90));
      }
    }
    pen
      ..rect(4, 98, 112, 12, AppTheme.marigoldDeep, 3)
      ..rect(10, 108, 100, 12, const Color(0xFFB85F05))
      ..rect(0, 0, 120, 28, AppTheme.marigold, 6);
    // The awning, a stripe and a scallop at a time.
    for (var i = 0; i < 6; i++) {
      final color = i.isEven ? AppTheme.rani : AppTheme.cream;
      pen
        ..rect(i * 20, 28, 20, 14, color)
        ..path('M${i * 20} 42h20a10 9 0 0 1-20 0z', color);
    }
  }

  @override
  bool shouldRepaint(_StallPainter old) => old.up != up;
}
