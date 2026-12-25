import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/batch_model.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';

/// What the date on a pack means today, for the card and for the filters above
/// the list, so that both always say the same.
extension BatchDate on BatchModel {
  /// Days on the calendar until the date: 0 is today, 1 is tomorrow, -1 was
  /// yesterday. Not full 24 hours: on the evening of the 24th the 29th was "in
  /// 4 days", and tomorrow "in less than a day".
  int get daysLeft {
    final now = DateTime.now();
    // In UTC, where no day is an hour shorter than the others.
    return DateTime.utc(
      expiryDate.year,
      expiryDate.month,
      expiryDate.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  }

  /// From the first minute of the day on the pack, like the alerts.
  bool get isOver =>
      status == BatchStatus.expired || expiryDate.isBefore(DateTime.now());

  bool get endsSoon => !isOver && daysLeft <= 30;
}

String _howFar(int days) => switch (days) {
  0 => 'today',
  1 => 'tomorrow',
  -1 => 'yesterday',
  < 0 => '${-days} days ago',
  < 60 => 'in $days days',
  _ => 'in ${(days / 30).round()} months',
};

/// The same batches in the table of a computer. What nobody filled in for any
/// of them gets no column.
List<RecordColumn<BatchModel>> batchColumns(
  BuildContext context,
  List<BatchModel> batches,
) {
  final products = context.watch<ProductProvider>();
  String nameOf(BatchModel b) => b.productName.trim().isEmpty
      ? 'Batch ${b.batchNumber}'
      : b.productName.trim();
  // A date far away is nothing to look at twice.
  Color? loud(BuildContext context, BatchModel b) => b.isOver
      ? AppTheme.danger(context)
      : b.endsSoon
      ? AppTheme.warning(context)
      : null;
  return [
    RecordColumn(
      'Product',
      flex: 3,
      by: (b) => nameOf(b).toLowerCase(),
      cell: (context, b) {
        final product = products.productById(b.productId);
        return NameCell(
          nameOf(b),
          picture: product == null
              ? ProductAvatar(look: ProductLook.named(b.productName), size: 36)
              : ProductAvatar.of(product, size: 36),
          line: [
            if (!Records.roomFor(context, 720) && b.productName.isNotEmpty)
              b.batchNumber,
            if (!Records.roomFor(context, 860)) b.location,
          ].where((s) => s.isNotEmpty).join(', '),
        );
      },
    ),
    RecordColumn(
      'Batch',
      width: 130,
      from: 720,
      by: (b) => b.batchNumber.isEmpty ? null : b.batchNumber.toLowerCase(),
      cell: (_, b) => TextCell(b.batchNumber),
    ),
    RecordColumn(
      'Expires',
      width: 100,
      by: (b) => b.expiryDate,
      cell: (context, b) => TextCell(
        AppDates.day.format(b.expiryDate),
        color: loud(context, b),
        strong: loud(context, b) != null,
      ),
    ),
    RecordColumn(
      'Time left',
      width: 100,
      from: 640,
      by: (b) => b.expiryDate,
      cell: (context, b) =>
          TextCell(_howFar(b.daysLeft), color: loud(context, b)),
    ),
    RecordColumn(
      'State',
      width: 112,
      by: (b) => _stateOf(b),
      cell: (context, b) => StatusBadge(
        _stateOf(b),
        color: b.status == BatchStatus.recalled
            ? AppTheme.danger(context)
            : loud(context, b) ?? AppTheme.success(context),
      ),
    ),
    RecordColumn(
      'Place',
      from: 860,
      by: (b) => b.location.isEmpty ? null : b.location.toLowerCase(),
      cell: (_, b) => TextCell(b.location),
    ),
    if (batches.any((b) => b.manufacturingDate != null))
      RecordColumn(
        'Made on',
        width: 100,
        from: 1120,
        by: (b) => b.manufacturingDate,
        cell: (_, b) => TextCell(switch (b.manufacturingDate) {
          null => '',
          final day => AppDates.day.format(day),
        }),
      ),
    if (batches.any((b) => b.notes.trim().isNotEmpty))
      RecordColumn(
        'Note',
        from: 1360,
        cell: (_, b) => TextCell(b.notes.replaceAll('\n', ' ')),
      ),
    RecordColumn(
      'How many',
      width: 90,
      end: true,
      by: (b) => b.quantity,
      cell: (_, b) => FigureCell(
        products.productById(b.productId)?.formatQuantity(b.quantity) ??
            '${b.quantity}',
      ),
    ),
  ];
}

/// In the words of the filters over the list.
String _stateOf(BatchModel b) => b.status == BatchStatus.recalled
    ? b.statusLabel
    : b.isOver
    ? 'Expired'
    : b.endsSoon
    ? 'Expires soon'
    : 'Still good';

/// One batch in a list: the goods on the left, when they expire on the right.
class BatchCard extends StatelessWidget {
  const BatchCard({super.key, required this.batch});

  final BatchModel batch;

  @override
  Widget build(BuildContext context) {
    final product = context.select<ProductProvider, ProductModel?>(
      (p) => p.productById(batch.productId),
    );
    final name = batch.productName.trim();
    final recalled = batch.status == BatchStatus.recalled;
    final expired = batch.isOver;
    final soon = batch.endsSoon;
    final color = expired
        ? AppTheme.danger(context)
        : soon
        ? AppTheme.warning(context)
        : AppTheme.success(context);
    // A date far away is nothing to look at twice.
    final loud = expired || soon ? color : null;
    final date = AppDates.day.format(batch.expiryDate);
    final howFar = _howFar(batch.daysLeft);
    // On a small phone, or with big letters, how many and where was cut off.
    // Then the date stands under the words.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        330;

    return RecordCard(
      leading: product == null
          ? ProductAvatar(look: ProductLook.named(name))
          : ProductAvatar.of(product),
      title: name.isEmpty ? 'Batch ${batch.batchNumber}' : name,
      subtitle: [
        if (name.isNotEmpty) 'Batch ${batch.batchNumber}',
        product?.formatQuantity(batch.quantity) ??
            (batch.quantity == 1 ? '1 piece' : '${batch.quantity} pieces'),
        if (batch.location.isNotEmpty) batch.location,
      ].join(', '),
      amount: under ? null : date,
      amountColor: loud,
      note: under ? null : howFar,
      noteColor: loud,
      // The same words as the filters above the list.
      badges: [
        if (recalled)
          StatusBadge(batch.statusLabel, color: AppTheme.danger(context)),
        if (!recalled || expired)
          StatusBadge(
            expired
                ? 'Expired'
                : soon
                ? 'Expires soon'
                : 'Still good',
            color: color,
          ),
        if (under)
          Text(
            '$date, $howFar',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: loud ?? AppTheme.textPri(context),
            ),
          ),
      ],
    );
  }
}
