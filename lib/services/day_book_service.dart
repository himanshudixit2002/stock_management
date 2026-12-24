import '../models/expense_model.dart';
import '../models/invoice_model.dart';
import '../models/register_session_model.dart';

enum DayBookEntryKind { saleReceipt, purchasePayment, expense, cashIn, cashOut }

class DayBookEntry {
  const DayBookEntry({
    required this.timestamp,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.account,
    required this.inflow,
    required this.outflow,
  });

  final DateTime timestamp;
  final DayBookEntryKind kind;
  final String title;
  final String subtitle;
  final String account;
  final double inflow;
  final double outflow;

  double get net => inflow - outflow;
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

  double get totalInflow => entries.fold(0.0, (s, e) => s + e.inflow);
  double get totalOutflow => entries.fold(0.0, (s, e) => s + e.outflow);
  double get netFlow => totalInflow - totalOutflow;
}

/// Pure daily ledger combining invoice payments, operating expenses, and POS
/// register cash drops/payouts — no second collection needed.
class DayBookService {
  DayBookService._();

  static const List<String> standardAccounts = [
    'cash',
    'upi',
    'card',
    'bank',
    'cheque',
  ];

  static String normalizeAccount(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return 'cash';
    if (s.contains('upi')) return 'upi';
    if (s.contains('card')) return 'card';
    if (s.contains('bank') || s.contains('neft') || s.contains('rtgs')) {
      return 'bank';
    }
    if (s.contains('cheq')) return 'cheque';
    return 'cash';
  }

  static String accountLabel(String key) => switch (key) {
    'cash' => 'Cash',
    'upi' => 'UPI',
    'card' => 'Card',
    'bank' => 'Bank',
    'cheque' => 'Cheque',
    _ => key,
  };

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static DayBookReport build({
    required DateTime date,
    required List<InvoiceModel> invoices,
    required List<ExpenseModel> expenses,
    List<RegisterSessionModel> sessions = const [],
    Map<String, double> openingBalances = const {},
  }) {
    final entries = <DayBookEntry>[];
    final inflowByAccount = <String, double>{};
    final outflowByAccount = <String, double>{};

    void addAccountFlow(String account, double inflow, double outflow) {
      if (inflow > 0) {
        inflowByAccount[account] = (inflowByAccount[account] ?? 0) + inflow;
      }
      if (outflow > 0) {
        outflowByAccount[account] = (outflowByAccount[account] ?? 0) + outflow;
      }
    }

    for (final inv in invoices) {
      if (inv.isCancelled || inv.isDraft || inv.isNonTaxDocument) continue;
      for (final p in inv.payments) {
        if (!_sameDay(p.date, date)) continue;
        final acct = normalizeAccount(p.method);
        final isIn = inv.isSales;
        entries.add(
          DayBookEntry(
            timestamp: p.date,
            kind: isIn
                ? DayBookEntryKind.saleReceipt
                : DayBookEntryKind.purchasePayment,
            title: switch (inv.invoiceType) {
              InvoiceType.sales => 'Bill ${inv.invoiceNumber}',
              InvoiceType.purchase => 'Supplier bill ${inv.invoiceNumber}',
              InvoiceType.creditNote => 'Given back, ${inv.invoiceNumber}',
              _ => '${inv.typeLabel} ${inv.invoiceNumber}',
            },
            subtitle: inv.partyName.isNotEmpty
                ? inv.partyName
                : accountLabel(acct),
            account: acct,
            inflow: isIn ? p.amount : 0,
            outflow: isIn ? 0 : p.amount,
          ),
        );
        addAccountFlow(acct, isIn ? p.amount : 0, isIn ? 0 : p.amount);
      }
    }

    for (final exp in expenses) {
      if (!exp.isPaid || !_sameDay(exp.paidAt ?? exp.expenseDate, date)) {
        continue;
      }
      final acct = normalizeAccount(exp.paymentMethod);
      entries.add(
        DayBookEntry(
          timestamp: exp.paidAt ?? exp.expenseDate,
          kind: DayBookEntryKind.expense,
          title: exp.categoryLabel,
          subtitle: exp.notes.isNotEmpty ? exp.notes : exp.vendorName,
          account: acct,
          inflow: 0,
          outflow: exp.total,
        ),
      );
      addAccountFlow(acct, 0, exp.total);
    }

    for (final s in sessions) {
      for (final m in s.movements) {
        if (!_sameDay(m.at, date)) continue;
        final isIn = !m.isPayout;
        final amt = m.amount.abs();
        entries.add(
          DayBookEntry(
            timestamp: m.at,
            kind: isIn ? DayBookEntryKind.cashIn : DayBookEntryKind.cashOut,
            title: isIn
                ? 'Cash put in, ${s.registerName}'
                : 'Cash taken out, ${s.registerName}',
            subtitle: m.reason,
            account: 'cash',
            inflow: isIn ? amt : 0,
            outflow: isIn ? 0 : amt,
          ),
        );
        addAccountFlow('cash', isIn ? amt : 0, isIn ? 0 : amt);
      }
    }

    entries.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    final keys = <String>{
      ...standardAccounts,
      ...openingBalances.keys.map(normalizeAccount),
      ...inflowByAccount.keys,
      ...outflowByAccount.keys,
    };
    final accounts = keys
        .map(
          (k) => AccountBalance(
            account: k,
            opening: openingBalances[k] ?? 0,
            inflow: inflowByAccount[k] ?? 0,
            outflow: outflowByAccount[k] ?? 0,
          ),
        )
        .toList();

    return DayBookReport(date: date, entries: entries, accounts: accounts);
  }
}
