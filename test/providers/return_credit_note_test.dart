import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/providers/return_provider.dart';
import 'package:stock_management/services/database_service.dart';

import '../helpers/credit_note_checks.dart';

/// The few reads and writes processing a customer return makes.
class _FakeDatabase implements DatabaseService {
  _FakeDatabase({required this.bill, required this.goodsBack});

  final InvoiceModel bill;
  final ReturnModel goodsBack;
  InvoiceModel? issued;

  @override
  Future<ReturnModel?> getReturnById(String id) async => goodsBack;

  @override
  Future<void> updateReturn(ReturnModel returnModel) async {}

  @override
  Future<SalesOrderModel?> getSalesOrderById(String id) async =>
      SalesOrderModel(
        id: id,
        customerId: 'c1',
        invoiceId: bill.id,
        createdAt: bill.createdAt,
        updatedAt: bill.updatedAt,
      );

  @override
  Future<InvoiceModel?> getInvoiceById(String id) async => bill;

  @override
  Future<String> getNextCreditNoteNumber(String prefix) async => 'CN-0001';

  @override
  Future<String> issueCreditNote({
    required String sourceInvoiceId,
    required InvoiceModel creditNote,
  }) async {
    issued = creditNote.copyWith(linkedSalesOrderId: sourceInvoiceId);
    return 'note-1';
  }

  /// Stock and order writes, which these tests are not about.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  /// Processes a return of [quantities] against [bill], keyed by product, and
  /// returns the credit note it raised.
  Future<InvoiceModel> noteForReturn(
    InvoiceModel bill,
    Map<String, int> quantities,
  ) async {
    final now = DateTime.now();
    final goodsBack = ReturnModel(
      id: 'return-1',
      type: ReturnType.customerReturn,
      relatedOrderId: 'order-1',
      status: ReturnStatus.approved,
      items: [
        for (final MapEntry(key: product, value: quantity)
            in quantities.entries)
          ReturnItem(
            productId: product,
            productName: 'Product $product',
            quantity: quantity,
          ),
      ],
      createdAt: now,
      updatedAt: now,
    );
    final db = _FakeDatabase(bill: bill, goodsBack: goodsBack);
    final provider = ReturnProvider(databaseService: db);
    final processed = await provider.processReturn(
      returnModel: goodsBack,
      userId: 'u1',
      userName: 'Owner',
      location: 'Main',
      db: db,
    );
    expect(processed, isTrue);
    expect(provider.errorMessage, isNull);
    return db.issued!;
  }

  Map<String, int> everythingOn(InvoiceModel bill) => {
    for (final item in bill.items) item.productId: item.quantity,
  };

  for (final MapEntry(key: kind, value: bill) in billsToCancel.entries) {
    test('returning a whole $kind bill cancels its GST', () async {
      final note = await noteForReturn(bill, everythingOn(bill));

      expect(note.grandTotal, bill.grandTotal);
      expectCancelsInGstReports(bill, note);
    });
  }

  group('a return credits what the customer was charged', () {
    test('with the tax on a tax-exclusive bill', () async {
      final bill = unpaidBill([billLine('a', quantity: 2, price: 1000)]);
      final note = await noteForReturn(bill, {'a': 1});

      expect(note.grandTotal, 1180);
      expect(note.totalTax, 180);
      expect(note.items.single.unitPrice, 1000);
    });

    test('less its share of a discount on the whole bill', () async {
      final bill = unpaidBill(
        [billLine('a', quantity: 2, price: 118), billLine('b', price: 500)],
        taxInclusive: true,
        billDiscountPercent: 10,
      );
      final note = await noteForReturn(bill, {'a': 1});

      expect(note.grandTotal, 106.2);
      expect(note.invoiceDiscount, 11.8);
      expect(note.totalTax, 16.2);
    });

    test('and never more than is still owed', () async {
      final bill = unpaidBill([
        billLine('a', price: 118),
      ], taxInclusive: true).copyWith(amountPaid: 59);
      final note = await noteForReturn(bill, {'a': 1});

      expect(note.grandTotal, 59);
      expect(note.totalTax, 9);
    });

    test('and no more when a product returns one piece at a time', () async {
      final bill = unpaidBill([
        billLine('a', price: 100),
        billLine('a', price: 50),
        billLine('b', price: 500),
      ]);
      final first = await noteForReturn(bill, {'a': 1});
      final second = await noteForReturn(
        bill.copyWith(creditedAmount: first.grandTotal),
        {'a': 1},
      );

      expect(first.grandTotal + second.grandTotal, 177);
    });
  });

  test('part of a bill comes back at the rate of its own line', () async {
    final bill = unpaidBill([
      billLine('a', quantity: 2, price: 118),
      billLine('b', price: 105, tax: 5),
    ], taxInclusive: true);
    final note = await noteForReturn(bill, {'b': 1});

    expect(note.items.single.taxRate, 5);
    expect(note.grandTotal, 105);
    expect(note.totalTax, 5);
    expect(note.customerGstin, bill.customerGstin);
    expect(note.placeOfSupply, bill.placeOfSupply);
  });
}
