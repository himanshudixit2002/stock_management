import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/services/bill_origin.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';

/// Stands in for a flaky line: it can drop the request, or do the work and
/// lose the reply.
class _FlakyService extends CounterSaleService {
  _FlakyService(FakeFirebaseFirestore db)
    : super(companyId: 'c1', firestore: db, plan: const CompanyPlan());

  bool down = false;
  bool loseReply = false;
  Object? refuse;
  int calls = 0;
  FutureOr<void> Function()? before;

  @override
  Future<CounterSaleResult> post({
    required InvoiceModel invoice,
    required String saleId,
    required String invoicePrefix,
    required String defaultLocation,
    required String actingUserId,
    required String actingUserName,
    bool createSalesOrder = false,
    bool allowShortStock = false,
    bool goodsAlreadyGone = false,
    BillOrigin? origin,
    double useKept = 0,
    String keptSlipId = '',
    bool fromDraft = false,
    DateTime? draftSeen,
    String action = 'counter_sale',
  }) async {
    calls++;
    await before?.call();
    if (refuse != null) throw refuse!;
    if (down) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    final result = await super.post(
      invoice: invoice,
      saleId: saleId,
      invoicePrefix: invoicePrefix,
      defaultLocation: defaultLocation,
      actingUserId: actingUserId,
      actingUserName: actingUserName,
      createSalesOrder: createSalesOrder,
      allowShortStock: allowShortStock,
      goodsAlreadyGone: goodsAlreadyGone,
      origin: origin,
      useKept: useKept,
      keptSlipId: keptSlipId,
      fromDraft: fromDraft,
      draftSeen: draftSeen,
      action: action,
    );
    if (loseReply) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'deadline-exceeded',
      );
    }
    return result;
  }
}

class _FromTheBrowser {
  const _FromTheBrowser(this.words);
  final String words;
  @override
  String toString() => 'Error: Dart exception: $words';
}

void main() {
  late FakeFirebaseFirestore db;
  late DocumentReference<Map<String, dynamic>> company;
  late _FlakyService service;
  late PosSyncProvider sync;

  InvoiceModel bill(String id, {int quantity = 2, double paid = 200}) {
    final now = DateTime(2026, 12, 23, 9, 30);
    return InvoiceModel(
      id: id,
      invoiceNumber: '',
      customerId: 'cust',
      customerName: 'Asha',
      status: InvoiceStatus.paid,
      items: [
        InvoiceItem(
          productId: 'tea',
          productName: 'Tea',
          quantity: quantity,
          unitPrice: 100,
          location: 'Main',
        ),
      ],
      subtotal: 200,
      grandTotal: 200,
      amountPaid: paid,
      payments: [PaymentRecord(id: 'p', amount: paid, date: now)],
      invoiceDate: now,
      dueDate: now,
      createdBy: 'ravi',
      createdByName: 'Ravi',
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<PosSaleOutcome> sell(InvoiceModel invoice) => sync.sell(
    invoice: invoice,
    invoicePrefix: 'INV-',
    defaultLocation: 'Main',
  );
  Future<int> count(String name) async =>
      (await company.collection(name).get()).docs.length;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
    company = db.collection('companies').doc('c1');
    await company.set({
      'counts': {'invoices': 0},
    });
    await company.collection('products').doc('tea').set({
      'name': 'Tea',
      'baseUnit': 'pcs',
      'quantity': 10,
      'locationQuantities': {'Main': 10},
    });
    service = _FlakyService(db);
    sync = PosSyncProvider(serviceFor: (_) => service);
    await sync.bind(companyId: 'c1', userId: 'u1', userName: 'Till');
  });
  tearDown(() => sync.dispose());

  test('a sale with a connection is saved straight away', () async {
    final outcome = await sell(bill('s1'));
    expect(outcome.isWaiting, isFalse);
    expect(outcome.invoice.invoiceNumber, 'INV-0001');
    expect(sync.waiting, isEmpty);
  });

  test('a sale without one is kept, then sent with its real number', () async {
    sync.setOnline(false);
    Map<String, Map<String, int>>? stock;
    final outcome = await sync.sell(
      invoice: bill('sale12345', paid: 50),
      invoicePrefix: 'INV-',
      defaultLocation: 'Main',
      onStock: (s) => stock = s,
      stockNow: {
        'tea': {
          'locationQuantities': {'Main': 10},
        },
      },
    );
    expect(outcome.isWaiting, isTrue);
    expect(outcome.invoice.invoiceNumber, 'OFF-SALE12');
    expect(service.calls, 0);
    expect(stock, {
      'tea': {'Main': 8},
    });
    expect(sync.waiting.single.invoice.outstanding, 150);

    sync.setOnline(true);
    await pumpEventQueue();
    expect(sync.waiting, isEmpty);
    final stored = (await company.collection('invoices').get()).docs.single;
    expect(stored['invoiceNumber'], 'INV-0001');
    expect(stored['createdByName'], 'Ravi');
    expect(stored['notes'], 'Sold offline as OFF-SALE12.');
    expect(
      (stored['invoiceDate'] as Timestamp).toDate(),
      DateTime(2026, 12, 23, 9, 30),
    );
  });

  test('a lost reply does not make a second sale', () async {
    service.loseReply = true;
    final outcome = await sell(bill('s1'));
    expect(outcome.isWaiting, isTrue);
    expect(await count('invoices'), 1);

    service.loseReply = false;
    expect(await sync.sendWaiting(), 1);
    expect(await count('invoices'), 1);
    expect(await count('transactions'), 1);
    final tea = await company.collection('products').doc('tea').get();
    expect(tea['quantity'], 8);
  });

  test('a slow line gives up waiting and keeps the bill', () async {
    sync.dispose();
    sync = PosSyncProvider(
      serviceFor: (_) => service,
      replyLimit: const Duration(milliseconds: 20),
    );
    await sync.bind(companyId: 'c1', userId: 'u1', userName: 'Till');
    service.before = () => Future.delayed(const Duration(milliseconds: 60));
    expect((await sell(bill('s1'))).isWaiting, isTrue);
  });

  test('a refusal is a refusal, not something to send later', () async {
    service.refuse = const CounterSaleException('Out of stock.');
    await expectLater(sell(bill('s1')), throwsA(isA<CounterSaleException>()));
    expect(sync.waiting, isEmpty);
  });

  // What Chrome gives back from a transaction that could not reach the server. It
  // has no type any more, and was taken for a refusal: nothing was kept.
  test('no connection is no connection, also when only its words are left', () {
    for (final (code, isLine) in [
      ('unavailable', true),
      ('deadline-exceeded', true),
      ('aborted', true),
      ('permission-denied', false),
      ('not-found', false),
      ('failed-precondition', false),
    ]) {
      expect(
        PosSyncProvider.isConnectionError(
          _FromTheBrowser('[cloud_firestore/$code] Connection failed.'),
        ),
        isLine,
        reason: code,
      );
    }
    expect(
      PosSyncProvider.isConnectionError(
        Exception('This order is unavailable now.'),
      ),
      isFalse,
    );
  });

  test('one bad bill is marked and does not hold up the rest', () async {
    sync.setOnline(false);
    await sell(bill('bad'));
    await sell(bill('good'));
    service.before = () => service.refuse = service.calls == 1
        ? FirebaseException(plugin: 'x', code: 'permission-denied')
        : null;
    sync.setOnline(true);
    await pumpEventQueue();
    expect(sync.waiting.single.id, 'bad');
    expect(sync.waiting.single.error, contains('not allowed'));
    expect(sync.attentionCount, 1);
    expect(await count('invoices'), 1);
  });

  test('a bill made while others are being sent is not lost', () async {
    sync.setOnline(false);
    await sell(bill('first'));
    final gate = Completer<void>();
    service.before = () => gate.future;
    sync.setOnline(true);
    await pumpEventQueue();
    expect(sync.isSending, isTrue);

    await OfflineQueueService().enqueue(
      QueuedMutation(
        id: 'second',
        companyId: 'c1',
        operation: 'other',
        payload: const {},
        createdAt: DateTime(2026),
      ),
    );
    gate.complete();
    await pumpEventQueue();
    final left = await OfflineQueueService().loadAll();
    expect(left.map((m) => m.id), ['second']);
  });

  test(
    'more is sold offline than was counted: it still goes through',
    () async {
      sync.setOnline(false);
      await sell(bill('s1', quantity: 14));
      sync.setOnline(true);
      await pumpEventQueue();
      expect(sync.waiting, isEmpty);
      final tea = await company.collection('products').doc('tea').get();
      expect(tea['quantity'], 0);
    },
  );

  group('a bill that cannot wait on this device', () {
    // Made from something, or paid with kept money: on another phone somebody may
    // do the same meanwhile, and there would be two.
    Future<PosSaleOutcome> from({
      BillOrigin? origin,
      double useKept = 0,
      bool fromDraft = false,
    }) => sync.sell(
      invoice: bill('s1', paid: 0),
      invoicePrefix: 'INV-',
      defaultLocation: 'Main',
      origin: origin,
      useKept: useKept,
      fromDraft: fromDraft,
      action: 'bill_made',
    );
    BillOrigin slip() => KeptGoodsOrigin(
      companyId: 'c1',
      firestore: db,
      sourceType: 'slip',
      sourceId: 'k1',
    );

    test('says that it needs the internet, and stays as it is', () async {
      sync.setOnline(false);
      for (final ask in [
        () => from(origin: slip()),
        () => from(useKept: 50),
        () => from(fromDraft: true),
      ]) {
        await expectLater(
          ask(),
          throwsA(
            isA<CounterSaleException>().having(
              (e) => e.message,
              'words',
              contains('needs the internet'),
            ),
          ),
        );
      }
      expect(sync.waiting, isEmpty);
      expect(service.calls, 0);
    });

    test('after a lost answer the second press finds it', () async {
      await company.collection('khata').doc('cust').set({'kept': 50});
      service.loseReply = true;
      await expectLater(
        from(useKept: 50),
        throwsA(
          isA<CounterSaleException>().having(
            (e) => e.message,
            'words',
            contains('Press again'),
          ),
        ),
      );
      expect(sync.waiting, isEmpty);

      service.loseReply = false;
      final again = await from(useKept: 50);
      expect((again.alreadySaved, again.isWaiting), (true, false));
      expect(again.invoice.amountPaid, 50);
      expect(await count('invoices'), 1);
      final khata = await company.collection('khata').doc('cust').get();
      expect(khata['kept'], 0);
    });
  });

  test('a full queue refuses instead of dropping the oldest bill', () async {
    SharedPreferences.setMockInitialValues({});
    final queue = OfflineQueueService();
    QueuedMutation item(int i) => QueuedMutation(
      id: 'm$i',
      companyId: 'c1',
      operation: 'x',
      payload: const {},
      createdAt: DateTime(2026),
    );
    for (var i = 0; i < OfflineQueueService.maxQueuedItems; i++) {
      await queue.enqueue(item(i));
    }
    await expectLater(
      queue.enqueue(item(9999)),
      throwsA(isA<OfflineQueueException>()),
    );
    expect((await queue.loadAll()).first.id, 'm0');
    // Replacing one already there is still fine.
    await queue.enqueue(item(3));
  });
}
