import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/stock_take_model.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import 'count_table.dart' show differenceOf;

/// A finished count: what was right, what was put right, and what nobody
/// counted.
class CountDone extends StatelessWidget {
  const CountDone({
    super.key,
    required this.take,
    required this.productOf,
    required this.costs,
    this.note,
    this.onTakeBack,
    this.onCountRest,
  });

  final StockTakeModel take;
  final ProductModel? Function(StockTakeItem item) productOf;

  /// Whoever looks may know what the goods cost.
  final bool costs;

  /// Something about it that has to be said: numbers that came too late.
  final String? note;

  /// Null when there is nothing to take back, or this person may not.
  final VoidCallback? onTakeBack;
  final VoidCallback? onCountRest;

  String get _headline {
    final wrong = take.wrongItems;
    return switch (wrong) {
      0 when take.countedItems == 0 => 'Nothing was counted',
      0 => 'Everything matched',
      1 => '1 number was wrong, and was put right',
      _ => '$wrong numbers were wrong, and were put right',
    };
  }

  /// What is missing, and what is too many, at the price it was bought for.
  (double, double) get _money {
    var missing = 0.0;
    var extra = 0.0;
    for (final item in take.items) {
      final worth = item.difference * (productOf(item)?.costPrice ?? 0);
      worth < 0 ? missing -= worth : extra += worth;
    }
    return (missing, extra);
  }

  String _facts() {
    final by = <String>{
      for (final item in take.items)
        if (item.counted && item.countedBy.isNotEmpty) item.countedBy,
    };
    if (by.isEmpty && take.createdByName.isNotEmpty) by.add(take.createdByName);
    final names = by.length < 2
        ? by.join()
        : '${by.take(by.length - 1).join(', ')} and ${by.last}';
    final words = [
      if (take.locationFilter.isNotEmpty) take.locationFilter,
      if (take.categoryFilter.isNotEmpty) take.categoryFilter,
      if (names.isNotEmpty) 'counted by $names',
      if (take.completedAt case final day?)
        'saved on ${AppDates.day.format(day)}'
            '${take.completedByName.isEmpty || take.completedByName == names ? '' : ' by ${take.completedByName}'}',
    ].join(', ');
    return words.isEmpty
        ? ''
        : '${words[0].toUpperCase()}${words.substring(1)}.';
  }

  @override
  Widget build(BuildContext context) {
    final left = take.items.length - take.countedItems;
    final (missing, extra) = _money;
    String money(double sum) => Money.of(context, sum);
    final quiet = TextStyle(
      fontSize: 13.5,
      height: 1.45,
      color: AppTheme.textSec(context),
    );
    final lines = take.items.indexed.toList()
      ..sort((a, b) {
        int rank(StockTakeItem i) => !i.counted
            ? 2
            : i.isWrong
            ? 0
            : 1;
        final first = rank(a.$2) - rank(b.$2);
        return first != 0 ? first : a.$1 - b.$1;
      });
    return Records<(int, StockTakeItem)>(
      top: 8,
      records: lines,
      idOf: (line) => '${line.$1}',
      head: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_headline, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            [
              _facts(),
              if (left > 0)
                '$left ${left == 1 ? 'was' : 'were'} not counted, and left as '
                    '${left == 1 ? 'it was' : 'they were'}.',
            ].where((w) => w.isNotEmpty).join('\n'),
            style: quiet,
          ),
          if (costs && (missing >= 1 || extra >= 1))
            Text(
              [
                if (missing >= 1) 'Missing goods cost you ${money(missing)}.',
                if (extra >= 1) 'Goods for ${money(extra)} were too many.',
              ].join(' '),
              style: quiet.copyWith(
                fontWeight: FontWeight.w600,
                color: missing >= 1
                    ? AppTheme.danger(context)
                    : AppTheme.textPri(context),
              ),
            ),
          if (note case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                note,
                style: quiet.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppTheme.warning(context),
                ),
              ),
            ),
          if (onTakeBack != null || onCountRest != null)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (onCountRest != null)
                    OutlinedButton(
                      style: _small,
                      onPressed: onCountRest,
                      child: Text(
                        left == 1
                            ? 'Count the other 1'
                            : 'Count the other $left',
                      ),
                    ),
                  if (onTakeBack != null)
                    OutlinedButton.icon(
                      style: _small,
                      onPressed: onTakeBack,
                      icon: const Icon(Icons.undo_rounded, size: 19),
                      label: const Text('Take it back'),
                    ),
                ],
              ),
            ),
        ],
      ),
      columns: [
        RecordColumn(
          'Product',
          flex: 3,
          by: (line) => line.$2.productName.toLowerCase(),
          cell: (_, line) =>
              NameCell(_nameOf(line.$2), picture: _toy(line.$2, 36)),
        ),
        RecordColumn(
          'Should be',
          width: 100,
          end: true,
          by: (line) => line.$2.counted ? line.$2.shouldBe : null,
          cell: (_, line) => FigureCell(
            line.$2.counted ? '${line.$2.shouldBe}' : null,
            strong: false,
          ),
        ),
        RecordColumn(
          'Counted',
          width: 100,
          end: true,
          by: (line) => line.$2.counted ? line.$2.countedQty : null,
          cell: (_, line) =>
              FigureCell(line.$2.counted ? '${line.$2.countedQty}' : null),
        ),
        RecordColumn(
          'Difference',
          width: 130,
          end: true,
          by: (line) => line.$2.difference.abs(),
          cell: (context, line) {
            if (!line.$2.counted) return const TextCell('Not counted');
            final (words, color) = differenceOf(context, line.$2.difference);
            return FigureCell(words, color: color);
          },
        ),
      ],
      card: (context, line) => _card(context, line.$2),
    );
  }

  static final _small = OutlinedButton.styleFrom(
    minimumSize: const Size(0, 44),
    padding: const EdgeInsets.symmetric(horizontal: 16),
  );

  static String _nameOf(StockTakeItem item) =>
      item.productName.isEmpty ? 'No name' : item.productName;

  Widget _toy(StockTakeItem item, double size) => switch (productOf(item)) {
    final product? => ProductAvatar.of(product, size: size),
    null => ProductAvatar(
      look: ProductLook.named(item.productName),
      size: size,
    ),
  };

  Widget _card(BuildContext context, StockTakeItem item) {
    final (words, color) = differenceOf(context, item.difference);
    // On a small phone, or with big letters, "Salted Peanuts 200g" lost its end,
    // and that is what tells two packs apart.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        330;
    final said = item.counted ? words : null;
    return RecordCard(
      leading: _toy(item, 44),
      title: _nameOf(item),
      subtitle: item.counted
          ? 'Should be ${item.shouldBe}, counted ${item.countedQty}'
          : 'Not counted, left as it was',
      note: under ? null : said,
      noteColor: color,
      badges: [
        if (under && said != null)
          Text(
            said,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
      ],
    );
  }
}
