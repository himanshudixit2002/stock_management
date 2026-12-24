import 'dart:math' as math;

import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';

/// How fast a product goes out, worked out from its stock history.
class ProductPace {
  const ProductPace({
    required this.out,
    required this.days,
    required this.left,
    required this.levels,
    this.lastIn,
    this.lastOut,
  });

  /// [history] is the product's own, in any order.
  factory ProductPace.of(
    ProductModel product,
    Iterable<StockTransactionModel> history, {
    required DateTime now,
    int window = 30,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final from = today.subtract(Duration(days: window - 1));
    final convertedAt = product.unitsConvertedAt;
    var out = 0;
    StockTransactionModel? first;
    DateTime? lastIn;
    DateTime? lastOut;
    // Change per day, so the level can be walked back from today's stock.
    final change = List<int>.filled(window, 0);
    var known = true;
    // What was there before the first row, walked back over all of them.
    int? before = product.quantity;
    for (final t in history) {
      if (first == null || t.date.isBefore(first.date)) first = t;
      if (t.type == TransactionType.stockIn &&
          !t.isUndo &&
          (lastIn == null || t.date.isAfter(lastIn))) {
        lastIn = t.date;
      }
      if (t.type == TransactionType.stockOut &&
          !t.isUndo &&
          (lastOut == null || t.date.isAfter(lastOut))) {
        lastOut = t.date;
      }
      final step = convertedAt != null && t.date.isBefore(convertedAt)
          ? null
          : t.signedEffect;
      before = before == null || step == null ? null : before - step;
      if (t.date.isBefore(from)) continue;
      // Counted in another unit back then: "5" was five boxes.
      final oldUnit = convertedAt != null && t.date.isBefore(convertedAt);
      if (!oldUnit) out += t.wentOut;
      final effect = t.signedEffect;
      if (effect == null || oldUnit) {
        known = false;
        continue;
      }
      final day = DateTime(t.date.year, t.date.month, t.date.day);
      final index = day.difference(from).inHours ~/ 24;
      change[index.clamp(0, window - 1)] += effect;
    }
    final levels = List<int>.filled(window, 0);
    var level = product.quantity;
    for (var i = window - 1; i >= 0; i--) {
      levels[i] = math.max(0, level);
      level -= change[i];
    }
    // A product that came last week has not had thirty days to sell. If the
    // first stock ever came then, that is the day; otherwise it had some from
    // the day it was added.
    final began =
        first != null &&
            first.type == TransactionType.stockIn &&
            before == 0 &&
            first.date.isAfter(product.createdAt)
        ? first.date
        : product.createdAt;
    final age =
        today.difference(DateTime(began.year, began.month, began.day)).inDays +
        1;
    return ProductPace(
      // Taking back something older than the window must not leave a debt.
      out: math.max(0, out),
      days: age.clamp(1, window),
      left: product.availableQuantity,
      // From the day it was there: the days before are not "empty shelf".
      levels: known ? levels.sublist(window - age.clamp(1, window)) : const [],
      lastIn: lastIn,
      lastOut: lastOut,
    );
  }

  /// How many went out in the last [days].
  final int out;
  final int days;
  final int left;

  /// Stock at the end of each day, oldest first. Empty when the history has a
  /// change of unknown size, because a made-up line is worse than none.
  final List<int> levels;

  /// Too few days to say how it sells.
  bool get isNew => days < 3;
  final DateTime? lastIn;
  final DateTime? lastOut;

  double get perDay => out / days;

  /// Days until it runs out at this speed, or null when it does not sell or a
  /// few days say too little.
  int? get daysLeft =>
      out == 0 || days < 3 || left <= 0 ? null : (left / perDay).floor();

  /// "about 2 a day", "about 3 a week", "about 1 a month".
  String get speed {
    if (isNew) return out == 0 ? 'Nothing yet, it is new' : '$out so far';
    if (out == 0) return 'None went out in $days days';
    if (perDay >= 0.95) return 'About ${perDay.round()} a day';
    final week = perDay * 7;
    if (week >= 0.95) return 'About ${week.round()} a week';
    return 'About ${math.max(1, (perDay * 30).round())} a month';
  }

  /// How long it lasts, in words, or null when nobody can say.
  String? get lasts {
    final d = daysLeft;
    if (d == null) return null;
    if (d < 1) return 'Ends today';
    if (d == 1) return 'Ends in about 1 day';
    if (d < 60) return 'Ends in about $d days';
    if (d < 365) return 'Lasts about ${(d / 30).round()} months';
    return 'Lasts more than a year';
  }
}

/// How much of each product went out in the last [days], for sorting a list by
/// what sells.
Map<String, int> soldLately(
  Iterable<StockTransactionModel> transactions, {
  required DateTime now,
  int days = 30,
}) {
  final from = now.subtract(Duration(days: days));
  final sold = <String, int>{};
  for (final t in transactions) {
    if (t.wentOut == 0 || t.date.isBefore(from)) continue;
    sold[t.productId] = (sold[t.productId] ?? 0) + t.wentOut;
  }
  return sold;
}
