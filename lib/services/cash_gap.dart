import '../models/expense_model.dart';
import '../models/invoice_model.dart';
import '../utils/bill_words.dart';
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import 'cash_drawer.dart';

/// Coins of less than one do not lie in a drawer, and bills have paise.
const double smallestCoin = 1;

/// Whether a drawer is right: [gap] is what was counted, less what there should
/// be.
bool isRight(double gap) => gap.abs() < smallestCoin;

/// What a difference in the drawer can come from.
enum GapKind {
  /// Two digits of the count changed places.
  digits,

  /// A payment stands under another way of paying.
  way,

  /// Paid out, but from another pocket.
  otherPocket,

  /// A customer paid, and nobody wrote it down.
  customerPaid,

  /// A supplier was paid, and nobody wrote it down.
  supplierPaid,

  /// Something the shop often buys is missing today.
  usualExpense,

  /// Cash went home on the evening of the last count, or on one after it.
  takenHome,

  /// A bill was cancelled, and its money may still be here.
  cancelled,

  /// One note for another.
  note,
}

/// One thing that would explain the whole difference, as a question with one
/// answer to tap.
class GapReason {
  const GapReason(
    this.kind,
    this.question,
    this.answer, {
    this.move,
    this.bill,
    this.expense,
    this.on,
    this.way = '',
  });

  final GapKind kind;

  /// `Bill INV-213 of ₹340 is written as UPI. Was it cash?`
  final String question;

  /// `It was cash`
  final String answer;

  /// The payment it is about.
  final MoneyMove? move;

  /// The bill that is still open.
  final InvoiceModel? bill;

  /// The expense of another day that is missing today.
  final ExpenseModel? expense;

  /// The evening the cash went home.
  final DateTime? on;

  /// The way of paying it should have been.
  final String way;
}

/// Looks for what a difference could be, the likeliest first.
///
/// A difference is nearly always one thing: a payment under UPI that was cash, a
/// supplier somebody paid between two customers. The amount gives it away. So
/// this looks through the day for exactly that amount, and does not ask anybody
/// to remember.
///
/// [gap] is what was counted, less what there should be. [money] is all money
/// since the last count, in every way of paying. [seesBills] is whether the bills
/// of customers and suppliers may be named to whoever counts.
List<GapReason> gapReasons({
  required double gap,
  required double counted,
  required CashDrawer drawer,
  required Iterable<MoneyMove> money,
  required String symbol,
  required DateTime now,
  Iterable<InvoiceModel> bills = const [],
  Iterable<ExpenseModel> expenses = const [],
  int most = 3,
}) {
  if (isRight(gap)) return const [];
  final size = gap.abs();
  final tooMuch = gap > 0;
  bool fits(double amount) => (amount.abs() - size).abs() < smallestCoin;
  String rupees(num v) => Money.short(symbol, v);
  final out = <GapReason>[];

  if (drawer.shouldBe case final shouldBe? when _swapped(counted, shouldBe)) {
    out.add(
      GapReason(
        GapKind.digits,
        'You wrote ${rupees(counted)}. Is it ${rupees(shouldBe)}? Two digits '
            'may have changed places.',
        'It is ${rupees(shouldBe)}',
      ),
    );
  }

  // Cash is missing when a cash payment was UPI, and there is too much of it when
  // a UPI payment was cash. What was given back goes the other way round.
  for (final m in money) {
    // Money on a slip of the khata is changed there, and not on one of its
    // bills.
    if (!m.isFromCustomer || m.billId.isEmpty || !fits(m.amount)) continue;
    final missingInCash = !m.isCash && (m.amount > 0) == tooMuch;
    final wronglyCash = m.isCash && (m.amount > 0) != tooMuch;
    if (!missingInCash && !wronglyCash) continue;
    if (wronglyCash && !drawer.moves.any((d) => d.id == m.id)) continue;
    final to = missingInCash ? 'cash' : 'upi';
    final what = m.what == MoneyFor.givenBack ? 'Given back' : 'Bill';
    out.add(
      GapReason(
        GapKind.way,
        '$what ${m.title}, ${rupees(m.amount.abs())}, is written as '
            '${_inWords(m.way)}. Was it ${_inWords(to)}?',
        'It was ${_inWords(to)}',
        move: m,
        way: to,
      ),
    );
  }

  if (tooMuch) {
    for (final m in drawer.moves) {
      if (m.amount >= 0 || !fits(m.amount)) continue;
      if (m.what != MoneyFor.supplier && m.what != MoneyFor.expense) continue;
      final name = m.what == MoneyFor.expense
          ? m.title
          : m.who.isEmpty
          ? 'the supplier'
          : m.who;
      out.add(
        GapReason(
          GapKind.otherPocket,
          'The ${rupees(m.amount.abs())} for $name: was it from another pocket, '
              'and not from this drawer?',
          'From another pocket',
          move: m,
        ),
      );
    }
  }

  final open = [
    for (final b in bills)
      if (b.outstanding > 0 &&
          (tooMuch ? b.isSales : b.isPurchase) &&
          fits(b.outstanding))
        b,
  ]..sort((a, b) => b.invoiceDate.compareTo(a.invoiceDate));
  for (final b in open.take(2)) {
    final who = isWalkIn(b) ? '' : b.partyName.trim();
    out.add(
      tooMuch
          ? GapReason(
              GapKind.customerPaid,
              '${who.isEmpty ? 'Bill ${b.invoiceNumber}' : who} has '
                  '${rupees(b.outstanding)} left to pay. Did they pay it in cash?',
              'Yes, they paid',
              bill: b,
            )
          : GapReason(
              GapKind.supplierPaid,
              'You have ${rupees(b.outstanding)} to pay '
                  '${who.isEmpty ? 'for ${b.invoiceNumber}' : 'to $who'}. Did you '
                  'pay it in cash?',
              'Yes, paid',
              bill: b,
            ),
    );
  }

  if (!tooMuch) {
    final today = {
      for (final m in money)
        if (m.what == MoneyFor.expense) m.title.toLowerCase(),
    };
    final from = now.subtract(const Duration(days: 21));
    final seen = <String>{};
    for (final e in expenses) {
      final name = e.categoryLabel;
      if (!e.isPaid || !fits(e.total) || e.expenseDate.isBefore(from)) continue;
      if (today.contains(name.toLowerCase()) || !seen.add(name.toLowerCase())) {
        continue;
      }
      out.add(
        GapReason(
          GapKind.usualExpense,
          '$name for ${rupees(e.total)}? You had it on '
              '${AppDates.of('EEEE, d MMM').format(e.expenseDate)}, and it is not '
              'written today.',
          'Yes, $name',
          expense: e,
        ),
      );
    }

    // A count from days ago: the evenings between went by without one.
    final days = DateTime(now.year, now.month, now.day)
        .difference(
          DateTime(drawer.since.year, drawer.since.month, drawer.since.day),
        )
        .inDays;
    if (drawer.start != null && days >= 1) {
      // The last evening before today is the likeliest.
      final evening = DateTime(now.year, now.month, now.day - 1, 21);
      final on = evening.isAfter(drawer.since) ? evening : drawer.since;
      out.add(
        GapReason(
          GapKind.takenHome,
          'Did ${rupees(size)} go home on '
              '${AppDates.of('EEEE').format(on)} evening?',
          'Yes, it went home',
          on: on,
        ),
      );
    }
  } else {
    for (final b in bills) {
      if (!b.isCancelled || !b.isSales || b.updatedAt.isBefore(drawer.since)) {
        continue;
      }
      if (!b.payments.any((p) => p.method == 'cash' && fits(p.amount))) {
        continue;
      }
      out.add(
        GapReason(
          GapKind.cancelled,
          'Bill ${b.invoiceNumber} was cancelled. Is its ${rupees(size)} still '
              'in the drawer?',
          'Yes, it is here',
          bill: b,
        ),
      );
    }
  }

  if (_notesApart(size) case (final big, final small)?) {
    out.add(
      GapReason(
        GapKind.note,
        tooMuch
            ? 'A ${rupees(big)} note counted for a ${rupees(small)}?'
            : 'A ${rupees(big)} note given out for a ${rupees(small)}?',
        'Could be',
      ),
    );
  }
  return out.take(most).toList();
}

String _inWords(String way) => switch (way) {
  'upi' => 'UPI',
  'bank' => 'bank transfer',
  _ => way,
};

/// Whether [a] is [b] with two digits beside each other changed: 6,530 for 6,350.
bool _swapped(double a, double b) {
  final x = '${a.round()}', y = '${b.round()}';
  if (x.length != y.length || x.length < 2) return false;
  final apart = [
    for (var i = 0; i < x.length; i++)
      if (x[i] != y[i]) i,
  ];
  return apart.length == 2 &&
      apart[1] == apart[0] + 1 &&
      x[apart[0]] == y[apart[1]] &&
      x[apart[1]] == y[apart[0]];
}

/// The two notes that are [size] apart, the nearest pair first: 400 is a 500 for
/// a 100.
(int, int)? _notesApart(double size) {
  const notes = [10, 20, 50, 100, 200, 500];
  for (final big in notes) {
    for (final small in notes.reversed) {
      if (small < big && (big - small - size).abs() < .005) return (big, small);
    }
  }
  return null;
}
