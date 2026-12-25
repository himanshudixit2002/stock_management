import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/thermal_receipt_text.dart';

/// The paper of a credit note asked the customer to pay it: "Not paid", "Due
/// 400.00". The page on the screen had been cured of that, the paper had not.
void main() {
  final day = DateTime(2026, 12, 3);
  const bs = BillingSettings(businessName: 'Gupta Kirana');

  InvoiceModel note({double back = 0}) => InvoiceModel(
    id: 'cn',
    invoiceType: InvoiceType.creditNote,
    invoiceNumber: 'CN-0001',
    customerId: 'asha',
    customerName: 'Asha',
    status: InvoiceStatus.sent,
    items: [
      InvoiceItem(
        productId: 'tea',
        productName: 'Tea',
        quantity: 2,
        unitPrice: 200,
      ),
    ],
    subtotal: 400,
    grandTotal: 400,
    amountPaid: back,
    payments: [if (back > 0) PaymentRecord(id: 'r', amount: back, date: day)],
    invoiceDate: day,
    dueDate: day,
    createdAt: day,
    updatedAt: day,
  );

  test('money taken off a debt is not asked for', () {
    final paper = ThermalReceiptText.format(note(), bs);
    expect(paper, contains('400.00'));
    for (final word in ['Due', 'Not paid', 'Paid']) {
      expect(paper, isNot(contains(word)), reason: word);
    }
  });

  test('money handed back is called that', () {
    final paper = ThermalReceiptText.format(note(back: 400), bs);
    expect(paper, contains('Given back'));
    expect(paper, isNot(contains('Due')));
  });

  test('a bill still says what is left', () {
    final paper = ThermalReceiptText.format(
      note().copyWith(invoiceType: InvoiceType.sales, amountPaid: 100),
      bs,
    );
    expect(paper, contains('Due'));
    expect(paper, contains('300.00'));
  });
}
