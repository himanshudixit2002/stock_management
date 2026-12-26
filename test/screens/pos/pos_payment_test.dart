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

  test('a part of it now, in any way, and the rest later', () {
    PosPaymentPlan part(PosPayMode mode, double given) =>
        PosPaymentPlan(total: 398.67, mode: mode, given: given);
    for (final mode in PosPayMode.single) {
      final p = part(mode, 100);
      expect(p.tenders.single.method, mode.method);
      expect(p.tenders.single.amount, 100);
      expect(p.change, 0, reason: 'nothing to give back');
      expect(p.due, 298.67);
      expect(p.cash, mode == PosPayMode.cash ? 100 : 0);
      expect(p.problem(hasCustomer: true, money: money), isNull);
      expect(
        p.problem(hasCustomer: false, money: money),
        contains('Rs 298.67 is still to pay'),
      );
    }
    expect(
      part(PosPayMode.upi, 0).problem(hasCustomer: true, money: money),
      'Write how much they give now.',
    );
    expect(
      part(PosPayMode.cash, 500).problem(hasCustomer: true, money: money),
      'That is Rs 101.33 more than the bill.',
    );
  });

  test('money of theirs that lies here pays first', () {
    PosPaymentPlan held(
      double held,
      PosPayMode mode, {
      double? received,
      List<PosSplitPart> parts = const [],
    }) => PosPaymentPlan(
      total: 620.25,
      held: held,
      mode: mode,
      received: received,
      parts: parts,
    );
    // The rest in cash, exact and with change, and on credit.
    var p = held(500, PosPayMode.cash);
    expect((p.usedHeld, p.toPay, p.due), (500, 120.25, 0));
    expect(p.tenders.single.amount, 120.25);
    p = held(500, PosPayMode.cash, received: 200);
    expect((p.tenders.single.amount, p.change), (120.25, 79.75));
    p = held(500, PosPayMode.later);
    expect(p.tenders, isEmpty);
    expect(p.due, 120.25);
    p = held(
      500,
      PosPayMode.split,
      parts: const [
        PosSplitPart(PosPayMode.cash, 100),
        PosSplitPart(PosPayMode.upi, 20.25),
      ],
    );
    expect((p.due, p.change, p.tenders.length), (0, 0, 2));
    // More than the bill: the rest of it stays here.
    p = held(700, PosPayMode.cash);
    expect((p.usedHeld, p.toPay, p.due, p.change), (620.25, 0, 0, 0));
    expect(p.tenders, isEmpty);
    expect(p.problem(hasCustomer: true, money: money), isNull);
    p = held(0, PosPayMode.upi);
    expect((p.usedHeld, p.tenders.single.amount), (0, 620.25));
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
      contains('bill is zero'),
    );
  });
}
