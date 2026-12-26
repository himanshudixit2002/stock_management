import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../../../widgets/brand/toys.dart';
import 'auth_frame.dart';

/// The shop everyone sees before they are in: a board over the door, goods on
/// the shelf, and the elephant.
///
/// The name being typed is painted on the board as it is typed, which is the
/// moment an app becomes somebody's own shop. The goods can be tapped into the
/// elephant's crate, for no reason but that it is nice.
class ShopFront extends StatefulWidget {
  const ShopFront({
    super.key,
    this.name = '',
    this.goods = const ['chai', 'oil', 'atta', 'soap'],
    this.eyesShut = false,
    this.happy = false,
  });

  final String name;

  /// Ids from [toys], left to right.
  final List<String> goods;
  final bool eyesShut;
  final bool happy;

  @override
  State<ShopFront> createState() => _ShopFrontState();
}

class _ShopFrontState extends State<ShopFront> {
  final List<String> _taken = [];

  void _take(String id) {
    HapticFeedback.lightImpact();
    setState(() => _taken.add(id));
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.peacock,
    child: LayoutBuilder(
      builder: (context, box) {
        // On a phone the form lies over the last bit of the floor.
        final hidden = AuthFrame.isWide(context) ? 0.0 : AuthFrame.overlap;
        final (w, h) = (box.maxWidth, box.maxHeight - hidden);
        final tall = h >= 340;
        final floor = (h * .13).clamp(22.0, 84.0);
        final elephant = math.min(
          w * (tall ? .56 : .42),
          math.min(h * (tall ? .5 : .54), 380.0),
        );
        final rope = tall ? h * .06 : 8.0;
        final board = tall ? (h * .13).clamp(66.0, 104.0) : 58.0;
        // Under the board and above the elephant's crate.
        final shelf = h * .52;
        final goodsRoom = shelf - rope - board - 14;

        return ClipRect(
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: floor + hidden,
                child: const ColoredBox(color: AppTheme.sceneFloor),
              ),
              if (tall)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: shelf + 26,
                  child: _Shelf(
                    goods: widget.goods,
                    room: goodsRoom,
                    onTap: _take,
                  ),
                ),
              Positioned(
                left: math.max(16, w * .11),
                right: math.max(16, w * .11),
                top: 0,
                height: rope + board,
                child: ShopBoard(name: widget.name, rope: rope),
              ),
              Positioned(
                left: tall ? w * .1 : (w - elephant) / 2,
                bottom: hidden + floor * .34,
                child: _RollIn(
                  from: tall ? w * .1 + elephant : (w + elephant) / 2,
                  width: elephant,
                  builder: (context, rolled) => ToyElephant(
                    width: elephant,
                    rolled: rolled,
                    load: tall ? ElephantLoad.crate : ElephantLoad.box,
                    goods: _taken,
                    eyesShut: widget.eyesShut,
                    happy: widget.happy || _taken.length >= 4,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The painted board with the shop's name on it, on two ropes.
class ShopBoard extends StatelessWidget {
  const ShopBoard({super.key, required this.name, this.rope = 0});

  final String name;
  final double rope;

  @override
  Widget build(BuildContext context) {
    final named = name.trim().isNotEmpty;
    return CustomPaint(
      painter: _RopePainter(rope),
      child: Padding(
        padding: EdgeInsets.only(top: rope),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppTheme.marigold,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          ),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: Border.all(color: AppTheme.cream, width: 2.5),
            ),
            child: FittedBox(
              child: Text(
                named ? name.trim() : 'SmartShelfKart',
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: AppTheme.display(28, color: AppTheme.toyInk),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RopePainter extends CustomPainter {
  const _RopePainter(this.length);

  final double length;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = AppTheme.cream;
    for (final x in [size.width * .14, size.width * .86 - 5]) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 5, length), paint);
    }
  }

  @override
  bool shouldRepaint(_RopePainter old) => old.length != length;
}

class _Shelf extends StatelessWidget {
  const _Shelf({required this.goods, required this.room, required this.onTap});

  final List<String> goods;

  /// How tall the tallest thing may be.
  final double room;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 18.0;
      const side = 28.0;
      final widths = goods.fold<double>(0, (sum, id) => sum + toys[id]!.width);
      final tallest = goods.fold<double>(
        0,
        (most, id) => math.max(most, toys[id]!.height),
      );
      final scale = [
        1.15,
        room / tallest,
        (box.maxWidth - side * 2 - gap * (goods.length - 1)) / widths,
      ].reduce(math.min).clamp(.2, 1.15);
      return Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: side),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final id in goods)
                  _Good(id: id, scale: scale, onTap: () => onTap(id)),
              ],
            ),
          ),
          const SizedBox(
            height: 26,
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.peacockDeep,
                border: Border(
                  top: BorderSide(color: AppTheme.peacockLit, width: 7),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Good extends StatefulWidget {
  const _Good({required this.id, required this.scale, required this.onTap});

  final String id;
  final double scale;
  final VoidCallback onTap;

  @override
  State<_Good> createState() => _GoodState();
}

class _GoodState extends State<_Good> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? .86 : 1,
        alignment: Alignment.bottomCenter,
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 130),
        curve: Curves.easeOutBack,
        child: ToyOnShelf(widget.id, scale: widget.scale),
      ),
    ),
  );
}

/// Rolls its child in from the left once, telling it how far it has come so
/// the wheels can turn with it.
class _RollIn extends StatelessWidget {
  const _RollIn({
    required this.from,
    required this.width,
    required this.builder,
  });

  final double from;
  final double width;
  final Widget Function(BuildContext context, double rolled) builder;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return builder(context, 0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 950),
      curve: Curves.easeOutQuart,
      builder: (context, left, _) => Transform.translate(
        offset: Offset(-from * left, 0),
        child: builder(context, -from * left / width),
      ),
    );
  }
}
