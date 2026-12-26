import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/billing_settings_model.dart';
import '../../models/product_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/currency.dart';
import '../../utils/goods_count.dart';
import '../../utils/product_look.dart';
import '../../utils/product_search.dart';
import '../../utils/responsive.dart';
import '../../utils/stock_places.dart';
import '../../utils/tax_name.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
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
    var cost = 0.0, selling = 0.0, profit = 0.0, fair = 0.0;
    var items = 0, withoutCost = 0;
    for (final p in products) {
      if (p.quantity <= 0) continue;
      items++;
      fair += fairCount(p.baseUnit, p.quantity);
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
      pieces: roundCount(fair),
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

class ValuationTrendsScreen extends StatefulWidget {
  const ValuationTrendsScreen({super.key});

  @override
  State<ValuationTrendsScreen> createState() => _ValuationTrendsScreenState();
}

class _ValuationTrendsScreenState extends State<ValuationTrendsScreen> {
  final _search = TextEditingController();

  /// Only the goods of this category, on a computer.
  String? _kind;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    child: PermissionGate(
      permission: AppPermissions.viewCosts,
      featureName: 'Stock value',
      child: ReportScope(builder: _page),
    ),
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
        if (q <= 0) return;
        final name = placeWords(place);
        places[name] = (places[name] ?? 0) + q * p.costPrice;
      });
    }
    final noCost = sums.withoutCost > 0
        ? PosNotice(
            sums.withoutCost == 1
                ? '1 item has no buying price, so its worth is not in this.'
                : '${sums.withoutCost} items have no buying price, so their '
                      'worth is not in this.',
            tone: PosTone.warning,
            actionLabel: pageIsOpen(context, AppRoutes.productTidy)
                ? 'Add buying prices'
                : null,
            onAction: () => Navigator.pushNamed(context, AppRoutes.productTidy),
          )
        : null;
    if (ReportPage.onDesk(context) && held.isNotEmpty) {
      return ReportPage(
        title: 'Stock value',
        showDays: false,
        maxWidth: ReportPage.widest,
        actions: const [HideAmountsButton()],
        tools: _tools(held.length),
        side: [
          AnswerCard(
            label: 'You paid for it',
            value: reportMoney(symbol, sums.cost),
            words: '${thingsOf(sums.items)}, ${piecesSaid(sums.pieces)}',
            lines: [
              AnswerLine('It will sell for', reportMoney(symbol, sums.selling)),
              AnswerLine(
                settings.enableTax && settings.taxInclusive
                    ? 'You will earn, after ${taxNameOf(context)}'
                    : 'You will earn',
                reportMoney(symbol, sums.profit),
                color: sums.profit < 0
                    ? AppTheme.danger(context)
                    : AppTheme.success(context),
              ),
            ],
          ),
          ?noCost,
          _share(
            context,
            'By category',
            kinds,
            sums.cost,
            symbol,
            onTap: (kind) =>
                setState(() => _kind = _kind == kind ? null : kind),
          ),
          if (places.length > 1)
            _share(context, 'By place', places, sums.cost, symbol),
        ],
        table: (context, foot) =>
            _table(context, held, sums.cost, symbol, foot),
      );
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
                hint: '${thingsOf(sums.items)}, ${piecesSaid(sums.pieces)}',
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
          ?noCost,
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
                        '${goodsCount(p.baseUnit, p.quantity, pieces: true)} '
                        'at ${reportPrice(symbol, p.costPrice)}',
                    onTap: () => _open(context, p),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static void _open(BuildContext context, ProductModel p) =>
      openRecord(context, AppRoutes.productDetail, arguments: p, id: p.id);

  Widget _tools(int count) => ListTools(
    search: TextField(
      controller: _search,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Search $count products',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => setState(_search.clear),
              ),
      ),
    ),
    chips: [
      if (_kind case final kind?)
        InputChip(
          label: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Text(kind, overflow: TextOverflow.ellipsis),
          ),
          selected: true,
          showCheckmark: false,
          deleteIconColor: Theme.of(context).colorScheme.onPrimary,
          deleteButtonTooltipMessage: 'Show all categories',
          onPressed: () => setState(() => _kind = null),
          onDeleted: () => setState(() => _kind = null),
        ),
    ],
  );

  /// Everything in the shop in columns, what holds the most money first.
  Widget _table(
    BuildContext context,
    List<ProductModel> held,
    double total,
    String symbol,
    Widget? foot,
  ) {
    final found = _search.text.trim().isEmpty
        ? held
        : productsMatchingBarcodeOrName(held, _search.text);
    final rows = [
      for (final p in found)
        if (_kind == null || p.kindLabel == _kind) p,
    ];
    final top = math.max(1.0, held.first.totalCostValue);
    if (rows.isEmpty) {
      final room = Responsive.horizontalPadding(context);
      return ListView(
        padding: EdgeInsets.fromLTRB(room, 4, room, 24),
        children: [
          const ReportCard(
            child: NothingHere(
              icon: Icons.search_off_rounded,
              text: 'Nothing with that name.',
            ),
          ),
          ?foot,
        ],
      );
    }
    return Records<ProductModel>(
      records: rows,
      idOf: (p) => p.id,
      top: 4,
      foot: foot,
      onOpen: (p) => _open(context, p),
      card: (context, p) => ReportCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: RankRow(
          look: ProductLook.of(p),
          name: p.name,
          share: p.totalCostValue / top,
          value: reportMoney(symbol, p.totalCostValue),
          hint:
              '${p.quantity} ${p.baseUnit} at '
              '${reportPrice(symbol, p.costPrice)}',
          onTap: () => _open(context, p),
        ),
      ),
      columns: [
        RecordColumn(
          'Item',
          flex: 3,
          by: (p) => p.name.toLowerCase(),
          cell: (_, p) => NameCell(
            p.name,
            picture: ProductAvatar(look: ProductLook.of(p), size: 40),
            line: p.kindLabel,
          ),
        ),
        RecordColumn(
          'Left',
          width: 76,
          end: true,
          by: (p) => p.quantity,
          cell: (_, p) =>
              FigureCell('${p.quantity} ${p.baseUnit}', strong: false),
        ),
        RecordColumn(
          'You buy at',
          width: 84,
          end: true,
          from: 680,
          by: (p) => p.costPrice,
          cell: (_, p) => FigureCell(
            p.costPrice <= 0 ? null : reportPrice(symbol, p.costPrice),
            strong: false,
          ),
        ),
        RecordColumn(
          'You paid',
          width: 96,
          end: true,
          by: (p) => p.totalCostValue,
          cell: (_, p) => FigureCell(
            p.costPrice <= 0 ? null : reportMoney(symbol, p.totalCostValue),
          ),
        ),
        RecordColumn(
          'Will sell for',
          width: 96,
          end: true,
          from: 860,
          by: (p) => p.totalStockValue,
          cell: (_, p) =>
              FigureCell(reportMoney(symbol, p.totalStockValue), strong: false),
        ),
        RecordColumn(
          'Of all',
          width: 130,
          from: 740,
          cell: (_, p) => ShareCell(
            p.totalCostValue / top,
            text: total <= 0 || p.totalCostValue <= 0
                ? ''
                : p.totalCostValue / total < .01
                ? '<1%'
                : '${(p.totalCostValue / total * 100).round()}%',
          ),
        ),
      ],
    );
  }

  Widget _share(
    BuildContext context,
    String title,
    Map<String, double> values,
    double total,
    String symbol, {
    ValueChanged<String>? onTap,
  }) {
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
              onTap: onTap == null ? null : () => onTap(e.key),
            ),
        ],
      ),
    );
  }
}
