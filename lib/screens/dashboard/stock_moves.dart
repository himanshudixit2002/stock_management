import 'dart:math' as math;

import '../../models/stock_transaction_model.dart';
import '../../utils/date_formats.dart';
import '../../utils/goods_count.dart';
import '../stock/stock_words.dart';

/// How much each kind of change moved on each day, as `2026-12-25`. [fair] says
/// how much one change is: a kilo is one, however it is counted.
Map<String, Map<TransactionType, double>> movesByDay(
  Iterable<StockTransactionModel> changes,
  double Function(StockTransactionModel change) fair,
) {
  final out = <String, Map<TransactionType, double>>{};
  for (final change in changes) {
    final day = out[AppDates.isoDay.format(change.date)] ??= {};
    day[change.type] = (day[change.type] ?? 0) + fair(change);
  }
  return out;
}

/// What came in, went out and was damaged on one day, or in one week.
class MovedBar {
  const MovedBar({
    required this.first,
    required this.last,
    required this.came,
    required this.went,
    required this.damaged,
  });

  factory MovedBar._between(
    Map<String, Map<TransactionType, num>> byDay,
    DateTime first,
    DateTime last,
  ) {
    var (came, went, damaged) = (0.0, 0.0, 0.0);
    for (
      var day = first;
      !day.isAfter(last);
      day = DateTime(day.year, day.month, day.day + 1)
    ) {
      final moved = byDay[AppDates.isoDay.format(day)];
      came += moved?[TransactionType.stockIn] ?? 0;
      went += moved?[TransactionType.stockOut] ?? 0;
      damaged += moved?[TransactionType.damage] ?? 0;
    }
    return MovedBar(
      first: first,
      last: last,
      came: roundCount(came),
      went: roundCount(went),
      damaged: roundCount(damaged),
    );
  }

  /// All of [bars] as one.
  factory MovedBar.total(List<MovedBar> bars) => MovedBar(
    first: bars.first.first,
    last: bars.last.last,
    came: bars.fold(0, (sum, bar) => sum + bar.came),
    went: bars.fold(0, (sum, bar) => sum + bar.went),
    damaged: bars.fold(0, (sum, bar) => sum + bar.damaged),
  );

  /// The last [days] days, the oldest first: a bar for each day of up to a
  /// month, for each week of more. Weeks end today, so the newest is a full one.
  ///
  /// [byDay] is what [movesByDay] gives.
  static List<MovedBar> of(
    Map<String, Map<TransactionType, num>> byDay, {
    required int days,
    required DateTime now,
  }) {
    DateTime before(int ago) => DateTime(now.year, now.month, now.day - ago);
    final step = days > 31 ? 7 : 1;
    return [
      for (var ago = (days - 1) ~/ step * step; ago >= 0; ago -= step)
        MovedBar._between(
          byDay,
          before(math.min(ago + step, days) - 1),
          before(ago),
        ),
    ];
  }

  final DateTime first;
  final DateTime last;
  final int came;
  final int went;
  final int damaged;

  bool get isDay => first == last;
  bool get isEmpty => came + went + damaged == 0;

  /// "Wednesday, 23 Dec", or "11 Dec to 17 Dec".
  String get name {
    if (isDay) return AppDates.of('EEEE, d MMM').format(first);
    final day = AppDates.of('d MMM');
    return '${day.format(first)} to ${day.format(last)}';
  }

  /// "24 came in, 163 went out", leaving out what there was none of.
  String get words => [
    if (came > 0) '$came came in',
    if (went > 0) '$went went out',
    if (damaged > 0) '$damaged damaged',
  ].join(', ');
}

/// How much of one product came in, or went out.
class MovedProduct {
  const MovedProduct(this.productId, this.name, this.count, this.pieces);

  final String productId;
  final String name;

  /// In the unit of the product, and as something to compare: see `fairCount`.
  final int count;
  final double pieces;

  /// The products of which the most moved this way, by [type], in the last
  /// [days] days. The most of all first.
  static List<MovedProduct> most(
    Iterable<StockTransactionModel> changes, {
    required TransactionType type,
    required int days,
    required DateTime now,
    double Function(StockTransactionModel change)? fair,
    int show = 10,
  }) {
    final from = DateTime(now.year, now.month, now.day - days + 1);
    final until = DateTime(now.year, now.month, now.day + 1);
    final sums = <String, MovedProduct>{};
    for (final change in changes) {
      if (change.type != type ||
          change.date.isBefore(from) ||
          !change.date.isBefore(until)) {
        continue;
      }
      final id = change.productId;
      final key = id.isEmpty ? change.productName : id;
      final before = sums[key];
      sums[key] = MovedProduct(
        id,
        before?.name ?? change.productTitle,
        (before?.count ?? 0) + change.quantity,
        (before?.pieces ?? 0) +
            (fair?.call(change) ?? change.quantity.toDouble()),
      );
    }
    final rows = [
      for (final sum in sums.values)
        if (sum.count > 0) sum,
    ]..sort((a, b) => b.pieces.compareTo(a.pieces));
    return rows.take(show).toList();
  }
}
