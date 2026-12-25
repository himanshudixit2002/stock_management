import 'dart:math' as math;

import '../models/invoice_model.dart';
import '../models/stock_transaction_model.dart';

/// So many pieces of a product in one place. [place] is empty when nobody
/// wrote it down.
typedef GoodsAtPlace = ({String productId, String place, int quantity});

/// How the stock history names [bill]: `INV #INV-0007`, `BILL #BILL-0003`.
String stockReasonOf(InvoiceModel bill) =>
    '${bill.isPurchase ? 'BILL' : 'INV'} #${bill.invoiceNumber}';

/// Whether [reason] is one of the lines [bill] wrote into the stock history.
///
/// Goods that had been kept aside have a line with more words behind the
/// number, and INV-0001 is not the beginning of INV-00012.
bool isStockReasonOf(InvoiceModel bill, String reason) {
  final own = stockReasonOf(bill);
  return reason == own ||
      reason == 'Rolled back $own' ||
      reason.startsWith('$own:') ||
      reason.startsWith('$own ');
}

/// Where the goods of [bill] left from, or where a supplier's goods went.
///
/// [history] has the lines of [isStockReasonOf]. It is asked first: it knows
/// where each piece really moved, and it is all there is for bills from before
/// their lines kept the place. What it does not know stands on the line.
List<GoodsAtPlace> placesOfBill(
  InvoiceModel bill,
  Iterable<StockTransactionModel> history,
) {
  final needed = <String, int>{};
  for (final line in bill.items) {
    // What had left with the order before the bill stays where it is.
    if (line.productId.isEmpty || line.moved <= 0) continue;
    needed[line.productId] = (needed[line.productId] ?? 0) + line.moved;
  }
  final (moved, back) = bill.isPurchase
      ? (TransactionType.stockIn, TransactionType.stockOut)
      : (TransactionType.stockOut, TransactionType.stockIn);
  final rows = history.toList()..sort((a, b) => a.date.compareTo(b.date));

  final result = <GoodsAtPlace>[];
  for (final MapEntry(key: id, value: pieces) in needed.entries) {
    final known = <String, int>{};
    var sum = 0;
    for (final row in rows) {
      if (row.productId != id) continue;
      final step = row.type == moved
          ? row.quantity
          : row.type == back
          ? -row.quantity
          : 0;
      // What follows is of another bill: a shop that begins to count anew in
      // April has two with the same number.
      if (step > 0 && sum >= pieces) break;
      known[row.location] = (known[row.location] ?? 0) + step;
      sum += step;
    }

    var left = pieces;
    final places = <String, int>{};
    void take(String place, int most) {
      final n = math.min(left, most);
      if (n <= 0) return;
      places[place] = (places[place] ?? 0) + n;
      left -= n;
    }

    known.forEach(take);
    for (final line in bill.items) {
      if (line.productId != id || line.location.trim().isEmpty) continue;
      take(line.location.trim(), line.moved);
    }
    take('', left);
    for (final MapEntry(key: place, value: n) in places.entries) {
      result.add((productId: id, place: place, quantity: n));
    }
  }
  return result;
}
