import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../providers/settings_provider.dart';
import '../../../utils/currency.dart';
import '../../../utils/racks.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/product_visuals.dart';
import '../product_actions.dart';
import 'quick_stock_sheet.dart';

/// One product in the list on a phone or tablet: picture, name, price, stock.
class ProductRow extends StatelessWidget {
  const ProductRow({
    super.key,
    required this.product,
    required this.rights,
    required this.onTap,
    this.picked = false,
    this.picking = false,
    this.onPick,
    this.stockModes = const [],
  });

  final ProductModel product;
  final ProductRights rights;
  final VoidCallback onTap;

  /// A selection is being made: a tap picks instead of opening.
  final bool picking;
  final bool picked;
  final VoidCallback? onPick;

  /// The stock changes this person may make. Each swipe needs its own.
  final List<QuickStockMode> stockModes;

  /// Where to reach for it comes first: the rest may be cut off.
  String _about(BuildContext context) => [
    rackSaid(product.rackAt(context.watch<SettingsProvider>().startPlace)),
    product.categoryName,
    product.company,
    product.size,
  ].where((s) => s.trim().isNotEmpty).join(' · ');

  @override
  Widget build(BuildContext context) {
    final canIn = !picking && stockModes.contains(QuickStockMode.came);
    final canOut = !picking && stockModes.contains(QuickStockMode.went);
    final card = GestureDetector(
      // As in every other list on the phone. What a menu showed here is under
      // "More" while one is picked, and on its page.
      onLongPressStart: picking
          ? null
          : (details) {
              HapticFeedback.mediumImpact();
              onPick == null
                  ? _menu(context, details.globalPosition)
                  : onPick!();
            },
      onSecondaryTapUp: (details) => _menu(context, details.globalPosition),
      child: GlassCard(
        borderRadius: AppTheme.radiusMD,
        onTap: picking ? onPick : onTap,
        child: Container(
          decoration: picked
              ? BoxDecoration(
                  color: AppTheme.primaryTint(context),
                  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                )
              : null,
          padding: const EdgeInsets.fromLTRB(12, 5, 4, 5),
          child: Row(
            children: [
              if (picking)
                _PickMark(picked: picked)
              else
                Hero(
                  tag: 'product-look-${product.id}',
                  child: ProductAvatar.of(product),
                ),
              const SizedBox(width: 12),
              Expanded(child: _words(context)),
              const SizedBox(width: 8),
              _figures(context),
            ],
          ),
        ),
      ),
    );
    if (!canIn && !canOut) return card;
    return Dismissible(
      key: ValueKey('swipe-${product.id}'),
      direction: canIn && canOut
          ? DismissDirection.horizontal
          : canIn
          ? DismissDirection.startToEnd
          : DismissDirection.endToStart,
      background: _swipe(context, QuickStockMode.came),
      secondaryBackground: _swipe(context, QuickStockMode.went),
      confirmDismiss: (direction) async {
        HapticFeedback.mediumImpact();
        await showQuickStock(
          context,
          product,
          mode: direction == DismissDirection.startToEnd
              ? QuickStockMode.came
              : QuickStockMode.went,
        );
        return false;
      },
      child: card,
    );
  }

  Future<void> _menu(BuildContext context, Offset at) => showProductMenu(
    context,
    product,
    at,
    rights.menu(picking: true),
    onSelect: onPick,
  );

  Widget _words(BuildContext context) {
    final about = _about(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          product.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPri(context),
          ),
        ),
        if (about.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            about,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
          ),
        ],
      ],
    );
  }

  Widget _figures(BuildContext context) => ConstrainedBox(
    // "5 box 10 pcs" and its ± need 146.
    constraints: const BoxConstraints(maxWidth: 156),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (rights.prices)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ProductPriceText(product: product),
          ),
        StockPill(
          product: product,
          onTap: picking || stockModes.isEmpty
              ? null
              : () => showQuickStock(context, product),
        ),
      ],
    ),
  );

  Widget _swipe(BuildContext context, QuickStockMode mode) {
    final came = mode == QuickStockMode.came;
    final ink = AppTheme.isDark(context) ? AppTheme.bg(context) : Colors.white;
    final parts = [
      Icon(mode.icon, color: ink, size: 24),
      const SizedBox(width: 8),
      Text(
        mode.label,
        style: TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 16),
      ),
    ];
    return Container(
      alignment: came ? Alignment.centerLeft : Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: came ? AppTheme.success(context) : AppTheme.danger(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: came ? parts : parts.reversed.toList(),
      ),
    );
  }
}

/// The selling price, or that there is none.
class ProductPriceText extends StatelessWidget {
  const ProductPriceText({super.key, required this.product, this.size = 15});

  final ProductModel product;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Selling at a loss is the owner's to know, so only the MRP colours it.
    final wrong = product.sellsAboveMrp;
    return Text(
      product.hasPrice
          ? Money.short(Money.symbolOf(context), product.sellingPrice)
          : 'No price',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: product.hasPrice ? size : 13,
        fontWeight: product.hasPrice ? FontWeight.w600 : FontWeight.w400,
        fontFeatures: AppTheme.tabular,
        color: !product.hasPrice || wrong
            ? AppTheme.warning(context)
            : AppTheme.textPri(context),
      ),
    );
  }
}

/// How much there is, in the colour of how that is going. Opens the stock sheet
/// when [onTap] is given.
class StockPill extends StatelessWidget {
  const StockPill({super.key, required this.product, this.onTap});

  final ProductModel product;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final level = product.stockLevel;
    final color = level.color(context);
    // Two figures only where they differ: some of it is kept aside, or on the
    // way.
    final total = product.formatQuantity(product.quantity);
    final free = product.sellableQuantity;
    final amount = free == product.quantity
        ? total
        // "0 of 12 pcs": the unit once is enough, and there is little room.
        : '${product.hasPackUnit ? product.formatQuantity(free) : free} '
              'of $total';
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, color),
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (level != StockLevel.good) ...[
            Icon(level.icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          // Never cut: "5 box 1…" is no number. Where there is too little room it
          // is written smaller.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                amount,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTheme.tabular,
                  color: color,
                ),
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Text(
              '±',
              style: TextStyle(
                fontSize: 16,
                height: 1,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) {
      return Semantics(
        label: '${level.label}: $amount',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 6, 8, 6),
          child: pill,
        ),
      );
    }
    // The pill looks small but the finger gets a full 44.
    return Semantics(
      button: true,
      label: '${level.label}: $amount. Change stock',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap!();
        },
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              alignment: Alignment.centerRight,
              child: pill,
            ),
          ),
        ),
      ),
    );
  }
}

class _PickMark extends StatelessWidget {
  const _PickMark({required this.picked});

  final bool picked;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 44,
    child: Icon(
      picked ? Icons.check_circle_rounded : Icons.circle_outlined,
      size: 28,
      color: picked ? AppTheme.primary(context) : AppTheme.iconMute(context),
    ),
  );
}
