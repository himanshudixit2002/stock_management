import 'dart:math' as math;

import '../models/invoice_model.dart';
import '../models/stock_transaction_model.dart';

/// Which pieces left the stock with a sales order and stand on a bill by now, or
/// are back because the order was called off.
///
/// What goes out without a bill counts as sold, at the price of today. For an
/// order that is first sent and then billed that was the same sale twice: once as
/// goods without a bill, and once more with the bill.
///
/// Gives for each such row of [history] how many of its pieces are not to be
/// counted. Give it all rows there are, not only those of some days: goods can
/// leave in one month and be billed in the next.
Map<StockTransactionModel, int> countedWithTheirBill(
  Iterable<StockTransactionModel> history,
  Iterable<InvoiceModel> invoices,
) {
  final sent = <(String, String), List<StockTransactionModel>>{};
  final back = <(String, String), int>{};
  for (final row in history) {
    final said = _ofOrder.firstMatch(row.reason);
    if (said == null) continue;
    final key = (said.group(2)!, row.productId);
    if (said.group(1) != null) {
      if (row.type == TransactionType.stockIn) {
        back[key] = (back[key] ?? 0) + row.quantity;
      }
    } else if (row.type == TransactionType.stockOut) {
      (sent[key] ??= []).add(row);
    }
  }
  final covered = Map<StockTransactionModel, int>.identity();
  if (sent.isEmpty) return covered;
  for (final rows in sent.values) {
    rows.sort((a, b) => a.date.compareTo(b.date));
  }

  void cover((String, String) key, int pieces, {DateTime? until}) {
    var left = pieces;
    for (final row in sent[key] ?? const <StockTransactionModel>[]) {
      if (left <= 0) return;
      if (until != null && row.date.isAfter(until)) return;
      final many = math.min(left, row.quantity - (covered[row] ?? 0));
      if (many <= 0) continue;
      covered[row] = (covered[row] ?? 0) + many;
      left -= many;
    }
  }

  final bills = [
    for (final bill in invoices)
      if (bill.isSales &&
          !bill.isDraft &&
          !bill.isCancelled &&
          bill.linkedSalesOrderId.isNotEmpty)
        bill,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  for (final bill in bills) {
    final order = shortCode(bill.linkedSalesOrderId);
    // A bill from before lines said how many had left. It was for the whole
    // order, so whatever had gone out by then is on it.
    final says = bill.items.any((line) => line.sentBefore != null);
    for (final line in bill.items) {
      cover(
        (order, line.productId),
        says ? line.sentBefore ?? 0 : line.quantity,
        until: says ? null : bill.createdAt,
      );
    }
  }
  back.forEach(cover);
  return covered;
}

/// How the stock history names an order: `SO #a1b2c3`.
String shortCode(String orderId) =>
    orderId.length > 6 ? orderId.substring(0, 6) : orderId;

final _ofOrder = RegExp(r'^(Cancelled )?SO #(\w{1,6})');
