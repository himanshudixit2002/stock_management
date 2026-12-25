import '../models/invoice_model.dart';

/// What a customer paid for one piece of a thing the last time.
class LastPrice {
  const LastPrice({
    required this.price,
    required this.on,
    this.discount = 0,
    this.usual,
    this.unit = '',
    this.gstInside = false,
  });

  /// As it stood on the bill, before [discount], which is in percent.
  final double price;
  final double discount;
  final DateTime on;

  /// What everybody else paid that day, when that was another price. Null on
  /// bills from before that was written down.
  final double? usual;
  final String unit;
  final bool gstInside;

  double get net => price * (1 - discount / 100);

  /// Whether it still stands. Somebody gave them this price while the thing cost
  /// [usualNow], and it costs that today. After a new price it is only good to
  /// know: nobody wants to sell at the price of last summer by mistake.
  bool standsAt(double usualNow) =>
      usual != null && (usual! - usualNow).abs() < 0.005;
}

/// Who mostly buys here on credit or by name, the likeliest first: whoever came
/// most often in the last [days], and of two the one who came last. Ids of
/// customers.
List<String> buyersOf(
  Iterable<InvoiceModel> bills, {
  int days = 60,
  DateTime? now,
}) {
  final from = (now ?? DateTime.now()).subtract(Duration(days: days));
  final times = <String, int>{};
  final last = <String, DateTime>{};
  for (final bill in bills) {
    final id = bill.customerId;
    if (id.isEmpty || !bill.isSales || bill.isDraft || bill.isCancelled) {
      continue;
    }
    if (bill.invoiceDate.isBefore(from)) continue;
    times[id] = (times[id] ?? 0) + 1;
    final before = last[id];
    if (before == null || bill.invoiceDate.isAfter(before)) {
      last[id] = bill.invoiceDate;
    }
  }
  return times.keys.toList()..sort((a, b) {
    final often = times[b]!.compareTo(times[a]!);
    return often != 0 ? often : last[b]!.compareTo(last[a]!);
  });
}

/// What a customer mostly takes and how they mostly pay, read from their bills.
///
/// The person who makes the bill knows it by heart. The page should not ask what
/// it could know as well.
class BuyerHabits {
  const BuyerHabits({
    this.last,
    this.often = const [],
    this.pieces = const {},
    this.prices = const {},
    this.paysAtOnce,
    this.way = '',
  });

  /// [customerId] is empty for somebody who only comes in. Then [often] is what
  /// the whole shop sells most, and nothing is known of prices and of paying.
  factory BuyerHabits.of(Iterable<InvoiceModel> bills, String customerId) {
    final theirs = [
      for (final bill in bills)
        if (bill.isSales &&
            !bill.isDraft &&
            !bill.isCancelled &&
            (customerId.isEmpty || bill.customerId == customerId))
          bill,
    ]..sort(_newestFirst);
    if (theirs.isEmpty) return const BuyerHabits();

    final seen = <String, int>{};
    for (final bill in theirs.take(customerId.isEmpty ? 200 : 20)) {
      // Ten of a thing on one bill are one time.
      for (final id in {for (final line in bill.items) line.productId}) {
        if (id.isNotEmpty) seen[id] = (seen[id] ?? 0) + 1;
      }
    }
    // Of two bought equally often the one that was bought last comes first: a map
    // keeps its order, and the newest bill was looked at first.
    final order = seen.keys.toList();
    final place = {for (final (i, id) in order.indexed) id: i};
    order.sort((a, b) {
      final times = seen[b]!.compareTo(seen[a]!);
      return times != 0 ? times : place[a]!.compareTo(place[b]!);
    });
    if (customerId.isEmpty) return BuyerHabits(often: order);

    final pieces = <String, int>{};
    final prices = <String, LastPrice>{};
    for (final bill in theirs) {
      final here = <String, int>{};
      for (final line in bill.items) {
        final id = line.productId;
        if (id.isEmpty || line.quantity <= 0) continue;
        here[id] = (here[id] ?? 0) + line.quantity;
        prices[id] ??= LastPrice(
          price: line.unitPrice,
          discount: line.discountPercent,
          on: bill.invoiceDate,
          usual: line.listPrice,
          unit: line.unit,
          gstInside: bill.taxInclusive,
        );
      }
      for (final MapEntry(key: id, value: many) in here.entries) {
        pieces[id] ??= many;
      }
    }

    final last = theirs.first;
    final atOnce = [
      for (final p in last.payments)
        if (_sameDay(p.date, last.invoiceDate)) p,
    ];
    final paid = atOnce.fold(0.0, (sum, p) => sum + p.amount);
    final paysAtOnce = last.grandTotal > 0 && paid >= last.grandTotal - 0.01;
    final ways = {for (final p in atOnce) p.method};
    return BuyerHabits(
      last: last,
      often: order,
      pieces: pieces,
      prices: prices,
      paysAtOnce: paysAtOnce,
      way: paysAtOnce && ways.length == 1 ? ways.single : '',
    );
  }

  /// Their last bill.
  final InvoiceModel? last;

  /// Ids of products, the most often bought first.
  final List<String> often;

  /// How many pieces of each they took the last time.
  final Map<String, int> pieces;

  /// What they paid for each the last time.
  final Map<String, LastPrice> prices;

  /// Whether the last bill was paid the day it was made. Null without one.
  final bool? paysAtOnce;

  /// How it was paid, when it was in one way.
  final String way;

  static int _newestFirst(InvoiceModel a, InvoiceModel b) {
    final day = b.invoiceDate.compareTo(a.invoiceDate);
    return day != 0 ? day : b.createdAt.compareTo(a.createdAt);
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
