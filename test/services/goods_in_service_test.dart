import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/plan_limits.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/delivery.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/goods_in_service.dart';
import 'package:stock_management/services/shop_report.dart';
import 'package:stock_management/utils/give_back.dart';
import 'package:stock_management/utils/report_range.dart';

import '../helpers/exact_firestore.dart';

void main() {
  late ExactFirestore db;
  late DocumentReference<Map<String, dynamic>> company;
  late GoodsInService service;
  final day = DateTime.now().subtract(const Duration(minutes: 2));

  CollectionReference<Map<String, dynamic>> col(String name) =>
      company.collection(name);
  Future<List<Map<String, dynamic>>> all(String name) async => [
    for (final d in (await col(name).get()).docs) d.data(),
  ];
  Future<Map<String, dynamic>> raw(String id) async =>
      (await col('products').doc(id).get()).data()!;
  Future<ProductModel> product(String id) async =>
      ProductModel.fromMap(await raw(id), id);
  Future<PurchaseOrderModel> order() async => PurchaseOrderModel.fromMap(
    (await col('purchaseOrders').doc('o1').get()).data()!,
    'o1',
  );

  Future<void> put(String id, {int stock = 0, double cost = 0, Map? more}) =>
      col('products').doc(id).set({
        'name': id,
        'baseUnit': 'pcs',
        'packUnit': 'box',
        'unitsPerPack': 12,
        'quantity': stock,
        'locationQuantities': stock > 0 ? {'Shop': stock} : <String, int>{},
        'costPrice': cost,
        'sellingPrice': cost * 1.2,
        ...?more,
      });
  Future<void> ask(Map<String, (int, double)> items) => col('purchaseOrders')
      .doc('o1')
      .set(
        PurchaseOrderModel(
          id: 'o1',
          vendorId: 'gupta',
          vendorName: 'Gupta Traders',
          status: POStatus.sent,
          items: [
            for (final MapEntry(key: id, value: (n, price)) in items.entries)
              POItem(
                productId: id,
                productName: id,
                quantity: n,
                unitPrice: price,
              ),
          ],
          expectedDate: day,
          createdAt: day,
          updatedAt: day,
        ).toMap(),
      );

  GoodsLine line(
    String id, {
    int paid = 0,
    int free = 0,
    int missing = 0,
    int broken = 0,
    double? amount,
    String unit = 'pcs',
    String place = '',
    String? name,
  }) => GoodsLine(
    productId: id,
    name: name ?? id,
    unit: unit,
    paid: paid,
    free: free,
    missing: missing,
    broken: broken,
    amount: amount,
    place: place,
  );
  GoodsIn van(
    List<GoodsLine> lines, {
    String id = 'goods_1',
    String orderId = '',
    int? seen,
    GoodsBill? bill,
    bool pricesLeft = false,
    bool rest = false,
    DateTime? at,
    String vendor = 'gupta',
    GoodsTax tax = const GoodsTax(),
    Map<String, Map<String, dynamic>> newThings = const {},
  }) => GoodsIn(
    id: id,
    place: 'Shop',
    lines: lines,
    at: at ?? day,
    vendorId: vendor,
    vendorName: vendor.isEmpty ? '' : 'Gupta Traders',
    orderId: orderId,
    orderSeen: seen,
    restIsComing: rest,
    bill: bill,
    tax: tax,
    byId: 'raju',
    byName: 'Raju',
    pricesLeft: pricesLeft,
    newThings: newThings,
  );
  Future<GoodsInResult> post(
    GoodsIn goods, {
    bool mayMakeBill = true,
    bool again = false,
    bool nobodyToAsk = false,
    GoodsInService? by,
  }) => (by ?? service).post(
    goods,
    userId: 'u1',
    userName: 'Owner',
    mayMakeBill: mayMakeBill,
    again: again,
    nobodyToAsk: nobodyToAsk,
  );
  Future<TakenBack> back(String id, {bool whatIsLeft = false}) async =>
      service.takeBack(
        (await service.book.read(id))!,
        userId: 'u1',
        userName: 'Owner',
        whatIsLeft: whatIsLeft,
      );
  Matcher says(String words) => throwsA(
    isA<GoodsInException>().having(
      (e) => e.message,
      'message',
      contains(words),
    ),
  );

  /// Everything a delivery may touch, to compare before with after.
  Future<Map<String, Object?>> shop() async => {
    for (final d in (await col('products').get()).docs)
      d.id: ({...d.data()}..remove('updatedAt')).toString(),
    for (final d in (await col('purchaseOrders').get()).docs)
      d.id: [
        d.data()['status'],
        for (final i in PurchaseOrderModel.fromMap(d.data(), d.id).items)
          (
            i.productId,
            i.quantity,
            i.receivedQuantity,
            i.unitPrice,
            i.freeQuantity,
            i.brokenQuantity,
          ),
      ].toString(),
  };

  setUp(() async {
    db = ExactFirestore();
    company = db.collection('companies').doc('c1');
    service = GoodsInService(companyId: 'c1', firestore: db);
    await company.set({
      'counts': {'invoices': 6, 'products': 6},
      'settings': {
        'billing': {'nextInvoiceNumber': 7, 'nextPurchaseNumber': 3},
      },
    });
    await put('oil', stock: 5, cost: 142);
    await put('salt', stock: 3, cost: 22);
    await put('biscuit', cost: 45);
    await put('soap', stock: 1, cost: 30);
    await put('tea', stock: 2, cost: 10);
    await put('sugar', stock: 9, cost: 10);
  });

  final theVan = [
    line('oil', paid: 12, amount: 1788),
    line('salt', paid: 18, amount: 396),
    line('biscuit', paid: 10, free: 1, amount: 450),
    line('soap', paid: 24, broken: 1, amount: 720),
  ];
  const theBill = GoodsBill(total: 3354, number: '4471');
  Future<void> askGupta() => ask({
    'oil': (12, 142),
    'salt': (20, 22),
    'biscuit': (10, 45),
    'soap': (24, 30),
    'tea': (6, 10),
    'sugar': (10, 10),
  });

  group('one van, everything different from the list', () {
    setUp(() async {
      await askGupta();
      await post(van(theVan, orderId: 'o1', seen: 0, bill: theBill));
    });

    test('the stock is what stands in the shop', () async {
      for (final (id, n) in [
        ('oil', 5 + 12),
        ('salt', 3 + 18),
        ('biscuit', 11),
        ('soap', 1 + 23),
        ('tea', 2),
        ('sugar', 9),
      ]) {
        final p = await product(id);
        expect((id, p.quantity), (id, n));
        expect((id, p.locationQuantities['Shop']), (id, n));
      }
    });

    test('buying prices are what was paid', () async {
      expect((await product('oil')).costPrice, 149);
      expect((await product('biscuit')).costPrice, closeTo(450 / 11, .00001));
      expect((await product('salt')).costPrice, 22);
      expect((await product('soap')).costPrice, 30);
      // What Gupta charges for one, and since when.
      final biscuit = await product('biscuit');
      expect(biscuit.vendorPrices, {'gupta': 45});
      expect(biscuit.vendorPriceDays['gupta']!.difference(day).inSeconds, 0);
      expect(biscuit.lastVendorName, 'Gupta Traders');
    });

    test('only prices that moved are in the price history', () async {
      final rows = {
        for (final r in await all('priceHistory'))
          r['productId']: (r['oldValue'], r['newValue'], r['changeId']),
      };
      expect(rows.keys.toSet(), {'oil', 'biscuit'});
      expect(rows['oil'], (142.0, 149.0, 'goods_1'));
    });

    test(
      'every row of the history says who brought it and with what',
      () async {
        final rows = [
          for (final d in (await col('transactions').get()).docs)
            StockTransactionModel.fromMap(d.data(), d.id),
        ];
        expect(rows, hasLength(4));
        for (final r in rows) {
          expect(r.type, TransactionType.stockIn);
          expect((r.vendorId, r.vendorName), ('gupta', 'Gupta Traders'));
          expect(r.deliveryId, 'goods_1');
          expect(r.userName, 'Raju');
          expect(r.reason, 'From Gupta Traders, bill 4471');
        }
        expect(rows.fold(0, (n, r) => n + r.quantity), 64);
      },
    );

    test('the order is done, and nothing is on the way any more', () async {
      final o = await order();
      expect(o.status, POStatus.received);
      expect(o.invoiceId, 'goods_1');
      expect(o.items.fold(0, (n, i) => n + i.quantity - i.receivedQuantity), 0);
      expect(o.items.fold(0, (n, i) => n + i.asked), 82);
    });

    test('Gupta is owed what the paper says, under their own number', () async {
      final bill = InvoiceModel.fromMap((await all('invoices')).single, 'x');
      expect((bill.outstanding, bill.supplierBillNumber), (3354, '4471'));
      expect(bill.invoiceNumber, 'BILL-0003');
      expect(bill.linkedPurchaseOrderId, 'o1');
      final numbers = (await all('billingSequences')).single;
      expect(numbers['nextPurchaseNumber'], 4);
      expect(numbers['nextInvoiceNumber'], 7, reason: 'our own bills');
      expect((await company.get())['counts']['invoices'], 7);
    });

    test('the same van sent again changes nothing', () async {
      final before = await shop();
      final again = await post(
        van(theVan, orderId: 'o1', seen: 0, bill: theBill),
      );
      expect(again.alreadySaved, isTrue);
      expect(again.reload, {'oil', 'salt', 'biscuit', 'soap'});
      expect(await shop(), before);
      expect(await all('invoices'), hasLength(1));
      expect(await all('transactions'), hasLength(4));
    });

    test('taken back, the shop is as it was', () async {
      await put('fresh');
      final o = await order();
      expect(o.status, POStatus.received);
      final done = await back('goods_1');
      expect(done.pieces, 64);
      expect(done.sold, isEmpty);
      expect((await product('oil')).quantity, 5);
      expect((await product('biscuit')).quantity, 0);
      expect((await product('oil')).costPrice, 142);
      expect((await product('biscuit')).costPrice, 45);
      expect((await product('oil')).vendorPrices, isEmpty);
      expect((await product('oil')).vendorPriceDays, isEmpty);
      expect((await product('biscuit')).locationQuantities, isEmpty);
      final after = await order();
      expect(after.status, POStatus.sent);
      expect(after.items.map((i) => i.quantity), [12, 20, 10, 24, 6, 10]);
      expect(after.items.every((i) => i.receivedQuantity == 0), isTrue);
      expect(after.invoiceId, '');
      final bill = InvoiceModel.fromMap((await all('invoices')).single, 'x');
      expect((bill.isCancelled, bill.outstanding), (true, 0));
      // The screen gets the same numbers without loading anything.
      expect(done.stock['oil'], {'Shop': 5});
      expect(done.fields['oil']!['costPrice'], 142);
    });

    test('taking it back twice takes it once', () async {
      await back('goods_1');
      final before = await shop();
      final again = await back('goods_1');
      expect(again.alreadyDone, isTrue);
      expect(await shop(), before);
    });
  });

  test('the list on the screen gets the numbers of the database', () async {
    final done = await post(van(theVan));
    for (final MapEntry(key: id, value: places) in done.stock.entries) {
      expect(places, (await product(id)).locationQuantities);
    }
    expect(done.fields['oil']!['costPrice'], 149);
    expect(done.fields['salt']!.containsKey('costPrice'), isFalse);
  });

  test('goods in two places are written once, whole', () async {
    await put(
      'soap',
      more: {
        'quantity': 4,
        'locationQuantities': {'Rack 1.2': 4},
      },
    );
    await post(
      van([line('soap', paid: 5), line('soap', paid: 7, place: 'Rack 1.2')]),
    );
    expect((await raw('soap'))['locationQuantities'], {
      'Rack 1.2': 11,
      'Shop': 5,
    });
    expect((await raw('soap'))['quantity'], 16);
    expect(await all('transactions'), hasLength(2));
  });

  test('stock without a place is counted before the new goods go in', () async {
    await put('soap', more: {'quantity': 4, 'locationQuantities': null});
    await post(van([line('soap', paid: 6)]));
    expect((await raw('soap'))['locationQuantities'], {'Shop': 10});
  });

  test('without a supplier it is just stock that came in', () async {
    await post(van([line('soap', paid: 5)], vendor: ''));
    final soap = await product('soap');
    expect((soap.quantity, soap.lastVendorId, soap.costPrice), (6, '', 30));
    expect(soap.vendorPrices, isEmpty);
    expect((await all('transactions')).single['reason'], '');
    expect(await all('invoices'), isEmpty);
  });

  test('only a name that was written down can be taken back too', () async {
    await post(van([line('', paid: 10, name: 'blue soap')], pricesLeft: true));
    expect(await service.book.toFinish(), hasLength(1));
    // It would have stood on the owner's list for ever.
    final done = await back('goods_1');
    expect((done.pieces, done.alreadyDone), (0, false));
    expect(await service.book.toFinish(), isEmpty);
    expect(await all('transactions'), isEmpty);
  });

  test('all of it broken: no stock, no row, and it is written down', () async {
    await post(van([line('soap', paid: 2, broken: 2, amount: 60)]));
    expect((await product('soap')).quantity, 1);
    expect(await all('transactions'), isEmpty);
    final owed = await service.book.withSomethingOwed();
    expect(owed.single.broken, 2);
    expect(owed.single.vendorId, 'gupta');
  });

  group('what cannot be put in', () {
    for (final (what, goods, words) in [
      ('nothing', van([]), 'Write what came'),
      ('a line with no number', van([line('oil')]), 'Write what came'),
      (
        'no place',
        van([line('oil', paid: 1)]).copyWith(place: ' '),
        'Choose where',
      ),
    ]) {
      test(what, () async {
        await expectLater(post(goods), says(words));
        expect(await all('auditLogs'), isEmpty);
      });
    }

    test('nobody can put goods on the road', () async {
      await expectLater(
        post(van([line('oil', paid: 1)]).copyWith(place: 'In transit')),
        says('on the way'),
      );
      await expectLater(
        post(van([line('oil', paid: 1, place: 'At vendor')])),
        says('with a worker'),
      );
      expect((await product('oil')).quantity, 5);
    });

    test('a deleted product stops all of it, and is named', () async {
      await expectLater(
        post(van([line('oil', paid: 1), line('gone', paid: 1, name: 'Maggi')])),
        says('Maggi is not in your products now'),
      );
      expect((await product('oil')).quantity, 5);
      expect(await all('transactions'), isEmpty);
    });

    test('when it waited, the rest goes in and that one is noted', () async {
      final done = await post(
        van([line('oil', paid: 1), line('gone', paid: 3, name: 'Maggi')]),
        nobodyToAsk: true,
      );
      expect((await product('oil')).quantity, 6);
      expect(done.leftOut.single.name, 'Maggi');
      final open = await service.book.toFinish();
      expect((open.single.notes, open.single.id), (1, 'goods_1'));
    });
  });

  group('a product counted in another unit since', () {
    test('a box is its pieces now', () async {
      await put(
        'soap',
        more: {
          'quantity': 120,
          'locationQuantities': {'Shop': 120},
          'unitsPerPack': 24,
          'unitsConvertedAt': Timestamp.now(),
        },
      );
      await post(van([line('soap', paid: 2, unit: 'Box ', amount: 1440)]));
      final soap = await product('soap');
      expect((soap.quantity, soap.costPrice), (168, 30));
      expect((await product('soap')).vendorPrices['gupta'], 30);
    });

    test('anything else has to be counted again', () async {
      await put('soap', more: {'unitsConvertedAt': Timestamp.now()});
      await expectLater(
        post(van([line('soap', paid: 2, unit: 'kg')])),
        says('soap is counted in pcs now, not in kg'),
      );
    });

    test('and then it cannot be taken back by the old numbers', () async {
      await post(van([line('soap', paid: 2)]));
      await col('products').doc('soap').update({
        'unitsConvertedAt': Timestamp.fromDate(
          DateTime.now().add(const Duration(minutes: 1)),
        ),
      });
      await expectLater(back('goods_1'), says('counted in another unit'));
    });
  });

  group('while the other phone is busy too', () {
    test('a sale in the middle is not lost', () async {
      db.meanwhile = () => col('products').doc('oil').update({
        'quantity': 3,
        'locationQuantities': {'Shop': 3},
      });
      await post(van([line('oil', paid: 12)]));
      expect(db.tries, 2);
      expect((await product('oil')).quantity, 15);
      expect(await all('transactions'), hasLength(1));
    });

    test('the same delivery sent by both goes in once', () async {
      final goods = van([line('oil', paid: 12)], bill: theBill);
      db.meanwhile = () async => post(goods);
      final late = await post(goods);
      expect(late.alreadySaved, isTrue);
      expect((await product('oil')).quantity, 17);
      expect(await all('invoices'), hasLength(1));
      expect((await company.get())['counts']['invoices'], 7);
    });

    test('two suppliers bills never get one number', () async {
      final other = van([line('salt', paid: 1)], id: 'goods_2', bill: theBill);
      db.meanwhile = () async => post(other);
      await post(van([line('oil', paid: 1)], bill: theBill));
      expect((await all('invoices')).map((b) => b['invoiceNumber']).toSet(), {
        'BILL-0003',
        'BILL-0004',
      });
    });

    test('an order called off in the middle does not stop the goods', () async {
      await ask({'oil': (12, 142)});
      db.meanwhile = () =>
          col('purchaseOrders').doc('o1').update({'status': 'cancelled'});
      final done = await post(
        van([line('oil', paid: 12)], orderId: 'o1', seen: 0),
      );
      expect(done.orderGone, isTrue);
      expect((await product('oil')).quantity, 17);
    });

    test('the answer got lost: the second try finds it', () async {
      db.losesAnswer = true;
      final goods = van(theVan, bill: theBill);
      await expectLater(post(goods), throwsA(isA<FirebaseException>()));
      expect((await product('oil')).quantity, 17);
      expect((await post(goods)).alreadySaved, isTrue);
      expect((await product('oil')).quantity, 17);
      expect(await all('invoices'), hasLength(1));
    });

    test('one is sold while it goes back: it asks after all', () async {
      await post(van([line('biscuit', paid: 4)]));
      db.meanwhile = () => col('products').doc('biscuit').update({
        'quantity': 3,
        'locationQuantities': {'Shop': 3},
      });
      await expectLater(back('goods_1'), throwsA(isA<GoodsSoldException>()));
      expect((await product('biscuit')).quantity, 3);
      expect(await all('transactions'), hasLength(1));
    });
  });

  group('two people and one van', () {
    test('the second one is asked, and told who and when', () async {
      await ask({'oil': (12, 142)});
      final goods = van([line('oil', paid: 12)], orderId: 'o1', seen: 0);
      await post(goods);
      final second = van(
        [line('oil', paid: 12)],
        id: 'goods_2',
        orderId: 'o1',
        seen: 0,
      );
      await expectLater(
        post(second),
        throwsA(
          isA<OrderMovedOnException>()
              .having((e) => e.by, 'by', 'Raju')
              .having((e) => e.message, 'message', contains('Raju put goods')),
        ),
      );
      expect((await product('oil')).quantity, 17);
      await post(second, again: true);
      expect((await product('oil')).quantity, 29);
      expect((await order()).items.single.receivedQuantity, 24);
    });

    test('the second half of an order is no surprise', () async {
      await ask({'oil': (12, 142)});
      await post(
        van([line('oil', paid: 5)], orderId: 'o1', seen: 0, rest: true),
      );
      expect((await order()).status, POStatus.partial);
      await post(
        van([line('oil', paid: 7)], id: 'goods_2', orderId: 'o1', seen: 5),
      );
      final o = await order();
      expect(
        (o.status, o.items.single.receivedQuantity),
        (POStatus.received, 12),
      );
    });

    test('called off in the meantime: the goods are in all the same', () async {
      await ask({'oil': (12, 142)});
      await col('purchaseOrders').doc('o1').update({'status': 'cancelled'});
      final done = await post(
        van([line('oil', paid: 12)], orderId: 'o1', seen: 0, bill: theBill),
      );
      expect(done.orderGone, isTrue);
      expect((await product('oil')).quantity, 17);
      expect((await order()).items.single.receivedQuantity, 0);
      await col('purchaseOrders').doc('o1').delete();
      final gone = await post(
        van([line('oil', paid: 1)], id: 'goods_2', orderId: 'o1'),
      );
      expect(gone.orderGone, isTrue);
      expect((await product('oil')).quantity, 18);
    });

    test('a bill made before the goods came is not made twice', () async {
      await ask({'oil': (12, 142)});
      await col('purchaseOrders').doc('o1').update({'invoiceId': 'typed'});
      final done = await post(
        van([line('oil', paid: 12)], orderId: 'o1', seen: 0, bill: theBill),
      );
      expect((done.bill, done.billLeft), (null, false));
      expect(await all('invoices'), isEmpty);
      expect((await order()).invoiceId, 'typed');
      // So nothing is left to do on it, on no list.
      expect((await service.book.read('goods_1'))!.isOpen, isFalse);
      expect((await service.book.latest()).single.isOpen, isFalse);
    });

    test('two vans of one order bring two papers', () async {
      await ask({'oil': (12, 142)});
      const first = GoodsBill(total: 710);
      const second = GoodsBill(total: 994);
      await post(
        van(
          [line('oil', paid: 5)],
          orderId: 'o1',
          seen: 0,
          bill: first,
          rest: true,
        ),
      );
      await post(
        van(
          [line('oil', paid: 7)],
          id: 'goods_2',
          orderId: 'o1',
          seen: 5,
          bill: second,
        ),
      );
      final bills = await all('invoices');
      expect(bills.map((b) => b['grandTotal']).toSet(), {710, 994});
      expect((await order()).invoiceId, 'goods_1');
    });
  });

  group('the bill', () {
    test('without an amount there is none', () async {
      await post(van([line('oil', paid: 1, amount: 142)]));
      await post(
        van([line('oil', paid: 1)], id: 'g2', bill: const GoodsBill(total: 0)),
      );
      expect(await all('invoices'), isEmpty);
      expect(await service.book.toFinish(), isEmpty);
    });

    test('a helper who may not make bills leaves it for the owner', () async {
      final done = await post(
        van([line('oil', paid: 1)], bill: theBill),
        mayMakeBill: false,
      );
      expect((done.bill, done.billLeft), (null, true));
      expect((await product('oil')).quantity, 6);
      expect((await company.get())['counts']['invoices'], 6);
      expect((await service.book.toFinish()).single.billIsLeft, isTrue);
    });

    test('a full plan does not keep the goods out', () async {
      final done = await post(
        van([line('oil', paid: 1)], bill: theBill),
        by: GoodsInService(
          companyId: 'c1',
          firestore: db,
          plan: const CompanyPlan(limitOverrides: {'invoices': 6}),
        ),
      );
      expect(done.billLeft, isTrue);
      expect(await all('invoices'), isEmpty);
      expect((await product('oil')).quantity, 6);
    });

    test('what was paid at the door is on it, and goes with it', () async {
      await post(
        van([
          line('oil', paid: 1),
        ], bill: const GoodsBill(total: 142, paid: 100, method: 'cash')),
      );
      final bill = InvoiceModel.fromMap((await all('invoices')).single, 'x');
      expect((bill.outstanding, bill.payments.single.amount), (42, 100));
      await back('goods_1');
      expect(
        InvoiceModel.fromMap((await all('invoices')).single, 'x').isCancelled,
        isTrue,
      );
    });

    test('money paid on it later has to be taken back first', () async {
      await post(van([line('oil', paid: 1)], bill: theBill));
      await col('invoices').doc('goods_1').update({
        'amountPaid': 500,
        'payments': [
          PaymentRecord(id: 'later', amount: 500, date: day).toMap(),
        ],
      });
      final before = await shop();
      await expectLater(back('goods_1'), says('Money was paid on bill'));
      expect(await shop(), before);
    });

    test('a bill somebody has cancelled already is left alone', () async {
      await post(van([line('oil', paid: 1)], bill: theBill));
      await col('invoices').doc('goods_1').update({'status': 'cancelled'});
      expect((await back('goods_1')).pieces, 1);
    });
  });

  group('some of it is sold already', () {
    setUp(() async {
      await ask({'biscuit': (24, 45), 'soap': (2, 30)});
      await post(
        van(
          [
            line('biscuit', paid: 24, amount: 1200),
            line('soap', paid: 2, amount: 70),
          ],
          orderId: 'o1',
          seen: 0,
          bill: const GoodsBill(total: 1270),
        ),
      );
      await col('products').doc('biscuit').update({
        'quantity': 21,
        'locationQuantities': {'Shop': 21},
      });
    });

    test('it asks first, and says how many', () async {
      final before = await shop();
      await expectLater(
        back('goods_1'),
        throwsA(
          isA<GoodsSoldException>()
              .having((e) => e.left, 'left', 23)
              .having((e) => piecesOf(e.sold), 'sold', 3)
              .having((e) => e.sold.single.name, 'name', 'biscuit'),
        ),
      );
      expect(await shop(), before);
    });

    test('the rest goes back, the sold ones did come', () async {
      final done = await back('goods_1', whatIsLeft: true);
      expect((done.pieces, piecesOf(done.sold)), (23, 3));
      expect(done.billStays, isTrue);
      expect((await product('biscuit')).quantity, 0);
      expect((await product('soap')).quantity, 1);
      // Bought at 50, and three of them are gone at that price.
      expect((await product('biscuit')).costPrice, 50);
      expect((await product('soap')).costPrice, 30);
      final o = await order();
      expect(
        [for (final i in o.items) (i.quantity, i.receivedQuantity)],
        [(24, 3), (2, 0)],
      );
      expect(o.status, POStatus.partial);
      final bill = InvoiceModel.fromMap((await all('invoices')).single, 'x');
      expect(bill.outstanding, 1270);
    });

    test('what is kept aside for somebody stays', () async {
      await col('products').doc('biscuit').update({
        'heldQuantity': 5,
        'heldLocationQuantities': {'(unassigned)': 5},
      });
      final done = await back('goods_1', whatIsLeft: true);
      expect(piecesOf(done.sold), 8);
      expect((await product('biscuit')).quantity, 5);
    });
  });

  test('no report sells what was taken back', () async {
    await post(van([line('oil', paid: 12, amount: 1788)]));
    await col('products').doc('oil').update({
      'quantity': 10,
      'locationQuantities': {'Shop': 10},
    });
    await back('goods_1', whatIsLeft: true);
    final rows = [
      for (final d in (await col('transactions').get()).docs)
        StockTransactionModel.fromMap(d.data(), d.id),
    ];
    final report = ShopReport.of(
      range: ReportRange.of(ReportPreset.all, now: DateTime.now()),
      invoices: const [],
      transactions: StockTransactionModel.withoutUndone(rows),
      products: [await product('oil')],
      expenses: const [],
      costsIncludeTax: false,
    );
    expect((report.withoutBill, report.revenue), (0, 0));
    final sum = rows.fold(0, (n, r) => n + r.signedEffect!);
    expect(sum, 12 - 10, reason: 'two are sold, and the history adds up');
  });

  test('taken back whole, both rows leave the lists, a day later too', () {
    StockTransactionModel row(
      TransactionType type,
      DateTime at, {
      String delivery = 'g',
      int n = 12,
    }) => StockTransactionModel(
      id: '$type$at',
      productId: 'oil',
      type: type,
      quantity: n,
      quantityDelta: type == TransactionType.adjustment ? -n : null,
      location: 'Shop',
      reason: type == TransactionType.adjustment ? 'Undo, goods' : 'From G',
      userId: 'u',
      date: at,
      deliveryId: delivery,
    );
    final came = row(TransactionType.stockIn, day);
    final other = row(TransactionType.stockIn, day, delivery: 'h');
    final gone = row(
      TransactionType.adjustment,
      day.add(const Duration(days: 1)),
    );
    expect(StockTransactionModel.withoutUndone([gone, other, came]), [other]);
    // Only ten could go back: both stay, because two did come and go.
    final some = row(
      TransactionType.adjustment,
      day.add(const Duration(days: 1)),
      n: 10,
    );
    expect(StockTransactionModel.withoutUndone([some, came]), [some, came]);
  });

  group('prices', () {
    test('somebody set another one since: that stays', () async {
      await post(van([line('oil', paid: 1, amount: 149)]));
      await col('products').doc('oil').update({'costPrice': 151});
      final done = await back('goods_1');
      final oil = await product('oil');
      expect((oil.costPrice, oil.quantity), (151, 5));
      expect(oil.vendorPrices, isEmpty);
      expect(done.fields['oil']!.containsKey('costPrice'), isFalse);
    });

    test('a van that waited does not bring back an older price', () async {
      await post(van([line('oil', paid: 1, amount: 150)], id: 'g2'));
      await post(
        van([
          line('oil', paid: 2, amount: 280),
        ], at: day.subtract(const Duration(days: 2))),
        nobodyToAsk: true,
      );
      final oil = await product('oil');
      expect((oil.costPrice, oil.quantity), (150, 8));
      expect(oil.vendorPrices, {'gupta': 150});
    });

    test('each supplier has a price of their own', () async {
      await post(van([line('oil', paid: 1, amount: 150)]));
      await col('products').doc('oil').update({'vendorPrices.verma': 145});
      await post(van([line('oil', paid: 1, amount: 151)], id: 'g2'));
      expect((await product('oil')).vendorPrices, {'gupta': 151, 'verma': 145});
      await back('g2');
      final oil = await product('oil');
      expect(oil.vendorPrices, {'gupta': 150, 'verma': 145});
      expect(oil.costPrice, 150);
    });

    test('the same price to the paisa is no news', () async {
      await put('salt', stock: 3, cost: 0.67);
      await post(van([line('salt', paid: 144, amount: 96)]));
      expect(await all('priceHistory'), isEmpty);
      expect((await product('salt')).vendorPrices['gupta'], 0.666667);
    });
  });

  group('counted by somebody who sees no prices', () {
    setUp(() async {
      await askGupta();
      await post(
        van(
          [
            for (final l in theVan) l.copyWith(withoutAmount: true),
            line('', paid: 24, name: 'Maggi Atta 70g'),
          ],
          orderId: 'o1',
          seen: 0,
          pricesLeft: true,
        ),
        mayMakeBill: false,
      );
    });

    test('the goods are in, the owner finds the rest on a list', () async {
      expect((await product('biscuit')).quantity, 11);
      expect((await product('oil')).costPrice, 142);
      final open = (await service.book.toFinish()).single;
      expect((open.byName, open.vendorName), ('Raju', 'Gupta Traders'));
      expect((open.pricesLeft, open.notes, open.things), (true, 1, 5));
      expect((await order()).items, hasLength(6));
    });

    test('the owner writes the prices, and the stock is not touched', () async {
      final delivery = (await service.book.read('goods_1'))!;
      final typed = delivery.toGoods();
      expect(typed.lines.map((l) => l.inStock), [
        true,
        true,
        true,
        true,
        false,
      ]);
      final amounts = [1788.0, 396.0, 450.0, 720.0, 240.0];
      final done = await service.finish(
        delivery,
        typed.copyWith(
          lines: [
            for (final (i, l) in typed.lines.indexed)
              l.copyWith(
                amount: amounts[i],
                productId: l.productId.isEmpty ? 'maggi' : null,
              ),
          ],
          newThings: {
            'maggi': {'name': 'Maggi Atta 70g', 'baseUnit': 'pcs', 'mrp': 15},
          },
          bill: const GoodsBill(total: 3594, number: '4471'),
        ),
        userId: 'u1',
        userName: 'Owner',
        mayMakeBill: true,
      );
      expect(done.bill!.grandTotal, 3594);
      // Raju counted. The paper was in the hand of who wrote the prices.
      expect(done.bill!.createdByName, 'Owner');
      final inTheList = (await service.book.latest()).single;
      expect((inTheList.bill?.total, inTheList.isOpen), (3594, false));
      expect((await product('oil')).quantity, 17);
      expect((await product('oil')).costPrice, 149);
      expect((await product('biscuit')).vendorPrices, {'gupta': 45});
      final maggi = await product('maggi');
      expect((maggi.quantity, maggi.costPrice, maggi.mrp), (24, 10, 15));
      expect((await order()).items.first.unitPrice, 149);
      expect((await order()).invoiceId, 'goods_1');
      expect(await service.book.toFinish(), isEmpty);
      expect((await company.get())['counts']['products'], 7);

      // Pressed twice.
      final before = await shop();
      final again = await service.finish(
        delivery,
        typed.copyWith(bill: const GoodsBill(total: 3594)),
        userId: 'u1',
        userName: 'Owner',
        mayMakeBill: true,
      );
      expect(again.alreadySaved, isTrue);
      expect(await shop(), before);
      expect(await all('invoices'), hasLength(1));

      // And all of it, prices and Maggi too, can be taken back.
      final whole = (await service.book.read('goods_1'))!;
      expect((whole.finished, whole.billId), (true, 'goods_1'));
      expect(whole.lines.first.amount, 1788);
      await back('goods_1');
      expect((await product('oil')).costPrice, 142);
      expect((await product('oil')).quantity, 5);
      expect((await product('maggi')).quantity, 0);
      expect((await order()).items.first.unitPrice, 142);
      expect((await order()).status, POStatus.sent);
    });

    test('after it went back there is nothing to write', () async {
      final delivery = (await service.book.read('goods_1'))!;
      await back('goods_1');
      expect(await service.book.toFinish(), isEmpty);
      await expectLater(
        service.finish(
          delivery,
          delivery.toGoods(),
          userId: 'u1',
          userName: 'Owner',
        ),
        says('taken back'),
      );
    });
  });

  group('something new', () {
    Map<String, Map<String, dynamic>> maggi() => {
      'maggi': {
        'name': 'Maggi Atta 70g',
        'baseUnit': 'pcs',
        'sellingPrice': 14,
        'quantity': 0,
        'createdAt': DateTime(2026, 12, 25),
      },
    };

    test('is added with the goods, once', () async {
      final goods = van([
        line('maggi', paid: 24, amount: 288),
      ], newThings: maggi());
      await post(goods);
      await post(goods);
      final p = await product('maggi');
      expect((p.quantity, p.costPrice, p.sellingPrice), (24, 12, 14));
      expect(p.createdAt, DateTime(2026, 12, 25));
      expect((await company.get())['counts']['products'], 7);
      expect(await all('priceHistory'), isEmpty, reason: 'it had no old price');
    });

    test('is not added when it was taken off the list again', () async {
      await post(van([line('oil', paid: 1)], newThings: maggi()));
      expect(await all('products'), hasLength(6));
    });

    test('a full plan says so before anything goes in', () async {
      await expectLater(
        post(
          van([
            line('oil', paid: 1),
            line('maggi', paid: 1),
          ], newThings: maggi()),
          by: GoodsInService(
            companyId: 'c1',
            firestore: db,
            plan: const CompanyPlan(limitOverrides: {'products': 6}),
          ),
        ),
        throwsA(isA<PlanLimitException>()),
      );
      expect((await product('oil')).quantity, 5);
      expect(await all('products'), hasLength(6));
    });
  });

  group('more than one step can hold', () {
    const many = 230;
    List<GoodsLine> lines() => [
      for (var i = 0; i < many; i++) line('p$i', paid: 2, amount: 20),
    ];

    setUp(() async {
      for (var i = 0; i < many; i++) {
        await put('p$i', stock: 1, cost: 9);
      }
    });

    test('goes in parts, each once', () async {
      final goods = van(lines(), bill: const GoodsBill(total: 4600));
      await post(goods);
      expect((await product('p0')).quantity, 3);
      expect((await product('p229')).quantity, 3);
      expect(await all('transactions'), hasLength(many));
      expect(await all('invoices'), hasLength(1));
      expect((await all('invoices')).single['items'], hasLength(many));
      expect((await post(goods)).alreadySaved, isTrue);
      expect(await all('transactions'), hasLength(many));

      final read = (await service.book.read('goods_1'))!;
      expect((read.parts, read.lines.length), (3, many));
      final done = await back('goods_1');
      expect(done.pieces, many * 2);
      expect((await product('p229')).quantity, 1);
      expect((await product('p229')).costPrice, 9);
    });

    test('a try that broke off after the first part goes on', () async {
      final goods = van(lines(), bill: const GoodsBill(total: 4600));
      await post(goods);
      // As if the line had dropped after the first hundred.
      for (final part in [1, 2]) {
        await col('auditLogs').doc('goods_1_lines_$part').delete();
      }
      for (var i = 100; i < many; i++) {
        await put('p$i', stock: 1, cost: 9);
      }
      final done = await post(goods);
      expect(done.alreadySaved, isFalse);
      expect(done.reload, hasLength(100));
      expect((await product('p0')).quantity, 3);
      expect((await product('p150')).quantity, 3);
      expect(await all('invoices'), hasLength(1));
    });

    test(
      'a deleted product in the last part stops it before the first',
      () async {
        await col('products').doc('p229').delete();
        await expectLater(
          post(van(lines())),
          says('p229 is not in your products'),
        );
        expect((await product('p0')).quantity, 1);
      },
    );

    test('one sold in the last part: the bill stays', () async {
      await post(van(lines(), bill: const GoodsBill(total: 4600)));
      await put('p229', stock: 1, cost: 10);
      await expectLater(back('goods_1'), throwsA(isA<GoodsSoldException>()));
      expect((await product('p0')).quantity, 3);
      final done = await back('goods_1', whatIsLeft: true);
      expect((done.billStays, piecesOf(done.sold)), (true, 1));
      expect((await all('invoices')).single['status'], 'sent');
      expect((await product('p0')).quantity, 1);
    });
  });

  group('what they owe waits for their next van', () {
    Future<List<Object?>> pile([String supplier = 'gupta']) async {
      final data = (await col('returns').doc(pileIdOf(supplier)).get()).data();
      return [
        for (final line in data?['items'] as List? ?? const [])
          (
            line['productId'],
            line['quantity'],
            line['condition'],
            line['price'],
          ),
      ];
    }

    test('broken ones, and what is on their bill and did not come', () async {
      await post(
        van([
          line('soap', paid: 24, broken: 1, amount: 720),
          line('oil', paid: 12, missing: 2, amount: 1788),
          line('salt', paid: 18, amount: 396),
        ]),
      );
      expect(await pile(), [
        ('soap', 1, 'broken', 30),
        ('oil', 2, 'missing', 149),
      ]);
      final saved = (await all('returns')).single;
      expect(
        (saved['vendorId'], saved['vendorName']),
        ('gupta', 'Gupta Traders'),
      );
      expect((saved['pile'], saved['status']), (true, 'pending'));
      expect((saved['items'] as List).first['byName'], 'Raju');
      // They never came into the stock, so an older app takes nothing out either.
      expect(saved['stockAppliedLines'], [0, 1]);
      expect((await product('soap')).quantity, 1 + 23);
    });

    test('the same delivery sent twice lies there once', () async {
      final goods = van([line('soap', paid: 24, broken: 1, amount: 720)]);
      await post(goods);
      await post(goods);
      await post(van(goods.lines, id: 'goods_2'));
      expect(await pile(), [
        ('soap', 1, 'broken', 30),
        ('soap', 1, 'broken', 30),
      ]);
    });

    test('nobody knows whose van it was: then nothing waits', () async {
      await post(
        van([line('soap', paid: 24, broken: 1, amount: 720)], vendor: ''),
      );
      expect(await all('returns'), isEmpty);
    });

    test('all came and all is good: there is no pile', () async {
      await post(van([line('soap', paid: 24, amount: 720)]));
      expect(await all('returns'), isEmpty);
    });

    test('taken back as a whole, it does not wait any more', () async {
      await post(van([line('soap', paid: 24, broken: 1, amount: 720)]));
      await post(
        van([line('tea', paid: 6, broken: 2, amount: 60)], id: 'goods_2'),
      );
      await back('goods_1');
      expect(await pile(), [('tea', 2, 'broken', 10)]);
      await back('goods_2');
      expect(await pile(), isEmpty);
    });

    test(
      'some is sold: the goods did come, and so did the broken one',
      () async {
        await post(van([line('soap', paid: 24, broken: 1, amount: 720)]));
        await put('soap', stock: 4, cost: 30);
        await back('goods_1', whatIsLeft: true);
        expect(await pile(), [('soap', 1, 'broken', 30)]);
      },
    );

    test('its price is written when the owner writes the prices', () async {
      await post(van([line('soap', paid: 24, broken: 1)], pricesLeft: true));
      expect(await pile(), [('soap', 1, 'broken', null)]);
      final delivery = (await service.book.read('goods_1'))!;
      await service.finish(
        delivery,
        delivery.toGoods().copyWith(
          lines: [line('soap', paid: 24, broken: 1, amount: 720)],
        ),
        userId: 'u1',
        userName: 'Owner',
      );
      expect(await pile(), [('soap', 1, 'broken', 30)]);
      // It is not laid down a second time.
      expect(await all('returns'), hasLength(1));
    });
  });

  group('the list of deliveries', () {
    test('the newest first, by supplier, with what became of them', () async {
      final ids = <String>[];
      for (final vendor in ['gupta', 'verma', 'gupta']) {
        final id = service.newId();
        ids.add(id);
        await post(van([line('oil', paid: 1)], id: id, vendor: vendor));
        await Future<void>.delayed(const Duration(milliseconds: 3));
      }
      await back(ids.first);
      expect((await service.book.latest()).map((d) => d.id), ids.reversed);
      final guptas = await service.book.latest(vendorId: 'gupta');
      expect(guptas.map((d) => (d.id, d.takenBack)), [
        (ids[2], false),
        (ids[0], true),
      ]);
      expect(await service.book.latest(vendorId: 'gup'), isEmpty);
      expect(guptas.first.lines, isEmpty, reason: 'opened one by one');
      expect((await service.book.read(ids[2]))!.lines.single.paid, 1);
      expect(await service.book.read('goods_none'), isNull);
    });

    test('the page of who did what gets one line for people', () async {
      await post(van(theVan, bill: theBill));
      final timed = [
        for (final log in await all('auditLogs'))
          if (log['timestamp'] != null) log,
      ];
      expect(timed.single['entityName'], 'Gupta Traders, 4 things');
      expect(timed.single['userId'], 'u1');
      expect(timed.single['action'], 'goods_came_in');
    });
  });
}
