import 'dart:math' as math;

import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import 'date_formats.dart';

/// What was left of [product] at the end of each of the last [window] days,
/// oldest first, walked back from what is there now.
///
/// [history] is its own, in any order. Empty when a change of unknown size is
/// in the way, because a made-up picture is worse than none.
List<int> stockLevels(
  ProductModel product,
  Iterable<StockTransactionModel> history, {
  required DateTime now,
  int window = 30,
}) {
  int daysAgo(DateTime day) => -AppDates.daysUntil(day, now: now);

  final convertedAt = product.unitsConvertedAt;
  final change = List<int>.filled(window, 0);
  StockTransactionModel? first;
  // What was there before the first row, walked back over all of them.
  int? before = product.quantity;
  for (final t in history) {
    if (first == null || t.date.isBefore(first.date)) first = t;
    // Counted in another unit back then: "5" was five boxes.
    final step = convertedAt != null && t.date.isBefore(convertedAt)
        ? null
        : t.signedEffect;
    before = before == null || step == null ? null : before - step;
    final ago = daysAgo(t.date);
    if (ago >= window) continue;
    if (step == null) return const [];
    change[math.max(0, ago)] += step;
  }
  // The days before it was there are not an empty shelf. It had some from the
  // day it was added, unless its first stock came later.
  final began =
      first != null &&
          first.type == TransactionType.stockIn &&
          before == 0 &&
          first.date.isAfter(product.createdAt)
      ? first.date
      : product.createdAt;
  final levels = <int>[];
  var level = product.quantity;
  for (var ago = 0; ago < (daysAgo(began) + 1).clamp(1, window); ago++) {
    levels.add(math.max(0, level));
    level -= change[ago];
  }
  return levels.reversed.toList();
}
