import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/plan_limits.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/utils/sale_refund.dart';

import '../helpers/credit_note_checks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late DocumentReference<Map<String, dynamic>> company;

  CollectionReference<Map<String, dynamic>> col(String name) =>
      company.collection(name);
  Future<List<Map<String, dynamic>>> all(String name) async => [
    for (final d in (await col(name).get()).docs) d.data(),
  ];
  Future<Map<String, dynamic>> product(String id) async =>
      (await col('products').doc(id).get()).data()!;

  CounterSaleService service({CompanyPlan plan = const CompanyPlan()}) =>
      CounterSaleService(companyId: 'c1', firestore: firestore, plan: plan);

  InvoiceItem item(
    String id, {
    int quantity = 1,
    String location = 'Main',
    String name = 'Tea',
  }) => InvoiceItem(
    productId: id,
    productName: name,
    quantity: quantity,
    unitPrice: 100,
    location: location,
  );

  InvoiceModel bill(List<InvoiceItem> items) {
    final now = DateTime(2026, 12, 23, 10);
    final total = items.fold(0.0, (t, i) => t + i.lineSubtotal);
    return InvoiceModel(
      id: '',
      invoiceNumber: '',
      customerId: '',
      customerName: 'Walk-in Customer',
      status: InvoiceStatus.paid,
      items: items,
      subtotal: total,
      grandTotal: total,
      amountPaid: total,
      invoiceDate: now,
      dueDate: now,
      createdBy: 'u1',
      createdByName: 'Ravi',
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<CounterSaleResult> post(
    List<InvoiceItem> items, {
    String saleId = 's1',
    bool allowShort = false,
    bool gone = false,
    bool order = false,
    CompanyPlan plan = const CompanyPlan(),
  }) => service(plan: plan).post(
    invoice: bill(items),
    saleId: saleId,
    invoicePrefix: 'INV-',
    defaultLocation: 'Main',
    actingUserId: 'u1',
    actingUserName: 'Ravi',
    allowShortStock: allowShort,
    goodsAlreadyGone: gone,
    createSalesOrder: order,
  );

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    company = firestore.collection('companies').doc('c1');
    await company.set({
      'companyName': 'Shop',
      'counts': {'invoices': 6},
      'settings': {
        'billing': {'nextInvoiceNumber': 7, 'nextPurchaseNumber': 3},
      },
    });
    await col('products').doc('tea').set({
      'name': 'Tea',
      'unit': 'pcs',
      'baseUnit': 'pcs',
      'costPrice': 60,
      'quantity': 15,
      'locationQuantities': {'Main': 10, 'Warehouse': 5},
      'heldLocationQuantities': <String, int>{},
    });
    await col('products').doc('chips').set({
      'name': 'Chips',
      'unit': 'pcs',
      'baseUnit': 'pcs',
      'costPrice': 18,
      'quantity': 4,
      'locationQuantities': {'Main': 4},
    });
  });

  test('writes the bill, the stock and the ledger together', () async {
    final result = await post([
      item('tea', quantity: 2),
      item('chips', name: 'Chips'),
    ]);

    expect(result.alreadySaved, isFalse);
    expect(result.invoice.invoiceNumber, 'INV-0007');
    final stored = (await col('invoices').doc('s1').get()).data()!;
    expect(stored['status'], 'paid');
    expect(stored['stockDeducted'], isTrue);
    expect((stored['items'] as List).first['unitCostAtSale'], 60);
    expect((await product('tea'))['locationQuantities'], {
      'Main': 8,
      'Warehouse': 5,
    });
    expect((await product('tea'))['quantity'], 13);
    expect((await product('chips'))['quantity'], 3);

    final ledger = await all('transactions');
    expect(ledger, hasLength(2));
    expect(ledger.map((t) => t['reason']).toSet(), {'INV #INV-0007'});
    final sequence = (await col('billingSequences').doc('default').get());
    expect(sequence['nextInvoiceNumber'], 8);
    expect(sequence['nextPurchaseNumber'], 3);
    expect((await company.get())['counts']['invoices'], 7);
  });

  test('posting the same bill again changes nothing', () async {
    await post([item('tea', quantity: 2)]);
    final again = await post([item('tea', quantity: 2)]);

    expect(again.alreadySaved, isTrue);
    expect(again.invoice.invoiceNumber, 'INV-0007');
    expect(await all('invoices'), hasLength(1));
    expect(await all('transactions'), hasLength(1));
    expect((await product('tea'))['quantity'], 13);
  });

  test('one product sold from two locations is written once, whole', () async {
    await post([
      item('tea', quantity: 2),
      item('tea', quantity: 3, location: 'Warehouse'),
    ]);
    expect((await product('tea'))['locationQuantities'], {
      'Main': 8,
      'Warehouse': 2,
    });
    expect((await product('tea'))['quantity'], 10);
  });

  test('a short line refuses the whole bill and uses no number', () async {
    await expectLater(
      post([item('tea', quantity: 2), item('chips', quantity: 9)]),
      throwsA(
        isA<StockShortException>().having(
          (e) => e.shortages.single.available,
          'available',
          4,
        ),
      ),
    );
    expect(await all('invoices'), isEmpty);
    expect(await all('transactions'), isEmpty);
    expect((await product('tea'))['quantity'], 15);
    expect(
      (await col('billingSequences').doc('default').get()).exists,
      isFalse,
    );
  });

  test('when allowed, a short line is corrected in the ledger first', () async {
    await post([item('chips', quantity: 6)], allowShort: true);
    final ledger = await all('transactions');
    final correction = ledger.singleWhere((t) => t['type'] == 'adjustment');
    final out = ledger.singleWhere((t) => t['type'] == 'stock_out');
    expect(correction['quantityDelta'], 2);
    expect(out['quantity'], 6);
    expect((await product('chips'))['quantity'], 0);
  });

  test('an item outside the product list sells without moving stock', () async {
    final result = await post([item('', name: 'Gift wrap')]);
    expect(result.invoice.stockDeducted, isFalse);
    expect(await all('transactions'), isEmpty);
    expect(await all('invoices'), hasLength(1));
  });

  test('a deleted product stops a live bill but not an offline one', () async {
    await expectLater(
      post([item('gone')]),
      throwsA(isA<CounterSaleException>()),
    );
    await post([item('gone')], saleId: 's2', gone: true);
    expect(await all('invoices'), hasLength(1));
  });

  test('the linked order is written only when asked for', () async {
    await post([item('tea')]);
    expect(await all('salesOrders'), isEmpty);

    final second = await post([item('tea')], saleId: 's2', order: true);
    final order = (await all('salesOrders')).single;
    expect(order['invoiceId'], 's2');
    expect(order['status'], 'dispatched');
    expect(second.invoice.linkedSalesOrderId, isNotEmpty);
    expect((await company.get())['counts']['salesOrders'], 1);
  });

  test('a plan at its invoice cap says so and saves nothing', () async {
    await expectLater(
      post([
        item('tea'),
      ], plan: const CompanyPlan(limitOverrides: {'invoices': 6})),
      throwsA(isA<PlanLimitException>()),
    );
    expect(await all('invoices'), isEmpty);
  });

  test('a plan at its order cap still sells, without the order', () async {
    await company.set({
      'counts': {'salesOrders': 5},
    }, SetOptions(merge: true));
    await post(
      [item('tea')],
      order: true,
      plan: const CompanyPlan(limitOverrides: {'salesOrders': 5}),
    );
    expect(await all('invoices'), hasLength(1));
    expect(await all('salesOrders'), isEmpty);
  });

  test('a product re-counted in a new unit has to be added again', () async {
    await col(
      'products',
    ).doc('tea').update({'baseUnit': 'g', 'unitsConvertedAt': Timestamp.now()});
    await expectLater(
      post([item('tea')]),
      throwsA(
        isA<CounterSaleException>().having(
          (e) => e.message,
          'message',
          contains('now counted in g'),
        ),
      ),
    );
    // Sold offline before the change: the money still has to be recorded.
    await post([item('tea')], saleId: 's2', gone: true);
    expect(await all('invoices'), hasLength(1));
    expect((await product('tea'))['quantity'], 15);
  });

  group('refund', () {
    Future<InvoiceModel> note(
      InvoiceModel source,
      Map<int, int> quantities, {
      String id = 'r1',
      Map<int, int> broken = const {},
      bool order = false,
    }) => service().refund(
      source: source,
      quote: quoteRefund(
        source: source,
        lines: refundableLines(source, const []),
        quantities: quantities,
      ),
      refundId: id,
      method: 'cash',
      broken: broken,
      defaultLocation: 'Main',
      userId: 'm1',
      userName: 'Manager',
      registerSessionId: 'shift',
      updateOrder: order,
    );

    for (final MapEntry(key: kind, value: sold) in billsToCancel.entries) {
      test('a whole $kind bill cancels its GST in every report', () async {
        for (final line in sold.items) {
          await col('products').doc(line.productId).set({
            'name': line.productName,
            'unit': 'pcs',
            'baseUnit': 'pcs',
            'costPrice': 40,
            'quantity': 50,
            'locationQuantities': {'Main': 50},
          });
        }
        final saved = await service().post(
          invoice: sold,
          saleId: 's1',
          invoicePrefix: 'INV-',
          defaultLocation: 'Main',
          actingUserId: 'u1',
          actingUserName: 'Ravi',
        );
        final credit = await note(saved.invoice, {
          for (final (i, line) in saved.invoice.items.indexed) i: line.quantity,
        });
        expectCancelsInGstReports(saved.invoice, credit);
      });
    }

    test('puts the goods and the money back on a paid bill', () async {
      final sale = (await post([item('tea', quantity: 3)], order: true));
      final credit = await note(sale.invoice, {0: 2}, order: true);

      expect(credit.invoiceNumber, 'CN-0001');
      expect(credit.grandTotal, 200);
      expect(credit.payments.single.amount, 200);
      expect(credit.registerSessionId, 'shift');
      final source = (await col('invoices').doc('s1').get()).data()!;
      expect(source['creditedAmount'], 200);
      expect(source['status'], 'paid');
      expect((await product('tea'))['locationQuantities'], {
        'Main': 9,
        'Warehouse': 5,
      });
      final back = (await all(
        'transactions',
      )).singleWhere((t) => t['type'] == 'stock_in');
      expect(back['quantity'], 2);
      final order = (await all('salesOrders')).single;
      expect((order['items'] as List).single['returnedQuantity'], 2);
      final sequence = await col('billingSequences').doc('default').get();
      expect(sequence['nextInvoiceNumber'], 8);
      expect(sequence['nextCreditNoteNumber'], 2);
    });

    test('a refund sent twice happens once', () async {
      final sale = await post([item('tea', quantity: 3)]);
      await note(sale.invoice, {0: 1});
      final again = await note(sale.invoice, {0: 1});
      expect(again.invoiceNumber, 'CN-0001');
      expect(await all('invoices'), hasLength(2));
      expect((await product('tea'))['quantity'], 13);
    });

    test('a stale copy of the bill is refused', () async {
      final sale = await post([item('tea', quantity: 3)]);
      await note(sale.invoice, {0: 2});
      await expectLater(
        note(sale.invoice, {0: 2}, id: 'r2'),
        throwsA(
          isA<CounterSaleException>().having(
            (e) => e.message,
            'message',
            contains('Somebody else has changed'),
          ),
        ),
      );
      expect((await product('tea'))['quantity'], 14);
    });

    test('damaged goods can be refunded without going back on sale', () async {
      final sale = await post([item('tea', quantity: 3)]);
      await note(sale.invoice, {0: 3}, broken: {0: 3});
      expect((await product('tea'))['quantity'], 12);
      expect(await all('invoices'), hasLength(2));
    });

    test('a deleted product says how to refund it anyway', () async {
      final sale = await post([item('tea')]);
      await col('products').doc('tea').delete();
      await expectLater(
        note(sale.invoice, {0: 1}),
        throwsA(isA<CounterSaleException>()),
      );
      await note(sale.invoice, {0: 1}, broken: {0: 1});
      expect(await all('invoices'), hasLength(2));
    });
  });
}
