import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/date_formats.dart';
import '../utils/parse_helpers.dart';
import 'money_move_model.dart';

/// One time the drawer was counted, and what there should have been.
class DrawerCount {
  const DrawerCount({
    required this.counted,
    required this.at,
    this.shouldBe,
    this.stays,
    this.by = '',
  });

  final double counted;
  final double? shouldBe;

  /// What was left in the drawer after it.
  final double? stays;
  final DateTime at;

  /// The name of whoever counted.
  final String by;

  static DrawerCount? fromMap(Object? map) =>
      map is! Map || map['counted'] is! num || map['at'] == null
      ? null
      : DrawerCount(
          counted: safeDouble(map['counted']),
          shouldBe: map['shouldBe'] is num ? safeDouble(map['shouldBe']) : null,
          stays: map['stays'] is num ? safeDouble(map['stays']) : null,
          at: safeTimestamp(map['at']),
          by: safeString(map['by']),
        );

  Map<String, dynamic> toMap() => {
    'counted': counted,
    'shouldBe': ?shouldBe,
    'stays': ?stays,
    'at': Timestamp.fromDate(at),
    'by': by,
  };
}

/// How one day ended: what the day was, what was counted, and what stays in the
/// drawer for tomorrow. Every part can be missing. A day nobody closed has no
/// such paper, and that is a normal day.
///
/// It is written in one piece and never read first, so that an evening without
/// internet can be closed too.
class DayClosing {
  const DayClosing({
    required this.day,
    this.closedAt,
    this.closedBy = '',
    this.closedByName = '',
    this.countedSince,
    this.start,
    this.counted,
    this.shouldBe,
    this.stays,
    this.lines = const [],
    this.pad = const {},
    this.notHere = const [],
    this.why = '',
    this.sold = 0,
    this.bills = 0,
    this.onCredit = 0,
    this.creditPeople = 0,
    this.ways = const {},
    this.bring = const [],
    this.note = '',
    this.earlier = const [],
  });

  /// Shifts, their locks and notes about cash are in the same collection.
  static const String idPrefix = 'day_';

  static String keyOf(DateTime day) => AppDates.isoDay.format(day);
  static String idOf(DateTime day) => '$idPrefix${keyOf(day)}';

  /// The day it is about, without its time. Closed after midnight, that is the
  /// day before [closedAt].
  final DateTime day;

  /// Null when there is only a [note] about the day, and nobody closed it.
  final DateTime? closedAt;
  final String closedBy;
  final String closedByName;

  /// When the drawer was counted the time before, and what was in it then.
  final DateTime? countedSince;
  final double? start;

  /// What was counted, or null when nobody counted this evening.
  final double? counted;

  /// What there should have been. Null at the very first count.
  final double? shouldBe;

  /// What was left in the drawer for the next morning.
  final double? stays;

  /// What [shouldBe] was made of.
  final List<DrawerLine> lines;
  final Map<int, int> pad;

  /// Cash that somebody said was not from this drawer, by its id.
  final List<String> notHere;

  /// What the difference was, in the words of the button that was tapped.
  final String why;

  final double sold;
  final int bills;
  final double onCredit;

  /// How many people took something on credit.
  final int creditPeople;

  /// What was paid today, by way of paying.
  final Map<String, double> ways;

  /// Small notes to bring in the morning, as `[10, 20]`.
  final List<int> bring;

  /// One line about the day: "Rain", "Fair".
  final String note;

  /// What was counted earlier on the same day.
  final List<DrawerCount> earlier;

  bool get isClosed => closedAt != null;
  bool get isCounted => counted != null;

  /// What was counted, less what there should have been: more than 0 is too
  /// much. Null when one of them is not known.
  double? get gap => counted == null || shouldBe == null
      ? null
      : ((counted! - shouldBe!) * 100).roundToDouble() / 100;

  /// The same paper with what the bills of the day say now. A bill that was made
  /// after closing, or taken back later, is in it.
  DayClosing withFacts({
    required double sold,
    required int bills,
    required double onCredit,
    required int creditPeople,
    required Map<String, double> ways,
  }) => DayClosing(
    day: day,
    closedAt: closedAt,
    closedBy: closedBy,
    closedByName: closedByName,
    countedSince: countedSince,
    start: start,
    counted: counted,
    shouldBe: shouldBe,
    stays: stays,
    lines: lines,
    pad: pad,
    notHere: notHere,
    why: why,
    sold: sold,
    bills: bills,
    onCredit: onCredit,
    creditPeople: creditPeople,
    ways: ways,
    bring: bring,
    note: note,
    earlier: earlier,
  );

  /// This count, to be kept beside the next one of the same day.
  DrawerCount? get asEarlier => switch ((counted, closedAt)) {
    (final counted?, final at?) => DrawerCount(
      counted: counted,
      shouldBe: shouldBe,
      stays: stays,
      at: at,
      by: closedByName,
    ),
    _ => null,
  };

  static DayClosing? fromMap(Map<String, dynamic> map) {
    final day = DateTime.tryParse(safeString(map['day']));
    if (day == null) return null;
    double? number(String key) => map[key] is num ? safeDouble(map[key]) : null;
    DateTime? time(String key) =>
        map[key] == null ? null : safeTimestamp(map[key]);
    final earlier = map['earlier'], bring = map['bring'];
    final notHere = map['notHere'], ways = map['ways'];
    return DayClosing(
      day: day,
      closedAt: time('closedAt'),
      closedBy: safeString(map['closedBy']),
      closedByName: safeString(map['closedByName']),
      countedSince: time('countedSince'),
      start: number('start'),
      counted: number('counted'),
      shouldBe: number('shouldBe'),
      stays: number('stays'),
      lines: DrawerLine.listFrom(map['lines']),
      pad: padFrom(map['pad']),
      notHere: [
        if (notHere is List)
          for (final id in notHere) '$id',
      ],
      why: safeString(map['why']),
      sold: safeDouble(map['sold']),
      bills: safeInt(map['bills']),
      onCredit: safeDouble(map['onCredit']),
      creditPeople: safeInt(map['creditPeople']),
      ways: {
        if (ways is Map)
          for (final MapEntry(:key, :value) in ways.entries)
            '$key': safeDouble(value),
      },
      bring: [
        if (bring is List)
          for (final note in bring)
            if (note is num) note.toInt(),
      ],
      note: safeString(map['note']),
      earlier: [
        if (earlier is List)
          for (final count in earlier) ?DrawerCount.fromMap(count),
      ],
    );
  }

  Map<String, dynamic> toMap() => {
    'docType': 'day',
    'day': keyOf(day),
    if (closedAt != null) 'closedAt': Timestamp.fromDate(closedAt!),
    'closedBy': closedBy,
    'closedByName': closedByName,
    if (countedSince != null) 'countedSince': Timestamp.fromDate(countedSince!),
    'start': ?start,
    'counted': ?counted,
    'shouldBe': ?shouldBe,
    'stays': ?stays,
    if (lines.isNotEmpty) 'lines': [for (final l in lines) l.toMap()],
    if (pad.isNotEmpty) 'pad': padToMap(pad),
    if (notHere.isNotEmpty) 'notHere': notHere,
    if (why.isNotEmpty) 'why': why,
    'sold': sold,
    'bills': bills,
    'onCredit': onCredit,
    'creditPeople': creditPeople,
    'ways': ways,
    'bring': bring,
    if (note.isNotEmpty) 'note': note,
    if (earlier.isNotEmpty) 'earlier': [for (final c in earlier) c.toMap()],
  };
}
