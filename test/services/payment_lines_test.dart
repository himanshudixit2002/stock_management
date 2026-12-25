import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/services/day_book_service.dart';
import 'package:stock_management/services/payment_lines.dart';
import 'package:stock_management/services/shop_money.dart';
import 'package:stock_management/utils/khata.dart';

final _day = DateTime(2026, 12, 25);
DateTime _at(int hour) => DateTime(2026, 12, 25, hour);

InvoiceModel _bill(
  String id,
  double total, {
  List<PaymentRecord> payments = const [],
  InvoiceType type = InvoiceType.sales,
  int daysAgo = 9,
}) {
  final day = _day.subtract(Duration(days: daysAgo));
  final supplier = type == InvoiceType.purchase;
  return InvoiceModel(
    id: id,
    invoiceNumber: 'INV-$id',
    invoiceType: type,
    customerId: supplier ? '' : 'sharma',
    customerName: supplier ? '' : 'Sharma ji',
    vendorId: supplier ? 'gupta' : '',
    vendorName: supplier ? 'Gupta Traders' : '',
    status: InvoiceStatus.sent,
    grandTotal: total,
    amountPaid: payments.fold(0, (a, p) => a + p.amount),
    payments: payments,
    invoiceDate: day,
    dueDate: day,
    createdAt: day,
    updatedAt: day,
  );
}

/// A slip as the khata writes it, and the bills as they are after it.
(ReceiptModel, List<InvoiceModel>) _take(
  List<MoneyWay> ways, {
  required List<InvoiceModel> bills,
  KhataModel? khata,
  KhataSide side = KhataSide.customer,
  int hour = 16,
}) {
  final plan = planTake(
    draft: ReceiptModel(
      id: 'slip$hour',
      partyId: side == KhataSide.customer ? 'sharma' : 'gupta',
      side: side,
      partyName: side == KhataSide.customer ? 'Sharma ji' : 'Gupta Traders',
      date: _at(hour),
      createdAt: _at(hour),
      ways: ways,
    ),
    bills: bills,
    khata: khata,
  );
  final after = {for (final (bill, _) in plan.bills) bill.id: bill};
  return (plan.receipt, [for (final b in bills) after[b.id] ?? b]);
}

void main() {
  test('one slip is one line, over three bills and in two ways', () {
    final (slip, bills) = _take(
      const [
        MoneyWay('cash', 1000),
        MoneyWay('upi', 1250.5, reference: 'UPI-77'),
      ],
      bills: [_bill('1', 800), _bill('2', 650), _bill('3', 900)],
      khata: const KhataModel(partyId: 'sharma', old: 100, oldLeft: 100),
    );
    expect(slip.spread, hasLength(4));
    final line = paymentLines(
      shopMoney(bills: bills, slips: [slip]),
      slips: [slip],
    ).single;
    expect(line.amount, 2250.5);
    expect(line.name, 'Sharma ji');
    expect(line.ways, 'Cash and UPI');
    expect(line.whatFor('₹'), 'Old balance and 3 bills');
    expect(line.reference, 'UPI-77');
    // It is found by the number of any bill it paid.
    expect(line.words, containsAll(['INV-1', 'INV-3', '2250.50']));
  });

  test('money on no bill is there: the old balance, and what is kept', () {
    const book = KhataModel(partyId: 'sharma', old: 500, oldLeft: 500);
    final (old, _) = _take(
      const [MoneyWay('cash', 300)],
      bills: const [],
      khata: book,
      hour: 10,
    );
    final (more, bills) = _take(
      const [MoneyWay('upi', 450)],
      bills: [_bill('1', 200)],
      hour: 11,
    );
    final (before, _) = _take(
      const [MoneyWay('cash', 70)],
      bills: const [],
      hour: 12,
    );
    final slips = [before, more, old];
    final lines = paymentLines(
      shopMoney(bills: bills, slips: slips),
      slips: slips,
    );
    expect(
      [for (final l in lines) (l.amount, l.whatFor('₹'))],
      [
        (70.0, 'Kept for later'),
        (450.0, 'Bill INV-1, ₹250 kept for later'),
        (300.0, 'Old balance'),
      ],
    );
  });

  test('a slip that was taken back, and kept money that is used, are no '
      'money', () {
    final (slip, bills) = _take(
      const [MoneyWay('cash', 300)],
      bills: [_bill('1', 300)],
    );
    final wrong = ReceiptModel.fromMap({
      ...slip.toMap(),
      'state': 'takenBack',
    }, slip.id);
    expect(
      paymentLines(
        shopMoney(bills: [_bill('1', 300)], slips: [wrong]),
        slips: [wrong],
      ),
      isEmpty,
    );
    final used = _bill(
      '2',
      200,
      payments: [
        PaymentRecord(id: 'p', amount: 200, date: _at(9), method: 'advance'),
      ],
    );
    expect(
      paymentLines(
        shopMoney(bills: [used, ...bills], slips: [slip]),
        slips: [slip],
      ).single.amount,
      300,
    );
  });

  test('every day comes to what the Day book says', () {
    final (got, sold) = _take(
      const [MoneyWay('cash', 500), MoneyWay('upi', 700)],
      bills: [_bill('1', 800), _bill('2', 900)],
    );
    final (paid, bought) = _take(
      const [MoneyWay('bank', 2000.25)],
      bills: [_bill('9', 5000, type: InvoiceType.purchase)],
      side: KhataSide.supplier,
      hour: 17,
    );
    final cash = _bill(
      '3',
      99.5,
      daysAgo: 0,
      payments: [PaymentRecord(id: 'c', amount: 99.5, date: _at(12))],
    );
    final back = _bill(
      '4',
      40,
      type: InvoiceType.creditNote,
      payments: [PaymentRecord(id: 'b', amount: 40, date: _at(13))],
    );
    final rent = ExpenseModel(
      id: 'rent',
      category: ExpenseCategory.rent,
      amount: 1200,
      status: ExpenseStatus.paid,
      paymentMethod: 'PhonePe',
      expenseDate: _at(9),
      createdAt: _at(9),
      updatedAt: _at(9),
    );
    DrawerMove note(DrawerMoveKind kind, double amount) => DrawerMove(
      id: kind.name,
      kind: kind,
      amount: amount,
      at: _at(18),
      supplierName: kind == DrawerMoveKind.supplier ? 'Amul' : '',
    );
    final bills = [...sold, ...bought, cash, back];
    final slips = [paid, got];
    final notes = [
      note(DrawerMoveKind.supplier, -150),
      note(DrawerMoveKind.home, -5000),
      note(DrawerMoveKind.change, 300),
    ];
    final lines = paymentLines(
      shopMoney(bills: bills, slips: slips, notes: notes, expenses: [rent]),
      slips: slips,
    );
    final book = DayBookService.build(
      date: _day,
      invoices: bills,
      expenses: [rent],
      notes: notes,
      slips: slips,
    );
    final (came, went) = inAndOut(lines);
    expect(fromPaise(came), 1299.5);
    expect(fromPaise(went), 3390.25);
    expect((book.totalInflow, book.totalOutflow), (1299.5, 3390.25));
    // And by way: what lies in the drawer, and what is in the bank.
    for (final account in book.accounts) {
      final (came, went) = inAndOut(
        paymentLines(
          shopMoney(
            bills: bills,
            slips: slips,
            notes: notes,
            expenses: [rent],
          ).where((m) => m.way == account.account),
          slips: slips,
        ),
      );
      expect(fromPaise(came), account.inflow, reason: account.account);
      expect(fromPaise(went), account.outflow, reason: account.account);
    }
    expect(
      [for (final l in lines) l.name],
      [
        'Amul',
        'Gupta Traders',
        'Sharma ji',
        'Sharma ji',
        'Sharma ji',
        rent.categoryLabel,
      ],
      reason: 'carried home or put into the drawer is no payment',
    );
  });
}
