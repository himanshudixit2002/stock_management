import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/quotation_model.dart';
import 'package:stock_management/services/billing_pdf_service.dart';
import 'package:stock_management/utils/quotation_paper.dart';
import 'package:stock_management/utils/whatsapp_share.dart';

/// A quotation as it leaves the shop.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const shop = BillingSettings(
    businessName: 'Gupta Kirana',
    businessState: '27',
    upiId: 'gupta@upi',
  );

  QuotationModel quote({
    int things = 2,
    bool inside = false,
    String name = 'Asha',
    String unit = 'pcs',
  }) => QuotationModel(
    id: 'q1',
    quoteNumber: 'QT-0007',
    customerId: 'asha',
    customerName: name,
    customerPhone: '98111 00001',
    status: QuotationStatus.draft,
    lines: [
      for (var i = 0; i < things; i++)
        QuotationLine(
          productId: 'p$i',
          productName: 'Masala Chai ${250 + i}g',
          unit: unit,
          quantity: 24,
          unitPrice: 128,
          discountPercent: i == 1 ? 2.5 : 0,
          taxRate: 5,
        ),
    ],
    notes: 'With delivery.',
    validUntil: DateTime(2027, 1, 5),
    taxInclusive: inside,
    createdAt: DateTime(2026, 12, 25),
    updatedAt: DateTime(2026, 12, 25),
  );

  test('says each price, the sum and how long it holds', () {
    final text = WhatsAppShare.buildQuotationMessage(quote(), shop);
    expect(text.split('\n').take(12), [
      'Namaste Asha, this is Gupta Kirana.',
      'Our prices for you (QT-0007):',
      '',
      '- Masala Chai 250g, 24 pcs x ₹128 = ₹3,072',
      '- Masala Chai 251g, 24 pcs x ₹128 (-2.5%) = ₹2,995.20',
      '',
      'GST: ₹303.36',
      'Total: ₹6,370.56',
      'These prices hold until 05 Jan 2027.',
      '',
      'With delivery.',
      '',
    ]);
    expect(text, contains('Shall we send it? Just answer here.'));
    // Nobody pays an offer.
    expect(text, isNot(contains('gupta@upi')));
  });

  test('in Hinglish, and with the GST in the price', () {
    final text = WhatsAppShare.buildQuotationMessage(
      quote(inside: true),
      shop,
      language: WhatsAppShareLanguage.hinglish,
    );
    expect(text, contains('Namaste Asha, Gupta Kirana se.'));
    expect(text, contains('GST daam mein hai'));
    expect(text, contains('Kul: ₹6,067.20'));
    expect(text, contains('05 Jan 2027 tak yahi daam.'));
  });

  test('a long list still fits into a link, and says what is missing', () {
    final long = quote(things: 140, name: 'मेहता और बेटे', unit: 'नग');
    final text = WhatsAppShare.buildQuotationMessage(long, shop);
    expect(WhatsAppShare.fitsInLink(long.customerPhone, text), isTrue);
    final shown = '\n- Masala'.allMatches(text).length;
    expect(shown, greaterThan(10));
    expect(text, contains('- and ${140 - shown} more'));
    // The sum is still that of all.
    expect(text, contains('Total: ₹4,5'));
  });

  test('its paper has the sums of the promise and the state of the buyer', () {
    final buyer = CustomerModel(
      id: 'asha',
      name: 'Asha',
      state: '29',
      gstin: '29AAPFU0939F1ZV',
      address: '14, Old Market Road',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    for (final inside in [true, false]) {
      final quotation = quote(inside: inside);
      final paper = quotationPaper(
        quotation,
        // The shop charges the other way round by now.
        shop: shop.copyWith(taxInclusive: !inside, enableRoundOff: true),
        customer: buyer,
      );
      expect(paper.grandTotal, quotation.grandTotal);
      expect(paper.totalTax, quotation.totalTax);
      expect(paper.taxInclusive, inside);
      expect((paper.igstTotal, paper.cgstTotal), (quotation.totalTax, 0));
      expect(paper.customerAddress, '14, Old Market Road');
      expect(paper.outstanding, 0, reason: 'nobody owes an offer');
    }
  });

  test('goes out as a PDF of its own', () async {
    final quotation = quote(things: 40);
    final pdf = await BillingPdfService().generateQuotationPdf(
      quotation,
      quotationPaper(quotation, shop: shop),
      shop,
    );
    expect(pdf.fileName, startsWith('quotation_QT-0007_'));
    expect(pdf.bytes.length, greaterThan(2000));
  });
}
