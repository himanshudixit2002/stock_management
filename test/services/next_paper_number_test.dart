import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/services/next_paper_number.dart';
import 'package:stock_management/utils/paper_code.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/models/purchase_order_model.dart';

/// Orders and returns were called by six letters of their address, SO-8ZEIDP, and
/// nobody could say that on the phone. They count now, as bills always did.
void main() {
  test('the first is 1, and each is one more than the highest', () async {
    final db = FakeFirebaseFirestore();
    final orders = db.collection('companies/c/salesOrders');
    expect(await nextPaperNumber(orders), 1);
    await orders.add({'number': 1});
    await orders.add({'number': 12});
    await orders.add({'number': 3});
    expect(await nextPaperNumber(orders), 13);
    // Deleting an old one does not give its number to somebody else.
    await (await orders.where('number', isEqualTo: 3).get())
        .docs
        .single
        .reference
        .delete();
    expect(await nextPaperNumber(orders), 13);
  });

  test('a shop with old orders goes on after them', () async {
    final db = FakeFirebaseFirestore();
    final orders = db.collection('companies/c/salesOrders');
    for (var i = 0; i < 7; i++) {
      await orders.add({'customerName': 'Asha $i'});
    }
    expect(await nextPaperNumber(orders), 8);
  });

  test('each new order takes the next number, and the shop counts it', () async {
    final db = FakeFirebaseFirestore();
    final shop = db.doc('companies/c');
    await shop.set({
      'counts': {'salesOrders': 4, 'purchaseOrders': 1},
    });
    await db.collection('companies/c/purchaseOrders').add({'number': 7});
    final service = DatabaseService.on(db, companyId: 'c');
    final now = DateTime(2026, 12, 26);
    Future<Object?> numberOf(String kind, String id) async =>
        (await db.doc('companies/c/$kind/$id').get()).data()!['number'];

    for (final next in [1, 2, 3]) {
      final id = await service.addSalesOrder(
        SalesOrderModel(
          id: '',
          customerId: 'asha',
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(await numberOf('salesOrders', id), next);
    }
    final list = await service.addPurchaseOrder(
      PurchaseOrderModel(
        id: '',
        vendorId: 'metro',
        expectedDate: now,
        createdAt: now,
        updatedAt: now,
      ),
    );
    expect(await numberOf('purchaseOrders', list), 8);
    // The shop's record is written with it, or two devices would not notice each
    // other. The pretended database here keeps only the last of the counters.
    expect((await shop.get()).data()!['counts'], contains('purchaseOrders'));
  });

  test('what they are called, and how they are found', () {
    expect(paperCode('SO', '8zeidpQ1', 8), 'SO-0008');
    expect(paperCode('SO', '8zeidpQ1', 12345), 'SO-12345');
    // From before: customers have these letters on WhatsApp.
    expect(paperCode('SO', '8zeidpQ1'), 'SO-8ZEIDP');
    expect(paperCode('RET', 'ab', 0), 'RET-AB');
    for (final typed in ['8', 'so 8', 'SO-0008', '0008', 'so-8']) {
      expect(isPaperCode('SO-0008', typed), isTrue, reason: typed);
    }
    for (final typed in ['', ' ', '9', 'po 8', 'asha']) {
      expect(isPaperCode('SO-0008', typed), isFalse, reason: typed);
    }
    expect(isPaperCode('SO-8ZEIDP', '8zei'), isTrue);
  });

  test('an order keeps its number, and others know it by its id', () {
    final now = DateTime(2026, 12, 26);
    final order = SalesOrderModel(
      id: 'keeps',
      number: 8,
      customerId: 'c',
      createdAt: now,
      updatedAt: now,
    );
    expect(order.toMap()['number'], 8);
    expect(order.copyWith(notes: 'x').number, 8);
    final old = SalesOrderModel(
      id: 'old',
      customerId: 'c',
      createdAt: now,
      updatedAt: now,
    );
    expect(old.toMap().containsKey('number'), isFalse);

    expect(SalesOrderModel.fromMap(order.toMap(), 'read-1').number, 8);
    expect(PaperNumbers.of('read-1'), 8);
    expect(PaperNumbers.of('never seen'), isNull);

    // Goods kept aside for an order have only letters of its address on them.
    String codeOf(String orderId) => NameSlip.of([
      StockHoldModel(
        id: 'hold of $orderId',
        productId: 'tea',
        quantity: 2,
        sourceType: StockHoldSourceType.salesOrder,
        sourceId: orderId,
        challanNumber: 'SO-${orderId.substring(0, 6)}',
        createdAt: now,
        updatedAt: now,
      ),
    ]).single.code;
    expect(codeOf('read-1'), 'SO-0008');
    expect(codeOf('old one'), 'SO-old on');
  });
}
