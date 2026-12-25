import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/thermal_receipt_text.dart';
import 'package:stock_management/utils/bill_foot.dart';

/// Total, paid and due add up on the paper, also after goods came back.
void main() {
  InvoiceModel bill({double paid = 0, double credited = 0, double letGo = 0}) {
    final day = DateTime(2026, 12, 25);
    return InvoiceModel(
      id: 'b',
      invoiceNumber: 'INV-1',
      customerId: 'asha',
      status: InvoiceStatus.sent,
      items: [
        InvoiceItem(
          productId: 'tea',
          productName: 'Tea',
          quantity: 10,
          unitPrice: 100,
        ),
      ],
      subtotal: 1000,
      grandTotal: 1000,
      amountPaid: paid,
      creditedAmount: credited,
      letGoAmount: letGo,
      invoiceDate: day,
      dueDate: day,
      createdAt: day,
      updatedAt: day,
    );
  }

  for (final (paid, credited, letGo, rows) in const [
    // Not paid, 400 came back: 600 is due.
    (0.0, 400.0, 0.0, [('Credit note', -400.0)]),
    // Paid, 400 came back and was given back.
    (1000.0, 400.0, 0.0, [('Credit note', -400.0), ('Money back', 400.0)]),
    // 700 paid, 400 came back: 300 was open, 100 given back.
    (700.0, 400.0, 0.0, [('Credit note', -400.0), ('Money back', 100.0)]),
    // Ten rupees that were let go are said by themselves.
    (990.0, 10.0, 10.0, <(String, double)>[]),
    (0.0, 0.0, 0.0, <(String, double)>[]),
  ]) {
    test('$paid paid, $credited credited, $letGo let go', () {
      final paper = bill(paid: paid, credited: credited, letGo: letGo);
      final off = takenOff(paper);
      expect(off, rows);
      expect(
        paper.grandTotal -
            paper.amountPaid -
            paper.letGoAmount +
            off.fold(0.0, (sum, row) => sum + row.$2),
        closeTo(paper.outstanding, .001),
      );
    });
  }

  test('the small receipt says it too', () {
    final text = ThermalReceiptText.format(
      bill(credited: 400),
      const BillingSettings(),
    );
    expect(text, contains(RegExp(r'Credit note\s+-₹?\S*400\.00')));
    expect(text, contains(RegExp(r'Due\s+\S*600\.00')));
  });
}
