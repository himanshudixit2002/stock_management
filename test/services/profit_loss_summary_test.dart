import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/reports/profit_loss_screen.dart';

void main() {
  final day = DateTime(2026, 4, 10);
  final products = {
    'p1': ProductModel(
      id: 'p1',
      name: 'Tea',
      categoryId: 'c1',
      categoryName: 'Grocery',
      quantity: 20,
      costPrice: 10,
      sellingPrice: 25,
      createdAt: day,
      updatedAt: day,
    ),
  };

  test('merges invoices with unlinked stock-outs without double-counting', () {
    final invoice = InvoiceModel(
      id: 'inv-1',
      invoiceNumber: 'INV-0001',
      customerId: 'c1',
      status: InvoiceStatus.sent,
      items: [
        InvoiceItem(
          productId: 'p1',
          productName: 'Tea',
          quantity: 2,
          unitPrice: 25,
          unitCostAtSale: 10,
        ),
      ],
      invoiceDate: day,
      dueDate: day,
      createdAt: day,
      updatedAt: day,
    );
    final summary = computeProfitLossSummary(
      invoicesInRange: [invoice],
      creditNotesInRange: const [],
      stockOutsInRange: [
        // Linked to INV-0001 -> must be skipped.
        StockTransactionModel(
          id: 't1',
          productId: 'p1',
          productName: 'Tea',
          type: TransactionType.stockOut,
          quantity: 2,
          reason: 'INV #INV-0001',
          userId: 'u1',
          date: day,
          unitCostAtSale: 10,
        ),
        // Unlinked counter sale -> must be merged.
        StockTransactionModel(
          id: 't2',
          productId: 'p1',
          productName: 'Tea',
          type: TransactionType.stockOut,
          quantity: 1,
          reason: 'Counter sale',
          userId: 'u1',
          date: day,
          unitCostAtSale: 10,
        ),
      ],
      knownSalesInvoiceNumbers: const {'inv-0001'},
      productsById: products,
    );

    expect(summary.revenue, 75);
    expect(summary.cost, 30);
    expect(summary.grossProfit, 45);
  });

  test(
    'allocates invoiceDiscount proportionally and nets out credit notes',
    () {
      final invoice = InvoiceModel(
        id: 'inv-2',
        invoiceNumber: 'INV-0002',
        customerId: 'c1',
        status: InvoiceStatus.sent,
        invoiceDiscount: 20,
        items: [
          InvoiceItem(
            productId: 'p1',
            productName: 'Tea',
            quantity: 4,
            unitPrice: 25,
            unitCostAtSale: 10,
          ),
        ],
        invoiceDate: day,
        dueDate: day,
        createdAt: day,
        updatedAt: day,
      );
      final cn = InvoiceModel(
        id: 'cn-1',
        invoiceType: InvoiceType.creditNote,
        invoiceNumber: 'CN-0001',
        customerId: 'c1',
        status: InvoiceStatus.sent,
        items: [
          InvoiceItem(
            productId: 'p1',
            productName: 'Tea',
            quantity: 1,
            unitPrice: 20,
            unitCostAtSale: 10,
          ),
        ],
        subtotal: 20,
        grandTotal: 20,
        invoiceDate: day,
        dueDate: day,
        createdAt: day,
        updatedAt: day,
      );
      final summary = computeProfitLossSummary(
        invoicesInRange: [invoice],
        creditNotesInRange: [cn],
        stockOutsInRange: const [],
        knownSalesInvoiceNumbers: const {'inv-0002'},
        productsById: products,
      );

      // Invoice revenue: 100 - 20 discount = 80; minus CN 20 = 60.
      // Invoice cost: 40; minus CN 10 = 30.
      expect(summary.revenue, 60);
      expect(summary.cost, 30);
      expect(summary.grossProfit, 30);
    },
  );
}
