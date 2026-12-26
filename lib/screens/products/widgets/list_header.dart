import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../providers/product_provider.dart';
import '../../../utils/product_tidy.dart';
import '../../../widgets/product_visuals.dart';

/// All, low and out: three figures that are also the filter.
///
/// They used to be chips behind every category name, so on a phone "Low stock"
/// was somewhere off the right edge.
class StockTiles extends StatelessWidget {
  const StockTiles({super.key});

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final chosen = products.selectedStockStatus;
    void show(String? status) {
      HapticFeedback.selectionClick();
      products.filterByStockStatus(chosen == status ? null : status);
    }

    return Row(
      children: [
        Expanded(
          child: _Tile(
            count: products.totalProducts,
            label: 'All',
            icon: Icons.inventory_2_rounded,
            color: AppTheme.primary(context),
            selected: chosen == null,
            onTap: () => show(null),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _Tile(
            count: products.lowStockCount,
            label: StockLevel.low.label,
            icon: StockLevel.low.icon,
            color: StockLevel.low.color(context),
            selected: chosen == 'low_stock',
            onTap: () => show('low_stock'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _Tile(
            count: products.outOfStockCount,
            label: StockLevel.out.label,
            icon: StockLevel.out.icon,
            color: StockLevel.out.color(context),
            selected: chosen == 'out_of_stock',
            onTap: () => show('out_of_stock'),
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.count,
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final int count;
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '$label: $count',
    excludeSemantics: true,
    child: Material(
      color: selected ? AppTheme.tint(context, color) : AppTheme.card(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        side: BorderSide(
          color: selected ? color : AppTheme.glassBorderCont(context),
          width: selected ? 1.6 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '$count',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.display(
                        20,
                        color: AppTheme.textPri(context),
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 1),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// How ready the list is, and the one thing to do next.
class TidyCard extends StatelessWidget {
  const TidyCard({
    super.key,
    required this.tidy,
    required this.onStart,
    required this.onHide,
    this.slim = false,
  });

  final ProductTidy tidy;

  /// One line, for a phone. There the head took half of the screen before the
  /// first product.
  final bool slim;
  final VoidCallback onStart;
  final VoidCallback onHide;

  /// "3 products have no price", for the most important thing there is.
  static String headline(ProductTidy tidy) {
    final kind = tidy.first;
    if (kind == null) return 'Everything is in order';
    final n = tidy.count(kind);
    final many = n == 1 ? '1 product' : '$n products';
    final has = n == 1 ? 'has' : 'have';
    return switch (kind) {
      TidyKind.oldPacksGone =>
        n == 1
            ? 'The old ${tidy.tasks.first.product.name} should be finished'
            : 'The old packs of $n products should be finished',
      TidyKind.belowCost =>
        '$many ${n == 1 ? 'sells' : 'sell'} for less than you paid',
      TidyKind.aboveMrp => '$many ${n == 1 ? 'is' : 'are'} priced above MRP',
      TidyKind.noPrice => '$many $has no price',
      TidyKind.noCost => '$many $has no buying price',
      TidyKind.noCategory => '$many $has no category',
    };
  }

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.glassBorderCont(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onStart,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, slim ? 0 : 10, 0, slim ? 0 : 10),
        child: Row(
          children: [
            if (slim)
              Icon(
                Icons.build_circle_rounded,
                size: 24,
                color: AppTheme.warning(context),
              )
            else
              ProgressRing(percent: tidy.percent, size: 46),
            SizedBox(width: slim ? 10 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    headline(tidy),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: slim ? 14 : 15,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  if (!slim) ...[
                    const SizedBox(height: 2),
                    Text(
                      tidy.first == TidyKind.oldPacksGone
                          ? 'Does the new price begin now?'
                          : 'Fix them one by one',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryText(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (slim)
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppTheme.iconMute(context),
              ),
            IconButton(
              tooltip: 'Not now',
              onPressed: onHide,
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: AppTheme.iconMute(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
