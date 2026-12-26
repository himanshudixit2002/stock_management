import 'package:intl/intl.dart';

import 'shop_clock.dart';

/// Shared, cached [DateFormat] instances.
///
/// Constructing a `DateFormat` parses its pattern, and screens were building
/// the same handful of patterns inside every `build`. `'dd MMM yyyy'` alone was
/// re-declared in ten files, so the display format drifted whenever one of them
/// was edited in isolation.
class AppDates {
  const AppDates._();

  static final Map<String, DateFormat> _cache = {};

  /// A cached formatter for [pattern]. Use the named getters below for the
  /// common patterns; this is for genuine one-offs.
  static DateFormat of(String pattern) =>
      _cache[pattern] ??= DateFormat(pattern);

  // No zero in front, for a day or an hour: "6 Dec, 4:56 PM" is how people write.
  // Half of the pages had "06 Dec" and "04:56 PM".

  /// `6 Mar 2025` — the app's default date display.
  static DateFormat get day => of('d MMM yyyy');

  /// `6 Mar 2025, 4:30 PM` — date with time of day.
  static DateFormat get dayTime => of('d MMM yyyy, h:mm a');

  /// `4:30 PM` — time of day alone.
  static DateFormat get time => of('h:mm a');

  /// `6 Mar` — compact axis/label form.
  static DateFormat get shortDay => of('d MMM');

  /// `2025-03-12` — a sortable grouping key, not for display.
  static DateFormat get isoDay => of('yyyy-MM-dd');

  /// Calendar days from today to [day]: 0 is today, below 0 is over.
  ///
  /// A day picked in the calendar is its midnight. Compared as a time it was
  /// over before the day had begun, so what was due today was already "late".
  static int daysUntil(DateTime day, {DateTime? now}) {
    final today = now ?? ShopClock.now();
    return DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  }

  static bool isOver(DateTime day, {DateTime? now}) =>
      daysUntil(day, now: now) < 0;
}
