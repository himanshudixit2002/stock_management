import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/stock_calculations.dart';
import '../../utils/date_formats.dart';
import '../../widgets/product_visuals.dart';
import '../../config/routes.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_picker.dart';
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

    return Scaffold(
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
                  : _Ledger(product: product),
            ),
          ],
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
    final byId = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    final seen = <String>{};
    final recent = <ProductModel>[];
    for (final t in context.watch<StockProvider>().allTransactions) {
      if (!seen.add(t.productId)) continue;
      if (byId[t.productId] case final p?) recent.add(p);
      if (recent.length == 12) break;
    }
    if (recent.isEmpty) {
      return const EmptyStateWidget(
        icon: Icons.inventory_2_rounded,
        title: 'Nothing has moved yet',
        subtitle: 'Every time stock comes in or goes out, it is kept here.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ReportCard(
              title: 'Changed lately',
              hint: 'Tap one to see every change and what was left after it.',
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
              child: Column(
                children: [
                  for (final p in recent)
                    ListTile(
                      contentPadding: const EdgeInsets.only(right: 8),
                      leading: ProductAvatar.of(p, size: 38),
                      title: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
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
          product?.name ?? 'Tap to select',
          style: TextStyle(
            color: product != null ? null : AppTheme.textSec(context),
          ),
        ),
      ),
    );
  }
}

class _Ledger extends StatelessWidget {
  const _Ledger({required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) {
    // The catalogue copy can be stale relative to the stream; prefer the live
    // one so the closing balance matches what the rest of the app shows.
    final live = context.watch<ProductProvider>().analyticsProducts.where(
      (p) => p.id == product.id,
    );
    final current = live.isNotEmpty ? live.first : product;

    return StreamBuilder<List<StockTransactionModel>>(
      stream: context.read<StockProvider>().getProductTransactions(product.id),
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
                'Stock in, stock out and corrections for this product show here.',
            // The empty state used to be a dead end, even though recording
            // stock is the only thing the user could do next.
            buttonText: 'Record stock in',
            onButtonPressed: () =>
                Navigator.pushNamed(context, AppRoutes.stockIn),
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
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$value $unit',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: emphasise ? AppTheme.primary(context) : null,
                    ),
                  ),
                ],
              ),
              if (incomplete) ...[
                const SizedBox(height: 6),
                Text(
                  'Some old corrections do not say in or out, so the opening number '
                  'may not be exact.',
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
    final effect = row.effect;
    final color = effect == null
        ? AppTheme.warning(context)
        : (effect > 0
              ? AppTheme.success(context)
              : (effect < 0
                    ? AppTheme.danger(context)
                    : AppTheme.textSec(context)));
    final conversion = row.transaction.conversionSummary;
    final effectLabel = conversion.isNotEmpty
        ? '×${row.transaction.factor}'
        : effect == null
        ? '?'
        : (effect > 0 ? '+$effect' : '$effect');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(row.transaction.typeIcon, style: const TextStyle(fontSize: 18)),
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
                    if (row.transaction.location.isNotEmpty)
                      row.transaction.location,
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
                effectLabel,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: color,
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
