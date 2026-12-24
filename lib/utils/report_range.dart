import 'date_formats.dart';

/// The days a report can be asked for with one tap.
enum ReportPreset {
  today('Today'),
  yesterday('Yesterday'),
  last7('7 days'),
  thisMonth('This month'),
  lastMonth('Last month'),
  last30('30 days'),
  last90('90 days'),
  thisYear('This year'),
  all('All time'),
  custom('Choose dates');

  const ReportPreset(this.label);
  final String label;
}

/// The days a report is about: whole days, by the calendar.
///
/// Every report used to work this out for itself. "7 days" went back seven days
/// and counted today as well, which is eight, and choosing dates ended at
/// midnight at the start of the last one, so that day was missing.
class ReportRange {
  const ReportRange._(this.preset, this.from, this.to, this._end);

  factory ReportRange.of(ReportPreset preset, {required DateTime now}) {
    final today = DateTime(now.year, now.month, now.day);
    DateTime day(int ago) => DateTime(today.year, today.month, today.day - ago);
    final tomorrow = day(-1);
    ReportRange running(DateTime from) =>
        ReportRange._(preset, from, tomorrow, now);
    return switch (preset) {
      ReportPreset.today => running(today),
      ReportPreset.yesterday => ReportRange._(preset, day(1), today, today),
      ReportPreset.last7 => running(day(6)),
      ReportPreset.last30 => running(day(29)),
      ReportPreset.last90 => running(day(89)),
      ReportPreset.thisMonth => running(DateTime(now.year, now.month)),
      ReportPreset.lastMonth => ReportRange._(
        preset,
        DateTime(now.year, now.month - 1),
        DateTime(now.year, now.month),
        DateTime(now.year, now.month),
      ),
      // April to March, as the taxman counts it.
      ReportPreset.thisYear => running(
        DateTime(now.month >= 4 ? now.year : now.year - 1, 4),
      ),
      ReportPreset.all || ReportPreset.custom => ReportRange._(
        ReportPreset.all,
        null,
        tomorrow,
        now,
      ),
    };
  }

  /// From the first to the last day, both counted in full.
  factory ReportRange.days(
    DateTime first,
    DateTime last, {
    required DateTime now,
  }) {
    final (a, b) = last.isBefore(first) ? (last, first) : (first, last);
    final to = DateTime(b.year, b.month, b.day + 1);
    return ReportRange._(
      ReportPreset.custom,
      DateTime(a.year, a.month, a.day),
      to,
      to.isAfter(now) ? now : to,
    );
  }

  final ReportPreset preset;

  /// The first moment, or null for everything there is.
  final DateTime? from;

  /// The first moment after the last day.
  final DateTime to;

  /// Where the records stop: now, while the period is still running.
  final DateTime _end;

  bool contains(DateTime at) =>
      (from == null || !at.isBefore(from!)) && at.isBefore(to);

  /// How many calendar days, or null for everything.
  int? get days => from == null ? null : daysBetween(from!, to);

  bool get isOneDay => days == 1;
  DateTime get lastDay => DateTime(to.year, to.month, to.day - 1);

  /// In UTC, where every day has 24 hours.
  static int daysBetween(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  /// The same stretch just before, to hold this one against. Null for
  /// everything.
  ///
  /// A period still running is held against the same part of the one before: at
  /// noon, today is compared with yesterday until noon. Against the whole of
  /// yesterday every morning would look like a bad day.
  ReportRange? get before {
    final start = from;
    if (start == null) return null;
    if (preset == ReportPreset.lastMonth) {
      return ReportRange._(
        ReportPreset.custom,
        DateTime(start.year, start.month - 1),
        start,
        start,
      );
    }
    if (preset == ReportPreset.thisMonth) {
      return _until(
        DateTime(start.year, start.month - 1),
        start,
        DateTime(start.year, start.month - 1, _end.day, _end.hour, _end.minute),
      );
    }
    if (preset == ReportPreset.thisYear) {
      return _until(
        DateTime(start.year - 1, 4),
        start,
        DateTime(_end.year - 1, _end.month, _end.day, _end.hour, _end.minute),
      );
    }
    final shift = days!;
    return _until(
      DateTime(start.year, start.month, start.day - shift),
      start,
      DateTime(
        _end.year,
        _end.month,
        _end.day - shift,
        _end.hour,
        _end.minute,
        _end.second,
      ),
    );
  }

  /// [stop] can run past [to], as 31 March does into a February of 28 days.
  static ReportRange _until(DateTime from, DateTime to, DateTime stop) {
    final end = stop.isAfter(to) ? to : stop;
    return ReportRange._(ReportPreset.custom, from, end, end);
  }

  /// `Today`, `7 days`, `3 Nov to 9 Nov`.
  String get label => switch (preset) {
    ReportPreset.custom => dates,
    _ => preset.label,
  };

  /// `18 Dec to 24 Dec`, or one day.
  String get dates {
    final start = from;
    if (start == null) return 'Everything so far';
    final f = AppDates.of(start.year == lastDay.year ? 'd MMM' : 'd MMM yyyy');
    return isOneDay
        ? AppDates.of('EEE, d MMM').format(start)
        : '${f.format(start)} to ${f.format(lastDay)}';
  }

  /// What the change is measured against, in words that follow a number.
  String get beforeLabel => switch (preset) {
    ReportPreset.today => 'than yesterday by this time',
    ReportPreset.yesterday => 'than the day before',
    ReportPreset.last7 => 'than the 7 days before',
    ReportPreset.last30 => 'than the 30 days before',
    ReportPreset.last90 => 'than the 90 days before',
    ReportPreset.thisMonth => 'than last month by this day',
    ReportPreset.lastMonth => 'than the month before',
    ReportPreset.thisYear => 'than last year by this day',
    ReportPreset.all => '',
    ReportPreset.custom =>
      isOneDay ? 'than the day before' : 'than the $days days before',
  };

  @override
  bool operator ==(Object other) =>
      other is ReportRange &&
      other.preset == preset &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(preset, from, to);
}
