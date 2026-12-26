import '../models/khata_model.dart';
import 'date_formats.dart';
import 'khata.dart';

/// Where somebody stands in the round of the evening.
enum RoundTurn {
  /// They named today, or a day that is over, and still owe it.
  promised,

  /// Nobody asked them lately.
  ask,

  /// They named a day that is still to come. Until then they are left alone.
  later,

  /// Asked in the last days. Asking again so soon only spoils the peace.
  asked,
}

/// One person who owes, and whether it is time to ask.
class RoundRow {
  const RoundRow(this.owed, this.turn, {this.late = 0, this.old = 0});

  final Owed owed;
  final RoundTurn turn;

  /// Days after the day that was agreed. 0 when none was.
  final int late;

  /// Days since the oldest thing that is open. 0 also when nobody knows: see
  /// [Owed.since].
  final int old;

  KhataModel? get khata => owed.khata;
  bool get isTurn => turn == RoundTurn.promised || turn == RoundTurn.ask;
}

/// So many days somebody is left in peace after they were asked.
const int daysOfPeace = 3;

/// Everybody in [book] who owes, in the order in which one asks them: first who
/// named today, then who waits longest. Whoever was asked, or named another day,
/// stands at the end.
List<RoundRow> roundOf(OweBook book, {DateTime? now}) {
  final rows = [
    for (final owed in book.people)
      if (owed.owesUs)
        RoundRow(
          owed,
          turnOf(owed.khata, now: now),
          late: owed.daysLate,
          old: owed.daysOld(now: now),
        ),
  ];
  return rows..sort((a, b) {
    final turn = a.turn.index.compareTo(b.turn.index);
    if (turn != 0) return turn;
    if (a.turn == RoundTurn.later) {
      return a.khata!.promisedOn!.compareTo(b.khata!.promisedOn!);
    }
    return Owed.longestFirst(a.owed, b.owed, now: now);
  });
}

RoundTurn turnOf(KhataModel? khata, {DateTime? now}) {
  final asked = khata?.askedAt;
  final sinceAsked = asked == null
      ? null
      : -AppDates.daysUntil(asked, now: now);
  if (khata?.promisedOn case final day?) {
    if (AppDates.daysUntil(day, now: now) > 0) return RoundTurn.later;
    // Asked again after that day came: then it is over.
    return sinceAsked != null && !asked!.isBefore(day)
        ? RoundTurn.asked
        : RoundTurn.promised;
  }
  return sinceAsked != null && sinceAsked < daysOfPeace
      ? RoundTurn.asked
      : RoundTurn.ask;
}

/// What customers paid on [day] for old bills, by the slips of the shop.
double cameInOn(DateTime day, Iterable<ReceiptModel> slips) => fromPaise(
  slips
      .where(
        (r) =>
            r.stands &&
            r.side == KhataSide.customer &&
            r.kind == ReceiptKind.taken &&
            AppDates.daysUntil(r.date, now: day) == 0,
      )
      .fold(0, (sum, r) => sum + toPaise(r.amount)),
);

/// "₹5,033 came in today. 6 more to ask.": said when money was taken. The next one
/// is easier to ask when the last one paid.
String cameInWords(String amount, int toAsk) =>
    '$amount came in today. ${switch (toAsk) {
      0 => 'Nobody else is left to ask.',
      1 => '1 more to ask.',
      final n => '$n more to ask.',
    }}';

/// How long money has been out.
enum DebtAge {
  month('Up to 1 month'),
  twoMonths('1 to 2 months'),
  threeMonths('2 to 3 months'),
  older('Older than 3 months');

  const DebtAge(this.label);
  final String label;

  static DebtAge of(int days) => days <= 30
      ? month
      : days <= 60
      ? twoMonths
      : days <= 90
      ? threeMonths
      : older;
}

/// How old the money is that people owe. Money the shop keeps for somebody is
/// taken off the oldest of theirs, as it will be when they pay next.
Map<DebtAge, double> agesOf(Iterable<Owed> people, {DateTime? now}) {
  final sums = {for (final age in DebtAge.values) age: 0};
  for (final owed in people) {
    var kept = toPaise(owed.khata?.kept ?? 0);
    for (final debt in openDebts(bills: owed.bills, khata: owed.khata)) {
      final paid = kept < debt.left ? kept : debt.left;
      kept -= paid;
      final day = debt.day;
      final age = day == null
          // Of the paper book, and nobody wrote down from when.
          ? DebtAge.older
          : DebtAge.of(-AppDates.daysUntil(day, now: now));
      sums[age] = sums[age]! + debt.left - paid;
    }
  }
  return {
    for (final MapEntry(key: age, value: paise) in sums.entries)
      age: fromPaise(paise),
  };
}
