import 'dart:math' as math;

import '../models/day_closing_model.dart';
import '../models/invoice_model.dart';
import '../models/pos_cart.dart' show roundMoney;
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import 'cash_gap.dart';
import 'day_book_service.dart';
import 'shop_money.dart';

/// Until this hour the evening before is not over: somebody who counts at half
/// past midnight counts for yesterday.
const int nightEnds = 4;

/// The day "Close the day" is about at [now].
DateTime dayToClose(DateTime now) =>
    DateTime(now.year, now.month, now.day - (now.hour < nightEnds ? 1 : 0));

/// From when on the shop thinks of closing, in minutes after midnight.
///
/// Learned from the last bill of each of the last two weeks, and half an hour
/// before it: no setting, and right for a tea stall and for a chemist. Seven in
/// the evening while there is too little to learn from.
int closingFrom(Iterable<InvoiceModel> bills, {required DateTime now}) {
  const usual = 19 * 60;
  final today = DateTime(now.year, now.month, now.day);
  final first = DateTime(now.year, now.month, now.day - 14);
  final last = <DateTime, int>{};
  for (final bill in bills) {
    final at = bill.invoiceDate;
    if (!bill.isSales || bill.isDraft || bill.isCancelled) continue;
    // A bill that was typed in later has a day and no hour.
    if (at.hour + at.minute + at.second == 0) continue;
    // What is sold after midnight belongs to the evening before.
    final day = dayToClose(at);
    if (day.isBefore(first) || !day.isBefore(today)) continue;
    final minute =
        at.hour * 60 + at.minute + (at.hour < nightEnds ? 24 * 60 : 0);
    last[day] = math.max(last[day] ?? 0, minute);
  }
  if (last.length < 3) return usual;
  final evenings = last.values.toList()..sort();
  // The middle one: a single evening that ran late does not move it.
  final middle = evenings[evenings.length ~/ 2] - 30;
  return middle.clamp(12 * 60, 23 * 60 + 30);
}

/// Whether it is time to offer "Close the day".
bool isEvening(DateTime now, int closingFrom) =>
    now.hour < nightEnds || now.hour * 60 + now.minute >= closingFrom;

/// Small notes of which few are left, to bring in the morning.
///
/// Few is less than half of what was there on other evenings, and never more than
/// that says: without counts to compare, less than five.
List<int> notesToBring(
  Map<int, int> pad, {
  Iterable<DayClosing> before = const [],
}) {
  if (pad.isEmpty) return const [];
  final counted = [
    for (final c in before)
      if (c.pad.isNotEmpty) c.pad,
  ].take(10).toList();
  return [
    for (final note in const [10, 20, 50])
      if ((pad[note] ?? 0) <
          (counted.length < 3
              ? 5
              : counted.fold(0, (sum, p) => sum + (p[note] ?? 0)) /
                    counted.length /
                    2))
        note,
  ];
}

/// What one day came to, for its card.
class DayFacts {
  const DayFacts._({
    required this.sold,
    required this.bills,
    required this.credit,
    required this.ways,
    required this.goods,
  });

  factory DayFacts.of(
    DateTime day, {
    required Iterable<InvoiceModel> bills,
    required Iterable<MoneyMove> money,
  }) {
    var sold = 0.0;
    var count = 0;
    final credit = <InvoiceModel>[];
    final goods = <String>{};
    for (final bill in bills) {
      if (bill.isDraft || bill.isCancelled) continue;
      if (!bill.isSales && !bill.isCreditNote) continue;
      if (!_isOn(day, bill.invoiceDate)) continue;
      if (bill.isCreditNote) {
        sold -= bill.grandTotal;
        continue;
      }
      count++;
      sold += bill.grandTotal;
      if (bill.outstanding > .5) credit.add(bill);
      for (final item in bill.items) {
        goods.add(item.productName);
      }
    }
    return DayFacts._(
      sold: roundMoney(sold),
      bills: count,
      credit: credit..sort((a, b) => b.outstanding.compareTo(a.outstanding)),
      ways: takenByWay(money.where((m) => _isOn(day, m.at))),
      goods: goods.toList(),
    );
  }

  /// Less what came back.
  final double sold;
  final int bills;

  /// Bills of the day with something left to pay, the most first.
  final List<InvoiceModel> credit;

  /// What was paid on that day, old credit too.
  final Map<String, double> ways;

  /// The names of what was sold.
  final List<String> goods;

  double get onCredit =>
      roundMoney(credit.fold(0.0, (sum, b) => sum + b.outstanding));

  /// One person with three bills is one.
  int get creditPeople => {
    for (final b in credit) b.customerId.isEmpty ? b.id : b.customerId,
  }.length;
}

bool _isOn(DateTime day, DateTime at) =>
    at.year == day.year && at.month == day.month && at.day == day.day;

/// Bills of the day that were made after it was closed: how many, and their sum.
(int, double) soldAfter(DayClosing closing, Iterable<InvoiceModel> bills) {
  final at = closing.closedAt;
  if (at == null) return (0, 0);
  var count = 0;
  var sum = 0.0;
  for (final b in bills) {
    if (!b.isSales || b.isDraft || b.isCancelled) continue;
    if (!_isOn(closing.day, b.invoiceDate) || !b.invoiceDate.isAfter(at)) {
      continue;
    }
    count++;
    sum += b.grandTotal;
  }
  return (count, roundMoney(sum));
}

/// What came back after the day was closed, in money.
double cameBackAfter(DayClosing closing, Iterable<InvoiceModel> bills) {
  final at = closing.closedAt;
  if (at == null) return 0;
  return roundMoney(
    [
      for (final b in bills)
        if (b.isCreditNote &&
            !b.isDraft &&
            !b.isCancelled &&
            _isOn(closing.day, b.invoiceDate) &&
            b.invoiceDate.isAfter(at))
          b.grandTotal,
    ].fold(0.0, (sum, one) => sum + one),
  );
}

/// How much could stay for tomorrow: what stayed last time, and round sums that
/// are there.
List<double> staysToOffer(double counted, {double? last}) => {
  if (last != null && last > 0 && last <= counted) last,
  for (final sum in const [500.0, 1000.0, 2000.0, 5000.0])
    if (sum < counted) sum,
}.take(4).toList();

/// The day on one card, line by line: what goes to the family. [hindi] is for a
/// message, in the letters people type on WhatsApp.
///
/// Never the profit. The card is held out to be read, and it is sent on.
List<String> dayCard(
  DayClosing day, {
  required String symbol,
  bool isToday = true,
  bool hindi = false,
}) {
  // Nobody tells their family about 2 paise.
  String money(num v) => Money.short(symbol, v.round());
  final gap = day.gap;
  final paid = [
    for (final way in DayBookService.standardAccounts)
      if ((day.ways[way] ?? 0) > 0)
        '${DayBookService.accountLabel(way)} ${money(day.ways[way]!)}',
  ].join(', ');
  final sold = money(day.sold);
  final people = switch (day.creditPeople) {
    0 => '',
    1 => hindi ? ' (1 aadmi)' : ' (1 person)',
    final n => hindi ? ' ($n log)' : ' ($n people)',
  };
  String cash(double counted) {
    if (gap == null) return money(counted);
    if (isRight(gap)) return hindi ? 'sahi' : 'right';
    final off = money(gap.abs());
    return gap < 0
        ? '$off ${hindi ? 'kam' : 'short'}'
        : '$off ${hindi ? 'zyada' : 'too much'}';
  }

  return [
    if (day.bills == 0)
      hindi
          ? 'Aaj koi bill nahi'
          : isToday
          ? 'No bills today'
          : 'No bills'
    else
      hindi
          ? 'Bikri $sold (${day.bills} bill)'
          : 'Sold $sold (${day.bills == 1 ? '1 bill' : '${day.bills} bills'})',
    if (paid.isNotEmpty) '${hindi ? 'Mila' : 'Received'}: $paid',
    if (day.onCredit > .5)
      '${hindi ? 'Udhaar' : 'On credit'}: ${money(day.onCredit)}$people',
    if (day.counted case final counted?)
      '${hindi ? 'Cash gina' : 'Cash counted'}: ${cash(counted)}',
    if (day.note.isNotEmpty) day.note,
    if (day.bring.isNotEmpty)
      hindi
          ? 'Kal ${_joined(symbol, day.bring, 'aur')} ke note lane hain'
          : 'Tomorrow: bring ${notesInWords(symbol, day.bring)}',
  ];
}

/// `₹10 and ₹20 notes`.
String notesInWords(String symbol, List<int> notes) =>
    '${_joined(symbol, notes, 'and')} notes';

String _joined(String symbol, List<int> notes, String and) {
  final names = [for (final note in notes) Money.short(symbol, note)];
  return names.length < 2
      ? names.join()
      : '${names.take(names.length - 1).join(', ')} $and ${names.last}';
}

/// The card as a message, with the name of the shop over it.
String dayMessage(
  DayClosing day, {
  required String shop,
  required String symbol,
  bool hindi = false,
}) => [
  if (shop.trim().isNotEmpty) '*${shop.trim()}*',
  AppDates.of('EEE, d MMM').format(day.day),
  '',
  ...dayCard(day, symbol: symbol, hindi: hindi),
].join('\n');

/// The card as somebody would say it: in Hindi in its own letters, because a
/// Hindi voice cannot read the ones people type.
String daySpoken(DayClosing day, {required String shop, bool hindi = false}) {
  // A voice reads "18,240" better without a sign before it.
  String rupees(num v) =>
      '${Money.short('₹', v.round()).replaceAll('₹', '')} '
      '${hindi ? 'रुपये' : 'rupees'}';
  final gap = day.gap;
  if (hindi) {
    return [
      day.bills == 0
          ? 'आज कोई बिल नहीं बना।'
          : 'आज की बिक्री ${rupees(day.sold)}, ${day.bills} बिल।',
      if (day.onCredit > .5) '${rupees(day.onCredit)} उधार।',
      if (gap != null)
        isRight(gap)
            ? 'कैश सही है।'
            : 'कैश ${rupees(gap.abs())} ${gap < 0 ? 'कम' : 'ज़्यादा'} है।',
      if (day.bring.isNotEmpty) 'कल ${day.bring.join(' और ')} के नोट लाने हैं।',
      'शुभ रात्रि।',
    ].join(' ');
  }
  return [
    if (shop.trim().isNotEmpty) '${shop.trim()}.',
    day.bills == 0
        ? 'No bills today.'
        : 'Today you sold ${rupees(day.sold)}, in '
              '${day.bills == 1 ? '1 bill' : '${day.bills} bills'}.',
    if (day.onCredit > .5) '${rupees(day.onCredit)} were on credit.',
    if (gap != null)
      isRight(gap)
          ? 'The cash is right.'
          : 'The cash is ${rupees(gap.abs())} '
                '${gap < 0 ? 'short' : 'too much'}.',
    if (day.bring.isNotEmpty)
      'Tomorrow bring ${day.bring.join(' and ')} rupee notes.',
    'Good night.',
  ].join(' ');
}
