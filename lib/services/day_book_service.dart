import '../models/day_closing_model.dart';
import '../models/drawer_move_model.dart';
import '../models/expense_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import '../models/pos_cart.dart' show roundMoney;
import '../models/register_session_model.dart';
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import 'shop_money.dart';

/// One line of the Day book.
class DayBookEntry {
  const DayBookEntry(this.move);

  final MoneyMove move;

  DateTime get timestamp => move.at;
  String get account => move.way;

  /// Only carried from the drawer to the bank or home, or back. It is in the
  /// book, and neither came in nor was spent.
  bool get isMoved => move.isMoved;

  double get inflow => isMoved || move.amount < 0 ? 0 : move.amount;
  double get outflow => isMoved || move.amount > 0 ? 0 : -move.amount;

  String get title => switch (move.what) {
    // A money slip has a name and no number: it can pay five bills.
    MoneyFor.bill || MoneyFor.oldBill =>
      move.title.isEmpty ? 'Old credit paid' : 'Bill ${move.title}',
    MoneyFor.givenBack => 'Given back, ${move.title}',
    MoneyFor.kept =>
      move.amount > 0 ? 'Kept for a customer' : 'Given back to a customer',
    MoneyFor.supplier when move.title.isNotEmpty =>
      'Supplier bill ${move.title}',
    MoneyFor.supplier =>
      move.amount > 0 ? 'Back from a supplier' : 'Paid a supplier',
    MoneyFor.expense => move.title,
    MoneyFor.putIn => 'Change put in the drawer',
    MoneyFor.home => 'Taken home',
    MoneyFor.bank => 'To the bank',
    MoneyFor.unsaid =>
      '${move.amount > 0 ? 'Cash put in' : 'Cash taken out'}, ${move.title}',
  };

  /// Who it was, or what was written with it.
  String get subtitle => switch (move.what) {
    MoneyFor.expense => move.note.isNotEmpty ? move.note : move.who,
    _ when move.who.isNotEmpty => move.who,
    MoneyFor.bill ||
    MoneyFor.oldBill ||
    MoneyFor.givenBack => DayBookService.accountLabel(move.way),
    _ => move.note,
  };
}

class AccountBalance {
  const AccountBalance({
    required this.account,
    required this.opening,
    required this.inflow,
    required this.outflow,
  });

  final String account;
  final double opening;
  final double inflow;
  final double outflow;

  double get closing => opening + inflow - outflow;
}

class DayBookReport {
  const DayBookReport({
    required this.date,
    required this.entries,
    required this.accounts,
  });

  final DateTime date;
  final List<DayBookEntry> entries;
  final List<AccountBalance> accounts;

  double get totalInflow =>
      roundMoney(entries.fold(0.0, (s, e) => s + e.inflow));
  double get totalOutflow =>
      roundMoney(entries.fold(0.0, (s, e) => s + e.outflow));
  double get netFlow => roundMoney(totalInflow - totalOutflow);

  /// What was carried home, to the bank, or into the drawer.
  Map<MoneyFor, double> get moved {
    final out = <MoneyFor, double>{};
    for (final e in entries) {
      if (!e.isMoved) continue;
      out[e.move.what] = (out[e.move.what] ?? 0) + e.move.amount.abs();
    }
    return out;
  }
}

/// All money of one day, from the list every page reads: see [shopMoney].
class DayBookService {
  DayBookService._();

  static const List<String> standardAccounts = payWays;

  static String normalizeAccount(String raw) => payWayOf(raw);

  static String accountLabel(String key) => switch (key) {
    'cash' => 'Cash',
    'upi' => 'UPI',
    'card' => 'Card',
    'bank' => 'Bank',
    'cheque' => 'Cheque',
    _ => key,
  };

  static DayBookReport build({
    required DateTime date,
    required List<InvoiceModel> invoices,
    required List<ExpenseModel> expenses,
    List<RegisterSessionModel> sessions = const [],
    List<DrawerMove> notes = const [],
    List<ReceiptModel> slips = const [],
    List<DayClosing> closings = const [],
    Map<String, double> openingBalances = const {},
  }) {
    final entries = [
      for (final move in shopMoney(
        bills: invoices,
        expenses: expenses,
        shifts: sessions,
        notes: notes,
        slips: slips,
        closings: closings,
        when: (at) =>
            at.year == date.year &&
            at.month == date.month &&
            at.day == date.day,
      ))
        DayBookEntry(move),
    ];
    final came = <String, double>{};
    final went = <String, double>{};
    for (final e in entries) {
      came[e.account] = (came[e.account] ?? 0) + e.inflow;
      went[e.account] = (went[e.account] ?? 0) + e.outflow;
    }
    return DayBookReport(
      date: date,
      entries: entries,
      accounts: [
        for (final way in {
          ...standardAccounts,
          ...openingBalances.keys.map(normalizeAccount),
        })
          AccountBalance(
            account: way,
            opening: openingBalances[way] ?? 0,
            inflow: roundMoney(came[way] ?? 0),
            outflow: roundMoney(went[way] ?? 0),
          ),
      ],
    );
  }

  /// The day in a few lines, for WhatsApp. What is left out is said, or the
  /// lines do not add up to the sum above them.
  static String message(
    DayBookReport report, {
    required String shop,
    required String symbol,
  }) {
    const most = 8;
    String money(double v) => Money.short(symbol, v);
    final out = [
      for (final e in report.entries)
        if (e.outflow > 0) e,
    ];
    return [
      if (shop.isNotEmpty) '*$shop*',
      'Day book, ${AppDates.of('EEE, d MMM yyyy').format(report.date)}',
      '',
      'Money in: ${money(report.totalInflow)}',
      for (final a in report.accounts)
        if (a.inflow > 0) '  ${accountLabel(a.account)} ${money(a.inflow)}',
      'Money out: ${money(report.totalOutflow)}',
      for (final e in out.take(most)) '  ${e.title} ${money(e.outflow)}',
      if (out.length > most)
        '  and ${out.length - most} more, '
            '${money(out.skip(most).fold(0.0, (sum, e) => sum + e.outflow))}',
      '*Left of the day: ${money(report.netFlow)}*',
      for (final MapEntry(key: what, value: sum) in report.moved.entries)
        '${switch (what) {
          MoneyFor.home => 'Taken home',
          MoneyFor.bank => 'To the bank',
          _ => 'Change put in the drawer',
        }}: ${money(sum)}',
    ].join('\n');
  }
}
