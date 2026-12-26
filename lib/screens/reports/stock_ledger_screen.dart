import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/stock_calculations.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_search.dart';
import '../../utils/responsive.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../config/routes.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_picker.dart';
import '../stock/stock_words.dart';
import 'widgets/report_kit.dart';

/// Per-product movement history with a running balance, so a discrepancy can
/// be traced to the movement that caused it. The transaction history screen
/// lists movements but never shows a balance, which makes reconciling
/// impossible.
class StockLedgerScreen extends StatefulWidget {
  const StockLedgerScreen({super.key, this.initialProduct});

  final ProductModel? initialProduct;

  @override
  State<StockLedgerScreen> createState() => _StockLedgerScreenState();
}

class _StockLedgerScreenState extends State<StockLedgerScreen> {
  ProductModel? _product;

  @override
  void initState() {
    super.initState();
    _product = widget.initialProduct;
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    if (ReportPage.onDesk(context) && FormSides.fitsIn(context)) {
      return _desk(context, product);
    }

    return PageScaffold(
      appBar: AppBar(title: const Text('Stock history of an item')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: _ProductSelector(
                product: product,
                onPick: (p) => setState(() => _product = p),
              ),
            ),
            Expanded(
              child: product == null
                  ? _Recent(onPick: (p) => setState(() => _product = p))
                  : _Ledger(key: ValueKey(product.id), product: product),
            ),
          ],
        ),
      ),
    );
  }

  /// The items on the left, and every change of one of them beside them.
  Widget _desk(BuildContext context, ProductModel? chosen) {
    // Before one is chosen, what changed last: that is what one mostly comes for.
    final inShop = context.watch<ProductProvider>().companyId.isNotEmpty;
    final product =
        chosen ??
        (inShop ? _changedLately(context, most: 1).firstOrNull : null);
    final width = ReportPage.widest + 2 * Responsive.horizontalPadding(context);
    return PageScaffold(
      maxWidth: width,
      appBar: AppBar(title: const Text('Stock history of an item')),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 316 + Responsive.horizontalPadding(context),
                child: _Items(
                  chosen: product?.id,
                  onPick: (p) => setState(() => _product = p),
                ),
              ),
              Expanded(
                child: product == null
                    ? const EmptyStateWidget(
                        icon: Icons.history_rounded,
                        title: 'Choose an item',
                        subtitle:
                            'You see every change, and what was left after it.',
                      )
                    : _Ledger(
                        key: ValueKey(product.id),
                        product: product,
                        table: true,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The items that changed last, the newest first.
List<ProductModel> _changedLately(BuildContext context, {int most = 12}) {
  final byId = {
    for (final p in context.watch<ProductProvider>().analyticsProducts) p.id: p,
  };
  final seen = <String>{};
  final recent = <ProductModel>[];
  for (final t in context.watch<StockProvider>().allTransactions) {
    if (!seen.add(t.productId)) continue;
    if (byId[t.productId] case final p?) recent.add(p);
    if (recent.length == most) break;
  }
  return recent;
}

/// Every item to choose from, those that changed last first, with a search over
/// them. On a phone they open over the page.
class _Items extends StatefulWidget {
  const _Items({required this.chosen, required this.onPick});

  final String? chosen;
  final ValueChanged<ProductModel> onPick;

  @override
  State<_Items> createState() => _ItemsState();
}

class _ItemsState extends State<_Items> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = context.watch<ProductProvider>().analyticsProducts;
    final lately = _changedLately(context);
    final ids = {for (final p in lately) p.id};
    final found = _search.text.trim().isEmpty
        ? [
            ...lately,
            ...[
              for (final p in all)
                if (!ids.contains(p.id)) p,
            ]..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            ),
          ]
        : productsMatchingBarcodeOrName(all, _search.text);
    final room = Responsive.horizontalPadding(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(room, 4, 0, 8),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            // Enter takes the first one.
            onSubmitted: (_) {
              if (found.isNotEmpty) widget.onPick(found.first);
            },
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search ${all.length} products',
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
        ),
        Expanded(
          child: found.isEmpty
              ? NothingHere(
                  icon: Icons.inventory_2_rounded,
                  text: all.isEmpty
                      ? 'There is nothing in the shop yet.'
                      : 'Nothing with that name.',
                )
              : ListView.builder(
                  primary: false,
                  padding: EdgeInsets.fromLTRB(room - 10, 0, 0, 24),
                  itemCount: found.length,
                  itemBuilder: (context, i) => _item(context, found[i]),
                ),
        ),
      ],
    );
  }

  Widget _item(BuildContext context, ProductModel p) {
    final chosen = p.id == widget.chosen;
    return Semantics(
      button: true,
      selected: chosen,
      child: Material(
        color: chosen ? AppTheme.primaryTint(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          hoverColor: AppTheme.hoverTint(context),
          onTap: () => widget.onPick(p),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: NameCell(
              p.name,
              picture: ProductAvatar.of(p, size: 40),
              line: '${p.quantity} ${p.baseUnit} now',
            ),
          ),
        ),
      ),
    );
  }
}

/// The items that changed last, one tap away. The page used to open empty.
class _Recent extends StatelessWidget {
  const _Recent({required this.onPick});

  final ValueChanged<ProductModel> onPick;

  @override
  Widget build(BuildContext context) {
    final recent = _changedLately(context);
    if (recent.isEmpty) {
      return const EmptyStateWidget(
        icon: Icons.inventory_2_rounded,
        title: 'Nothing has moved yet',
        subtitle: 'Every time stock comes in or goes out, it is kept here.',
      );
    }
    final side = Responsive.horizontalPadding(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 0, side, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: PageWidths.tablet),
            child: ReportCard(
              title: 'Changed lately',
              hint: 'Tap one to see every change and what was left after it.',
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
              child: Column(
                children: [
                  for (final p in recent)
                    ListTile(
                      contentPadding: const EdgeInsets.only(right: 8),
                      leading: ProductAvatar.of(p, size: 40),
                      title: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text('${p.quantity} ${p.baseUnit} now'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => onPick(p),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProductSelector extends StatelessWidget {
  const _ProductSelector({required this.product, required this.onPick});

  final ProductModel? product;
  final ValueChanged<ProductModel> onPick;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () async {
        final picked = await showProductPicker(
          context: context,
          products: context.read<ProductProvider>().analyticsProducts,
          selectedProductId: product?.id,
        );
        if (picked != null) onPick(picked);
      },
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Product',
          prefixIcon: Icon(Icons.inventory_2_rounded),
        ),
        child: Text(
          product?.name ?? 'Choose',
          style: TextStyle(
            color: product != null ? null : AppTheme.textSec(context),
          ),
        ),
      ),
    );
  }
}

class _Ledger extends StatefulWidget {
  const _Ledger({super.key, required this.product, this.table = false});

  final ProductModel product;

  /// In columns, beside the items.
  final bool table;

  @override
  State<_Ledger> createState() => _LedgerState();
}

class _LedgerState extends State<_Ledger> {
  // Asked for once. Asked for in `build`, the list went away for a moment with
  // every letter typed in the search beside it.
  late final Stream<List<StockTransactionModel>> _changes = context
      .read<StockProvider>()
      .getProductTransactions(widget.product.id);

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    // The catalogue copy can be stale relative to the stream; prefer the live
    // one so the closing balance matches what the rest of the app shows.
    final live = context.watch<ProductProvider>().analyticsProducts.where(
      (p) => p.id == product.id,
    );
    final current = live.isNotEmpty ? live.first : product;

    return StreamBuilder<List<StockTransactionModel>>(
      stream: _changes,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          // A skeleton of the ledger rather than a bare spinner — the shape of
          // what is coming is more reassuring than an indeterminate circle.
          return const ShimmerLoading(layout: ShimmerLayout.listTile);
        }
        if (snapshot.hasError) {
          return EmptyStateWidget(
            icon: Icons.error_outline_rounded,
            title: 'Could not load the stock changes',
            // Deliberately not the raw exception: a stack trace rendered
            // into the UI tells the user nothing and leaks internals.
            subtitle:
                'Could not load the history of this product. Check your internet '
                'and try again.',
          );
        }
        final transactions = snapshot.data ?? const <StockTransactionModel>[];
        if (transactions.isEmpty) {
          return EmptyStateWidget(
            icon: Icons.history_rounded,
            title: 'No stock changes yet',
            subtitle:
                'What came in, went out or was corrected of this product stands here.',
            // The empty state used to be a dead end, even though recording
            // stock is the only thing the user could do next.
            buttonText: pageIsOpen(context, AppRoutes.stockIn)
                ? 'Goods came in'
                : null,
            onButtonPressed: () => Navigator.pushNamed(
              context,
              AppRoutes.stockIn,
              arguments: current,
            ),
          );
        }

        final rows = StockCalculations.buildLedger(
          transactions,
          closingBalance: current.quantity,
        );
        final incomplete = StockCalculations.hasUnknownDirection(transactions);
        final opening = rows.isEmpty
            ? current.quantity
            : rows.first.balanceAfter - (rows.first.effect ?? 0);
        // Rows before a unit conversion are counted in the unit it converted
        // from, the opening balance included.
        final openingUnit =
            rows
                .map((r) => r.transaction)
                .where((t) => t.type == TransactionType.unitConversion)
                .firstOrNull
                ?.fromUnit ??
            current.baseUnit;

        if (widget.table) {
          return _table(
            context,
            current,
            rows,
            opening: '$opening $openingUnit',
            incomplete: incomplete,
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          // header + rows + footer
          itemCount: rows.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _BalanceCard(
                label: 'Opening balance',
                value: opening,
                unit: openingUnit,
                incomplete: incomplete,
              );
            }
            if (index == rows.length + 1) {
              return _BalanceCard(
                label: 'Closing balance',
                value: current.quantity,
                unit: current.baseUnit,
                emphasise: true,
              );
            }
            // Newest first reads better, so walk the list backwards.
            return _LedgerRowTile(row: rows[rows.length - index]);
          },
        );
      },
    );
  }

  Widget _table(
    BuildContext context,
    ProductModel product,
    List<LedgerRow> rows, {
    required String opening,
    required bool incomplete,
  }) {
    final newest = rows.reversed.toList();
    return Records<LedgerRow>(
      records: newest,
      idOf: (r) => r.transaction.id,
      top: 4,
      head: _Balances(
        product: product,
        opening: opening,
        changes: rows.length,
        incomplete: incomplete,
      ),
      card: (_, r) => _LedgerRowTile(row: r),
      columns: [
        RecordColumn(
          'What',
          flex: 3,
          by: (r) => r.transaction.typeLabel,
          cell: (context, r) => NameCell(
            r.transaction.typeLabel,
            line: [
              if (r.transaction.conversionSummary.isNotEmpty)
                r.transaction.conversionSummary,
              r.transaction.plainReason,
              if (!Records.roomFor(context, 700)) r.transaction.place,
            ].where((w) => w.isNotEmpty).join(', '),
          ),
        ),
        RecordColumn(
          'When',
          width: 172,
          by: (r) => r.transaction.date,
          cell: (_, r) => TextCell(AppDates.dayTime.format(r.transaction.date)),
        ),
        RecordColumn(
          'Where',
          width: 140,
          from: 700,
          by: (r) => r.transaction.place.toLowerCase(),
          cell: (_, r) => TextCell(r.transaction.place),
        ),
        RecordColumn(
          'Who',
          width: 110,
          from: 820,
          by: (r) => r.transaction.userName.toLowerCase(),
          cell: (_, r) => TextCell(r.transaction.userName),
        ),
        RecordColumn(
          'In or out',
          width: 72,
          end: true,
          by: (r) => r.effect,
          cell: (context, r) => FigureCell(r.words, color: r.color(context)),
        ),
        RecordColumn(
          'Left after',
          width: 76,
          end: true,
          by: (r) => r.balanceAfter,
          cell: (_, r) => FigureCell('${r.balanceAfter}'),
        ),
      ],
    );
  }
}

extension on LedgerRow {
  /// "+12", "−3", "×10" for a new unit, and "?" where nobody wrote down which.
  String get words => transaction.conversionSummary.isNotEmpty
      ? '×${transaction.factor}'
      : effect == null
      ? '?'
      : effect! > 0
      ? '+$effect'
      : '$effect';

  Color color(BuildContext context) => switch (effect) {
    null => AppTheme.warning(context),
    > 0 => AppTheme.success(context),
    < 0 => AppTheme.danger(context),
    _ => AppTheme.textSec(context),
  };
}

/// The item over its changes: how many there are now, and with how many the
/// list begins.
class _Balances extends StatelessWidget {
  const _Balances({
    required this.product,
    required this.opening,
    required this.changes,
    required this.incomplete,
  });

  final ProductModel product;
  final String opening;
  final int changes;
  final bool incomplete;

  @override
  Widget build(BuildContext context) {
    Widget fact(String label, String value, {Color? color}) => Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
        ),
        Text(
          value,
          style: AppTheme.display(
            20,
            height: 1.3,
            color: color ?? AppTheme.textPri(context),
          ),
        ),
      ],
    );
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 24,
            children: [
              Expanded(
                child: NameCell(
                  product.name,
                  picture: ProductAvatar.of(product, size: 40),
                  line: changes == 1 ? '1 change' : '$changes changes',
                ),
              ),
              fact('Opening balance', opening),
              fact(
                'Closing balance',
                '${product.quantity} ${product.baseUnit}',
                color: AppTheme.primaryText(context),
              ),
            ],
          ),
          if (incomplete) ...[
            const SizedBox(height: 8),
            Text(
              _BalanceCard.unsure,
              style: TextStyle(fontSize: 13, color: AppTheme.warning(context)),
            ),
          ],
        ],
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.label,
    required this.value,
    required this.unit,
    this.emphasise = false,
    this.incomplete = false,
  });

  final String label;
  final int value;
  final String unit;
  final bool emphasise;
  final bool incomplete;

  static const unsure =
      'Some old corrections do not say in or out, so the opening number '
      'may not be exact.';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: GlassPanel(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$value $unit',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: emphasise ? AppTheme.primary(context) : null,
                    ),
                  ),
                ],
              ),
              if (incomplete) ...[
                const SizedBox(height: 6),
                Text(
                  unsure,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTheme.warning(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LedgerRowTile extends StatelessWidget {
  const _LedgerRowTile({required this.row});

  final LedgerRow row;

  @override
  Widget build(BuildContext context) {
    final conversion = row.transaction.conversionSummary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(row.transaction.typeIcon, style: const TextStyle(fontSize: 17)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.transaction.typeLabel,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  [
                    AppDates.dayTime.format(row.transaction.date),
                    if (row.transaction.place.isNotEmpty) row.transaction.place,
                    if (row.transaction.userName.isNotEmpty)
                      row.transaction.userName,
                  ].join(' • '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (conversion.isNotEmpty)
                  Text(
                    '$conversion (${row.transaction.reason})',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else if (row.transaction.reason.isNotEmpty)
                  Text(
                    row.transaction.reason,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                row.words,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: row.color(context),
                ),
              ),
              Text(
                '${row.balanceAfter}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
