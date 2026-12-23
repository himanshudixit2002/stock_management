import 'dart:math';

import '../models/stock_transaction_model.dart';

/// The days a report is about, what to hold them against, and the sales a
/// forecast can go by.
///
/// Four screens each worked this out for themselves and took "All Time" to be
/// thirty days: a year of sales read as a month's, so everything was about to
/// run out and sales had always just doubled.
class ReportPeriod {
  ReportPeriod({
    required this.current,
    required List<StockTransactionModel> all,
    required DateTime? start,
    required DateTime? end,
    required bool truncated,
    DateTime? now,
  }) : isAllTime = start == null {
    final today = now ?? DateTime.now();
    final until = end ?? today;

    // Older rows are left out of a very busy shop's list, and what is not
    // loaded must not be read as "nothing was sold".
    DateTime? loadedFrom;
    if (truncated) {
      for (final t in all) {
        if (loadedFrom == null || t.date.isBefore(loadedFrom)) {
          loadedFrom = t.date;
        }
      }
    }

    before = _daysBefore(all, start, until, loadedFrom);

    final chosen = start == null ? 0 : until.difference(start).inDays.abs();
    if (chosen >= shortestPace) {
      pace = current;
      paceDays = chosen;
    } else {
      final from = today.subtract(const Duration(days: usualPace));
      pace = [
        for (final t in all)
          if (!t.date.isBefore(from) && !t.date.isAfter(today)) t,
      ];
      paceDays = loadedFrom != null && loadedFrom.isAfter(from)
          ? max(today.difference(loadedFrom).inDays, 1)
          : usualPace;
    }
  }

  static const int shortestPace = 7;
  static const int usualPace = 30;

  final List<StockTransactionModel> current;
  final bool isAllTime;

  /// The same number of days just before. Null when there is no "before":
  /// everything is on screen already, or those days are not loaded.
  late final List<StockTransactionModel>? before;

  /// What sells per day is read off these. One day is too few to go by and all
  /// time too many, so both use the last [usualPace] days.
  late final List<StockTransactionModel> pace;
  late final int paceDays;

  static List<StockTransactionModel>? _daysBefore(
    List<StockTransactionModel> all,
    DateTime? start,
    DateTime until,
    DateTime? loadedFrom,
  ) {
    if (start == null) return null;
    final last = start.subtract(const Duration(days: 1));
    final first = last.subtract(until.difference(start));
    final from = DateTime(first.year, first.month, first.day);
    final to = DateTime(last.year, last.month, last.day + 1);
    if (loadedFrom != null && loadedFrom.isAfter(from)) return null;
    return [
      for (final t in all)
        if (!t.date.isBefore(from) && t.date.isBefore(to)) t,
    ];
  }
}
