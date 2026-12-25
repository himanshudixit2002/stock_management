import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/cash_drawer.dart';
import 'package:stock_management/services/cash_gap.dart';
import 'package:stock_management/services/shop_money.dart';

import 'day_test_app.dart';

DateTime _at(int hour, [int minute = 0, int daysAgo = 0]) =>
    DayShop.at(hour, minute, daysAgo);

ExpenseModel _spent(String what, double amount, {int daysAgo = 0}) =>
    ExpenseModel(
      id: '$what$daysAgo',
      customCategory: what,
      amount: amount,
      status: ExpenseStatus.paid,
      paymentMethod: 'cash',
      expenseDate: _at(16, 0, daysAgo),
      paidAt: _at(16, 0, daysAgo),
      createdAt: _at(16, 0, daysAgo),
      updatedAt: _at(16, 0, daysAgo),
    );

/// The reasons for a drawer that holds [gap] more than it should.
List<GapReason> _why(
  double gap, {
  List<InvoiceModel> bills = const [],
  List<ExpenseModel> expenses = const [],
  DateTime? since,
  double start = 2000,
  double? counted,
}) {
  final from = since ?? _at(21, 10, 1);
  final money = shopMoney(
    bills: bills,
    expenses: expenses,
    when: (at) => at.isAfter(from),
  );
  final drawer = CashDrawer.of(
    DrawerSpan(since: from),
    money: money,
    start: start,
  );
  final have = counted ?? drawer.shouldBe! + gap;
  return gapReasons(
    gap: have - drawer.shouldBe!,
    counted: have,
    drawer: drawer,
    money: money,
    bills: bills,
    expenses: expenses,
    symbol: '₹',
    now: DayShop.evening,
  );
}

void main() {
  final day = [
    DayShop.bill('INV-1', 4000, on: _at(11)),
    DayShop.bill('INV-213', 340, on: _at(13), ways: {'upi': 340}),
    DayShop.bill('INV-5', 120, on: _at(14)),
  ];

  test('a drawer that is right needs no reason, nor do a few paise', () {
    expect(_why(0, bills: day), isEmpty);
    expect(_why(-.4, bills: day), isEmpty);
    expect(isRight(.99), isTrue);
    expect(isRight(-1), isFalse);
  });

  test('340 too much: the UPI bill of 340 was cash', () {
    final why = _why(340, bills: day).first;
    expect(why.kind, GapKind.way);
    expect(why.question, 'Bill INV-213, ₹340, is written as UPI. Was it cash?');
    expect(why.answer, 'It was cash');
    expect((why.move!.billId, why.way), ('INV-213', 'cash'));
  });

  test('120 short: the cash bill of 120 was UPI', () {
    final why = _why(-120, bills: day).first;
    expect((why.kind, why.move!.title, why.way), (GapKind.way, 'INV-5', 'upi'));
  });

  test('two that fit are both asked, and never more than three', () {
    final two = [
      ...day,
      DayShop.bill('INV-214', 340, on: _at(15), ways: {'upi': 340}),
    ];
    expect(
      [
        for (final r in _why(340, bills: two))
          if (r.kind == GapKind.way) r.move!.title,
      ],
      ['INV-214', 'INV-213'],
    );
    final many = [
      for (var i = 0; i < 9; i++)
        DayShop.bill('U$i', 340, on: _at(15, i), ways: {'upi': 340}),
    ];
    expect(_why(340, bills: many), hasLength(3));
  });

  test('1,000 short: somebody paid the supplier', () {
    final bill = DayShop.bill(
      'PUR-1',
      1000,
      on: _at(10, 0, 3),
      ways: const {},
      customer: 'Gupta Traders',
      type: InvoiceType.purchase,
    );
    final why = _why(-1000, bills: [...day, bill]).first;
    expect(why.kind, GapKind.supplierPaid);
    expect(
      why.question,
      'You have ₹1,000 to pay to Gupta Traders. Did you pay it in cash?',
    );
    // Too much money is not explained by it.
    expect(
      _why(1000, bills: [...day, bill]).map((r) => r.kind),
      isNot(contains(GapKind.supplierPaid)),
    );
  });

  test('450 too much: Ramesh paid, and nobody wrote it down', () {
    final credit = DayShop.bill(
      'INV-7',
      450,
      on: _at(12, 0, 4),
      ways: const {},
      customer: 'Ramesh',
    );
    final why = _why(450, bills: [...day, credit]).first;
    expect(why.kind, GapKind.customerPaid);
    expect(why.bill!.id, 'INV-7');
  });

  test('1,000 too much: the supplier was paid from another pocket', () {
    final paid = DayShop.bill(
      'PUR-2',
      1000,
      on: _at(17),
      customer: 'Sharma Oil',
      type: InvoiceType.purchase,
    );
    final why = _why(1000, bills: [...day, paid]).first;
    expect(why.kind, GapKind.otherPocket);
    expect(why.question, contains('Sharma Oil'));
  });

  test('50 short: the tea of every day is not written today', () {
    final before = [
      _spent('Tea', 50, daysAgo: 1),
      _spent('Tea', 50, daysAgo: 2),
    ];
    final why = _why(-50, bills: day, expenses: before).first;
    expect(why.kind, GapKind.usualExpense);
    expect(why.answer, 'Yes, Tea');
    // Written today, it is no reason any more.
    expect(
      _why(
        -50,
        bills: day,
        expenses: [...before, _spent('Tea', 50)],
      ).map((r) => r.kind),
      isNot(contains(GapKind.usualExpense)),
    );
  });

  test('6,530 for 6,350: two digits changed places', () {
    final bills = [DayShop.bill('INV-1', 4350, on: _at(11))];
    final why = _why(0, bills: bills, counted: 6530).first;
    expect(why.kind, GapKind.digits);
    expect(why.answer, 'It is ₹6,350');
    expect(
      _why(0, bills: bills, counted: 6340).map((r) => r.kind),
      isNot(contains(GapKind.digits)),
    );
  });

  test('last counted three days ago: the cash went home in between', () {
    final why = _why(-9310, bills: day, since: _at(21, 0, 3)).first;
    expect(why.kind, GapKind.takenHome);
    expect(why.question, 'Did ₹9,310 go home on Thursday evening?');
    expect(why.on, _at(21, 0, 1));
  });

  test('400 off: a 500 note for a 100', () {
    final short = _why(-400).firstWhere((r) => r.kind == GapKind.note);
    expect(short.question, 'A ₹500 note given out for a ₹100?');
    final much = _why(400).firstWhere((r) => r.kind == GapKind.note);
    expect(much.question, 'A ₹500 note counted for a ₹100?');
    // 100 can be a 200 for a 100, which is nearer than a 500 for anything.
    expect(
      _why(-100).firstWhere((r) => r.kind == GapKind.note).question,
      contains('₹200'),
    );
  });

  test('an amount nothing fits gets no made-up reason', () {
    expect(_why(77, bills: day), isEmpty);
  });

  test('a cancelled bill whose money may still be here', () {
    final gone = DayShop.bill(
      'INV-9',
      777,
      on: _at(16),
    ).copyWith(status: InvoiceStatus.cancelled, updatedAt: _at(17));
    final why = _why(777, bills: [...day, gone]).first;
    expect(why.kind, GapKind.cancelled);
    expect(why.question, contains('INV-9'));
  });
}
