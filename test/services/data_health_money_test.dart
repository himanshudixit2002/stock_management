import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/data_health_service.dart';

void main() {
  test('an overpaid bill is described in the shop currency', () {
    final day = DateTime(2026);
    String detail(String symbol) => const DataHealthService()
        .scan(
          products: const [],
          holds: const [],
          salesOrders: const [],
          symbol: symbol,
          invoices: [
            InvoiceModel(
              id: 'i1',
              invoiceNumber: 'INV-1',
              customerId: 'c1',
              status: InvoiceStatus.paid,
              grandTotal: 328381.2,
              amountPaid: 328381.2,
              creditedAmount: 100000,
              invoiceDate: day,
              dueDate: day,
              createdAt: day,
              updatedAt: day,
            ),
          ],
        )
        .expand((check) => check.findings)
        .single
        .detail;

    expect(
      detail('₹'),
      'INV-1: ₹3,28,381.20 paid plus ₹1,00,000.00 credited against a total '
      'of ₹3,28,381.20.',
    );
    expect(detail(r'$'), contains(r'$328,381.20 paid plus $100,000.00'));
  });

  test('a refund is no mistake, and taking money twice still is', () {
    final day = DateTime(2026);
    InvoiceModel doc(
      String id, {
      double paid = 0,
      double credited = 0,
      InvoiceType type = InvoiceType.sales,
      String credits = '',
    }) => InvoiceModel(
      id: id,
      invoiceNumber: id,
      invoiceType: type,
      customerId: 'c1',
      status: InvoiceStatus.paid,
      grandTotal: type == InvoiceType.creditNote ? paid : 100,
      amountPaid: paid,
      creditedAmount: credited,
      payments: [if (paid > 0) PaymentRecord(id: 'p', amount: paid, date: day)],
      linkedSalesOrderId: credits,
      invoiceDate: day,
      dueDate: day,
      createdAt: day,
      updatedAt: day,
    );
    List<String> wrong(List<InvoiceModel> invoices) => const DataHealthService()
        .scan(
          products: const [],
          holds: const [],
          salesOrders: const [],
          invoices: invoices,
        )
        .expand((check) => check.findings)
        .map((f) => f.entityId)
        .toList();

    // Paid 100, 30 of goods came back, and 30 was handed back.
    expect(
      wrong([
        doc('a', paid: 100, credited: 30),
        doc('cn', paid: 30, type: InvoiceType.creditNote, credits: 'a'),
      ]),
      isEmpty,
    );
    // The same, but the 30 was never handed back.
    expect(
      wrong([
        doc('a', paid: 100, credited: 30),
        doc('cn', type: InvoiceType.creditNote, credits: 'a'),
      ]),
      ['a'],
    );
  });
}
