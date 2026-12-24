import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../models/product_model.dart';

/// Compact stock status pill.
///
/// Static by design: running a repeating animation controller per low-stock
/// badge repainted long product lists continuously on idle mobile screens.
class StockBadge extends StatelessWidget {
  final ProductModel product;
  final bool showQuantity;

  const StockBadge({
    super.key,
    required this.product,
    this.showQuantity = true,
  });

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.stockColorFor(
      context,
      product.availableQuantity,
      threshold: product.lowStockThreshold,
    );
    final label = AppTheme.getStockLabel(
      product.availableQuantity,
      threshold: product.lowStockThreshold,
    );
    final borderAlpha = product.needsReorder ? 0.50 : 0.30;
    // Two numbers only where they differ: some of it is kept aside.
    final total = product.formatQuantity(product.quantity);
    final amount = product.availableQuantity == product.quantity
        ? total
        : '${product.formatQuantity(product.availableQuantity)} of $total';

    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        border: Border.all(color: color.withValues(alpha: borderAlpha)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            AppTheme.getStockIcon(
              product.availableQuantity,
              threshold: product.lowStockThreshold,
            ),
            size: 11,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            showQuantity ? amount : label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      ),
    );

    return Semantics(
      label: '$label: $amount',
      child: ExcludeSemantics(child: content),
    );
  }
}
