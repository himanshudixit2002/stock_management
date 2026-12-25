import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/quotation_model.dart';
import 'package:stock_management/utils/bill_sums.dart';

/// One place adds up a bill. A quotation, and the bill that comes of it, have to
/// say the same, whatever the shop's settings are by then.
void main() {
  final day = DateTime(2026, 12, 25);
  const lines = [
    QuotationLine(
      productId: 'a',
      quantity: 3,
      unitPrice: 118,
      discountPercent: 10,
      taxRate: 18,
    ),
    QuotationLine(productId: 'b', quantity: 2, unitPrice: 52.37, taxRate: 5),
    QuotationLine(productId: 'c', quantity: 1, unitPrice: 33.33),
  ];

  InvoiceModel billOf(QuotationModel quote, BillingSettings shop) => withSums(
    InvoiceModel(
      id: 'b',
      invoiceNumber: '',
      customerId: 'k',
      items: [
        for (final line in quote.lines)
          InvoiceItem(
            productId: line.productId,
            quantity: line.quantity,
            unitPrice: line.unitPrice,
            discountPercent: line.discountPercent,
            taxRate: line.taxRate,
          ),
      ],
      invoiceDate: day,
      dueDate: day,
      createdAt: day,
      updatedAt: day,
    ),
    shop: shop,
    gstInside: quote.taxInclusive,
  );

  for (final inside in [true, false]) {
    for (final rounds in [true, false]) {
      test('quote and bill agree, GST inside: $inside, rounded: $rounds', () {
        final quote = QuotationModel(
          id: 'q',
          lines: lines,
          taxInclusive: inside,
          roundsOff: rounds,
          createdAt: day,
          updatedAt: day,
        );
        // The shop has turned its prices round since.
        final bill = billOf(
          quote,
          BillingSettings(taxInclusive: !inside, enableRoundOff: rounds),
        );
        expect(bill.grandTotal, quote.grandTotal);
        expect(bill.totalTax, quote.totalTax);
        expect(bill.amountDue, quote.grandTotal);
        if (rounds) expect(quote.grandTotal, quote.grandTotal.round());
        expect(
          quote.lines.fold(0.0, (all, line) => all + quote.amountOf(line)),
          closeTo(quote.grandTotal - quote.sums.roundOff, .011),
        );
      });
    }
  }

  test('a quote from before has GST on top and no rounding', () {
    final old = QuotationModel.fromMap({
      'lines': [lines.first.toMap()],
      'grandTotal': 375.95,
    }, 'q');
    expect(old.grandTotal, 375.95);
    expect(old.amountOf(old.lines.single), closeTo(375.948, .0001));
  });

  test('a paper that is no bill asks for nothing', () {
    final paper = billOf(
      QuotationModel(id: 'q', lines: lines, createdAt: day, updatedAt: day),
      const BillingSettings(),
    ).copyWith(invoiceType: InvoiceType.proforma);
    expect(withSums(paper, shop: const BillingSettings()).amountDue, 0);
  });
}
