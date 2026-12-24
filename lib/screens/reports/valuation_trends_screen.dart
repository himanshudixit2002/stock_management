import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/billing_settings_model.dart';
import '../../models/product_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/currency.dart';
import '../../utils/product_look.dart';
import '../../utils/tax_name.dart';
import '../../widgets/permission_gate.dart';
import '../pos/widgets/pos_ui.dart';
import 'reports_screen.dart' show RankRow;
import 'widgets/report_kit.dart';

/// What the goods in the shop are worth: what they cost, and what they will
/// bring once sold.
class StockWorthSums {
  const StockWorthSums({
    required this.cost,
    required this.selling,
    required this.profit,
    required this.pieces,
    required this.items,
    required this.withoutCost,
  });

  factory StockWorthSums.of(
    Iterable<ProductModel> products,
    BillingSettings settings,
  ) {
    var cost = 0.0, selling = 0.0, profit = 0.0;
    var pieces = 0, items = 0, withoutCost = 0;
    for (final p in products) {
      if (p.quantity <= 0) continue;
      items++;
      pieces += p.quantity;
      cost += p.totalCostValue;
      selling += p.totalStockValue;
      if (p.costPrice <= 0) {
        withoutCost++;
        continue;
      }
      // Tax inside a price is not the shop's to keep.
      final rate = settings.enableTax
          ? (p.taxRate ?? settings.defaultTaxRate)
          : 0.0;
      final without = 1 + rate / 100;
      profit +=
          p.totalStockValue / (settings.taxInclusive ? without : 1) -
          p.totalCostValue / (settings.costIncludesTax == true ? without : 1);
    }
    return StockWorthSums(
      cost: cost,
      selling: selling,
      profit: profit,
      pieces: pieces,
      items: items,
      withoutCost: withoutCost,
    );
  }

  final double cost;
  final double selling;

  /// Without tax, and only for goods whose buying price is known.
  final double profit;
  final int pieces;
  final int items;
  final int withoutCost;
}

class ValuationTrendsScreen extends StatelessWidget {
  const ValuationTrendsScreen({super.key});

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    child: ReportScope(builder: _page),
  );

  Widget _page(BuildContext context) {
    final products = context.watch<ProductProvider>().analyticsProducts;
    final settings = context.watch<BillingSettingsProvider>().settings;
    final symbol = Money.symbolOf(context);
    final sums = StockWorthSums.of(products, settings);
    final held = [
      for (final p in products)
        if (p.quantity > 0) p,
    ]..sort((a, b) => b.totalCostValue.compareTo(a.totalCostValue));

    final kinds = <String, double>{};
    final places = <String, double>{};
    for (final p in held) {
      kinds[p.kindLabel] = (kinds[p.kindLabel] ?? 0) + p.totalCostValue;
      p.locationQuantities.forEach((place, q) {
        if (q > 0) places[place] = (places[place] ?? 0) + q * p.costPrice;
      });
    }
    return ReportPage(
      title: 'Stock value',
      showDays: false,
      maxWidth: 980,
      actions: const [HideAmountsButton()],
      children: [
        if (held.isEmpty)
          const ReportCard(
            child: NothingHere(
              icon: Icons.inventory_2_rounded,
              text: 'There is no stock in the shop yet.',
            ),
          )
        else ...[
          TileGrid(
            minWidth: 150,
            tiles: [
              FigureTile(
                icon: Icons.shopping_bag_rounded,
                label: 'You paid for it',
                value: reportMoney(symbol, sums.cost),
                hint: '${sums.items} items, ${sums.pieces} pieces',
              ),
              FigureTile(
                icon: Icons.sell_rounded,
                label: 'It will sell for',
                value: reportMoney(symbol, sums.selling),
                hint: 'At today\'s prices',
              ),
              FigureTile(
                icon: Icons.savings_rounded,
                label: 'You will earn',
                value: reportMoney(symbol, sums.profit),
                color: sums.profit < 0
                    ? AppTheme.danger(context)
                    : AppTheme.success(context),
                hint: settings.enableTax && settings.taxInclusive
                    ? 'After ${taxNameOf(context)}'
                    : 'When all is sold',
              ),
            ],
          ),
          if (sums.withoutCost > 0)
            PosNotice(
              sums.withoutCost == 1
                  ? '1 item has no buying price, so its worth is not in this.'
                  : '${sums.withoutCost} items have no buying price, so their '
                        'worth is not in this.',
              tone: PosTone.warning,
              actionLabel: 'Add buying prices',
              onAction: () =>
                  Navigator.pushNamed(context, AppRoutes.productTidy),
            ),
          LayoutBuilder(
            builder: (context, box) {
              final cards = [
                _share(context, 'By category', kinds, sums.cost, symbol),
                if (places.length > 1)
                  _share(context, 'By place', places, sums.cost, symbol),
              ];
              return box.maxWidth < 700 || cards.length == 1
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: cards,
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [for (final c in cards) Expanded(child: c)],
                    );
            },
          ),
          ReportCard(
            title: 'Where most of the money sits',
            child: Column(
              children: [
                for (final p in held.take(10))
                  RankRow(
                    look: ProductLook.of(p),
                    name: p.name,
                    share:
                        p.totalCostValue /
                        math.max(1, held.first.totalCostValue),
                    value: reportMoney(symbol, p.totalCostValue),
                    hint:
                        '${p.quantity} ${p.baseUnit} at '
                        '${reportPrice(symbol, p.costPrice)}',
                    onTap: () => Navigator.pushNamed(
                      context,
                      AppRoutes.productDetail,
                      arguments: p,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _share(
    BuildContext context,
    String title,
    Map<String, double> values,
    double total,
    String symbol,
  ) {
    final rows = values.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (rows.isEmpty) return const SizedBox.shrink();
    return ReportCard(
      title: title,
      child: Column(
        children: [
          for (final e in rows.take(10))
            RankRow(
              look: ProductLook.named(e.key, category: e.key),
              name: e.key,
              share: e.value / rows.first.value,
              value: reportMoney(symbol, e.value),
              hint: total <= 0
                  ? null
                  : '${(e.value / total * 100).round()}% of all',
            ),
        ],
      ),
    );
  }
}
