import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/motion.dart';
import '../config/theme.dart';
import '../models/product_model.dart';
import '../utils/product_look.dart';
import 'brand/toy_block.dart';
import 'brand/toys.dart';

/// Colour, icon and words for a [StockLevel], the same everywhere.
extension StockLevelLook on StockLevel {
  Color color(BuildContext context) => switch (this) {
    StockLevel.good => AppTheme.success(context),
    StockLevel.low => AppTheme.warning(context),
    StockLevel.out => AppTheme.danger(context),
  };

  IconData get icon => switch (this) {
    StockLevel.good => Icons.check_circle_rounded,
    StockLevel.low => Icons.warning_amber_rounded,
    StockLevel.out => Icons.error_rounded,
  };

  String get label => switch (this) {
    StockLevel.good => 'In stock',
    StockLevel.low => 'Low stock',
    StockLevel.out => 'Out of stock',
  };
}

/// The picture of a product: its toy, standing on a tile. See [ProductLook].
class ProductAvatar extends StatelessWidget {
  const ProductAvatar({super.key, required this.look, this.size = 40});

  ProductAvatar.of(ProductModel product, {super.key, this.size = 40})
    : look = ProductLook.of(product);

  final ProductLook look;
  final double size;

  @override
  Widget build(BuildContext context) {
    final id = look.toy;
    if (id == null) {
      return LetterBlock(look.letter, size: size, paint: look.paint);
    }
    final toy = toys[id]!;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.bottomCenter,
        padding: EdgeInsets.only(bottom: size * .1),
        decoration: BoxDecoration(
          color: AppTheme.toyTile(context),
          borderRadius: BorderRadius.circular(size * .28),
        ),
        // As big as the tile allows, whichever way it is long.
        child: ToyView(
          id,
          height: math.min(size * .76, size * .82 * toy.height / toy.width),
        ),
      ),
    );
  }
}

/// How full the shelf is: empty at nothing, half at the low stock limit, full
/// from twice the limit.
class StockMeter extends StatelessWidget {
  const StockMeter({
    super.key,
    required this.available,
    required this.limit,
    this.height = 6,
    this.animate = true,
  });

  StockMeter.of(
    ProductModel product, {
    super.key,
    this.height = 6,
    this.animate = true,
  }) : available = product.availableQuantity,
       limit = product.lowStockThreshold;

  final int available;
  final int limit;
  final double height;
  final bool animate;

  static double fill(int available, int limit) {
    if (available <= 0) return 0;
    if (limit <= 0) return 1;
    return (available / (limit * 2)).clamp(0.04, 1);
  }

  static StockLevel levelOf(int available, int limit) => available <= 0
      ? StockLevel.out
      : available <= limit
      ? StockLevel.low
      : StockLevel.good;

  @override
  Widget build(BuildContext context) {
    final color = levelOf(available, limit).color(context);
    final share = fill(available, limit);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final still = !animate || reduceMotion(context);
          return Container(
            height: height,
            decoration: BoxDecoration(
              color: AppTheme.well(context),
              borderRadius: BorderRadius.circular(height),
            ),
            alignment: Alignment.centerLeft,
            child: AnimatedContainer(
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 320),
              curve: Curves.easeOutBack,
              width: box.maxWidth.isFinite ? box.maxWidth * share : 0,
              height: height,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(height),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A ring that fills with progress, with the figure in the middle.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.percent,
    this.size = 48,
    this.stroke = 5,
  });

  final int percent;
  final double size;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final color = percent >= 100
        ? AppTheme.success(context)
        : AppTheme.primary(context);
    return Semantics(
      label: '$percent percent ready',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: percent / 100),
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) => SizedBox.square(
          dimension: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: value,
                strokeWidth: stroke,
                strokeCap: StrokeCap.round,
                color: color,
                backgroundColor: AppTheme.well(context),
              ),
              Center(
                child: Text(
                  '${(value * 100).round()}%',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: size * 0.26,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabular,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
