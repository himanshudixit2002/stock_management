import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../providers/stock_provider.dart';
import '../../../services/shop_report.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/shop_clock.dart';
import '../../pos/widgets/pos_ui.dart';

/// Says that a report goes back further than the stock changes that are loaded,
/// and offers to load them. Null when nothing is missing.
///
/// Bills and damage are always all there. Goods that went out without a bill are
/// not: a shop that makes no bills saw its last eight days under "This month",
/// and nothing said so.
Widget? olderNote(BuildContext context, ShopReport report) {
  final stock = context.watch<StockProvider>();
  final known = stock.knownFrom;
  final from = report.range.from;
  if (known == null || (from != null && !from.isBefore(known))) return null;
  // Everything that is loaded went out on a bill, so there is nothing to miss.
  if (report.bills > 0 && report.withoutBill <= 0.5) return null;
  final today = ShopClock.today;
  final near =
      from != null &&
      !from.isBefore(
        DateTime(today.year, today.month, today.day - StockProvider.olderDays),
      );
  return PosNotice(
    'Goods that went out without a bill before '
    '${AppDates.of('d MMM').format(known)} are not in this.',
    actionLabel: !near
        ? null
        : stock.isLoadingOlder
        ? 'Counting'
        : 'Count them too',
    onAction: !near || stock.isLoadingOlder
        ? null
        : () => stock.loadOlder(from),
  );
}
