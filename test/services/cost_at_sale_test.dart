import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/cost_at_sale.dart';

ProductModel _product({double cost = 10}) => ProductModel(
  id: 'p1',
  name: 'Widget',
  categoryId: 'cat1',
  quantity: 20,
  costPrice: cost,
  sellingPrice: 25,
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

void main() {
  group('snapshotting', () {
    test('copies live costPrice onto a new sales-order line', () {
      final item = CostAtSale.snapshotSOItem(
        SOItem(productId: 'p1', quantity: 2, unitPrice: 25),
        {'p1': _product(cost: 11)},
      );
      expect(item.unitCostAtSale, 11);
    });

    test('does not rewrite a cost that was already frozen', () {
      final item = CostAtSale.snapshotSOItem(
        SOItem(productId: 'p1', quantity: 2, unitPrice: 25, unitCostAtSale: 11),
        {'p1': _product(cost: 99)},
      );
      expect(item.unitCostAtSale, 11);
    });

    test('later product cost changes do not mutate a stored snapshot', () {
      final sold = CostAtSale.snapshotInvoiceItem(
        InvoiceItem(productId: 'p1', quantity: 1, unitPrice: 25),
        {'p1': _product(cost: 10)},
      );
      final afterEdit = _product(cost: 40);
      expect(sold.unitCostAtSale, 10);
      expect(afterEdit.costPrice, 40);
      expect(
        CostAtSale.snapshotInvoiceItem(sold, {'p1': afterEdit}).unitCostAtSale,
        10,
      );
    });

    test('preserve keeps a legacy null instead of backfilling live cost', () {
      final preserved = CostAtSale.preserveInvoiceItems(
        incoming: [
          InvoiceItem(
            productId: 'p1',
            quantity: 1,
            unitPrice: 25,
            unitCostAtSale: 15,
          ),
        ],
        existing: [InvoiceItem(productId: 'p1', quantity: 1, unitPrice: 25)],
        products: {'p1': _product(cost: 15)},
      );
      expect(preserved.single.unitCostAtSale, isNull);
    });

    test(
      'editing a line cannot replace the stored snapshot with live cost',
      () {
        final preserved = CostAtSale.preserveInvoiceItems(
          incoming: [
            InvoiceItem(
              productId: 'p1',
              quantity: 2,
              unitPrice: 25,
              unitCostAtSale: 40,
            ),
          ],
          existing: [
            InvoiceItem(
              productId: 'p1',
              quantity: 1,
              unitPrice: 25,
              unitCostAtSale: 10,
            ),
          ],
          products: {'p1': _product(cost: 40)},
        );
        expect(preserved.single.unitCostAtSale, 10);
      },
    );

    test('a new line added on edit snapshots the current cost', () {
      final preserved = CostAtSale.preserveSOItems(
        incoming: [
          SOItem(productId: 'p1', quantity: 1, unitCostAtSale: 8),
          SOItem(productId: 'p2', quantity: 1),
        ],
        existing: [SOItem(productId: 'p1', quantity: 1, unitCostAtSale: 8)],
        products: {
          'p1': _product(cost: 99),
          'p2': ProductModel(
            id: 'p2',
            name: 'Bolt',
            categoryId: 'cat1',
            quantity: 10,
            costPrice: 3,
            sellingPrice: 6,
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
          ),
        },
      );
      expect(preserved[0].unitCostAtSale, 8);
      expect(preserved[1].unitCostAtSale, 3);
    });
  });

  group('carry-over and reversals', () {
    test('invoice-from-SO copies the order line snapshot', () {
      final invoiceItems = CostAtSale.carrySOCostsOntoInvoice(
        invoiceItems: [
          InvoiceItem(productId: 'p1', quantity: 2, unitPrice: 25),
        ],
        orderItems: [
          SOItem(
            productId: 'p1',
            quantity: 2,
            unitPrice: 25,
            unitCostAtSale: 9,
          ),
        ],
      );
      expect(invoiceItems.single.unitCostAtSale, 9);
    });

    test('invoice-from-SO keeps frozen SO cost over incoming live cost', () {
      final invoiceItems = CostAtSale.carrySOCostsOntoInvoice(
        invoiceItems: [
          InvoiceItem(
            productId: 'p1',
            quantity: 2,
            unitPrice: 25,
            unitCostAtSale: 40,
          ),
        ],
        orderItems: [
          SOItem(
            productId: 'p1',
            quantity: 2,
            unitPrice: 25,
            unitCostAtSale: 9,
          ),
        ],
      );
      expect(invoiceItems.single.unitCostAtSale, 9);
    });

    test('SO-from-invoice copies the invoice line snapshot', () {
      final orderItems = CostAtSale.carryInvoiceCostsOntoSO(
        orderItems: [SOItem(productId: 'p1', quantity: 2, unitPrice: 25)],
        invoiceItems: [
          InvoiceItem(
            productId: 'p1',
            quantity: 2,
            unitPrice: 25,
            unitCostAtSale: 9,
          ),
        ],
      );
      expect(orderItems.single.unitCostAtSale, 9);
    });

    test('returns keep the original frozen cost on the source line', () {
      final order = SalesOrderModel(
        id: 'so1',
        customerId: 'c1',
        items: [
          SOItem(
            productId: 'p1',
            quantity: 5,
            dispatchedQuantity: 5,
            unitPrice: 25,
            unitCostAtSale: 9,
          ),
        ],
        createdAt: DateTime(2026, 3, 1),
        updatedAt: DateTime(2026, 3, 1),
      );
      expect(CostAtSale.costForProductOnOrder(order, 'p1'), 9);

      final restored = StockTransactionModel(
        id: 'r1',
        productId: 'p1',
        type: TransactionType.stockIn,
        quantity: 2,
        userId: 'u1',
        date: DateTime(2026, 3, 4),
        unitCostAtSale: CostAtSale.costForProductOnOrder(order, 'p1'),
      );
      expect(restored.unitCostAtSale, 9);
    });

    test(
      'cancellations keep the original frozen cost, including genuine zero',
      () {
        final invoice = InvoiceModel(
          id: 'inv1',
          invoiceNumber: 'INV-1',
          customerId: 'c1',
          status: InvoiceStatus.sent,
          items: [
            InvoiceItem(
              productId: 'p1',
              quantity: 3,
              unitPrice: 25,
              unitCostAtSale: 0,
            ),
          ],
          invoiceDate: DateTime(2026, 3, 1),
          dueDate: DateTime(2026, 3, 8),
          createdAt: DateTime(2026, 3, 1),
          updatedAt: DateTime(2026, 3, 1),
        );
        expect(CostAtSale.costForProductOnInvoice(invoice, 'p1'), 0);

        final reversal = StockTransactionModel(
          id: 'c1',
          productId: 'p1',
          type: TransactionType.stockIn,
          quantity: 3,
          userId: 'u1',
          date: DateTime(2026, 3, 5),
          reason: 'Cancelled INV #INV-1',
          unitCostAtSale: CostAtSale.costForProductOnInvoice(invoice, 'p1'),
        );
        expect(reversal.unitCostAtSale, 0);
        expect(
          CostAtSale.snapshotFromProduct(_product(cost: 40)),
          40,
          reason:
              'a later live cost must not replace the cancelled line snapshot',
        );
      },
    );
  });

  group('margin calculation', () {
    InvoiceModel invoice(
      List<InvoiceItem> items, {
      bool taxInclusive = false,
    }) => InvoiceModel(
      id: 'inv1',
      invoiceNumber: 'INV-1',
      customerId: 'c1',
      status: InvoiceStatus.sent,
      items: items,
      taxInclusive: taxInclusive,
      invoiceDate: DateTime(2026, 3, 1),
      dueDate: DateTime(2026, 3, 8),
      createdAt: DateTime(2026, 3, 1),
      updatedAt: DateTime(2026, 3, 1),
    );

    test('excludes legacy null cost rows and includes genuine zero cost', () {
      final totals = CostAtSale.invoiceMargins([
        invoice([
          InvoiceItem(productId: 'legacy', quantity: 2, unitPrice: 50),
          InvoiceItem(
            productId: 'freebie',
            quantity: 1,
            unitPrice: 20,
            unitCostAtSale: 0,
          ),
          InvoiceItem(
            productId: 'p1',
            quantity: 2,
            unitPrice: 30,
            unitCostAtSale: 10,
          ),
        ]),
      ]);

      expect(totals.excludedLegacyLines, 1);
      expect(totals.includedLines, 2);
      // zero-cost line: 20; normal line: (30-10)*2 = 40; total profit 60
      expect(totals.revenue, 80);
      expect(totals.cost, 20);
      expect(totals.profit, 60);
    });

    test('tax inside the price is not counted as margin', () {
      InvoiceItem item(double price) => InvoiceItem(
        productId: 'p1',
        quantity: 2,
        unitPrice: price,
        discountPercent: 10,
        taxRate: 18,
        unitCostAtSale: 70,
      );
      final totals = CostAtSale.invoiceMargins([
        invoice([item(118)], taxInclusive: true),
        invoice([item(100)]),
      ]);

      // Each bill is worth 180 before tax and cost 140.
      expect(totals.revenue, closeTo(360, 1e-9));
      expect(totals.cost, 280);
      expect(totals.profit, closeTo(80, 1e-9));
    });

    test('stock-out margin skips rows without unitCostAtSale', () {
      final totals = CostAtSale.stockOutMargins(
        transactions: [
          StockTransactionModel(
            id: '1',
            productId: 'p1',
            type: TransactionType.stockOut,
            quantity: 2,
            userId: 'u1',
            date: DateTime(2026, 3, 1),
          ),
          StockTransactionModel(
            id: '2',
            productId: 'p1',
            type: TransactionType.stockOut,
            quantity: 2,
            userId: 'u1',
            date: DateTime(2026, 3, 2),
            unitCostAtSale: 0,
          ),
        ],
        unitPriceOf: (_) => 15,
      );
      expect(totals.excludedLegacyLines, 1);
      expect(totals.includedLines, 1);
      expect(totals.revenue, 30);
      expect(totals.cost, 0);
      expect(totals.profit, 30);
    });
  });
}
