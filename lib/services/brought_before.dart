import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/name_order.dart';

/// One product, as this supplier brought it the last time.
class BroughtBefore {
  const BroughtBefore({
    required this.product,
    this.pieces = 0,
    this.day,
    this.times = 0,
  });

  final ProductModel product;

  /// Pieces the last time, 0 when nobody has written that down yet.
  final int pieces;
  final DateTime? day;

  /// In how many deliveries it was.
  final int times;
}

/// What [vendorId] usually brings, the most usual first.
///
/// From the history of the stock, and from products that name this supplier. A
/// kirana buys the same thirty things from the same eight people: knowing them
/// turns typing a delivery into ticking it off.
List<BroughtBefore> broughtBefore(
  String vendorId, {
  required Iterable<StockTransactionModel> history,
  required Iterable<ProductModel> products,
}) {
  if (vendorId.isEmpty) return const [];
  // Deliveries from before they had an id were one row for each thing, on a day.
  final deliveries = <String, Map<String, (DateTime, int)>>{};
  for (final t in history) {
    if (t.vendorId != vendorId ||
        t.type != TransactionType.stockIn ||
        t.isUndo) {
      continue;
    }
    final day = DateTime(t.date.year, t.date.month, t.date.day);
    final key = t.deliveryId.isEmpty ? '$day' : t.deliveryId;
    final of = deliveries.putIfAbsent(t.productId, () => {});
    final (date, pieces) = of[key] ?? (t.date, 0);
    of[key] = (date.isAfter(t.date) ? date : t.date, pieces + t.quantity);
  }
  final result = <BroughtBefore>[];
  for (final product in products) {
    final of = deliveries[product.id];
    if (of == null) {
      if (product.preferredVendorId == vendorId ||
          product.lastVendorId == vendorId ||
          product.vendorPrices.containsKey(vendorId)) {
        result.add(BroughtBefore(product: product));
      }
      continue;
    }
    final (day, pieces) = of.values.reduce(
      (a, b) => b.$1.isAfter(a.$1) ? b : a,
    );
    result.add(
      BroughtBefore(
        product: product,
        // Counted in another unit since, the old number means something else.
        pieces: product.unitsConvertedAfter(day) ? 0 : pieces,
        day: day,
        times: of.length,
      ),
    );
  }
  return result..sort((a, b) {
    final often = b.times.compareTo(a.times);
    if (often != 0) return often;
    final (x, y) = (a.day, b.day);
    if (x != null && y != null && x != y) return y.compareTo(x);
    return compareNames(a.product.name, b.product.name);
  });
}

/// Who probably stands at the door, the likeliest first.
///
/// Salespeople come on fixed days, so somebody who mostly comes on Tuesdays is
/// first on a Tuesday. Whoever was here today already steps back a little, but
/// not to the end: something is always forgotten and put in a minute later.
List<String> likelySuppliers(
  Iterable<StockTransactionModel> history, {
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final visits = <String, Set<DateTime>>{};
  for (final t in history) {
    if (t.vendorId.isEmpty ||
        t.type != TransactionType.stockIn ||
        t.isUndo ||
        now.difference(t.date).inDays > 90) {
      continue;
    }
    visits
        .putIfAbsent(t.vendorId, () => {})
        .add(DateTime(t.date.year, t.date.month, t.date.day));
  }
  double score(Set<DateTime> days) {
    var sum = 0.0;
    for (final day in days) {
      // A visit three weeks ago says half as much as one yesterday.
      final age = today.difference(day).inDays;
      sum += (day.weekday == today.weekday ? 3 : 1) * 21 / (21 + age);
    }
    return days.contains(today) ? sum / 3 : sum;
  }

  final scores = {
    for (final MapEntry(:key, :value) in visits.entries) key: score(value),
  };
  return scores.keys.toList()..sort((a, b) {
    final order = scores[b]!.compareTo(scores[a]!);
    return order != 0 ? order : a.compareTo(b);
  });
}
