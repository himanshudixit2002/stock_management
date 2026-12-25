import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/providers/goods_in_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/goods_in_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';

import '../helpers/exact_firestore.dart';

/// A queue on a phone that has no room left.
class _FullQueue extends OfflineQueueService {
  @override
  Future<void> enqueue(QueuedMutation item) async =>
      throw const OfflineQueueException('This phone is full.');
}

/// A service whose answer never comes.
class _Silent extends GoodsInService {
  _Silent(ExactFirestore db) : super(companyId: 'c1', firestore: db);

  @override
  Future<GoodsInResult> post(
    GoodsIn goods, {
    required String userId,
    required String userName,
    bool mayMakeBill = false,
    bool again = false,
    bool nobodyToAsk = false,
  }) => Completer<GoodsInResult>().future;
}

void main() {
  late ExactFirestore db;
  late DocumentReference<Map<String, dynamic>> company;
  late PosSyncProvider sync;
  late GoodsInProvider goods;
  final came = DateTime.now().subtract(const Duration(hours: 3));

  /// The app as it starts: the queue, and the deliveries that share it.
  Future<(PosSyncProvider, GoodsInProvider)> start({
    GoodsInService? service,
    OfflineQueueService? queue,
    Duration replyLimit = const Duration(seconds: 12),
  }) async {
    final sync = PosSyncProvider(
      serviceFor: (id) => CounterSaleService(companyId: id, firestore: db),
    );
    final goods =
        GoodsInProvider(
            queue: queue,
            replyLimit: replyLimit,
            serviceFor: (id) =>
                service ?? GoodsInService(companyId: id, firestore: db),
          )
          ..attach(sync)
          ..initialize(
            companyId: 'c1',
            userId: 'u1',
            userName: 'Owner',
            mayMakeBills: true,
            seesCosts: true,
          );
    await sync.bind(companyId: 'c1', userId: 'u1', userName: 'Owner');
    return (sync, goods);
  }

  void stop(PosSyncProvider sync, GoodsInProvider goods) {
    goods.dispose();
    sync.dispose();
  }

  Future<int> stock() async =>
      ((await company.collection('products').doc('tea').get())['quantity']
              as num)
          .toInt();
  Future<List<Map<String, dynamic>>> all(String name) async => [
    for (final d in (await company.collection(name).get()).docs) d.data(),
  ];
  GoodsIn van({
    String id = 'goods_1',
    String product = 'tea',
    int paid = 24,
    String orderId = '',
    int? seen,
    GoodsBill? bill,
  }) => GoodsIn(
    id: id,
    place: 'Shop',
    at: came,
    vendorId: 'v1',
    vendorName: 'Sharma',
    orderId: orderId,
    orderSeen: seen,
    byName: 'Raju',
    bill: bill,
    lines: [
      GoodsLine(productId: product, name: 'Tea', paid: paid, amount: paid * 10),
    ],
  );
  const onScreen = {
    'tea': {
      'quantity': 2,
      'costPrice': 9,
      'locationQuantities': {'Shop': 2},
    },
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = ExactFirestore();
    company = db.collection('companies').doc('c1');
    await company.set({
      'counts': {'invoices': 0},
    });
    await company.collection('products').doc('tea').set({
      'name': 'Tea',
      'baseUnit': 'pcs',
      'quantity': 2,
      'costPrice': 9,
      'locationQuantities': {'Shop': 2},
    });
    (sync, goods) = await start();
  });
  tearDown(() => stop(sync, goods));

  test('with a connection they are in at once, and nothing waits', () async {
    var kept = false;
    Map<String, Map<String, int>>? shown;
    final outcome = await goods.putIn(
      van(),
      onKept: () => kept = true,
      onStock: (stock, _) => shown = stock,
    );
    expect(outcome.isWaiting, isFalse);
    expect(kept, isTrue);
    expect(shown, {
      'tea': {'Shop': 26},
    });
    expect(await stock(), 26);
    await pumpEventQueue();
    expect(goods.waiting, isEmpty);
    expect(await OfflineQueueService().loadAll(), isEmpty);
  });

  test('without one they are kept, shown, and sent when it is back', () async {
    sync.setOnline(false);
    Set<String>? sent;
    goods.onSent = (ids) => sent = ids;
    Map<String, Map<String, int>>? shown;
    Map<String, Map<String, Object?>>? fields;
    final outcome = await goods.putIn(
      van(bill: const GoodsBill(total: 240, number: '4471')),
      stockNow: onScreen,
      onStock: (stock, f) => (shown, fields) = (stock, f),
    );
    expect(outcome.isWaiting, isTrue);
    expect(shown, {
      'tea': {'Shop': 26},
    });
    expect(fields!['tea']!['costPrice'], 10);
    expect(await stock(), 2);
    expect(goods.waiting.single.goods.vendorName, 'Sharma');
    expect(goods.waiting.single.needsAttention, isFalse);

    sync.setOnline(true);
    await pumpEventQueue();
    expect(goods.waiting, isEmpty);
    expect(await stock(), 26);
    expect(sent, {'tea'});
    expect((await all('invoices')).single['supplierBillNumber'], '4471');
    // They came at eleven, not when the internet did.
    final row = (await all('transactions')).single;
    expect((row['date'] as Timestamp).toDate().difference(came).inSeconds, 0);
    expect(row['userName'], 'Raju');
  });

  test('a lost answer does not put them in twice', () async {
    db.losesAnswer = true;
    final outcome = await goods.putIn(van(), stockNow: onScreen);
    expect(outcome.isWaiting, isTrue);
    expect(await stock(), 26);
    expect(await sync.sendWaiting(), 1);
    expect(await stock(), 26);
    expect(await all('transactions'), hasLength(1));
  });

  // The old page said "not saved" when it was closed while it was saving,
  // although every line went in. Typed again, it was counted twice.
  test('the app is closed in the middle: they go in the next time', () async {
    stop(sync, goods);
    (sync, goods) = await start(service: _Silent(db));
    var kept = false;
    unawaited(goods.putIn(van(), onKept: () => kept = true));
    await pumpEventQueue();
    expect(kept, isTrue);
    expect(await stock(), 2);

    // The phone was switched off, and is on again.
    final (nextSync, next) = await start();
    await pumpEventQueue();
    expect(await stock(), 26);
    expect(next.waiting, isEmpty);
    stop(nextSync, next);
  });

  test('a slow line gives up and keeps them', () async {
    stop(sync, goods);
    (sync, goods) = await start(
      service: _Silent(db),
      replyLimit: const Duration(milliseconds: 20),
    );
    expect((await goods.putIn(van())).isWaiting, isTrue);
    expect(goods.waiting, hasLength(1));
  });

  test('a refusal is said at once and nothing waits', () async {
    await expectLater(
      goods.putIn(van(product: 'gone')),
      throwsA(isA<GoodsInException>()),
    );
    await pumpEventQueue();
    expect(goods.waiting, isEmpty);
    expect(await OfflineQueueService().loadAll(), isEmpty);
  });

  test('a full phone does not stop goods that can go in now', () async {
    stop(sync, goods);
    (sync, goods) = await start(queue: _FullQueue());
    var kept = false;
    await goods.putIn(van(), onKept: () => kept = true);
    expect(kept, isFalse);
    expect(await stock(), 26);
    sync.setOnline(false);
    await expectLater(
      goods.putIn(van(id: 'goods_2')),
      throwsA(isA<OfflineQueueException>()),
    );
  });

  group('somebody else put the same van in meanwhile', () {
    setUp(() async {
      final now = DateTime.now();
      await company
          .collection('purchaseOrders')
          .doc('o1')
          .set(
            PurchaseOrderModel(
              id: 'o1',
              vendorId: 'v1',
              status: POStatus.sent,
              items: [POItem(productId: 'tea', quantity: 24)],
              expectedDate: now,
              createdAt: now,
              updatedAt: now,
            ).toMap(),
          );
      sync.setOnline(false);
      await goods.putIn(van(orderId: 'o1', seen: 0));
      await GoodsInService(companyId: 'c1', firestore: db).post(
        van(id: 'goods_2', orderId: 'o1', seen: 0),
        userId: 'u2',
        userName: 'Raju',
      );
      expect(await stock(), 26);
      sync.setOnline(true);
      await pumpEventQueue();
    });

    test('it does not go in by itself, and says why', () async {
      expect(await stock(), 26);
      final waiting = goods.waiting.single;
      expect(waiting.needsAttention, isTrue);
      expect(waiting.error, startsWith('Raju put goods in on this order at'));
      // Bills are another list, and have their own count.
      expect(sync.attentionCount, 0);
    });

    test('it was the same van: let go', () async {
      await goods.forget('goods_1');
      expect(goods.waiting, isEmpty);
      await sync.sendWaiting();
      expect(await stock(), 26);
    });

    test('it was another one: put in as well', () async {
      await goods.sendNow('goods_1', again: true);
      expect(goods.waiting, isEmpty);
      expect(await stock(), 50);
    });
  });

  test('a product deleted meanwhile does not keep the rest out', () async {
    sync.setOnline(false);
    final van1 = van();
    await goods.putIn(
      van1.copyWith(
        lines: [
          ...van1.lines,
          const GoodsLine(productId: 'gone', name: 'Maggi', paid: 5),
        ],
      ),
    );
    sync.setOnline(true);
    await pumpEventQueue();
    expect(await stock(), 26);
    expect(goods.waiting, isEmpty);
    // And the owner is told that five Maggi stand there.
    expect(goods.toFinish.single.notes, 1);
  });

  test('what came goes in before what was sold of it', () async {
    sync.setOnline(false);
    await goods.putIn(van());
    final now = DateTime.now();
    await sync.sell(
      invoice: InvoiceModel(
        id: 'sale1',
        invoiceNumber: '',
        customerId: '',
        status: InvoiceStatus.paid,
        items: [InvoiceItem(productId: 'tea', quantity: 20, location: 'Shop')],
        invoiceDate: now,
        dueDate: now,
        createdAt: now,
        updatedAt: now,
      ),
      invoicePrefix: 'INV',
      defaultLocation: 'Shop',
    );
    expect((sync.waiting.length, goods.waiting.length), (1, 1));
    sync.setOnline(true);
    await pumpEventQueue();
    expect(await stock(), 6);
    // Nothing had to be "corrected" to make the sale possible.
    expect(
      (await all('transactions')).where((t) => t['type'] == 'adjustment'),
      isEmpty,
    );
  });
}
