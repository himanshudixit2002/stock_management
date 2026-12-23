import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/tax_summary_service.dart';
import 'package:stock_management/utils/credit_note_builder.dart';

import '../helpers/credit_note_checks.dart';

void main() {
  InvoiceModel credit(
    InvoiceModel bill,
    double amount, {
    List<InvoiceItem>? returned,
  }) => buildCreditNote(
    source: bill,
    amount: amount,
    returned: returned,
    number: 'CN-0001',
    reason: 'Goodwill',
    userId: 'u1',
    userName: 'Owner',
    now: DateTime.now(),
  );

  test('any whole bill cancels to the paisa, rate by rate', () {
    final random = Random(7);
    const rates = [0.0, 5.0, 12.0, 18.0, 40.0];
    for (var n = 0; n < 300; n++) {
      final bill = unpaidBill(
        [
          for (var i = 0; i <= random.nextInt(6); i++)
            billLine(
              'p$i',
              quantity: 1 + random.nextInt(9),
              price: (1 + random.nextInt(50000)) / 100,
              tax: rates[random.nextInt(rates.length)],
              discount: random.nextBool() ? random.nextInt(40) / 2 : 0,
            ),
        ],
        taxInclusive: random.nextBool(),
        interState: random.nextBool(),
        roundOff: random.nextBool(),
        billDiscountPercent: random.nextBool() ? random.nextInt(30) / 2 : 0,
      );
      final everything = billedLinesFor(bill, {
        for (final item in bill.items) item.productId: item.quantity,
      });
      expect(billedFor(bill, everything), bill.grandTotal);

      for (final note in [
        credit(bill, bill.grandTotal),
        credit(bill, bill.grandTotal, returned: everything),
      ]) {
        final summary = TaxSummaryService.build([
          bill,
          note,
        ], TaxPeriod.month(DateTime.now()));
        List<List<double>> figures(TaxSide side) => [
          for (final s in side.slabs)
            [s.rate, s.taxableValue, s.taxAmount, s.cgst, s.sgst, s.igst],
        ];
        List<double> totals(InvoiceModel doc) => [
          doc.subtotal - doc.totalDiscount,
          doc.totalTax,
          doc.cgstTotal,
          doc.sgstTotal,
          doc.igstTotal,
          doc.roundOff,
          doc.grandTotal,
        ];

        expect(figures(summary.credits), figures(summary.output));
        expect(totals(note), totals(bill), reason: 'bill $n');
      }
    }
  });

  test('part credits add up to the whole bill', () {
    for (final MapEntry(key: kind, value: bill) in billsToCancel.entries) {
      final third = (bill.grandTotal / 3 * 100).floorToDouble() / 100;
      final notes = [
        credit(bill, third),
        credit(bill, third),
        credit(bill, bill.grandTotal - third * 2),
      ];

      expect(
        notes.fold(0.0, (sum, n) => sum + n.totalTax),
        closeTo(bill.totalTax, 0.02),
        reason: kind,
      );
    }
  });

  test('a bill made with tax switched off gives none back', () {
    final bill = unpaidBill([billLine('a', price: 118)], taxEnabled: false);
    final note = credit(bill, bill.grandTotal);

    expect(note.taxEnabled, isFalse);
    expect(note.totalTax, 0);
    expect(note.subtotal, 118);
  });

  // Bills only began saving whether they were taxed in December 2026. An older
  // one made with tax off reads as taxed, with the shop's rate on its lines.
  for (final inclusive in [false, true]) {
    test('an older untaxed bill gives no tax back, inclusive $inclusive', () {
      final bill = unpaidBill(
        [billLine('a', quantity: 2, price: 118)],
        taxEnabled: false,
        taxInclusive: inclusive,
      ).copyWith(taxEnabled: true);
      final whole = credit(bill, bill.grandTotal);
      final part = credit(bill, 100);
      final goods = credit(bill, 118, returned: billedLinesFor(bill, {'a': 1}));

      for (final note in [whole, part, goods]) {
        expect(note.totalTax, 0);
        expect(note.cgstTotal + note.sgstTotal + note.igstTotal, 0);
        expect(note.subtotal, note.grandTotal);
      }
      expectCancelsInGstReports(bill, whole);
    });
  }

  test('a bill with no lines still gets a note for the amount', () {
    final bill = unpaidBill([billLine('a', price: 118)]).copyWith(items: []);
    final note = credit(bill, 50);

    expect(note.items, isEmpty);
    expect(note.subtotal, 50);
    expect(note.grandTotal, 50);
    expect(note.roundOff, 0);
  });

  group('goods that came back', () {
    test('keep their product, price, rate and cost', () {
      final bill = unpaidBill([
        billLine('a', quantity: 3, price: 118, discount: 10),
        billLine('b', price: 105, tax: 5),
      ], taxInclusive: true);
      final line = billedLinesFor(bill, {'a': 2}).single;

      expect(line.productId, 'a');
      expect(line.quantity, 2);
      expect(line.unitPrice, 118);
      expect(line.discountPercent, 10);
      expect(line.taxRate, 18);
      expect(line.unitCostAtSale, 40);
    });

    test('billed on several lines come back at the average price', () {
      final bill = unpaidBill([
        billLine('a', quantity: 2, price: 100),
        billLine('a', quantity: 2, price: 100, discount: 50),
      ]);

      expect(
        billedLinesFor(bill, {
          'a': 3,
        }).map((l) => (l.quantity, l.unitPrice, l.discountPercent)),
        [(2, 75.0, 0.0), (1, 75.0, 0.0)],
      );
    });

    test('billed on several lines keep each price when all come back', () {
      final bill = unpaidBill([
        billLine('a', quantity: 2, price: 100),
        billLine('a', quantity: 2, price: 50, tax: 5),
      ]);

      expect(
        billedLinesFor(bill, {
          'a': 4,
        }).map((l) => (l.quantity, l.unitPrice, l.taxRate)),
        [(2, 100.0, 18.0), (2, 50.0, 5.0)],
      );
    });

    test('credited for less than their price keep the tax in proportion', () {
      final bill = unpaidBill([billLine('a', price: 118)], taxInclusive: true);
      final note = credit(bill, 59, returned: billedLinesFor(bill, {'a': 1}));

      expect(note.items.single.quantity, 1);
      expect(note.items.single.unitPrice, 59);
      expect(note.totalTax, 9);
    });
  });
}
