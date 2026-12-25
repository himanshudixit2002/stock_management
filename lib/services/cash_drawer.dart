import '../models/money_move_model.dart';
import '../models/pos_cart.dart' show roundMoney;
import '../models/register_session_model.dart';

export '../models/money_move_model.dart';

/// Which money belongs to one drawer, between one count and the next.
///
/// Whoever sold it, on whichever page. The drawer used to know only the bills of
/// the person who had opened the shift, so in a shop with a helper it was never
/// right, and nobody trusts a drawer that is never right.
class DrawerSpan {
  /// [since] is when the drawer was counted last.
  ///
  /// A payment can carry a day and no hour. It belongs here from [fromDay] on,
  /// which is the day after [since] when nothing is said.
  ///
  /// [counter] is the shift this drawer is counted for, and [others] are the
  /// shifts of the other counters. Only while one of those is open too can cash
  /// be somewhere else.
  ///
  /// [told] is what a person answered: is the money with this id in this drawer?
  DrawerSpan({
    required this.since,
    DateTime? fromDay,
    this.until,
    this.counter,
    this.others = const [],
    this.told = const {},
  }) : fromDay = fromDay ?? DateTime(since.year, since.month, since.day + 1);

  /// The drawer of an open or closed shift. A second shift on the same day
  /// leaves payments without an hour to the first one.
  factory DrawerSpan.ofShift(
    RegisterSessionModel shift, {
    Iterable<RegisterSessionModel> all = const [],
    Map<String, bool> told = const {},
  }) {
    final day = DateTime(
      shift.openedAt.year,
      shift.openedAt.month,
      shift.openedAt.day,
    );
    final second = all.any(
      (s) =>
          s.registerKey == shift.registerKey &&
          !s.openedAt.isBefore(day) &&
          s.openedAt.isBefore(shift.openedAt),
    );
    return DrawerSpan(
      since: shift.openedAt,
      fromDay: second ? null : day,
      until: shift.closedAt,
      counter: shift,
      others: [
        for (final s in all)
          // One counter has one shift at a time.
          if (s.registerKey != shift.registerKey) s,
      ],
      told: told,
    );
  }

  final DateTime since;
  final DateTime fromDay;
  final DateTime? until;
  final RegisterSessionModel? counter;
  final Iterable<RegisterSessionModel> others;
  final Map<String, bool> told;

  bool _inTime(MoneyMove m) =>
      !m.at.isBefore(m.isDayOnly ? fromDay : since) &&
      (until == null || !m.at.isAfter(until!));

  /// Whether [m] went through this drawer, and null when nobody can tell.
  bool? holds(MoneyMove m) {
    if (m.isElsewhere) return false;
    final here = counter?.id ?? '';
    if (here.isNotEmpty && m.counter == here) {
      // Rung up at this counter: the clock of another phone does not matter.
      return until == null || !m.at.isAfter(until!);
    }
    if (here.isNotEmpty && m.counter.isNotEmpty) return false;
    if (!_inTime(m)) return false;
    if (told[m.id] case final answer?) return answer;
    final beside = [
      for (final s in others)
        if (_isOpenAt(s, m)) s,
    ];
    if (beside.isEmpty) return true;
    if (m.by.isEmpty) return null;
    if (m.by == counter?.openedBy) return true;
    return beside.any((s) => s.openedBy == m.by) ? false : null;
  }

  static bool _isOpenAt(RegisterSessionModel shift, MoneyMove m) {
    final last = m.isDayOnly ? m.at.add(const Duration(days: 1)) : m.at;
    return !shift.openedAt.isAfter(last) &&
        (shift.closedAt == null || !shift.closedAt!.isBefore(m.at));
  }
}

/// What should lie in a drawer: what was in it when it was counted last, and all
/// cash that came and went since then.
class CashDrawer {
  CashDrawer._({
    required this.since,
    required this.start,
    required this.moves,
    required this.unsure,
    required this.leftOut,
    required this.byWay,
  });

  /// [money] is the list of `shopMoney`, and [start] is what was in the drawer
  /// at the last count, or null when nobody knows.
  factory CashDrawer.of(
    DrawerSpan span, {
    required Iterable<MoneyMove> money,
    double? start,
  }) {
    final inside = <MoneyMove>[];
    final unsure = <MoneyMove>[];
    final leftOut = <MoneyMove>[];
    final byWay = <String, double>{};
    for (final m in money) {
      final here = span.holds(m);
      if (here == true && m.isFromCustomer) {
        byWay[m.way] = roundMoney((byWay[m.way] ?? 0) + m.amount);
      }
      if (!m.isCash) continue;
      if (here == null) {
        unsure.add(m);
      } else if (here) {
        inside.add(m);
      } else if (span.told[m.id] == false && span._inTime(m)) {
        leftOut.add(m);
      }
    }
    return CashDrawer._(
      since: span.since,
      start: start,
      moves: inside,
      unsure: unsure,
      leftOut: leftOut,
      byWay: byWay,
    );
  }

  /// The order of the lines: first what came in.
  static const _order = [
    MoneyFor.bill,
    MoneyFor.oldBill,
    MoneyFor.kept,
    MoneyFor.putIn,
    MoneyFor.givenBack,
    MoneyFor.supplier,
    MoneyFor.expense,
    MoneyFor.home,
    MoneyFor.bank,
    MoneyFor.unsaid,
  ];

  final DateTime since;

  /// What was in it at the last count. Null when it was never counted: then
  /// nobody can say what there should be.
  final double? start;

  /// The cash that went through this drawer, the newest first.
  final List<MoneyMove> moves;

  /// Cash that is in this drawer or in the one beside it.
  final List<MoneyMove> unsure;

  /// Cash somebody said was not from this drawer.
  final List<MoneyMove> leftOut;

  /// What customers paid here, in every way, less what was given back.
  final Map<String, double> byWay;

  /// What came and went since the last count.
  double get change => roundMoney(moves.fold(0.0, (sum, m) => sum + m.amount));

  /// What there should be, or null when nobody knows what was in it.
  double? get shouldBe => switch (start) {
    null => null,
    final start => roundMoney(start + change),
  };

  List<DrawerLine> get lines {
    final byKind = <MoneyFor, List<MoneyMove>>{};
    for (final m in moves) {
      (byKind[m.what] ??= []).add(m);
    }
    return [
      for (final what in _order)
        if (byKind[what] case final own?)
          DrawerLine(
            what,
            roundMoney(own.fold(0.0, (sum, m) => sum + m.amount)),
            own.length,
            own,
          ),
    ];
  }
}
