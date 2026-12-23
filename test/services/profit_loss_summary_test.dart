import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/reports/profit_loss_screen.dart';
import 'package:stock_management/utils/invoice_totals.dart';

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

  group('bills whose prices already include tax', () {
    InvoiceItem line(
      String id,
      double price, {
      double taxRate = 0,
      double cost = 0,
      int quantity = 1,
    }) => InvoiceItem(
      productId: id,
      productName: id,
      quantity: quantity,
      unitPrice: price,
      taxRate: taxRate,
      unitCostAtSale: cost,
    );

    /// A document with the totals the app would have saved on it. [amount] and
    /// [amountTax] stand in for them on a credit note that has no lines.
    InvoiceModel doc(
      List<InvoiceItem> items, {
      String id = 'inv-1',
      InvoiceType type = InvoiceType.sales,
      bool taxInclusive = true,
      bool taxEnabled = true,
      double invoiceDiscount = 0,
      double amount = 0,
      double amountTax = 0,
      String creditedInvoiceId = '',
    }) {
      final totals = calculateInvoiceTotals(
        lines: [
          for (final i in items)
            InvoiceTotalsLineInput(
              quantity: i.quantity,
              unitPrice: i.unitPrice,
              lineTaxRate: i.taxRate,
            ),
        ],
        invoiceDiscountAmount: invoiceDiscount,
        taxEnabled: taxEnabled,
        taxInclusive: taxInclusive,
      );
      return InvoiceModel(
        id: id,
        invoiceType: type,
        invoiceNumber: id.toUpperCase(),
        customerId: 'c1',
        status: InvoiceStatus.sent,
        items: items,
        taxInclusive: taxInclusive,
        taxEnabled: taxEnabled,
        subtotal: items.isEmpty ? amount : totals.subtotal,
        totalDiscount: totals.totalDiscount,
        invoiceDiscount: totals.invoiceDiscount,
        totalTax: items.isEmpty ? amountTax : totals.totalTax,
        grandTotal: items.isEmpty ? amount : totals.grandTotal,
        linkedSalesOrderId: creditedInvoiceId,
        invoiceDate: day,
        dueDate: day,
        createdAt: day,
        updatedAt: day,
      );
    }

    ProfitLossSummary summarise(
      List<InvoiceModel> invoices, {
      List<InvoiceModel> creditNotes = const [],
    }) => computeProfitLossSummary(
      invoicesInRange: invoices,
      creditNotesInRange: creditNotes,
      stockOutsInRange: const [],
      knownSalesInvoiceNumbers: const {},
      productsById: products,
      salesInvoicesById: {for (final i in invoices) i.id: i},
    );

    test('revenue and profit leave out the tax inside the price', () {
      final summary = summarise([
        doc([line('p1', 118, taxRate: 18, cost: 70)]),
      ]);

      expect(summary.revenue, closeTo(100, 1e-9));
      expect(summary.cost, 70);
      expect(summary.grossProfit, closeTo(30, 1e-9));
      expect(summary.byProduct['p1']!.revenue, closeTo(100, 1e-9));
      expect(summary.byCategory['Grocery']!.revenue, closeTo(100, 1e-9));
      expect(summary.byDay.values.single.revenue, closeTo(100, 1e-9));
    });

    test('each line loses its own rate on a mixed 0, 5 and 18 bill', () {
      final summary = summarise([
        doc([
          line('exempt', 100, cost: 60),
          line('five', 105, taxRate: 5, cost: 60),
          line('eighteen', 118, taxRate: 18, cost: 60),
        ]),
      ]);

      expect(summary.byProduct['exempt']!.revenue, 100);
      expect(summary.byProduct['five']!.revenue, closeTo(100, 1e-9));
      expect(summary.byProduct['eighteen']!.revenue, closeTo(100, 1e-9));
      expect(summary.revenue, closeTo(300, 1e-9));
      expect(summary.grossProfit, closeTo(120, 1e-9));
    });

    test('a bill discount comes off before the tax is taken out', () {
      // 223 on the shelf, less 22.30 (10%), is 200.70 paid. That is 94.50 at
      // 5% and 106.20 at 18%, so 90 + 90 of value.
      final summary = summarise([
        doc([
          line('five', 105, taxRate: 5, cost: 60),
          line('eighteen', 118, taxRate: 18, cost: 60),
        ], invoiceDiscount: 22.30),
      ]);

      expect(summary.byProduct['five']!.revenue, closeTo(90, 1e-9));
      expect(summary.byProduct['eighteen']!.revenue, closeTo(90, 1e-9));
      expect(summary.grossProfit, closeTo(60, 1e-9));
    });

    test('a bill made with tax switched off keeps its full price', () {
      final summary = summarise([
        doc([line('p1', 118, taxRate: 18, cost: 70)], taxEnabled: false),
      ]);

      expect(summary.revenue, 118);
    });

    test('a tax-exclusive bill is unchanged', () {
      final summary = summarise([
        doc([line('p1', 100, taxRate: 18, cost: 70)], taxInclusive: false),
      ]);

      expect(summary.revenue, 100);
      expect(summary.grossProfit, 30);
    });

    test('a tax-inclusive credit note reverses only the value', () {
      final summary = summarise(
        [
          doc([line('p1', 118, taxRate: 18, cost: 70, quantity: 3)]),
        ],
        creditNotes: [
          doc(
            [line('p1', 118, taxRate: 18, cost: 70)],
            id: 'cn-1',
            type: InvoiceType.creditNote,
          ),
        ],
      );

      expect(summary.revenue, closeTo(200, 1e-9));
      expect(summary.cost, 140);
    });

    test('an amount-only tax-inclusive credit note leaves out its tax', () {
      final summary = summarise(
        const [],
        creditNotes: [
          doc(
            const [],
            id: 'cn-1',
            type: InvoiceType.creditNote,
            amount: 118,
            amountTax: 18,
          ),
        ],
      );

      expect(summary.revenue, -100);
    });

    // Returns and hand-raised credit notes copy the bill's price without
    // recording that tax is inside it, so the bill itself has to say so.
    test('an untaxed return note cancels out its tax-inclusive bill', () {
      final summary = summarise(
        [
          doc([
            line('five', 105, taxRate: 5, cost: 60),
            line('eighteen', 118, taxRate: 18, cost: 70),
          ]),
        ],
        creditNotes: [
          doc(
            [line('eighteen', 118, cost: 70)],
            id: 'cn-1',
            type: InvoiceType.creditNote,
            taxInclusive: false,
            creditedInvoiceId: 'inv-1',
          ),
        ],
      );

      expect(summary.byProduct['eighteen']!.revenue, closeTo(0, 1e-9));
      expect(summary.revenue, closeTo(100, 1e-9));
      expect(summary.cost, 60);
    });

    test('an untaxed amount-only note cancels out its tax-inclusive bill', () {
      final summary = summarise(
        [
          doc([
            line('five', 105, taxRate: 5, cost: 60),
            line('eighteen', 118, taxRate: 18, cost: 70),
          ]),
        ],
        creditNotes: [
          doc(
            const [],
            id: 'cn-1',
            type: InvoiceType.creditNote,
            taxInclusive: false,
            amount: 223,
            creditedInvoiceId: 'inv-1',
          ),
        ],
      );

      expect(summary.revenue, closeTo(0, 1e-9));
    });

    test('a note that records its own tax is not reduced again', () {
      final summary = summarise(
        [
          doc([line('p1', 118, taxRate: 18, cost: 70)]),
        ],
        creditNotes: [
          doc(
            [line('p1', 100, taxRate: 18, cost: 70)],
            id: 'cn-1',
            type: InvoiceType.creditNote,
            taxInclusive: false,
            creditedInvoiceId: 'inv-1',
          ),
        ],
      );

      expect(summary.revenue, closeTo(0, 1e-9));
    });

    test('a note against a tax-exclusive bill is unchanged', () {
      final summary = summarise(
        [
          doc([line('p1', 100, taxRate: 18, cost: 70)], taxInclusive: false),
        ],
        creditNotes: [
          doc(
            [line('p1', 100, cost: 70)],
            id: 'cn-1',
            type: InvoiceType.creditNote,
            taxInclusive: false,
            creditedInvoiceId: 'inv-1',
          ),
          doc(
            const [],
            id: 'cn-2',
            type: InvoiceType.creditNote,
            taxInclusive: false,
            amount: 18,
            creditedInvoiceId: 'inv-1',
          ),
        ],
      );

      expect(summary.revenue, -18);
    });
  });
}
