import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/providers/place_work.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/goods_in_service.dart';
import 'package:stock_management/services/parcel_service.dart';
import 'package:stock_management/services/place_service.dart';
import 'package:stock_management/services/slip_service.dart';
import 'package:stock_management/services/stock_count_service.dart';
import 'package:stock_management/utils/main_place.dart';
import 'package:stock_management/utils/place_names.dart';
import 'package:stock_management/utils/stock_places.dart';

import '../helpers/exact_firestore.dart';
import '../helpers/firebase_test_setup.dart';

/// Counts the transactions, and lets one of them fail.
class _Db extends ExactFirestore {
  int n = 0;
  void Function(int number)? before;
  int? failsAt;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) {
    n++;
    before?.call(n);
    if (n == failsAt) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    return super.runTransaction(
      transactionHandler,
      timeout: timeout,
      maxAttempts: maxAttempts,
    );
  }
}

/// A place gets another name, or is closed, and opens again, while bills wait, a
/// parcel is on the way, a count is open and somebody sells. No piece may be lost
/// or counted twice.
void main() {
  setUpAll(setupFirebaseForTests);

  late _Db db;
  late DocumentReference<Map<String, dynamic>> shop;
  late SettingsProvider settings;
  late ProductProvider products;
  late PlaceWork work;
  final day = DateTime(2026, 12, 25);

  CollectionReference<Map<String, dynamic>> col(String name) =>
      shop.collection(name);
  Future<Map<String, dynamic>> read(String path) async =>
      (await db.doc('${shop.path}/$path').get()).data() ?? const {};

  /// As it is stored.
  Future<Object?> lies([String id = 'tea']) async =>
      (await read('products/$id'))['locationQuantities'];

  /// As a page shows it.
  Future<ProductModel> product([String id = 'tea']) async =>
      ProductModel.fromMap(await read('products/$id'), id);
  Future<Map<String, dynamic>> saved() async =>
      Map<String, dynamic>.from((await shop.get()).data()!['settings'] as Map);
  Future<int> pieces() async {
    var all = 0;
    for (final d in (await col('products').get()).docs) {
      final at = d.data()['locationQuantities'] as Map;
      final sum = at.values.fold<int>(0, (a, n) => a + (n as int));
      expect(d.data()['quantity'], sum, reason: d.id);
      all += sum;
    }
    return all;
  }

  Future<void> put(
    String id,
    Map<String, int> at, {
    Map<String, int> kept = const {},
    Map<String, String> racks = const {},
  }) => col('products').doc(id).set({
    'name': id,
    'unit': 'pcs',
    'baseUnit': 'pcs',
    'costPrice': 60,
    'quantity': at.values.fold<int>(0, (a, n) => a + n),
    'locationQuantities': at,
    'heldQuantity': kept.values.fold<int>(0, (a, n) => a + n),
    'heldLocationQuantities': kept,
    if (racks.isNotEmpty) 'racks': racks,
  });

  /// The app opens on a phone.
  Future<void> open() async {
    settings = SettingsProvider(firestore: db);
    await settings.initialize('c1');
    products = ProductProvider(
      database: DatabaseService.on(db, companyId: 'c1'),
    );
    await products.initialize(companyId: 'c1');
    await products.loadAnalytics(force: true);
    settings.learnPlacesFrom(
      history: () => const [],
      goods: () => products.piecesByPlace,
      onNames: products.readPlacesAnew,
    );
    work = PlaceWork(
      settings: settings,
      products: products,
      serviceFor: (id) => PlaceService(companyId: id, firestore: db),
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = _Db();
    shop = db.collection('companies').doc('c1');
    await shop.set({
      'companyName': 'Shop',
      'counts': {'invoices': 0},
      'settings': {
        'locations': ['Shop', 'Godown'],
        'mainPlace': 'Shop',
        'billing': {'nextInvoiceNumber': 1},
      },
    });
    await put(
      'tea',
      {'Shop': 10, 'Godown': 40},
      kept: {'Godown': 3},
      racks: {'Godown': 'B1', 'Shop': 'A2'},
    );
    await put('salt', {'Godown': 7});
    await put('soap', {'Shop': 5});
    await col('categories').doc('food').set({
      'name': 'Food',
      'racks': {'Godown': 'C4', 'Shop': 'A1'},
    });
    await col('stockHolds').doc('h1').set({
      'productId': 'tea',
      'productName': 'tea',
      'location': 'Godown',
      'quantity': 3,
      'status': 'active',
      'sourceType': 'slip',
      'sourceId': 's1',
      'customerName': 'Sharma ji',
      'createdAt': Timestamp.fromDate(day),
      'updatedAt': Timestamp.fromDate(day),
    });
    await open();
  });
  tearDown(() {
    PlaceNames.now = PlaceNames(const {}, const []);
    PlaceNames.onLearned = null;
  });

  Future<bool> rename(String from, String to) =>
      settings.renameLocation(from, to, userId: 'u1', userName: 'Asha');
  Future<bool> close(String from, String to) =>
      settings.closePlace(from, to, userId: 'u1', userName: 'Asha');
  Future<PlaceMoved?> write() => work.run(userId: 'u1', userName: 'Asha');
  Future<List<StockTransactionModel>> history() async => [
    for (final d in (await col('transactions').get()).docs)
      StockTransactionModel.fromMap(d.data(), d.id),
  ];

  /// A phone that was opened before, and has heard of nothing since.
  void asBefore() =>
      PlaceNames.now = PlaceNames(const {}, const ['Shop', 'Godown']);

  CounterSaleService counter() => CounterSaleService(
    companyId: 'c1',
    firestore: db,
    plan: const CompanyPlan(),
  );
  Future<InvoiceModel> sell(
    String id,
    int n,
    String place, {
    bool offline = false,
    bool evenShort = false,
  }) async => (await counter().post(
    invoice: InvoiceModel(
      id: '',
      invoiceNumber: '',
      customerId: '',
      customerName: 'Walk-in Customer',
      status: InvoiceStatus.paid,
      items: [
        InvoiceItem(
          productId: id,
          productName: id,
          quantity: n,
          unitPrice: 100,
          location: place,
        ),
      ],
      subtotal: 100.0 * n,
      grandTotal: 100.0 * n,
      amountPaid: 100.0 * n,
      invoiceDate: day,
      dueDate: day,
      createdBy: 'u1',
      createdByName: 'Ravi',
      createdAt: day,
      updatedAt: day,
    ),
    saleId: 'sale-$id-$n-$place',
    invoicePrefix: 'INV-',
    defaultLocation: 'Shop',
    actingUserId: 'u1',
    actingUserName: 'Ravi',
    goodsAlreadyGone: offline,
    allowShortStock: evenShort,
  )).invoice;

  ParcelService parcels() => ParcelService(companyId: 'c1', firestore: db);
  TransferOrderModel parcel(
    String id, {
    String from = 'Shop',
    String to = 'Godown',
    int many = 6,
  }) => TransferOrderModel(
    id: id,
    fromLocation: from,
    toLocation: to,
    lines: [
      TransferOrderLine(
        productId: 'tea',
        productName: 'tea',
        quantity: many,
        unit: 'pcs',
      ),
    ],
    createdAt: day,
    updatedAt: day,
  );
  Future<TransferOrderModel> stored(String id) async =>
      TransferOrderModel.fromMap(await read('transferOrders/$id'), id);
  Future<void> takeIn(String id) async {
    final it = await stored(id);
    await parcels().open(
      it,
      openingId: 'o-$id',
      answers: {0: ParcelAnswer.all(it.lines.first)},
      userId: 'u1',
      userName: 'Asha',
    );
  }

  group('another name', () {
    test('holds everywhere at once, before anything is written anew', () async {
      expect(await rename('Godown', 'Back room'), isTrue);
      expect(settings.locations, ['Shop', 'Back room']);
      // Nobody has touched the goods yet.
      expect(await lies(), {'Shop': 10, 'Godown': 40});
      final tea = await product();
      expect(tea.locationQuantities, {'Shop': 10, 'Back room': 40});
      expect(tea.heldLocationQuantities, {'Back room': 3});
      expect(tea.racks, {'Shop': 'A2', 'Back room': 'B1'});
      expect(tea.sellableQuantity, 47);
      expect(tea.availableAtLocation('Back room'), 37);
      expect(products.piecesByPlace, {'Shop': 15, 'Back room': 47});
      final shelf = CategoryModel.fromMap(await read('categories/food'), 'f');
      expect(shelf.racks, {'Shop': 'A1', 'Back room': 'C4'});
      final slip = StockHoldModel.fromMap(await read('stockHolds/h1'), 'h1');
      expect(slip.location, 'Back room');

      // And everything that moves goods takes them from there.
      await sell('tea', 2, 'Back room');
      expect(await lies(), {'Shop': 10, 'Back room': 38});
      final data = DatabaseService.on(db, companyId: 'c1');
      await data.addStock(
        productId: 'salt',
        productName: 'salt',
        quantity: 5,
        location: 'Back room',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies('salt'), {'Back room': 12});
      await SlipService(
        companyId: 'c1',
        firestore: db,
      ).handOver(NameSlip.of([slip]).single, userId: 'u1', userName: 'Asha');
      expect(await lies(), {'Shop': 10, 'Back room': 35});
      expect((await read('products/tea'))['heldLocationQuantities'], isEmpty);
      expect(await pieces(), 62 - 2 + 5 - 3);
    });

    test('then the goods, slips and racks are written anew', () async {
      await settings.setPhonePlace('Godown');
      await rename('Godown', 'Back room');
      expect(products.withOldPlace, unorderedEquals(['tea', 'salt']));
      await write();
      expect(await lies(), {'Shop': 10, 'Back room': 40});
      final tea = await read('products/tea');
      expect(tea['heldLocationQuantities'], {'Back room': 3});
      expect(tea['racks'], {'Shop': 'A2', 'Back room': 'B1'});
      expect((await read('categories/food'))['racks'], {
        'Shop': 'A1',
        'Back room': 'C4',
      });
      expect((await read('stockHolds/h1'))['location'], 'Back room');
      expect(await pieces(), 62);
      final now = await saved();
      expect(now['locations'], ['Shop', 'Back room']);
      expect(now['oldPlaceNames'], {'Godown': 'Back room'});
      expect(now.containsKey('goodsToWrite'), isFalse);
      expect(settings.phonePlace, 'Back room');
      expect(products.withOldPlace, isEmpty);
      expect(work.isNeeded, isFalse);
      // Nothing was carried anywhere, so the history says nothing of it.
      expect(await history(), isEmpty);
    });

    test('letters alone, and the main place', () async {
      expect(await rename('Shop', 'SHOP'), isTrue);
      expect(settings.mainPlace, 'SHOP');
      expect((await saved())['mainPlace'], 'SHOP');
      await write();
      expect(await lies('soap'), {'SHOP': 5});
    });

    test('with a dot, a slash and a bracket in it', () async {
      const odd = 'Rack 1.2/A (up)';
      expect(await rename('Godown', odd), isTrue);
      expect((await product()).locationQuantities, {'Shop': 10, odd: 40});
      await write();
      expect(await lies(), {'Shop': 10, odd: 40});
      expect((await read('products/tea'))['racks'], {'Shop': 'A2', odd: 'B1'});
      await rename(odd, 'v2.0');
      await write();
      expect(await lies(), {'Shop': 10, 'v2.0': 40});
      expect(await close('v2.0', 'Shop'), isTrue);
      await write();
      expect(await lies(), {'Shop': 50});
      expect(await pieces(), 62);
    });

    test('not that of the other place, nor one that cannot be', () async {
      expect(await rename('Godown', 'shop'), isFalse);
      expect(settings.errorMessage, 'You have "Shop" already.');
      expect(await rename('Godown', 'In transit'), isFalse);
      expect(await rename('Godown', 'a, b'), isFalse);
      expect(settings.locations, ['Shop', 'Godown']);
    });

    test('somebody else was quicker', () async {
      await shop.update({
        'settings.locations': ['Shop', 'Shed'],
      });
      expect(await rename('Godown', 'Back room'), isFalse);
      expect(settings.errorMessage, contains('no place called Godown'));
      expect((await saved())['locations'], ['Shop', 'Shed']);
    });

    test('a sale at the same moment is not undone', () async {
      await rename('Godown', 'Back room');
      db.meanwhile = () => col('products').doc('salt').update({
        'locationQuantities': {'Godown': 4},
        'quantity': 4,
      });
      await write();
      expect(await lies('salt'), {'Back room': 4});
    });

    test('stopped, and carried on by the next phone; nothing twice', () async {
      for (var i = 0; i < 90; i++) {
        await put('more$i', {'Godown': 2});
      }
      await open();
      await rename('Godown', 'Back room');
      final seen = <(int, int)>[];
      work.addListener(() {
        if (work.progress case final now?) seen.add(now);
        if (seen.length == 2) work.stop();
      });
      expect(await write(), isNull);
      expect(seen, [(0, 92), (40, 92)]);
      expect(work.left, 52);
      expect(products.piecesByPlace, {'Shop': 15, 'Back room': 47 + 180});
      expect(await pieces(), 62 + 180);

      await open();
      expect(work.isNeeded, isTrue);
      expect(work.left, 52);
      expect(await write(), isNotNull);
      expect(work.isNeeded, isFalse);
      expect(await pieces(), 62 + 180);
      for (final d in (await col('products').get()).docs) {
        expect((d.data()['locationQuantities'] as Map).keys, isNot('Godown'));
      }
      expect((await saved()).containsKey('goodsToWrite'), isFalse);
    });

    test('two thousand products, closed, stopped twice, and back', () async {
      const many = 2000;
      for (var i = 0; i < many; i++) {
        await put('more$i', {'Godown': 1 + i % 7, if (i.isEven) 'Shop': 3});
      }
      final all = await pieces();
      await open();
      await close('Godown', 'Shop');
      var steps = 0;
      work.addListener(() {
        if ((work.progress?.$1 ?? 0) == 0) return;
        if (++steps == 3 || steps == 20 || steps == 75) work.stop();
      });
      expect(await write(), isNull);
      expect(await write(), isNull);
      expect(products.piecesByPlace, {'Shop': all});
      expect(await write(), isNotNull);
      expect(work.isNeeded, isFalse);
      expect(await pieces(), all);
      final lines = [
        for (final line in await history())
          if (line.reason == 'Godown was closed') line,
      ];
      // One for each product, and no more.
      expect({for (final line in lines) line.productId}, hasLength(many + 2));
      expect(lines, hasLength(many + 2));

      await settings.openPlaceAgain('Godown', userId: 'u1', userName: 'Asha');
      if (await write() == null) expect(await write(), isNotNull);
      expect(await pieces(), all);
      expect(await lies('more5'), {'Godown': 6});
      expect(await lies('more6'), {'Godown': 7, 'Shop': 3});
    });

    test('the line goes away in the middle', () async {
      for (var i = 0; i < 45; i++) {
        await put('more$i', {'Godown': 2});
      }
      await open();
      await rename('Godown', 'Back room');
      db.failsAt = db.n + 2;
      expect(await write(), isNull);
      expect(work.isRunning, isFalse);
      expect(work.isNeeded, isTrue);
      expect(await pieces(), 62 + 90);
      db.failsAt = null;
      await write();
      expect(work.isNeeded, isFalse);
      expect(await pieces(), 62 + 90);
    });

    test('what an older app puts under the old name comes home', () async {
      await rename('Godown', 'Back room');
      await write();
      await col('products').doc('salt').update({
        'locationQuantities': {'Back room': 7, 'Godown': 5},
        'quantity': 12,
      });
      await open();
      expect((await product('salt')).locationQuantities, {'Back room': 12});
      expect(work.isNeeded, isTrue);
      await write();
      expect(await lies('salt'), {'Back room': 12});
    });

    test('the past is read by the new name', () async {
      await col('transactions').add(
        StockTransactionModel(
          id: '',
          productId: 'tea',
          productName: 'tea',
          type: TransactionType.transfer,
          quantity: 1,
          location: 'Shop → Godown',
          userId: '',
          date: day,
        ).toMap(),
      );
      final before = (await history()).single;
      await rename('Godown', 'Back room');
      expect((await history()).single.location, 'Shop → Back room');
      // The list on the page was read before.
      expect(before.location, 'Shop → Back room');
      expect(shelfOr('Godown', 'Shop'), 'Back room');
      expect(placeAsWritten('godown', settings.locations), 'Back room');
    });

    test('names in a row, and back again', () async {
      await rename('Godown', 'Back room');
      await rename('Back room', 'Attic');
      expect(PlaceNames.now.of('Godown'), 'Attic');
      await rename('Attic', 'Godown');
      expect(PlaceNames.now.of('Godown'), 'Godown');
      expect(PlaceNames.now.of('Back room'), 'Godown');
      expect(await lies(), {'Shop': 10, 'Godown': 40});
      await write();
      // A new place may have a name of before.
      expect(await settings.addLocation('Attic'), isTrue);
      expect(PlaceNames.now.of('Attic'), 'Attic');
      expect((await saved())['oldPlaceNames'], isNot(contains('Attic')));
      expect((await product()).locationQuantities, {'Shop': 10, 'Godown': 40});
    });

    test('a new place waits until nothing else has its name', () async {
      await rename('Godown', 'Back room');
      expect(await settings.addLocation('Godown'), isFalse);
      expect(settings.errorMessage, contains('Try again in a minute'));
      await write();
      expect(await settings.addLocation('Godown'), isTrue);
      expect(settings.locations, ['Shop', 'Back room', 'Godown']);
      expect((await product()).locationQuantities, {
        'Shop': 10,
        'Back room': 40,
      });
    });

    test('an Excel file with the old name brings no new place', () async {
      await rename('Godown', 'Back room');
      expect(await settings.addLocationsFromImport(['godown', 'Shed']), isTrue);
      expect(settings.locations, ['Shop', 'Back room', 'Shed']);
    });
  });

  group('phones that have not heard of the new name', () {
    setUp(() async {
      await rename('Godown', 'Back room');
      await write();
      asBefore();
    });

    test('a bill that waited for the internet', () async {
      final bill = await sell('salt', 2, 'Godown', offline: true);
      expect(await lies('salt'), {'Back room': 5});
      expect(await pieces(), 60);
      expect(bill.items.single.location, 'Back room');
      expect(
        [for (final line in await history()) line.type],
        [TransactionType.stockOut],
      );
    });

    test('a bill, also one for more than there is', () async {
      await sell('salt', 2, 'Godown');
      expect(await lies('salt'), {'Back room': 5});
      asBefore();
      // Taken for an empty shelf, 5 would have been written up here first.
      await sell('salt', 5, 'Godown', evenShort: true);
      expect(await lies('salt'), isEmpty);
      expect(await pieces(), 55);
      expect((await history()).map((line) => line.type).toSet(), {
        TransactionType.stockOut,
      });
    });

    test('they learn the name with that, and ask for the rest', () async {
      var asked = 0;
      PlaceNames.onLearned = (_, _) => asked++;
      await sell('salt', 1, 'Godown');
      expect(PlaceNames.now.of('Godown'), 'Back room');
      expect(asked, 1);
      await sell('salt', 2, 'Back room');
      expect(asked, 1);
    });

    test('goods that come in, go out, break and are counted', () async {
      final data = DatabaseService.on(db, companyId: 'c1');
      await data.addStock(
        productId: 'tea',
        productName: 'tea',
        quantity: 5,
        location: 'Godown',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies(), {'Shop': 10, 'Back room': 45});
      asBefore();
      await data.removeStock(
        productId: 'tea',
        productName: 'tea',
        quantity: 2,
        location: 'Godown',
        userId: 'u1',
        userName: 'Asha',
      );
      asBefore();
      await data.recordDamage(
        productId: 'tea',
        productName: 'tea',
        quantity: 1,
        location: 'Godown',
        reason: 'Broken',
        userId: 'u1',
        userName: 'Asha',
      );
      asBefore();
      await data.recordAdjustment(
        productId: 'tea',
        productName: 'tea',
        countedQuantity: 41,
        location: 'Godown',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies(), {'Shop': 10, 'Back room': 41});
      expect(
        {for (final line in await history()) line.location},
        {'Back room'},
      );
      expect(await pieces(), 63);
    });

    test('a whole delivery', () async {
      await GoodsInService(companyId: 'c1', firestore: db).post(
        GoodsIn(
          id: 'd1',
          place: 'Godown',
          at: day,
          lines: const [
            GoodsLine(productId: 'salt', name: 'salt', paid: 12, unit: 'pcs'),
          ],
        ),
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies('salt'), {'Back room': 19});
    });

    test('goods that are tied up, and a parcel sent offline', () async {
      await SlipService(companyId: 'c1', firestore: db).tie(
        const SlipDraft(
          id: 's9',
          customerId: 'k',
          customerName: 'Meena',
          place: 'Godown',
          goods: [SlipGoods(productId: 'salt', name: 'salt', quantity: 2)],
        ),
        userId: 'u1',
        userName: 'Asha',
      );
      expect((await read('products/salt'))['heldLocationQuantities'], {
        'Back room': 2,
      });
      asBefore();
      await parcels().send(
        parcel('p9', from: 'Godown', to: 'Shop', many: 4),
        userId: 'u1',
        userName: 'Asha',
        goodsAlreadyGone: true,
      );
      expect(await lies(), {'Shop': 10, 'Back room': 36, roadPlace: 4});
      expect(await pieces(), 62);
      asBefore();
      await takeIn('p9');
      expect(await lies(), {'Shop': 14, 'Back room': 36});
    });

    test('a count', () async {
      final counts = StockCountService(companyId: 'c1', firestore: db);
      final take = StockTakeModel(
        id: 'n1',
        name: 'Friday',
        status: StockTakeStatus.inProgress,
        locationFilter: 'Godown',
        startedAt: day,
        items: [
          StockTakeItem(
            productId: 'salt',
            productName: 'salt',
            expectedQty: 7,
          ).withCount(5, stockThen: 7, at: DateTime.now(), offline: true),
        ],
      );
      await counts.begin(take);
      final done = await counts.finish(
        take,
        usualPlace: 'Shop',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(done.corrected, 1);
      expect(await lies('salt'), {'Back room': 5});
      expect(done.take.locationFilter, 'Back room');
    });

    test('a count that is open on the screen says no wrong number', () async {
      final take = StockTakeModel(
        id: 'n2',
        name: 'Monday',
        status: StockTakeStatus.inProgress,
        locationFilter: 'Godown',
        startedAt: day,
        items: const [],
      );
      // Looked up as "Godown" there are none, and "0 pcs should be here" stood
      // on the page. Whoever wrote the true 40 had 80.
      final shown = <int>[];
      final reads = <String>[];
      PlaceNames.onLearned = (shop, _) => reads.add(shop);
      final page = StockCountService(companyId: 'c1', firestore: db)
          .watch(['tea', 'salt'])
          .listen(
            (now) => shown.add(
              now.products['tea']!.locationQuantities[take.locationFilter] ?? 0,
            ),
          );
      addTearDown(page.cancel);
      await pumpEventQueue();
      await sell('tea', 3, 'Back room');
      await pumpEventQueue();
      expect(shown, isNotEmpty);
      expect(shown, everyElement(isIn([40, 37])));
      expect(shown.last, 37);
      expect(reads, ['c1']);
    });

    test('a place that is only off the list is asked about once', () async {
      await put('odd', {'Attic': 3});
      final shopDoc = db.collection('companies').doc('c1');
      final odd = (await col('products').doc('odd').get()).data();
      await PlaceNames.learnNow(shopDoc, [odd]);
      expect(PlaceNames.now.of('Godown'), 'Back room');
      // Nothing to find out by it, so the names stay the ones there are.
      final names = PlaceNames.now;
      await PlaceNames.learnNow(shopDoc, [odd]);
      final after = PlaceNames.now;
      await PlaceNames.learnNow(shopDoc, [odd]);
      expect(identical(PlaceNames.now, after), isTrue);
      expect(after.isLike(names), isTrue);
    });
  });

  group('phones that have not heard that a place was closed', () {
    // All its goods lie in Shop now, and nothing in them tells of another place.
    setUp(() async {
      await close('Godown', 'Shop');
      await write();
      asBefore();
    });
    Future<Set<TransactionType>> since() async => {
      for (final line in await history())
        if (line.reason != 'Godown was closed') line.type,
    };

    test('a bill takes them from where they are now', () async {
      final bill = await sell('salt', 2, 'Godown');
      expect(await lies('salt'), {'Shop': 5});
      expect(bill.items.single.location, 'Shop');
      expect(PlaceNames.now.of('Godown'), 'Shop');
      expect(await pieces(), 60);
    });

    test('with the first bill it knows the places of today', () async {
      final helper = SettingsProvider(firestore: db);
      await settings.openPlaceAgain('Godown', userId: 'u1', userName: 'Asha');
      await write();
      await helper.initialize('c1');
      await helper.setPhonePlace('Godown');
      expect(helper.startPlace, 'Godown');
      await close('Godown', 'Shop');
      await write();
      asBefore();
      expect(helper.locations, ['Shop', 'Godown']);

      var told = 0;
      helper
        ..learnPlacesFrom(
          history: () => const [],
          goods: () => const {},
          onNames: () => told++,
        )
        ..addListener(() => told++);
      await sell('salt', 2, 'Godown');
      await pumpEventQueue();
      expect(helper.locations, ['Shop']);
      expect(helper.startPlace, 'Shop');
      expect(told, 2);
    });

    test('nothing is written up first to sell it', () async {
      await sell('salt', 5, 'Godown', evenShort: true);
      expect(await lies('salt'), {'Shop': 2});
      expect(await since(), {TransactionType.stockOut});
      expect(await pieces(), 57);
    });

    test('goods that go out, break and are sent', () async {
      final data = DatabaseService.on(db, companyId: 'c1');
      await data.removeStock(
        productId: 'tea',
        productName: 'tea',
        quantity: 2,
        location: 'Godown',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies(), {'Shop': 48});
      asBefore();
      await data.recordDamage(
        productId: 'tea',
        productName: 'tea',
        quantity: 1,
        location: 'Godown',
        reason: 'Broken',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies(), {'Shop': 47});
      await settings.addLocation('Shed');
      PlaceNames.now = PlaceNames(const {}, const ['Shop', 'Godown', 'Shed']);
      await parcels().send(
        parcel('p9', from: 'Godown', to: 'Shed', many: 4),
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies(), {'Shop': 43, roadPlace: 4});
      expect(await pieces(), 59);
    });

    test('a parcel to it, or between the two, is refused in words', () async {
      final closed = throwsA(
        isA<ParcelException>().having(
          (e) => '$e',
          'says',
          contains('Godown is closed. Its goods are in Shop now.'),
        ),
      );
      await settings.addLocation('Shed');
      PlaceNames.now = PlaceNames(const {}, const ['Shop', 'Godown', 'Shed']);
      for (final (from, to) in [
        ('Godown', 'Shop'),
        ('Shop', 'Godown'),
        ('Shed', 'Godown'),
      ]) {
        PlaceNames.now = PlaceNames(const {}, const ['Shop', 'Godown', 'Shed']);
        await expectLater(
          parcels().send(
            parcel('p9', from: from, to: to, many: 4),
            userId: 'u1',
            userName: 'Asha',
          ),
          closed,
          reason: '$from to $to',
        );
      }
      expect(await lies(), {'Shop': 50});
      // Without internet it had left already, so it is on its way.
      PlaceNames.now = PlaceNames(const {}, const ['Shop', 'Godown', 'Shed']);
      await parcels().send(
        parcel('p9', from: 'Shop', to: 'Godown', many: 4),
        userId: 'u1',
        userName: 'Asha',
        goodsAlreadyGone: true,
      );
      expect(await lies(), {'Shop': 46, roadPlace: 4});
      await takeIn('p9');
      expect(await lies(), {'Shop': 50});
      expect(await pieces(), 62);
    });

    test('a number counted there is not taken for the whole shop', () async {
      await expectLater(
        DatabaseService.on(db, companyId: 'c1').recordAdjustment(
          productId: 'tea',
          productName: 'tea',
          countedQuantity: 39,
          location: 'Godown',
          userId: 'u1',
          userName: 'Asha',
        ),
        throwsA(
          predicate(
            (e) =>
                '$e'.contains('Godown is closed. Its goods are in Shop now.'),
          ),
        ),
      );
      expect(await lies(), {'Shop': 50});
      // Some more or less can only be meant for where they are.
      await DatabaseService.on(db, companyId: 'c1').recordAdjustment(
        productId: 'tea',
        productName: 'tea',
        adjustmentDelta: -1,
        location: 'Godown',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies(), {'Shop': 49});
    });

    test(
      'asking costs nothing while the goods are where they should be',
      () async {
        var asked = 0;
        PlaceNames.onLearned = (_, _) => asked++;
        await sell('tea', 1, 'Shop');
        expect(asked, 0);
        expect(PlaceNames.now.of('Godown'), 'Godown');
      },
    );
  });

  group('while the name changes', () {
    test('a parcel on the way arrives under the new name', () async {
      await parcels().send(parcel('p1'), userId: 'u1', userName: 'Asha');
      await parcels().pack(
        parcel('p2', from: 'Godown', to: 'Shop'),
        userId: 'u1',
        userName: 'Asha',
      );
      await rename('Godown', 'Back room');
      expect((await stored('p1')).toLocation, 'Back room');
      expect((await stored('p2')).fromLocation, 'Back room');
      await takeIn('p1');
      expect(await lies(), {'Shop': 4, 'Back room': 46});
      await parcels().send(await stored('p2'), userId: 'u1', userName: 'Asha');
      expect(await lies(), {'Shop': 4, 'Back room': 40, roadPlace: 6});
      await parcels().takeBack('p2', userId: 'u1', userName: 'Asha');
      expect(await lies(), {'Shop': 4, 'Back room': 46});
      expect(await pieces(), 62);
    });

    test('a count that is open goes on', () async {
      final counts = StockCountService(companyId: 'c1', firestore: db);
      final take = StockTakeModel(
        id: 'n1',
        name: 'Friday',
        status: StockTakeStatus.inProgress,
        locationFilter: 'Godown',
        startedAt: day,
        items: [
          StockTakeItem(
            productId: 'salt',
            productName: 'salt',
            expectedQty: 7,
          ).withCount(6, stockThen: 7, at: day),
        ],
      );
      await counts.begin(take);
      await rename('Godown', 'Back room');
      expect(take.locationFilter, 'Back room');
      await write();
      expect((await read('stockTakes/n1'))['locationFilter'], 'Back room');
      final done = await counts.finish(
        take,
        usualPlace: 'Shop',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies('salt'), {'Back room': 6});
      // And back, after one more name.
      await rename('Back room', 'Shed');
      await counts.takeBack(
        done.take,
        usualPlace: 'Shop',
        userId: 'u1',
        userName: 'Asha',
      );
      expect(await lies('salt'), {'Shed': 7});
      expect(await pieces(), 62);
    });

    test('goods of an old bill come back there', () async {
      final bill = await sell('salt', 2, 'Godown');
      await rename('Godown', 'Back room');
      expect(bill.items.single.location, 'Back room');
      expect(
        InvoiceModel.fromMap(
          await read('invoices/${bill.id}'),
          bill.id,
        ).items.single.location,
        'Back room',
      );
    });
  });

  group('closing', () {
    test('all is in the other place at once', () async {
      expect(await close('Godown', 'Shop'), isTrue);
      expect(settings.locations, ['Shop']);
      final tea = await product();
      expect(tea.locationQuantities, {'Shop': 50});
      expect(tea.heldLocationQuantities, {'Shop': 3});
      // B1 in the godown says nothing about the shop.
      expect(tea.racks, {'Shop': 'A2'});
      await sell('tea', 45, 'Shop');
      expect(await lies(), {'Shop': 5});
      expect(shelfOr('Godown', 'x'), 'Shop');
    });

    test('every piece is written over, with a line for it', () async {
      await close('Godown', 'Shop');
      final moved = await write();
      expect(moved, (goods: 2, pieces: 47, stayed: 0));
      expect(await lies(), {'Shop': 50});
      expect(await lies('salt'), {'Shop': 7});
      expect(await pieces(), 62);
      final tea = await read('products/tea');
      expect(tea['heldLocationQuantities'], {'Shop': 3});
      expect(tea['racks'], {'Shop': 'A2'});
      expect((await read('categories/food'))['racks'], {'Shop': 'A1'});
      expect((await read('stockHolds/h1'))['location'], 'Shop');
      final lines = await history();
      expect(lines, hasLength(2));
      expect({for (final line in lines) line.location}, {'Godown → Shop'});
      expect({for (final line in lines) line.reason}, {'Godown was closed'});
    });

    test('the past stays where it happened', () async {
      await sell('salt', 1, 'Godown');
      await close('Godown', 'Shop');
      final line = (await history()).single;
      expect(line.location, 'Godown');
      final done = TransferOrderModel(
        id: 'x',
        fromLocation: 'Shop',
        toLocation: 'Godown',
        status: TransferOrderStatus.received,
        createdAt: day,
        updatedAt: day,
      );
      expect(done.toLocation, 'Godown');
    });

    test('the main place can go too', () async {
      expect(await close('Shop', 'Godown'), isTrue);
      expect(settings.mainPlace, 'Godown');
      await write();
      expect(await lies('soap'), {'Godown': 5});
    });

    test('waits for a count that is open there', () async {
      await col('stockTakes').doc('s1').set({
        'name': 'Friday',
        'status': 'inProgress',
        'locationFilter': 'Godown',
      });
      expect(await close('Godown', 'Shop'), isFalse);
      expect(settings.errorMessage, contains('A count of Godown is not'));
      expect(settings.locations, ['Shop', 'Godown']);
      // One of the whole shop is in nobody's way.
      await col('stockTakes').doc('s1').update({'locationFilter': ''});
      expect(await close('Godown', 'Shop'), isTrue);
    });

    test('a count of the other place goes on', () async {
      final counts = StockCountService(companyId: 'c1', firestore: db);
      final take = StockTakeModel(
        id: 'n1',
        name: 'Friday',
        status: StockTakeStatus.inProgress,
        locationFilter: 'Shop',
        startedAt: day,
        items: [
          StockTakeItem(
            productId: 'tea',
            productName: 'tea',
            expectedQty: 10,
          ).withCount(8, stockThen: 10, at: day),
        ],
      );
      await counts.begin(take);
      expect(await close('Godown', 'Shop'), isTrue);
      await write();
      await counts.finish(
        take,
        usualPlace: 'Shop',
        userId: 'u1',
        userName: 'Asha',
      );
      // Two were missing there, and the 40 from the godown stay.
      expect(await lies(), {'Shop': 48});
    });

    test('parcels to it arrive in the other one', () async {
      await parcels().send(parcel('p1'), userId: 'u1', userName: 'Asha');
      await parcels().send(
        parcel('p2', from: 'Godown', to: 'Shop', many: 5),
        userId: 'u1',
        userName: 'Asha',
      );
      await parcels().pack(parcel('p3'), userId: 'u1', userName: 'Asha');
      await close('Godown', 'Shop');
      await write();
      final p1 = await stored('p1');
      expect((p1.fromLocation, p1.toLocation), ('Shop', 'Shop'));
      final p2 = await stored('p2');
      expect((p2.fromLocation, p2.toLocation), ('Godown', 'Shop'));
      // From a place to itself: it is unpacked.
      expect((await stored('p3')).status, TransferOrderStatus.cancelled);
      await takeIn('p1');
      await parcels().takeBack('p2', userId: 'u1', userName: 'Asha');
      expect(await lies(), {'Shop': 50});
      expect(await pieces(), 62);
    });

    test('a bill from there that waited for the internet', () async {
      await close('Godown', 'Shop');
      await write();
      asBefore();
      await sell('salt', 3, 'Godown', offline: true);
      expect(await lies('salt'), {'Shop': 4});
      expect(await pieces(), 59);
    });

    test('two places into one, one after the other', () async {
      await settings.addLocation('Shed');
      await put('rice', {'Shed': 9, 'Godown': 1});
      await open();
      expect(await close('Shed', 'Godown'), isTrue);
      expect(await close('Godown', 'Shop'), isTrue);
      expect((await product('rice')).locationQuantities, {'Shop': 10});
      await write();
      expect(await lies('rice'), {'Shop': 10});
      expect(await pieces(), 72);
      expect(
        {for (final line in await history()) line.location},
        {'Godown → Shop', 'Shed → Shop'},
      );
    });

    test('a list without goods in it only', () async {
      expect(await settings.removeLocation('Godown'), isFalse);
      expect(settings.errorMessage, contains('Products lie in Godown'));
      await settings.addLocation('Attic');
      expect(await settings.removeLocation('Attic'), isTrue);
    });
  });

  group('open again', () {
    Future<bool> openAgain({bool goods = true}) => settings.openPlaceAgain(
      'Godown',
      goods: goods,
      userId: 'u1',
      userName: 'Asha',
    );

    /// All that a place is about, without the times.
    Future<Map<String, Object?>> shot() async => {
      for (final name in ['products', 'categories', 'stockHolds'])
        for (final doc in (await col(name).get()).docs)
          '$name/${doc.id}': {...doc.data()}..remove('updatedAt'),
      for (final field in ['locations', 'mainPlace'])
        field: (await saved())[field],
    };

    test('everything is as it was', () async {
      final before = await shot();
      await close('Godown', 'Shop');
      await write();
      expect(await shot(), isNot(before));
      expect(settings.closedPlaces.single.name, 'Godown');

      expect(await openAgain(), isTrue);
      final back = await write();
      expect(back, (goods: 2, pieces: 47, stayed: 0));
      expect(await shot(), before);
      expect(settings.closedPlaces, isEmpty);
      expect(PlaceNames.now.of('Godown'), 'Godown');
      final now = await saved();
      expect(now['oldPlaceNames'], isEmpty);
      expect(now.containsKey('placeComesBack'), isFalse);
      expect(await openAgain(), isFalse);
      await write();
      expect(await shot(), before);
    });

    test('the main place is the main place again', () async {
      final before = await shot();
      await close('Shop', 'Godown');
      await write();
      expect(settings.mainPlace, 'Godown');
      await settings.openPlaceAgain('Shop', userId: 'u1', userName: 'Asha');
      await write();
      expect(settings.mainPlace, 'Shop');
      expect(await shot(), before);
    });

    test('what was sold and handed out meanwhile stays gone', () async {
      await close('Godown', 'Shop');
      await write();
      await sell('salt', 5, 'Shop');
      await SlipService(companyId: 'c1', firestore: db).handOver(
        NameSlip.of([
          StockHoldModel.fromMap(await read('stockHolds/h1'), 'h1'),
        ]).single,
        userId: 'u1',
        userName: 'Asha',
      );
      await openAgain();
      final back = await write();
      // 40 of 47 are there. Whether the others were from here nobody knows.
      expect(await lies(), {'Shop': 7, 'Godown': 40});
      expect(await lies('salt'), {'Godown': 2});
      expect(back?.stayed, 1);
      expect(await pieces(), 62 - 5 - 3);
    });

    test('from the middle of closing', () async {
      for (var i = 0; i < 60; i++) {
        await put('more$i', {'Godown': 2});
      }
      await open();
      final before = await shot();
      await close('Godown', 'Shop');
      work.addListener(() {
        if ((work.progress?.$1 ?? 0) > 0) work.stop();
      });
      expect(await write(), isNull);
      expect(await lies('more0'), {'Shop': 2});
      expect(await lies('tea'), {'Shop': 10, 'Godown': 40});
      await open();
      await openAgain();
      await write();
      expect(await shot(), before);
    });

    test('broken off on the way back, and nothing twice', () async {
      for (var i = 0; i < 60; i++) {
        await put('more$i', {'Godown': 2});
      }
      await open();
      final before = await shot();
      await close('Godown', 'Shop');
      await write();
      await openAgain();
      db.failsAt = db.n + 2;
      expect(await write(), isNull);
      db.failsAt = null;
      expect(await pieces(), 62 + 120);
      // Another phone goes on with it.
      await open();
      expect(settings.placeComesBack?.place, 'Godown');
      expect(await close('Shop', 'Godown'), isFalse);
      expect(settings.errorMessage, contains('still coming back'));
      db.losesAnswer = true;
      await write();
      await write();
      expect(await shot(), before);
    });

    test('a parcel to it goes to it again', () async {
      await parcels().send(parcel('p1'), userId: 'u1', userName: 'Asha');
      await close('Godown', 'Shop');
      await write();
      expect((await stored('p1')).toLocation, 'Shop');
      await openAgain();
      await write();
      expect((await stored('p1')).toLocation, 'Godown');
      await takeIn('p1');
      expect(await lies(), {'Shop': 4, 'Godown': 46});
    });

    test('empty, when the goods stay', () async {
      await close('Godown', 'Shop');
      await write();
      expect(await openAgain(goods: false), isTrue);
      await write();
      expect(settings.locations, ['Shop', 'Godown']);
      expect((await product()).locationQuantities, {'Shop': 50});
      expect(await pieces(), 62);
    });

    test('the place that took them has another name by now', () async {
      final before = await shot();
      await close('Godown', 'Shop');
      await write();
      await rename('Shop', 'Counter');
      await write();
      await openAgain();
      await write();
      expect(await lies(), {'Counter': 10, 'Godown': 40});
      await rename('Counter', 'Shop');
      await write();
      expect(await shot(), before);
    });
  });
}
