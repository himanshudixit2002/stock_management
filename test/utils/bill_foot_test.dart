import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/customer_sales.dart';
import 'package:stock_management/services/thermal_receipt_text.dart';
import 'package:stock_management/utils/bill_foot.dart';
import 'package:stock_management/utils/khata_words.dart';
import 'package:stock_management/utils/whatsapp_share.dart';

/// The two small lines that end quarrels: what is owed in all, and who took it.
void main() {
  final day = DateTime(2026, 12, 25);
  InvoiceModel bill({
    double total = 540,
    double paid = 0,
    double? before,
    String took = '',
    String id = '1',
    DateTime? at,
  }) => InvoiceModel(
    id: id,
    invoiceNumber: 'INV-$id',
    customerId: 'sharma',
    customerName: 'Sharma ji',
    status: paid >= total ? InvoiceStatus.paid : InvoiceStatus.sent,
    items: [
      InvoiceItem(
        productId: '',
        productName: 'Rice',
        quantity: 2,
        unitPrice: total / 2,
      ),
    ],
    grandTotal: total,
    amountPaid: paid,
    amountDue: total - paid,
    owedBefore: before,
    collectedBy: took,
    invoiceDate: at ?? day,
    dueDate: at ?? day,
    createdAt: at ?? day,
    updatedAt: at ?? day,
  );

  test('this bill, from before, in all', () {
    expect(billFoot(bill(before: 1650)), [
      ('Left of this bill', 540),
      ('From before', 1650),
      ('To pay in all', 2190),
    ]);
    // Paid at once: one number says it.
    expect(billFoot(bill(before: 1650, paid: 540)), [('From before', 1650)]);
    // The shop holds 200 of theirs.
    expect(billFoot(bill(before: -200)), [
      ('Left of this bill', 540),
      ('Kept for you', 200),
      ('To pay in all', 340),
    ]);
    expect(billFoot(bill(before: -800)).last, ('Then still kept', 260));
    expect(billFoot(bill(before: 0)), isEmpty);
    expect(billFoot(bill()), isEmpty);
  });

  test('it is on the paper and in the chat, and never in the database', () {
    const bs = BillingSettings(businessName: 'Verma Kirana');
    final sold = bill(before: 1650, took: 'Ramu');
    final paper = ThermalReceiptText.format(sold, bs, columns: 32);
    expect(paper, contains(RegExp(r'Taken by +Ramu')));
    expect(paper, contains(RegExp(r'From before +₹?1,650\.00')));
    expect(paper, contains(RegExp(r'To pay in all +₹?2,190\.00')));

    final chat = WhatsAppShare.buildInvoiceMessage(sold, bs);
    expect(chat, contains('From before: ₹1,650.00'));
    expect(chat, contains('To pay in all: ₹2,190.00'));
    expect(
      WhatsAppShare.buildInvoiceMessage(
        sold,
        bs,
        language: WhatsAppShareLanguage.hinglish,
      ),
      contains('Kul baaki: ₹2,190.00'),
    );
    expect(sold.toMap().keys, isNot(contains('owedBefore')));
    expect(InvoiceModel.fromMap(sold.toMap(), '1').collectedBy, 'Ramu');
    // Nobody was sent: nothing is written, as before.
    expect(bill().toMap().keys, isNot(contains('collectedBy')));
  });

  test('the khata says who took it, the counter knows whom they send', () {
    expect(whatWasIn(bill(took: 'Ramu')), 'Rice ×2');
    final bills = [
      bill(id: '1', took: 'Ramu', at: DateTime(2026, 11, 1)),
      bill(id: '2', took: 'The driver', at: DateTime(2026, 12, 1)),
      bill(id: '3', took: 'Ramu', at: DateTime(2026, 12, 20)),
      bill(id: '4'),
    ];
    expect(CustomerSales.sentBefore(bills, 'sharma'), ['Ramu', 'The driver']);
    expect(CustomerSales.sentBefore(bills, 'asha'), isEmpty);
    expect(CustomerSales.sentBefore(bills, ''), isEmpty);
  });
}
