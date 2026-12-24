import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/report_range.dart';

void main() {
  final now = DateTime(2026, 12, 24, 11, 30);
  ReportRange of(ReportPreset p) => ReportRange.of(p, now: now);

  test('seven days are seven, today counted', () {
    final r = of(ReportPreset.last7);
    expect(r.days, 7);
    expect(r.from, DateTime(2026, 12, 18));
    expect(r.contains(DateTime(2026, 12, 18)), isTrue);
    expect(r.contains(DateTime(2026, 12, 17, 23, 59, 59)), isFalse);
    expect(r.contains(DateTime(2026, 12, 24, 23, 59)), isTrue);
    expect(of(ReportPreset.last30).days, 30);
    expect(of(ReportPreset.last90).days, 90);
  });

  test('dates that are chosen include all of the last day', () {
    final r = ReportRange.days(
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 5),
      now: now,
    );
    expect(r.days, 5);
    expect(r.contains(DateTime(2026, 12, 5, 21, 15)), isTrue);
    expect(r.contains(DateTime(2026, 12, 6)), isFalse);
    expect(r.dates, '1 Dec to 5 Dec');
    // Chosen the wrong way round, it is the same five days.
    expect(
      ReportRange.days(DateTime(2026, 12, 5), DateTime(2026, 12, 1), now: now),
      r,
    );
  });

  test('a day that is still going is held against the same hours', () {
    final before = of(ReportPreset.today).before!;
    expect(before.contains(DateTime(2026, 12, 23, 11, 29)), isTrue);
    expect(before.contains(DateTime(2026, 12, 23, 11, 31)), isFalse);
    // A day that is over is held against a whole one.
    final whole = of(ReportPreset.yesterday).before!;
    expect(whole.contains(DateTime(2026, 12, 22, 23, 59)), isTrue);
    expect(whole.contains(DateTime(2026, 12, 23)), isFalse);
  });

  test('the days before are as many, and touch', () {
    for (final p in [
      ReportPreset.last7,
      ReportPreset.last30,
      ReportPreset.last90,
    ]) {
      final r = of(p);
      final b = r.before!;
      expect(
        b.from,
        DateTime(r.from!.year, r.from!.month, r.from!.day - r.days!),
      );
      expect(b.contains(r.from!), isFalse);
    }
  });

  test('this month is held against the same days of the last', () {
    final r = of(ReportPreset.thisMonth);
    expect(r.from, DateTime(2026, 12));
    final b = r.before!;
    expect(b.from, DateTime(2026, 11));
    expect(b.contains(DateTime(2026, 11, 24, 11)), isTrue);
    expect(b.contains(DateTime(2026, 11, 25)), isFalse);
  });

  test('the 31st does not spill into the month it is held against', () {
    final r = ReportRange.of(
      ReportPreset.thisMonth,
      now: DateTime(2026, 3, 31, 12),
    );
    final b = r.before!;
    expect(b.from, DateTime(2026, 2));
    expect(b.contains(DateTime(2026, 2, 28, 23)), isTrue);
    expect(b.contains(DateTime(2026, 3)), isFalse);
  });

  test('last month is whole, across the new year too', () {
    final r = ReportRange.of(ReportPreset.lastMonth, now: DateTime(2027, 1, 9));
    expect(r.from, DateTime(2026, 12));
    expect(r.to, DateTime(2027));
    expect(r.before!.from, DateTime(2026, 11));
  });

  test('the year starts in April', () {
    expect(of(ReportPreset.thisYear).from, DateTime(2026, 4));
    expect(
      ReportRange.of(ReportPreset.thisYear, now: DateTime(2027, 2)).from,
      DateTime(2026, 4),
    );
  });

  test('everything has no days before', () {
    final r = of(ReportPreset.all);
    expect(r.from, isNull);
    expect(r.before, isNull);
    expect(r.contains(DateTime(2001)), isTrue);
  });

  test('nothing is counted in two presets as it should not be', () {
    final at = DateTime(2026, 12, 23, 20);
    expect(of(ReportPreset.today).contains(at), isFalse);
    expect(of(ReportPreset.yesterday).contains(at), isTrue);
  });
}
