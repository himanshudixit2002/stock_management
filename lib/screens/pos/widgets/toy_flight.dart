import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../../models/pos_cart.dart';
import '../../../models/product_model.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/brand/toys.dart';
import '../pos_controller.dart';

/// A product was picked, and where on the screen its picture was.
typedef PosAddFrom = void Function(ProductModel product, Rect? from);

/// What is on the bill, as toys for the elephant's crate: one for each piece,
/// the last thing touched in front.
List<String> goodsOnBill(PosController pos) {
  final lines = [...pos.cart.lines];
  final last = lines.indexWhere((l) => l.id == pos.lastTouched);
  if (last >= 0) lines.add(lines.removeAt(last));
  return [for (final line in lines) ..._pieces(line, pos)];
}

/// More than six of one thing look like six: the crate holds no more.
Iterable<String> _pieces(PosLine line, PosController pos) {
  final product = pos.productById(line.productId);
  final look = product == null
      ? ProductLook.named(line.name)
      : ProductLook.of(product);
  return Iterable.generate(
    math.min(line.quantity, 6),
    (_) => look.toy ?? 'box',
  );
}

/// A toy on its way from the shelf into the elephant's crate.
///
/// It says "that one is on the bill" to somebody whose eyes are still on the
/// shelf. Nothing waits for it: the bill has already changed.
class ToyFlight extends StatelessWidget {
  const ToyFlight({
    super.key,
    required this.toy,
    required this.from,
    required this.to,
    required this.onDone,
  });

  final String toy;
  final Rect from;
  final Offset to;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final drawn = toys[toy]!;
    final height = math.min(from.height, 72.0);
    final width = drawn.width * height / drawn.height;
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 440),
        onEnd: onDone,
        builder: (context, t, child) {
          // Up first, then down into the crate, as something thrown.
          final fall = Curves.easeInQuad.transform(t);
          final x = lerpDouble(from.center.dx, to.dx, t)!;
          final y =
              lerpDouble(from.center.dy, to.dy, fall)! -
              math.sin(t * math.pi) * 54;
          return Stack(
            children: [
              Positioned(
                left: x - width / 2,
                top: y - height / 2,
                child: Transform.rotate(
                  angle: math.sin(t * math.pi) * -.2,
                  child: Transform.scale(scale: 1 - .5 * fall, child: child),
                ),
              ),
            ],
          );
        },
        child: ToyView(toy, height: height),
      ),
    );
  }
}
