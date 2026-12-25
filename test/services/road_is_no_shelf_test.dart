import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/bom_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_take_provider.dart';
import 'package:stock_management/screens/pos/pos_controller.dart';
import 'package:stock_management/screens/pos/widgets/shelf_view.dart';
import 'package:stock_management/services/counter_stock_planner.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/integrations_payload_service.dart';
import 'package:stock_management/utils/default_location.dart';
import 'package:stock_management/utils/stock_places.dart';
import 'package:stock_management/utils/validators.dart';

import '../helpers/exact_firestore.dart';
import '../helpers/firebase_test_setup.dart';

final day = DateTime(2026, 12, 25);

ProductModel product(
  Map<String, int> at, {
  Map<String, int> kept = const {},
  int? quantity,
}) => ProductModel(
  id: 'tea',
  name: 'Tea',
  categoryId: 'c',
  quantity: quantity ?? at.values.fold(0, (a, b) => a + b),
  locationQuantities: at,
  heldQuantity: kept.values.fold(0, (a, b) => a + b),
  heldLocationQuantities: kept,
  createdAt: day,
  updatedAt: day,
);

/// Goods on the way and with a worker belong to the shop, but nobody can sell
/// them, count them or put more beside them. Every way to do so is tried here.
void main() {
  setUpAll(setupFirebaseForTests);

  group('what is free', () {
    const loose = kUnassignedHoldLocation;
    // places, kept aside, then: what can be sold, from the shop, from Godown.
    const cases = <(Map<String, int>, Map<String, int>, int, int, int)>[
      ({'Shop': 5}, {}, 5, 5, 0),
      ({'Shop': 5, roadPlace: 10}, {}, 5, 5, 0),
      ({roadPlace: 10}, {}, 0, 0, 0),
      ({workerPlace: 10}, {}, 0, 0, 0),
      ({'Shop': 5, 'Godown': 2, roadPlace: 10}, {'Shop': 4}, 3, 1, 2),
      // Tied up without saying where: it stays, wherever it lies.
      ({'Shop': 5, 'Godown': 2, roadPlace: 10}, {loose: 4}, 3, 3, 2),
      ({'Shop': 5, roadPlace: 10}, {loose: 5}, 0, 0, 0),
      ({'Shop': 5, roadPlace: 10}, {loose: 7}, 0, 0, 0),
      // An order of before today was promised what is in the parcel itself.
      ({'Shop': 5, roadPlace: 10}, {roadPlace: 10}, 5, 5, 0),
      // Six of them were taken in, and are not for anybody else.
      ({'Shop': 11, roadPlace: 4}, {roadPlace: 10}, 5, 5, 0),
      ({'Shop': 15}, {roadPlace: 10}, 5, 5, 0),
      ({'Shop': 5}, {'Shop': 9}, 0, 0, 0),
      ({}, {}, 0, 0, 0),
    ];
    for (final (places, kept, all, shop, godown) in cases) {
      test('$places, kept $kept', () {
        expect(freeOnShelves(places, kept), all);
        expect(freeAtPlace(places, kept, 'Shop'), shop);
        expect(freeAtPlace(places, kept, 'Godown'), godown);
        expect(freeAtPlace(places, kept, roadPlace), 0);
        expect(freeAtPlace(places, kept, workerPlace), 0);
      });
    }

    test('a product counts the road for buying and not for selling', () {
      final tea = product(const {'Shop': 2, roadPlace: 10, workerPlace: 1});
      expect(tea.availableQuantity, 13);
      expect(tea.stockLevel, StockLevel.good);
      expect(tea.needsReorder, isFalse);
      expect(tea.sellableQuantity, 2);
      expect(tea.shelfQuantity, 2);
      expect(tea.onTheRoad, 10);
      expect(tea.shelves, {'Shop': 2});
      expect(tea.availableAtLocation(roadPlace), 0);
    });

    test('a product without any place has all of it in the shop', () {
      final rice = product(const {}, quantity: 20);
      expect(rice.sellableQuantity, 20);
      expect(rice.shelfQuantity, 20);
      expect(rice.onTheRoad, 0);
    });

    test('a webshop is not promised what is still on the way', () {
      final feed = IntegrationsPayloadService.buildMarketplaceStockFeed([
        product(const {'Shop': 2, roadPlace: 10}),
      ]);
      expect(feed.single['available_quantity'], 2);
    });
  });

  test('a person reads words, and what is stored stays', () {
    expect(placeWords(roadPlace), 'On the way');
    expect(placeWords(workerPlace), 'With a worker');
    expect(placeWords('Godown → $roadPlace'), 'Godown → On the way');
    expect(placeWords('Main Store'), 'Main Store');
    expect(placeWords(''), '');
    expect((roadPlace, workerPlace), ('In transit', 'At vendor'));
    expect(DatabaseService.inTransitLocation, roadPlace);
    expect(DatabaseService.atVendorLocation, workerPlace);
  });

  test('no place can be called like the road', () {
    for (final name in [
      'In transit',
      'in TRANSIT ',
      'on the way',
      'At vendor',
    ]) {
      expect(validateLocationName(name), isNotNull, reason: name);
    }
    expect(validateLocationName('Transit Road Shop'), isNull);
    expect(shelfOr(' $roadPlace ', 'Shop'), 'Shop');
    expect(shelfOr('', 'Shop'), 'Shop');
    expect(shelfOr(' Godown ', 'Shop'), 'Godown');
  });

  group('the counter', () {
    late Map<String, ProductModel> products;
    PosController counter({bool beyond = false}) => PosController(
      companyId: 'c1',
      userId: 'u1',
      newId: () => 'bill',
      settings: () => BillingSettings(allowSaleBeyondStock: beyond),
      productById: (id) => products[id],
      priceFor: (_, _, _) => 40,
      locations: () => const ['Shop', 'Godown'],
    );
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('does not sell out of a parcel, and says why', () {
      final tea = product(const {roadPlace: 10});
      products = {'tea': tea};
      final pos = counter();
      expect(pos.placesWith(tea), isEmpty);
      expect(
        (pos.add(tea) as PosNotAdded).reason,
        'Tea: 10 pcs on the way. Open the parcel first.',
      );
      // It used to come "from In transit", and the parcel was then refused.
      expect(pos.cart.isEmpty, isTrue);
      final standing = PosStanding(pos, tea);
      expect((standing.stock, standing.canSell), ('On the way', false));
    });

    test('stops at the shelf, also with more on the way', () {
      final tea = product(const {'Godown': 2, roadPlace: 10});
      products = {'tea': tea};
      final pos = counter();
      final line = (pos.add(tea) as PosAdded).line;
      expect(line.location, 'Godown');
      expect(pos.setQuantity(line.id, 2), isNull);
      expect(pos.setQuantity(line.id, 3), 'Only 2 pcs of Tea left at Godown.');
    });

    test('moves a line of an old bill off the road', () async {
      final tea = product(const {'Shop': 3, roadPlace: 10});
      products = {'tea': tea};
      final pos = counter(beyond: true);
      final line = (pos.add(tea, from: roadPlace) as PosAdded).line;
      expect(line.location, roadPlace);
      pos.catchUp();
      expect(pos.cart.lines.single.location, 'Shop');
    });

    test('is refused by the plan too, whatever its screen says', () {
      ProductStockPlan plan({bool allowShort = false}) => planCounterStock(
        productId: 'tea',
        productName: 'Tea',
        productData: const {
          'quantity': 15,
          'locationQuantities': {'Shop': 5, roadPlace: 10},
        },
        demands: const [StockDemand(location: roadPlace, quantity: 4)],
        defaultLocation: 'Shop',
        allowShort: allowShort,
      );
      expect(plan().shortages.single.available, 0);
      expect(plan().locationQuantities, {'Shop': 5, roadPlace: 10});
      // Sold without internet by an app of before today: they have left the
      // parcel, and no piece is made up.
      final late = plan(allowShort: true);
      expect(late.shortages, isEmpty);
      expect(late.movements.single.correction, 0);
      expect(late.locationQuantities, {'Shop': 5, roadPlace: 6});
    });
  });

  group('the database', () {
    late ExactFirestore firestore;
    late DatabaseService db;
    late DocumentReference<Map<String, dynamic>> company;

    Future<Map<String, dynamic>> tea() async =>
        (await company.collection('products').doc('tea').get()).data()!;
    Future<int> rows() async =>
        (await company.collection('transactions').get()).docs.length;

    Future<void> put(
      Map<String, int> places, {
      Map<String, int> kept = const {},
    }) => company.collection('products').doc('tea').set({
      'name': 'Tea',
      'unit': 'pcs',
      'baseUnit': 'pcs',
      'costPrice': 60,
      'quantity': places.values.fold<int>(0, (a, b) => a + b),
      'locationQuantities': places,
      'heldQuantity': kept.values.fold<int>(0, (a, b) => a + b),
      'heldLocationQuantities': kept,
    });

    setUp(() async {
      firestore = ExactFirestore();
      company = firestore.collection('companies').doc('c1');
      db = DatabaseService.on(firestore, companyId: 'c1');
      await put({'Shop': 5, roadPlace: 10});
    });

    // Every way stock is changed by hand, on the road.
    final doors = <String, Future<void> Function(DatabaseService db)>{
      'stock in': (db) => db.addStock(
        productId: 'tea',
        productName: 'Tea',
        quantity: 1,
        location: roadPlace,
        userId: 'u',
        userName: 'U',
      ),
      'stock out': (db) => db.removeStock(
        productId: 'tea',
        productName: 'Tea',
        quantity: 1,
        location: roadPlace,
        userId: 'u',
        userName: 'U',
      ),
      'damage': (db) => db.recordDamage(
        productId: 'tea',
        productName: 'Tea',
        quantity: 1,
        location: roadPlace,
        userId: 'u',
        userName: 'U',
        reason: 'Broken',
      ),
      'a count': (db) => db.recordAdjustment(
        productId: 'tea',
        productName: 'Tea',
        countedQuantity: 0,
        location: roadPlace,
        userId: 'u',
        userName: 'U',
      ),
      'a bill': (db) => db.consumeHeldStockForOutbound(
        productId: 'tea',
        productName: 'Tea',
        quantity: 1,
        location: roadPlace,
        userId: 'u',
        userName: 'U',
      ),
      'making something': (db) => db.runAssembly(
        bom: BomModel(
          id: 'b',
          name: 'Gift',
          outputProductId: 'tea',
          outputProductName: 'Tea',
          components: [
            BomComponent(productId: 'tea', productName: 'Tea', quantity: 1),
          ],
          createdAt: day,
          updatedAt: day,
        ),
        runs: 1,
        location: roadPlace,
        userId: 'u',
        userName: 'U',
      ),
    };
    for (final MapEntry(key: name, value: open) in doors.entries) {
      test('$name on the road is refused, and nothing is written', () async {
        await expectLater(
          open(db),
          throwsA(
            isA<Exception>().having(
              (e) => '$e',
              'words',
              contains('Open the parcel first.'),
            ),
          ),
        );
        expect((await tea())['locationQuantities'], {'Shop': 5, roadPlace: 10});
        expect(await rows(), 0);
      });
    }

    Future<void> out(int quantity) => db.removeStock(
      productId: 'tea',
      productName: 'Tea',
      quantity: quantity,
      location: 'Shop',
      userId: 'u',
      userName: 'U',
    );

    test('what is kept aside is not covered by what is on the way', () async {
      await put({'Shop': 5, roadPlace: 10}, kept: {'(unassigned)': 3});
      await expectLater(
        out(3),
        throwsA(
          isA<Exception>().having(
            (e) => '$e',
            'words',
            contains('You can take out 2 pcs.'),
          ),
        ),
      );
      await out(2);
      expect((await tea())['locationQuantities'], {'Shop': 3, roadPlace: 10});
    });

    SalesOrderModel order(int quantity) => SalesOrderModel(
      id: 'order1',
      customerId: 'c',
      customerName: 'Asha',
      status: SOStatus.confirmed,
      items: [SOItem(productId: 'tea', productName: 'Tea', quantity: quantity)],
      createdAt: day,
      updatedAt: day,
    );

    test('an order keeps nothing aside in a parcel', () async {
      await expectLater(
        db.syncSalesOrderHoldsOnConfirmOrEdit(
          order: order(8),
          userId: 'u',
          userName: 'U',
          defaultLocation: 'Shop',
        ),
        throwsA(
          isA<Exception>().having(
            (e) => '$e',
            'words',
            contains('You need 8 and have 5. 10 more are on the way.'),
          ),
        ),
      );
      expect((await tea())['heldLocationQuantities'], isEmpty);
      await db.syncSalesOrderHoldsOnConfirmOrEdit(
        order: order(5),
        userId: 'u',
        userName: 'U',
        defaultLocation: 'Godown',
      );
      expect((await tea())['heldLocationQuantities'], {'Shop': 5});
    });

    test(
      'goods promised in a parcel go out from where it was opened',
      () async {
        Future<int> send() => db.consumeHeldStockForOutbound(
          productId: 'tea',
          productName: 'Tea',
          quantity: 4,
          location: roadPlace,
          leavesFrom: 'Shop',
          userId: 'u',
          userName: 'U',
          sourceId: 'order1',
        );
        await company.collection('stockHolds').doc('h1').set({
          'productId': 'tea',
          'productName': 'Tea',
          'location': roadPlace,
          'quantity': 4,
          'status': 'active',
          'sourceType': 'sales_order',
          'sourceId': 'order1',
          'createdAt': Timestamp.fromDate(day),
        });
        await put({roadPlace: 10}, kept: {roadPlace: 4});
        await expectLater(
          send(),
          throwsA(
            isA<Exception>().having((e) => '$e', 'words', contains('Open the')),
          ),
        );

        // Somebody opens it. Four of the ten are still promised.
        await put({'Shop': 10}, kept: {roadPlace: 4});
        await expectLater(out(7), throwsException);
        expect(await send(), 4);
        final after = await tea();
        expect(after['locationQuantities'], {'Shop': 6});
        expect(after['heldLocationQuantities'], isEmpty);
        final row =
            (await company.collection('transactions').get()).docs.single;
        expect(row['location'], 'Shop');
        await out(6);
      },
    );

    test('a delivery cannot be put on the road', () async {
      final po = PurchaseOrderModel(
        id: 'order1',
        vendorId: 'v',
        vendorName: 'V',
        expectedDate: day,
        items: [POItem(productId: 'tea', productName: 'Tea', quantity: 2)],
        createdAt: day,
        updatedAt: day,
      );
      await expectLater(
        db.receivePurchaseOrder(
          po: po,
          userId: 'u',
          userName: 'U',
          location: roadPlace,
        ),
        throwsException,
      );
      expect((await tea())['quantity'], 15);
    });

    test('a count of everything leaves the parcel alone', () async {
      final counts = StockTakeProvider(databaseService: db)
        ..initialize(companyId: 'c1');
      addTearDown(counts.dispose);
      final all = StockTakeModel(
        id: 'st',
        name: 'All',
        startedAt: day,
        items: [
          StockTakeItem(
            productId: 'tea',
            productName: 'Tea',
            expectedQty: 5,
            countedQty: 4,
            counted: true,
          ),
        ],
      );
      await company.collection('stockTakes').doc('st').set(all.toMap());
      // "You keep Tea in 2 places", it said, for one shelf and one parcel.
      final done = await counts.finish(
        all,
        usualPlace: 'Shop',
        userId: 'u',
        userName: 'U',
      );
      expect(done?.isDone, isTrue, reason: counts.errorMessage);
      expect((await tea())['locationQuantities'], {'Shop': 4, roadPlace: 10});
    });

    test('Excel does not make a place of the road', () async {
      await company.set({
        'settings': {
          'locations': ['Shop', roadPlace, workerPlace],
        },
      });
      final settings = SettingsProvider(firestore: firestore);
      await settings.initialize('c1');
      expect(settings.locations, ['Shop']);
      expect(defaultStockLocation(settings), 'Shop');
      expect(
        onlyPlace(settings, product(const {'Shop': 1, roadPlace: 3})),
        'Shop',
      );

      await settings.syncFromProductList([
        product(const {'Godown': 1, roadPlace: 3, workerPlace: 1}),
      ]);
      expect(settings.locations, unorderedEquals(['Godown', 'Shop']));
      expect(await settings.addLocation('in transit'), isFalse);
      expect(await settings.renameLocation('Shop', 'On the way'), isFalse);
      final stored = (await company.get()).data()!['settings']['locations'];
      expect(stored, containsAll(<String>['Shop', 'Godown']));
      expect((stored as List).where((p) => p == roadPlace).length, 1);
    });
  });
}
