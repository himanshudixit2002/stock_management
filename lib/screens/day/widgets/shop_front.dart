import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../../../widgets/brand/toy_house.dart';
import '../../../widgets/brand/toy_pen.dart';

/// The shop on its street, with its own name over it.
///
/// In the evening the shutter hangs half down and can be pulled with a finger, as
/// the real one. Pulled far enough it falls the rest of the way by itself. The
/// lamp goes out then, and the elephant shuts its eyes.
class ShopFront extends StatefulWidget {
  const ShopFront({
    super.key,
    required this.name,
    required this.isClosed,
    this.goods = const [],
    this.height = 190,
    this.onPulled,
    this.hangs = .62,
  });

  final String name;
  final bool isClosed;

  /// Toys in the elephant's crate, by the ids in `toys.dart`: what was sold.
  final List<String> goods;
  final double height;

  /// The shutter was pulled down. Null when it cannot be, now.
  final VoidCallback? onPulled;

  /// How far it is up while the shop is open: 1 is all the way.
  final double hangs;

  @override
  State<ShopFront> createState() => _ShopFrontState();
}

class _ShopFrontState extends State<ShopFront>
    with SingleTickerProviderStateMixin {
  late final AnimationController _up = AnimationController(
    vsync: this,
    value: widget.isClosed ? 0 : widget.hangs,
  );
  int _slat = 0;

  @override
  void didUpdateWidget(ShopFront old) {
    super.didUpdateWidget(old);
    if (widget.isClosed != old.isClosed) {
      widget.isClosed ? _fall() : _settle(widget.hangs);
    } else if (!widget.isClosed && widget.hangs != old.hangs) {
      _settle(widget.hangs);
    }
  }

  @override
  void dispose() {
    _up.dispose();
    super.dispose();
  }

  void _settle(double at) {
    if (reduceMotion(context)) {
      _up.value = at;
    } else {
      _up.animateTo(
        at,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _fall() {
    if (reduceMotion(context)) {
      _up.value = 0;
      return;
    }
    _up
        .animateTo(
          0,
          duration: Duration(milliseconds: 180 + (_up.value * 420).round()),
          curve: Curves.easeInCubic,
        )
        .whenComplete(HapticFeedback.heavyImpact);
  }

  /// [by] is a part of the whole height of the shutter.
  void _pull(double by) {
    _up.value = (_up.value - by).clamp(0.0, widget.hangs);
    // A slat rattles past.
    final slat = (_up.value * 6).floor();
    if (slat != _slat) HapticFeedback.selectionClick();
    _slat = slat;
  }

  void _letGo(double speed) {
    if (_up.value < widget.hangs * .5 || speed > 500) {
      widget.onPulled?.call();
      // Whether it closes is up to the page: it says so with isClosed.
      if (mounted && !widget.isClosed) _settle(widget.hangs);
    } else {
      _settle(widget.hangs);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const floor = 36.0;
      final height = widget.height;
      final stall = math.min(height - 26, box.maxWidth * .46);
      final elephant = math.min(box.maxWidth * .36, 150.0);
      final canPull = widget.onPulled != null && !widget.isClosed;
      return SizedBox(
        height: height,
        child: Stack(
          children: [
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: floor,
              child: ColoredBox(color: AppTheme.sceneFloor),
            ),
            Positioned(
              left: 18,
              bottom: floor * .42,
              child: ToyElephant(
                width: elephant,
                load: ElephantLoad.crate,
                goods: widget.goods,
                eyesShut: widget.isClosed,
              ),
            ),
            Positioned(
              right: 16,
              bottom: floor * .5,
              width: stall,
              height: stall,
              child: Semantics(
                button: canPull,
                label: widget.isClosed
                    ? 'The shop is closed'
                    : 'The shop. Pull the shutter down to close the day',
                onTap: canPull ? widget.onPulled : null,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: canPull
                      ? (d) => _pull(d.delta.dy / (stall * .45))
                      : null,
                  onVerticalDragEnd: canPull
                      ? (d) => _letGo(d.velocity.pixelsPerSecond.dy)
                      : null,
                  child: AnimatedBuilder(
                    animation: _up,
                    builder: (context, child) => CustomPaint(
                      painter: _FrontPainter(_up.value, canPull),
                      child: child,
                    ),
                    child: _Board(widget.name),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Board extends StatelessWidget {
  const _Board(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, -.94),
    child: FractionallySizedBox(
      widthFactor: .88,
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
  );
}

class _FrontPainter extends CustomPainter {
  const _FrontPainter(this.up, this.canPull);

  final double up;
  final bool canPull;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    final pen = ToyPen(canvas);
    paintStall(pen, up);
    // The hand on the shutter: where one takes hold of it.
    if (canPull && up > .02) {
      final edge = 44 + 54 * (1 - up);
      pen
        ..rect(14, edge - 4, 92, 4, const Color(0xFFB89F6B), 1)
        ..rect(50, edge - 3, 20, 6, AppTheme.toyInk, 3);
    }
  }

  @override
  bool shouldRepaint(_FrontPainter old) =>
      old.up != up || old.canPull != canPull;
}
