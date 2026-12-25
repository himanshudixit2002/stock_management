import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../models/price_history_model.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/price_history_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../services/change_book.dart';
import '../../../utils/currency.dart';
import '../../../utils/parse_helpers.dart';
import '../../../utils/product_look.dart';
import '../../../utils/product_words.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/show_sheet.dart';

/// What one person may see and do in the list of changes.
class ChangeSight {
  const ChangeSight({
    required this.costs,
    required this.edit,
    required this.bulk,
    required this.add,
    this.shelves = false,
    required this.symbol,
  });

  factory ChangeSight.of(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    bool can(String right) => user?.hasPermission(right) ?? false;
    return ChangeSight(
      costs: user?.seesCosts ?? false,
      edit: can(AppPermissions.editProducts),
      bulk: can(AppPermissions.bulkEdit),
      add: can(AppPermissions.addProducts),
      shelves:
          can(AppPermissions.editProducts) &&
          can(AppPermissions.manageCategories),
      symbol: Money.symbolOf(context),
    );
  }

  final bool costs;
  final bool edit;
  final bool bulk;
  final bool add;
  final bool shelves;
  final String symbol;

  static const _money = {'sellingPrice', 'costPrice', 'mrp'};

  bool _hides(String field) => !costs && field == 'costPrice';

  bool mayOpen(ProductChange change) =>
      change.kind != ChangeKind.gone &&
      (costs || change.kind != ChangeKind.costs);

  bool mayPutBack(ProductChange change) => switch (change.kind) {
    ChangeKind.costs => edit && costs,
    ChangeKind.together => edit || bulk,
    ChangeKind.gone => add,
    ChangeKind.shelf => shelves,
    _ => edit,
  };

  /// Without the amount for whoever may not know what the shop pays.
  String titleOf(ProductChange change) =>
      change.kind == ChangeKind.costs && !costs
      ? 'Buying prices'
      : change.title;

  String _value(String field, Object? value) => switch (value) {
    {'sellingPrice': final num later} => Money.short(symbol, later),
    final num price when _money.contains(field) && price > 0 => Money.short(
      symbol,
      price,
    ),
    _ when _money.contains(field) => 'none',
    _ => valueWords(value),
  };

  /// "₹10 → ₹11", "Category Snacks → Biscuits".
  List<String> words(ChangedRow row) => [
    for (final MapEntry(key: field, value: (before, after))
        in row.fields.entries)
      if (fieldWords(field).isNotEmpty && !_hides(field))
        '${field == 'sellingPrice' ? '' : '${fieldWords(field)} '}'
            '${_value(field, before)} → ${_value(field, after)}',
    if (costs && !row.fields.containsKey('costPrice')) ?_ofSupplier(row),
  ];

  /// What one supplier asks, where the buying price of the shop stays: "They ask
  /// ₹135 → ₹138".
  String? _ofSupplier(ChangedRow row) {
    final (before, after) = row.fields['vendorPrices'] ?? (null, null);
    final (had, got) = (safeMap(before), safeMap(after));
    for (final id in {...got.keys, ...had.keys}) {
      if (ChangeBook.sameValue(had[id], got[id])) continue;
      final asks = _value('costPrice', got[id]);
      return had[id] == null
          ? 'They ask $asks'
          : 'They ask ${_value('costPrice', had[id])} → $asks';
    }
    return row.fields.containsKey('vendorPriceDays')
        ? 'The same price as before'
        : null;
  }

  /// The first products of a change, to know it by.
  String few(ProductChange change) {
    // Its name is in the title.
    if (change.count == 1 && change.few.length == 1) {
      return words(change.few.single).join(', ');
    }
    final some = [
      for (final row in change.few)
        if (words(row) case final words when words.isNotEmpty)
          '${row.name}: ${words.first}',
    ];
    final more = change.count - some.length;
    return some.isEmpty
        ? ''
        : '${some.join(', ')}${more > 0 ? ' and $more more' : ''}';
  }
}

/// Every product of a change, with what it had and what it got.
Future<void> showChange(
  BuildContext context,
  ProductChange change,
  ChangeSight sees, {
  VoidCallback? onPutBack,
}) => showSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (context) =>
      _ChangeSheet(change: change, sees: sees, onPutBack: onPutBack),
);

class _ChangeSheet extends StatefulWidget {
  const _ChangeSheet({
    required this.change,
    required this.sees,
    required this.onPutBack,
  });

  final ProductChange change;
  final ChangeSight sees;
  final VoidCallback? onPutBack;

  @override
  State<_ChangeSheet> createState() => _ChangeSheetState();
}

class _ChangeSheetState extends State<_ChangeSheet> {
  late final Future<List<ChangedRow>> _rows = context
      .read<PriceHistoryProvider>()
      .book
      .rowsOf(widget.change.id);

  @override
  Widget build(BuildContext context) {
    final onPutBack = widget.onPutBack;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .86,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.sees.titleOf(widget.change),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Flexible(
            child: FutureBuilder(
              future: _rows,
              builder: (context, snap) {
                if (snap.hasError) {
                  return const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'Could not load this. Check your internet.',
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                final rows = snap.data;
                if (rows == null) {
                  return const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  itemCount: rows.length,
                  separatorBuilder: (context, _) =>
                      Divider(height: 1, color: AppTheme.dividerC(context)),
                  itemBuilder: (context, i) => _Row(rows[i], sees: widget.sees),
                );
              },
            ),
          ),
          if (onPutBack != null)
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: AppTheme.dividerC(context)),
                ),
              ),
              child: SafeArea(
                top: false,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 50),
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    onPutBack();
                  },
                  icon: Icon(
                    widget.change.isReturn
                        ? Icons.redo_rounded
                        : Icons.undo_rounded,
                    size: 19,
                  ),
                  label: Text(
                    widget.change.isReturn
                        ? 'Do all of it again'
                        : 'Put all of it back',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.row, {required this.sees});

  final ChangedRow row;
  final ChangeSight sees;

  @override
  Widget build(BuildContext context) {
    final product = context.read<ProductProvider>().productById(row.productId);
    final now = product?.toMap();
    // Somebody set another value since, and meant it: that one stays.
    final since =
        now != null &&
        row.fields.entries.any(
          (f) =>
              fieldWords(f.key).isNotEmpty &&
              !ChangeBook.sameValue(now[f.key], f.value.$2) &&
              !ChangeBook.sameValue(now[f.key], f.value.$1),
        );
    final quiet = TextStyle(
      fontSize: 12.5,
      height: 1.4,
      color: AppTheme.textTer(context),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          product == null
              ? ProductAvatar(look: ProductLook.named(row.name), size: 38)
              : ProductAvatar.of(product, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name.isEmpty ? 'No name' : row.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                for (final words in sees.words(row))
                  Text(
                    words,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                if (product == null)
                  Text('Not in your products any more', style: quiet)
                else if (since)
                  Text('Changed again since', style: quiet),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How much a price went up or down, green when that is good for the shop.
class PercentMoved extends StatelessWidget {
  const PercentMoved(this.change, {super.key});

  final PriceHistoryModel change;

  /// With its sign, to sort by. Null for a first price.
  static double? of(PriceHistoryModel h) =>
      h.oldValue <= 0 ? null : (h.newValue - h.oldValue) / h.oldValue * 100;

  @override
  Widget build(BuildContext context) {
    final percent = of(change);
    if (percent == null) {
      return Text(
        'First price',
        style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
      );
    }
    final up = change.newValue > change.oldValue;
    // Paying more is bad for the shop, earning more is good.
    final good = change.field == 'costPrice' ? !up : up;
    final color = good ? AppTheme.success(context) : AppTheme.warning(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
          size: 14,
          color: color,
        ),
        Text(
          '${percent.abs().round()}%',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

/// One price that was changed by itself.
class PriceMoved extends StatelessWidget {
  const PriceMoved(this.change, {super.key, required this.product, this.onTap});

  final PriceHistoryModel change;
  final ProductModel? product;
  final VoidCallback? onTap;

  static String which(String field) => switch (field) {
    'costPrice' => 'You buy at',
    'mrp' => 'MRP',
    _ => 'You sell at',
  };

  @override
  Widget build(BuildContext context) {
    final h = change;
    final symbol = Money.symbolOf(context);
    final name = product?.name ?? h.productName;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            ProductAvatar(
              look: product == null
                  ? ProductLook.named(name)
                  : ProductLook.of(product!),
              size: 38,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? 'Deleted product' : name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    [
                      which(h.field),
                      if (h.changedByName.isNotEmpty) 'by ${h.changedByName}',
                    ].join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      h.oldValue <= 0
                          ? Money.short(symbol, h.newValue)
                          : '${Money.short(symbol, h.oldValue)} → '
                                '${Money.short(symbol, h.newValue)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTheme.tabular,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  PercentMoved(h),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
