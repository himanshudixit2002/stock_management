import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/screens/pos/pos_payment.dart';

void main() {
  String money(double v) => 'Rs ${v.toStringAsFixed(2)}';
  PosPaymentPlan plan(
    PosPayMode mode, {
    double? received,
    List<PosSplitPart> parts = const [],
    double total = 398.67,
  }) => PosPaymentPlan(
    total: total,
    mode: mode,
    received: received,
    parts: parts,
  );

  test('exact cash needs nothing typed', () {
    final p = plan(PosPayMode.cash);
    expect(p.change, 0);
    expect(p.due, 0);
    expect(p.tenders.single.amount, 398.67);
    expect(p.tenders.single.received, 0);
  });

  test('more cash gives change, and only the bill is counted', () {
    final p = plan(PosPayMode.cash, received: 500);
    expect(p.change, 101.33);
    expect(p.tenders.single.amount, 398.67);
    expect(p.tenders.single.received, 500);
    expect(p.tenders.single.change, 101.33);
  });

  test('less cash leaves the rest due, to somebody', () {
    final p = plan(PosPayMode.cash, received: 300);
    expect(p.due, 98.67);
    expect(p.tenders.single.amount, 300);
    expect(
      p.problem(hasCustomer: false, money: money),
      contains('Rs 98.67 is still to pay'),
    );
    expect(p.problem(hasCustomer: true, money: money), isNull);
  });

  test('pay later takes no money and needs a customer', () {
    final p = plan(PosPayMode.later);
    expect(p.tenders, isEmpty);
    expect(p.due, 398.67);
    expect(
      p.problem(hasCustomer: false, money: money),
      'Choose who is paying later.',
    );
  });

  test('a split adds up, with change out of the cash part', () {
    final p = plan(
      PosPayMode.split,
      parts: const [
        PosSplitPart(PosPayMode.upi, 200),
        PosSplitPart(PosPayMode.cash, 200),
      ],
    );
    expect(p.change, 1.33);
    expect(p.tenders.map((t) => t.amount), [200, 198.67]);
    expect(p.tenders.last.received, 200);
    expect(p.problem(hasCustomer: false, money: money), isNull);
  });

  test('too much by card is refused, not given back in cash', () {
    final p = plan(
      PosPayMode.split,
      parts: const [
        PosSplitPart(PosPayMode.card, 450),
        PosSplitPart(PosPayMode.cash, 10),
      ],
    );
    expect(p.change, 0);
    expect(
      p.problem(hasCustomer: true, money: money),
      contains('Only cash can be given back'),
    );
  });

  test('a bill of nothing cannot be finished', () {
    expect(
      plan(PosPayMode.cash, total: 0).problem(hasCustomer: true, money: money),
      contains('comes to zero'),
    );
  });
}
