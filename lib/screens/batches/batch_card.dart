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

/// One batch in a list: the goods on the left, when they expire on the right.
class BatchCard extends StatelessWidget {
  const BatchCard({super.key, required this.batch});

  final BatchModel batch;

  static String _howFar(int days) => switch (days) {
    0 => 'today',
    1 => 'tomorrow',
    -1 => 'yesterday',
    < 0 => '${-days} days ago',
    < 60 => 'in $days days',
    _ => 'in ${(days / 30).round()} months',
  };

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
