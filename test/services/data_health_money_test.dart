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
}
