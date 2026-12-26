import 'dart:math' as math;

import '../models/day_closing_model.dart';
import '../models/drawer_move_model.dart';
import '../models/expense_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import '../models/money_move_model.dart';
import '../models/pos_cart.dart' show roundMoney;
import '../models/register_session_model.dart';
import '../utils/bill_words.dart';
import '../utils/khata.dart' show isNewMoney, moneyComesIn;

export '../models/money_move_model.dart';

/// The ways of paying that are told apart, in the words that are stored.
const List<String> payWays = ['cash', 'upi', 'card', 'bank', 'cheque'];

/// Which of [payWays] somebody meant. Expenses had a free text for it, and
/// "PhonePe" was counted as cash.
String payWayOf(String typed) {
  final s = typed.trim().toLowerCase();
  bool says(List<String> words) => words.any(s.contains);
  if (says(const ['card', 'swipe'])) return 'card';
  if (says(const ['cheq', 'check'])) return 'cheque';
  if (says(const ['bank', 'neft', 'rtgs', 'imps', 'transfer', 'debit'])) {
    return 'bank';
  }
  if (says(const [
    'upi', 'phonepe', 'phone pe', 'gpay', 'g pay', 'google', 'paytm', //
    'bhim', 'amazon', 'online', 'qr', 'wallet',
  ])) {
    return 'upi';
  }
  return 'cash';
}

/// All money of the shop in one list, the newest first.
///
/// [bills] are all bills, also those that wait on this device. [notes] is cash
/// that went out of the drawer or into it without a bill. [slips] are the money
/// slips of the khata, and [closings] say what went home in the evening. [when]
/// leaves out the days nobody asked for before anything is made of them.
List<MoneyMove> shopMoney({
  required Iterable<InvoiceModel> bills,
  Iterable<ExpenseModel> expenses = const [],
  Iterable<RegisterSessionModel> shifts = const [],
  Iterable<DrawerMove> notes = const [],
  Iterable<ReceiptModel> slips = const [],
  Iterable<DayClosing> closings = const [],
  bool Function(DateTime at)? when,
}) {
  bool wanted(DateTime at) => when == null || when(at);
  final out = <MoneyMove>[];

  // One slip can pay five bills. It is one piece of money, so it is one line, and
  // the payments it became on those bills are not counted beside it.
  final onSlip = <String>{};
  for (final slip in slips) {
    onSlip.add(slip.id);
    if (!slip.stands || slip.kind == ReceiptKind.used || !wanted(slip.date)) {
      continue;
    }
    final kept = <String, double>{};
    for (final way in slip.keptWays) {
      kept[way.method] = (kept[way.method] ?? 0) + way.amount;
    }
    void add(int i, MoneyFor what, MoneyWay way, double amount) {
      if (amount.abs() < .005) return;
      out.add(
        MoneyMove(
          id: '${slip.id}-$i-${what.name}',
          at: slip.date,
          what: what,
          amount: moneyComesIn(slip) ? amount : -amount,
          way: payWayOf(way.method),
          who: slip.partyName,
          note: slip.note,
          reference: way.reference,
          by: slip.takenBy,
          byName: slip.takenByName,
          counter: slip.registerSessionId,
          slipId: slip.id,
        ),
      );
    }

    for (final (i, way) in slip.ways.indexed) {
      if (way.isAdvance) continue;
      if (slip.side == KhataSide.supplier) {
        add(i, MoneyFor.supplier, way, way.amount);
      } else if (slip.kind == ReceiptKind.givenBack) {
        add(i, MoneyFor.kept, way, way.amount);
      } else {
        // What was more than the debts stays theirs: it is kept for later.
        final later = math.min(kept[way.method] ?? 0, way.amount);
        kept[way.method] = (kept[way.method] ?? 0) - later;
        add(i, MoneyFor.kept, way, later);
        add(i, MoneyFor.oldBill, way, way.amount - later);
      }
    }
  }

  for (final bill in bills) {
    if (bill.isCancelled || bill.isDraft || bill.isNonTaxDocument) continue;
    for (final p in bill.payments) {
      if (p.amount == 0 || !isNewMoney(p) || !wanted(p.date)) continue;
      if (onSlip.contains(ReceiptModel.receiptOf(p.id))) continue;
      final withBill = p.date.difference(bill.createdAt).inMinutes.abs() < 2;
      out.add(
        MoneyMove(
          id: p.id.isEmpty ? '${bill.id}-${p.date}' : p.id,
          at: p.date,
          what: switch (bill.invoiceType) {
            InvoiceType.sales when _sameDay(p.date, bill.invoiceDate) =>
              MoneyFor.bill,
            InvoiceType.sales => MoneyFor.oldBill,
            InvoiceType.creditNote => MoneyFor.givenBack,
            _ => MoneyFor.supplier,
          },
          amount: bill.isSales ? p.amount : -p.amount,
          way: payWayOf(p.method),
          title: bill.invoiceNumber,
          who: bill.isVendorSide ? bill.partyName : buyerNameOf(bill.partyName),
          note: p.notes,
          reference: p.referenceNumber,
          by: withBill ? bill.createdBy : '',
          byName: withBill ? bill.createdByName : '',
          counter: withBill ? bill.registerSessionId : '',
          billId: bill.id,
        ),
      );
    }
  }

  for (final e in expenses) {
    final at = e.paidAt ?? e.expenseDate;
    if (!e.isPaid || e.total == 0 || !wanted(at)) continue;
    out.add(
      MoneyMove(
        id: e.id,
        at: at,
        what: MoneyFor.expense,
        amount: -e.total,
        way: payWayOf(e.paymentMethod),
        title: e.categoryLabel,
        who: e.vendorName,
        note: e.notes,
        by: e.createdBy,
        byName: e.createdByName,
        expenseId: e.id,
        isElsewhere: e.fromDrawer == false,
      ),
    );
  }

  // Written into the shift itself, as it was done before there were notes.
  for (final shift in shifts) {
    for (final m in shift.movements) {
      if (m.amount == 0 || !wanted(m.at)) continue;
      out.add(
        MoneyMove(
          id: m.id,
          at: m.at,
          what: MoneyFor.unsaid,
          amount: m.amount,
          way: 'cash',
          title: shift.registerName,
          note: m.reason,
          by: m.userId,
          byName: m.userName,
          counter: shift.id,
        ),
      );
    }
  }

  for (final n in notes) {
    if (n.amount == 0 || !wanted(n.at)) continue;
    out.add(
      MoneyMove(
        id: n.id,
        at: n.at,
        what: switch (n.kind) {
          DrawerMoveKind.home => MoneyFor.home,
          DrawerMoveKind.bank => MoneyFor.bank,
          DrawerMoveKind.supplier => MoneyFor.supplier,
          DrawerMoveKind.change => MoneyFor.putIn,
        },
        amount: n.amount,
        way: 'cash',
        who: n.supplierName,
        note: n.note,
        by: n.by,
        byName: n.byName,
        counter: n.counter,
      ),
    );
  }

  // What went home when the drawer had been counted. The next count begins with
  // what stayed, so for the drawer it is gone already.
  for (final c in closings) {
    for (final count in [...c.earlier, ?c.asEarlier]) {
      final home = count.counted - (count.stays ?? count.counted);
      if (home < .005 || !wanted(count.at)) continue;
      out.add(
        MoneyMove(
          id: 'home-${count.at.millisecondsSinceEpoch}',
          at: count.at,
          what: MoneyFor.home,
          amount: -home,
          way: 'cash',
          note: 'After counting',
          byName: count.by,
          isElsewhere: true,
        ),
      );
    }
  }

  return out..sort((a, b) => b.at.compareTo(a.at));
}

/// What customers paid, by way of paying, less what was given back the same way.
Map<String, double> takenByWay(Iterable<MoneyMove> money) {
  final out = <String, double>{};
  for (final m in money) {
    if (!m.isFromCustomer) continue;
    out[m.way] = roundMoney((out[m.way] ?? 0) + m.amount);
  }
  return out;
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
