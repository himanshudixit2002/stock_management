import 'package:flutter/material.dart';

import '../../../models/product_model.dart';
import '../../../models/stock_transaction_model.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/product_look.dart';
import '../../stock/stock_words.dart';
import 'dashboard_panel.dart';

/// The newest changes of stock: what it was, when, where, by whom, how many.
class RecentPanel extends StatelessWidget {
  const RecentPanel({
    super.key,
    required this.changes,
    required this.productOf,
    this.onOpen,
    this.onAll,
    this.loading = false,
  });

  final List<StockTransactionModel> changes;

  /// The product of a change by its id, or null when it is gone.
  final ProductModel? Function(String id) productOf;
  final ValueChanged<ProductModel>? onOpen;

  /// Opens the whole history.
  final VoidCallback? onAll;
  final bool loading;

  @override
  Widget build(BuildContext context) => DashboardPanel(
    title: 'Recent Activity',
    trailing: onAll == null
        ? null
        : TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.only(left: 16),
              minimumSize: const Size(44, 44),
            ),
            onPressed: onAll,
            child: const Text('View All'),
          ),
    child: changes.isEmpty
        ? DashboardPanel.nothing(
            context,
            'Nothing yet. Stock that comes in or goes out shows here.',
            loading: loading,
          )
        : Column(
            children: [
              for (final (i, change) in changes.indexed) ...[
                if (i > 0) DashboardRow.line,
                _row(context, change),
              ],
            ],
          ),
  );

  Widget _row(BuildContext context, StockTransactionModel change) {
    final product = productOf(change.productId);
    final open = onOpen;
    return DashboardRow(
      look: product == null
          ? ProductLook.named(change.productName)
          : ProductLook.of(product),
      name: change.productTitle,
      facts: [
        _when(change.date),
        if (change.location.isNotEmpty) change.location,
        if (change.userName.isNotEmpty) change.userName,
      ],
      figure: change.figure,
      color: change.color(context),
      words: change.happened,
      onTap: product == null || open == null ? null : () => open(product),
    );
  }

  /// "5:12 PM", "Yesterday, 5:12 PM", "12 Dec 2026, 5:12 PM".
  static String _when(DateTime date) {
    final time = AppDates.time.format(date);
    return DateUtils.isSameDay(date, DateTime.now())
        ? time
        : '${dayHeading(date)}, $time';
  }
}
