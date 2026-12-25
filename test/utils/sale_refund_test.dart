import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/pos_cart.dart';
import 'package:stock_management/utils/pos_invoice_builder.dart';
import 'package:stock_management/utils/sale_refund.dart';

import '../helpers/credit_note_checks.dart';

void main() {
  final now = DateTime(2026, 12, 23);

  InvoiceModel sale({
    List<PosLine>? lines,
    PosDiscount discount = PosDiscount.none,
    double? paid,
    bool roundOff = false,
    bool inclusive = false,
  }) {
    final settings = BillingSettings(
      defaultTaxRate: 18,
      enableRoundOff: roundOff,
      taxInclusive: inclusive,
    );
    final cart = PosCart(
      id: 'b1',
      createdAt: now,
      discount: discount,
      lines:
          lines ??
          const [
            PosLine(
              id: 'a',
              productId: 'tea',
              name: 'Tea',
              quantity: 3,
              unitPrice: 33.33,
              taxRate: 5,
              location: 'Main',
            ),
            PosLine(
              id: 'b',
              productId: 'soap',
              name: 'Soap',
              quantity: 1,
              unitPrice: 199,
              location: 'Main',
              discount: PosDiscount.percent(10),
            ),
          ],
    );
    final total = cart.totals(settings).grandTotal;
    return buildCounterInvoice(
      cart: cart,
      settings: settings,
      now: now,
      userId: 'u',
      userName: 'U',
      tenders: [PosTender(method: 'cash', amount: paid ?? total)],
    );
  }

  RefundQuote quote(
    InvoiceModel source,
    Map<int, int> quantities, [
    List<InvoiceModel> notes = const [],
  ]) => quoteRefund(
    source: source,
    lines: refundableLines(source, notes),
    quantities: quantities,
  );

  InvoiceModel noteFrom(RefundQuote q) => sale().copyWith(
    invoiceType: InvoiceType.creditNote,
    items: q.items,
    grandTotal: q.total,
  );

  test('one of three comes back at the price it was sold for', () {
    final q = quote(sale(), {0: 1});
    expect(q.total, 35);
    expect(q.totalTax, 1.67);
    expect(q.moneyBack, 35);
    expect(q.items.single.quantity, 1);
  });

  test('a share of the bill discount comes off the refund', () {
    final source = sale(discount: const PosDiscount.percent(10));
    expect(quote(source, {0: 1}).total, 31.5);
  });

  test('returning everything gives back exactly what was charged', () {
    final source = sale(
      discount: const PosDiscount.amount(7.77),
      roundOff: true,
    );
    final all = quote(source, {0: 3, 1: 1});
    expect(all.total, source.grandTotal);

    // And in pieces, it still ends at the same figure.
    final first = quote(source, {0: 2});
    final after = source.copyWith(creditedAmount: first.total);
    final rest = quoteRefund(
      source: after,
      lines: refundableLines(after, [noteFrom(first)]),
      quantities: {0: 1, 1: 1},
    );
    expect(first.total + rest.total, closeTo(source.grandTotal, 0.001));
  });

  test('what has come back cannot come back again', () {
    final source = sale();
    final lines = refundableLines(source, [
      noteFrom(quote(source, {0: 2})),
    ]);
    expect(lines.first.returned, 2);
    expect(lines.first.left, 1);
    final q = quoteRefund(source: source, lines: lines, quantities: {0: 3});
    expect(q.items.single.quantity, 1);
  });

  test('a note raised elsewhere, at a net price, is matched by product', () {
    final source = sale();
    final note = noteFrom(quote(source, {1: 1})).copyWith(
      items: [
        InvoiceItem(
          productId: 'soap',
          productName: 'Soap',
          quantity: 1,
          unitPrice: 179.1,
        ),
      ],
    );
    expect(refundableLines(source, [note])[1].left, 0);
  });

  test('what is still owed is settled before money is handed back', () {
    final source = sale(paid: 100);
    final owed = source.outstanding;
    final all = quote(source, {0: 3, 1: 1});
    expect(all.offBalance, closeTo(owed, 0.001));
    expect(all.moneyBack, closeTo(100, 0.001));
    final small = quote(source, {0: 1});
    expect(small.moneyBack, 0);
    expect(small.offBalance, 35);
  });

  test('prices that include tax are refunded without adding it again', () {
    final source = sale(inclusive: true);
    expect(quote(source, {0: 1}).total, 33.33);
  });

  test('nothing chosen is nothing to refund', () {
    expect(quote(sale(), {}).isEmpty, isTrue);
  });

  test('a whole bill coming back repeats the tax it charged', () {
    // Worked out again from the rounded discount, about one discounted bill in
    // forty came to a paisa more or less tax than it had charged.
    final random = Random(7);
    for (var n = 0; n < 400; n++) {
      final bill = unpaidBill(
        [
          for (var i = 0; i <= random.nextInt(4); i++)
            billLine(
              'p$i',
              quantity: 1 + random.nextInt(5),
              price: (100 + random.nextInt(99900)) / 100,
              tax: const [0.0, 5.0, 12.0, 18.0, 28.0][random.nextInt(5)],
              discount: const [0.0, 7.5, 10.0][random.nextInt(3)],
            ),
        ],
        taxInclusive: random.nextBool(),
        roundOff: random.nextBool(),
        billDiscountPercent: const [3.3, 10.0, 12.5][random.nextInt(3)],
      );
      final all = quote(bill, {
        for (final (i, item) in bill.items.indexed) i: item.quantity,
      });
      expect(all.total, bill.grandTotal);
      expect(all.totalTax, bill.totalTax, reason: 'bill $n');
      expect(all.subtotal, bill.subtotal);
      expect(all.totalDiscount, bill.totalDiscount);
    }
  });

  /// The figures on a note lead from its lines to its total, as on any bill.
  void addsUp(RefundQuote q, InvoiceModel bill, String why) => expect(
    q.subtotal -
        q.totalDiscount +
        (bill.taxInclusive ? 0 : q.totalTax) +
        q.roundOff,
    closeTo(q.total, .011),
    reason: why,
  );

  test('money back without goods takes its own GST along', () {
    final bill = unpaidBill([billLine('tea', quantity: 5, price: 100)]);
    final q = quoteMoney(source: bill, amount: 59);
    expect((q.total, q.totalTax, q.subtotal), (59, 9, 50));
    expect(q.items.single.productId, isEmpty, reason: 'nothing moves');
    expect(q.offBalance, 59);
    addsUp(q, bill, 'money only');
    // No more than what is on the bill.
    expect(quoteMoney(source: bill, amount: 700).total, 590);
    expect(quoteMoney(source: bill, amount: 0).isEmpty, isTrue);

    // Then the goods come back as well. They bring the rest, and no GST twice.
    final after = bill.copyWith(creditedAmount: 59);
    final all = quoteRefund(
      source: after,
      lines: refundableLines(after, [noteFrom(q)]),
      quantities: {0: 5},
    );
    expect((all.total, all.totalTax), (531, 81));
    expect(all.items.single.quantity, 5);
    expect(all.indexes, [0]);
    addsUp(all, after, 'the rest');
  });

  test('goods and money, in any order: the notes undo the bill', () {
    final random = Random(11);
    for (var n = 0; n < 600; n++) {
      // One rate for a bill. With several, money without goods takes their
      // average, and a line that comes back later its own.
      final rate = const [0.0, 5.0, 18.0, 40.0][random.nextInt(4)];
      final bill = unpaidBill(
        [
          for (var i = 0; i <= random.nextInt(4); i++)
            billLine(
              'p$i',
              quantity: 1 + random.nextInt(5),
              price: (100 + random.nextInt(99900)) / 100,
              tax: rate,
              discount: const [0.0, 7.5, 10.0][random.nextInt(3)],
            ),
        ],
        taxInclusive: random.nextBool(),
        roundOff: random.nextBool(),
        billDiscountPercent: const [0.0, 3.3, 12.5][random.nextInt(3)],
      );
      var now = bill;
      final notes = <InvoiceModel>[];
      var tax = 0.0;
      void write(RefundQuote q, String what) {
        addsUp(q, bill, 'bill $n, $what');
        expect(
          q.roundOff.abs(),
          lessThanOrEqualTo(1),
          reason: 'bill $n, $what',
        );
        notes.add(noteFrom(q));
        tax += q.totalTax;
        now = now.copyWith(
          creditedAmount:
              (now.creditedAmount * 100 + q.total * 100).round() / 100,
        );
      }

      for (var step = 0; step < 6; step++) {
        final lines = refundableLines(now, notes);
        if (random.nextInt(3) == 0) {
          final some = quoteMoney(
            source: now,
            amount: now.grandTotal * random.nextInt(20) / 100,
          );
          if (!some.isEmpty && some.total < worthLeftOn(now) - 1) {
            write(some, 'money in step $step');
          }
          continue;
        }
        final q = quoteRefund(
          source: now,
          lines: lines,
          quantities: {
            for (final line in lines) line.index: random.nextInt(line.left + 1),
          },
        );
        if (!q.isEmpty) write(q, 'goods in step $step');
      }
      final lines = refundableLines(now, notes);
      final rest = quoteRefund(
        source: now,
        lines: lines,
        quantities: {for (final line in lines) line.index: line.left},
      );
      if (!rest.isEmpty) write(rest, 'the rest');
      expect(worthLeftOn(now), closeTo(0, .005), reason: 'bill $n');
      // Each paper is rounded by itself.
      expect(
        tax,
        closeTo(bill.totalTax, .02 * notes.length + .16),
        reason: 'GST of bill $n after ${notes.length} notes',
      );
    }
  });
}
