import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../providers/product_provider.dart';
import '../../../utils/currency.dart';
import '../../../widgets/product_visuals.dart';
import '../product_actions.dart';
import 'product_row.dart';
import 'quick_stock_sheet.dart';

/// Which columns fit in a table of a given width. Names and stock are always
/// there; the rest come in the order they matter.
class ProductColumns {
  const ProductColumns({
    required this.price,
    required this.cost,
    required this.earn,
    required this.about,
  });

  factory ProductColumns.fit(
    double width, {
    required bool prices,
    required bool costs,
  }) => ProductColumns(
    price: prices,
    about: width >= 720,
    earn: costs && width >= 860,
    cost: costs && width >= 960,
  );

  final bool price;
  final bool cost;
  final bool earn;

  /// Category and brand in a column of their own, instead of under the name.
  final bool about;

  static const double stockWidth = 206;
  static const double moneyWidth = 104;
  static const double aboutWidth = 170;

  @override
  bool operator ==(Object other) =>
      other is ProductColumns &&
      listEquals(
        [price, cost, earn, about],
        [other.price, other.cost, other.earn, other.about],
      );

  @override
  int get hashCode => Object.hash(price, cost, earn, about);
}

/// Headings over the table. A click sorts, a second click turns it round.
class ProductTableHead extends StatelessWidget {
  const ProductTableHead({
    super.key,
    required this.columns,
    required this.sortBy,
    required this.onSort,
    required this.picking,
    required this.allPicked,
    this.onPickAll,
  });

  final ProductColumns columns;
  final String sortBy;
  final ValueChanged<String> onSort;
  final bool picking;
  final bool allPicked;

  /// Null hides the tick box, for somebody who may not change products.
  final VoidCallback? onPickAll;

  @override
  Widget build(BuildContext context) => Container(
    height: 44,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: AppTheme.surface(context),
      border: Border(bottom: BorderSide(color: AppTheme.dividerC(context))),
    ),
    child: Row(
      children: [
        if (onPickAll != null)
          SizedBox(
            width: 40,
            child: Tooltip(
              message: allPicked ? 'Pick none' : 'Pick all shown',
              child: Checkbox(
                value: allPicked ? true : (picking ? null : false),
                tristate: true,
                onChanged: (_) => onPickAll!(),
              ),
            ),
          ),
        Expanded(
          child: _Heading(
            'Product',
            active: sortBy == ProductSort.name,
            onTap: () => onSort(ProductSort.name),
          ),
        ),
        if (columns.about)
          const Padding(
            padding: EdgeInsets.only(left: 12),
            child: SizedBox(
              width: ProductColumns.aboutWidth - 12,
              child: _Heading('Category and company'),
            ),
          ),
        SizedBox(
          width: ProductColumns.stockWidth,
          child: _Heading(
            'Stock',
            active:
                sortBy == ProductSort.stockLow ||
                sortBy == ProductSort.stockHigh,
            down: sortBy == ProductSort.stockHigh,
            onTap: () => onSort(
              sortBy == ProductSort.stockLow
                  ? ProductSort.stockHigh
                  : ProductSort.stockLow,
            ),
          ),
        ),
        if (columns.price)
          SizedBox(
            width: ProductColumns.moneyWidth,
            child: _Heading(
              'You sell at',
              end: true,
              active:
                  sortBy == ProductSort.priceLow ||
                  sortBy == ProductSort.priceHigh,
              down: sortBy == ProductSort.priceHigh,
              onTap: () => onSort(
                sortBy == ProductSort.priceHigh
                    ? ProductSort.priceLow
                    : ProductSort.priceHigh,
              ),
            ),
          ),
        if (columns.cost)
          const SizedBox(
            width: ProductColumns.moneyWidth,
            child: _Heading('You buy at', end: true),
          ),
        if (columns.earn)
          const SizedBox(
            width: ProductColumns.moneyWidth,
            child: _Heading('You earn', end: true),
          ),
        const SizedBox(width: 48),
      ],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(
    this.text, {
    this.onTap,
    this.active = false,
    this.down = false,
    this.end = false,
  });

  final String text;
  final VoidCallback? onTap;
  final bool active;
  final bool down;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? AppTheme.primaryText(context)
        : AppTheme.textTer(context);
    final row = Row(
      mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: color,
            ),
          ),
        ),
        if (active) ...[
          const SizedBox(width: 2),
          Icon(
            down ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            size: 18,
            color: color,
          ),
        ],
      ],
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      label: 'Sort by $text',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusXS),
        child: SizedBox(height: 40, child: row),
      ),
    );
  }
}

/// One product across the table.
class ProductTableRow extends StatefulWidget {
  const ProductTableRow({
    super.key,
    required this.product,
    required this.columns,
    required this.rights,
    required this.onTap,
    required this.picking,
    required this.picked,
    required this.selected,
    required this.stockModes,
    this.onPick,
  });

  static const double height = 64;

  final ProductModel product;
  final ProductColumns columns;
  final ProductRights rights;
  final VoidCallback onTap;
  final bool picking;
  final bool picked;

  /// Open in the panel beside the table.
  final bool selected;
  final VoidCallback? onPick;
  final List<QuickStockMode> stockModes;

  @override
  State<ProductTableRow> createState() => _ProductTableRowState();
}

class _ProductTableRowState extends State<ProductTableRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final columns = widget.columns;
    final symbol = Money.symbolOf(context);
    final about = [
      p.categoryName,
      p.company,
    ].where((s) => s.trim().isNotEmpty).join(' · ');
    final quiet = TextStyle(fontSize: 13, color: AppTheme.textTer(context));
    final money = TextStyle(
      fontSize: 14,
      fontFeatures: AppTheme.tabular,
      color: AppTheme.textSec(context),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onSecondaryTapUp: (d) => showProductMenu(
          context,
          p,
          d.globalPosition,
          widget.rights.menu(picking: true),
          onSelect: widget.onPick,
        ),
        child: Material(
          color: widget.selected || widget.picked
              ? AppTheme.primaryTint(context)
              : _hover
              ? AppTheme.hoverTint(context)
              : AppTheme.card(context),
          child: InkWell(
            onTap: widget.picking ? widget.onPick : widget.onTap,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: ProductTableRow.height,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppTheme.dividerC(context)),
                  left: BorderSide(
                    width: 3,
                    color: widget.selected
                        ? AppTheme.primary(context)
                        : Colors.transparent,
                  ),
                ),
              ),
              child: Row(
                children: [
                  if (widget.onPick != null)
                    SizedBox(
                      width: 37,
                      child: Checkbox(
                        value: widget.picked,
                        semanticLabel: 'Pick ${p.name}',
                        onChanged: (_) => widget.onPick!(),
                      ),
                    ),
                  ProductAvatar.of(p, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        if (!columns.about && about.isNotEmpty)
                          Text(
                            about,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: quiet,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (columns.about)
                    SizedBox(
                      width: ProductColumns.aboutWidth - 12,
                      child: Text(
                        about.isEmpty ? 'No category' : about,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: quiet,
                      ),
                    ),
                  SizedBox(
                    width: ProductColumns.stockWidth,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 48,
                          child: StockMeter.of(p, animate: false),
                        ),
                        Flexible(
                          child: StockPill(
                            product: p,
                            onTap: widget.picking || widget.stockModes.isEmpty
                                ? null
                                : () => showQuickStock(context, p),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (columns.price)
                    SizedBox(
                      width: ProductColumns.moneyWidth,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: ProductPriceText(product: p),
                      ),
                    ),
                  if (columns.cost)
                    SizedBox(
                      width: ProductColumns.moneyWidth,
                      child: Text(
                        p.hasCost ? Money.short(symbol, p.costPrice) : '–',
                        textAlign: TextAlign.right,
                        style: money,
                      ),
                    ),
                  if (columns.earn)
                    SizedBox(
                      width: ProductColumns.moneyWidth,
                      child: Text(
                        p.hasCost && p.hasPrice
                            ? Money.short(symbol, p.profit)
                            : '–',
                        textAlign: TextAlign.right,
                        style: money.copyWith(
                          fontWeight: FontWeight.w600,
                          color: !p.hasCost || !p.hasPrice
                              ? AppTheme.textTer(context)
                              : p.profit < 0
                              ? AppTheme.danger(context)
                              : AppTheme.success(context),
                        ),
                      ),
                    ),
                  SizedBox(
                    width: 48,
                    child: PopupMenuButton<ProductAction>(
                      tooltip: 'More',
                      icon: Icon(
                        Icons.more_vert_rounded,
                        size: 20,
                        color: AppTheme.iconMute(context),
                      ),
                      onSelected: (action) => doProductAction(
                        context,
                        p,
                        action,
                        onSelect: widget.onPick,
                      ),
                      itemBuilder: (context) => productMenuItems(
                        context,
                        p,
                        widget.rights.menu(picking: true),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
