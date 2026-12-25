import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';

import '../helpers/exact_firestore.dart';

/// Money taken at the counter while the line comes and goes.
void main() {
  late ExactFirestore store;
  late PosSyncProvider sync;
  late KhataProvider khatas;

  const sharma = KhataParty(id: 'sharma', name: 'Sharma ji');
  const raju = KhataActor(userId: 'raju', userName: 'Raju');
  final day = DateTime(2026, 12, 1, 10);

  CollectionReference<Map<String, dynamic>> of(String name) =>
      store.collection('companies').doc('shop').collection(name);

  InvoiceModel bill(String id, double total) => InvoiceModel(
    id: id,
    invoiceNumber: 'INV-$id',
    customerId: 'sharma',
    customerName: 'Sharma ji',
    status: InvoiceStatus.sent,
    items: [
      InvoiceItem(
        productId: '',
        productName: 'Tea',
        quantity: 1,
        unitPrice: total,
      ),
    ],
    grandTotal: total,
    amountDue: total,
    invoiceDate: day,
    dueDate: day,
    createdAt: day,
    updatedAt: day,
  );

  /// What the billing provider would have streamed in, with the waiting bills.
  Future<List<InvoiceModel>> bills() async => [
    for (final d in (await of('invoices').get()).docs)
      InvoiceModel.fromMap(d.data(), d.id),
    for (final w in sync.waiting) w.invoice,
  ];

  TakeMoney ask(String id, double amount, {List<String> bills = const ['1']}) =>
      TakeMoney(
        receiptId: id,
        party: sharma,
        ways: [MoneyWay('cash', amount)],
        openBillIds: bills,
        takenBy: raju,
        at: DateTime(2026, 12, 25, 16),
      );

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = ExactFirestore();
    await store.collection('companies').doc('shop').set({
      'companyName': 'Shop',
    });
    await of('invoices').doc('1').set(bill('1', 800).toMap());
    final queue = OfflineQueueService();
    sync = PosSyncProvider(
      queue: queue,
      serviceFor: (id) => CounterSaleService(
        companyId: id,
        firestore: store,
        plan: const CompanyPlan(),
      ),
    );
    khatas = KhataProvider(
      queue: queue,
      serviceFor: (id) => KhataService(companyId: id, firestore: store),
    )..attach(sync);
    await sync.bind(companyId: 'shop', userId: 'raju', userName: 'Raju');
    khatas.initialize(companyId: 'shop', userId: 'raju', userName: 'Raju');
    await settle();
  });

  tearDown(() {
    khatas.dispose();
    sync.dispose();
  });

  test('with internet it is saved, and every page hears of it', () async {
    final taken = await khatas.take(ask('r1', 500), invoices: await bills());
    expect(taken.isWaiting, isFalse);
    expect(taken.receipt.owedAfter, 300);
    await settle();
    expect(khatas.receipts.single.id, 'r1');
    final view = khatas.viewOf('sharma', invoices: await bills());
    expect(view.owed, 300);
    expect(view.lines.last.left, 30000);
  });

  test('without internet it waits here, and counts already', () async {
    sync.setOnline(false);
    final taken = await khatas.take(ask('r1', 1000), invoices: await bills());
    expect(taken.isWaiting, isTrue);
    expect((taken.receipt.owedBefore, taken.receipt.owedAfter), (800, -200));
    expect((await of('receipts').get()).docs, isEmpty);

    final all = await bills();
    final view = khatas.viewOf('sharma', invoices: all);
    expect(view.waiting, {'r1'});
    expect(view.owed, -200);
    expect(view.lines.last.left, -20000);
    expect(khatas.book(all).of('sharma'), -200);

    // More money before the first went: it goes on from there.
    final more = await khatas.take(ask('r2', 100), invoices: all);
    expect(more.receipt.owedBefore, -200);
    expect(khatas.viewOf('sharma', invoices: all).owed, -300);

    sync.setOnline(true);
    await settle();
    expect(khatas.waiting, isEmpty);
    expect((await of('receipts').get()).docs, hasLength(2));
    expect(khatas.viewOf('sharma', invoices: await bills()).owed, -300);
  });

  test('money for a bill that is not sent yet goes after the bill', () async {
    sync.setOnline(false);
    await sync.sell(
      invoice: bill('offline', 540),
      invoicePrefix: 'INV',
      defaultLocation: 'Main',
    );
    await khatas.take(
      ask('r1', 1340, bills: ['1', 'offline']),
      invoices: await bills(),
    );
    expect(khatas.viewOf('sharma', invoices: await bills()).owed, 0);

    sync.setOnline(true);
    await settle();
    await settle();
    expect(sync.waiting, isEmpty);
    expect(khatas.waiting, isEmpty);
    final sent = await of('invoices').doc('offline').get();
    expect(sent.data()!['status'], 'paid');
    expect(khatas.viewOf('sharma', invoices: await bills()).owed, 0);
  });

  test('a lost answer: kept here, sent again, counted once', () async {
    store.losesAnswer = true;
    final taken = await khatas.take(ask('r1', 500), invoices: await bills());
    expect(taken.isWaiting, isTrue);
    await settle();
    // It did arrive. Until the queue is empty it must not count twice.
    expect(khatas.viewOf('sharma', invoices: await bills()).owed, 300);
    await sync.sendWaiting();
    await settle();
    expect(khatas.waiting, isEmpty);
    expect((await of('receipts').get()).docs, hasLength(1));
    expect(khatas.viewOf('sharma', invoices: await bills()).owed, 300);
  });

  test(
    'what the shop refuses stays, says why, and can be thrown away',
    () async {
      sync.setOnline(false);
      await khatas.take(ask('r1', 100, bills: ['gone']), invoices: const []);
      // Meanwhile nothing is left to pay, and nothing can be kept: a slip for
      // nothing cannot be written.
      await khatas.take(
        TakeMoney(
          receiptId: 'r2',
          party: sharma,
          ways: const [],
          letGo: 5,
          openBillIds: const ['gone'],
          takenBy: raju,
          at: day,
        ),
        invoices: const [],
      );
      sync.setOnline(true);
      await settle();
      expect(khatas.waiting.single.ask.receiptId, 'r2');
      expect(khatas.waiting.single.error, contains('nothing left to pay'));
      await khatas.forget('r2');
      expect(khatas.waiting, isEmpty);
    },
  );

  test('the rest says that it needs the internet', () async {
    sync.setOnline(false);
    final slip = ReceiptModel(
      id: 'r1',
      partyId: 'sharma',
      date: day,
      createdAt: day,
    );
    expect(
      await khatas.takeBack(
        slip,
        view: const KhataView(papers: [], khata: null, receipts: []),
      ),
      contains('needs the internet'),
    );
    expect(
      await khatas.setOldBalance(sharma, 900),
      contains('needs the internet'),
    );
  });

  test('the book is worked out once for the same bills', () async {
    final all = await bills();
    final first = khatas.book(all);
    expect(identical(khatas.book(all), first), isTrue);
    await khatas.take(ask('r1', 500), invoices: all);
    await settle();
    expect(identical(khatas.book(all), first), isFalse);
  });
}
