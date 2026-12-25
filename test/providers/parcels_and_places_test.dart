import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/services/data_health_service.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/parcel_service.dart';
import 'package:stock_management/utils/place_names.dart';
import 'package:stock_management/utils/stock_places.dart';

import '../helpers/exact_firestore.dart';
import '../helpers/firebase_test_setup.dart';

/// What the rest of the shop has to know about parcels: the names of its places,
/// the start of the app, and Data Health.
void main() {
  late ExactFirestore db;
  late DocumentReference<Map<String, dynamic>> shop;

  setUpAll(setupFirebaseForTests);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = ExactFirestore();
    shop = db.collection('companies').doc('c1');
  });
  tearDown(() => PlaceNames.now = PlaceNames(const {}, const []));

  Future<void> parcel(
    String id,
    TransferOrderStatus status, {
    String from = 'Godown',
    String to = 'Shop',
    int many = 4,
    int came = 0,
    int ago = 0,
  }) => shop
      .collection('transferOrders')
      .doc(id)
      .set(
        TransferOrderModel(
          id: id,
          fromLocation: from,
          toLocation: to,
          status: status,
          lines: [
            TransferOrderLine(
              productId: 'tea',
              productName: 'Tea',
              quantity: many,
              dispatchedQuantity: status == TransferOrderStatus.draft
                  ? 0
                  : many,
              receivedQuantity: came,
            ),
          ],
          createdAt: DateTime(2026, 12, 25).subtract(Duration(days: ago)),
          updatedAt: DateTime(2026, 12, 25),
        ).toMap(),
      );

  /// As a phone reads it: a new name holds before anything is written anew.
  Future<(String, String)> way(String id) async {
    final doc = await shop.collection('transferOrders').doc(id).get();
    final parcel = TransferOrderModel.fromMap(doc.data()!, id);
    return (parcel.fromLocation, parcel.toLocation);
  }

  Future<SettingsProvider> settings(Map<String, Object?> stored) async {
    await shop.set({'settings': stored});
    final settings = SettingsProvider(firestore: db);
    await settings.initialize('c1');
    return settings;
  }

  test('a place gets a new name while a parcel is on its way there', () async {
    await parcel('p1', TransferOrderStatus.dispatched);
    await parcel('p2', TransferOrderStatus.draft, from: 'Shop', to: 'Godown');
    await parcel('p3', TransferOrderStatus.dispatched, to: 'Shop two');
    final places = await settings({
      'locations': ['Shop', 'Godown', 'Shop two'],
    });
    expect(await places.renameLocation('Shop', 'Bazaar shop'), isTrue);
    // It came in under the old name, where nobody could sell it.
    expect(await way('p1'), ('Godown', 'Bazaar shop'));
    expect(await way('p2'), ('Bazaar shop', 'Godown'));
    expect(await way('p3'), ('Godown', 'Shop two'));
  });

  test('with a second place the list of parcels shows itself', () async {
    final places = await settings({
      'locations': ['Shop'],
      'hiddenFeatures': ['boms', 'transferOrders'],
    });
    expect(await places.addLocation('Godown'), isTrue);
    await pumpEventQueue();
    expect(places.hiddenFeatures, {'boms'});

    // Whoever switches it off after that has switched it off.
    await places.setFeatureHidden('transferOrders', true);
    await places.addLocation('Second shop');
    await pumpEventQueue();
    expect(places.hiddenFeatures, {'boms', 'transferOrders'});
  });

  test('from the start only the open parcels are followed', () async {
    for (final (i, status) in TransferOrderStatus.values.indexed) {
      await parcel('p$i', status, ago: i);
    }
    final parcels = TransferOrderProvider(
      databaseService: DatabaseService.on(db, companyId: 'c1'),
      serviceFor: (_) => ParcelService(companyId: 'c1', firestore: db),
    );
    expect(parcels.knowsOpen, isFalse);
    parcels.watchOpen(companyId: 'c1');
    await pumpEventQueue();
    expect(parcels.knowsOpen, isTrue);
    expect(parcels.orders.map((o) => o.id), ['p0', 'p1']);

    // The list loads the others too, and an old one is found by its id.
    parcels.initialize(companyId: 'c1');
    await pumpEventQueue();
    expect(parcels.orders.length, TransferOrderStatus.values.length);

    parcels.reset();
    expect(parcels.orders, isEmpty);
    expect(parcels.knowsOpen, isFalse);
    parcels.dispose();
  });

  group('without internet', () {
    late PosSyncProvider sync;
    late TransferOrderProvider parcels;
    final service = Expando<ParcelService>();

    TransferOrderModel load({bool direct = false, int many = 10}) =>
        TransferOrderModel(
          id: 'p1',
          fromLocation: 'Godown',
          toLocation: 'Shop',
          direct: direct,
          lines: [
            TransferOrderLine(
              productId: 'tea',
              productName: 'Tea',
              unit: 'pcs',
              quantity: many,
            ),
          ],
          createdAt: DateTime(2026, 12, 25),
          updatedAt: DateTime(2026, 12, 25),
        );

    Future<void> tea(Map<String, int> places) =>
        shop.collection('products').doc('tea').set({
          'name': 'Tea',
          'unit': 'pcs',
          'quantity': places.values.fold<int>(0, (a, b) => a + b),
          'locationQuantities': places,
        });
    Future<Object?> places() async =>
        (await shop.collection('products').doc('tea').get())
            .data()!['locationQuantities'];
    Future<int> stored() async =>
        (await shop.collection('transferOrders').get()).docs.length;

    TransferOrderProvider open() =>
        TransferOrderProvider(
            databaseService: DatabaseService.on(db, companyId: 'c1'),
            serviceFor: (_) =>
                service[db] ??= ParcelService(companyId: 'c1', firestore: db),
          )
          ..attach(sync)
          ..watchOpen(companyId: 'c1');

    setUp(() async {
      await tea({'Godown': 12});
      sync = PosSyncProvider()..setOnline(false);
      await sync.bind(companyId: 'c1', userId: 'u1', userName: 'Ravi');
      parcels = open();
    });
    tearDown(() {
      parcels.dispose();
      sync.dispose();
    });

    Future<ParcelResult?> send(TransferOrderModel parcel) => parcels.send(
      parcel,
      userId: 'u1',
      userName: 'Ravi',
      stockNow: (_) => {'Godown': 12},
    );

    test('it waits on the phone, shows as gone, and goes in by itself', () async {
      final result = await send(load());
      expect(result!.stock, {
        'tea': {'Godown': 2, roadPlace: 10},
      });
      expect(parcels.isWaiting('p1'), isTrue);
      expect(parcels.inTransit.single.dispatchedByName, 'Ravi');
      expect(await stored(), 0);

      // The app is closed and opened again.
      parcels.dispose();
      parcels = open();
      await pumpEventQueue();
      expect(parcels.isWaiting('p1'), isTrue);
      expect(parcels.byId('p1')!.totalInTransit, 10);

      // Meanwhile somebody sold five in the godown. The goods have left all the
      // same, so the books follow them.
      await tea({'Godown': 7});
      sync.setOnline(true);
      await pumpEventQueue(times: 60);
      expect(parcels.isWaiting('p1'), isFalse);
      expect(await stored(), 1);
      expect(await places(), {roadPlace: 10});
      // Going on and off again sends nothing twice.
      sync
        ..setOnline(false)
        ..setOnline(true);
      await pumpEventQueue(times: 60);
      expect(await places(), {roadPlace: 10});
    });

    test('next door it is on the other shelf at once', () async {
      final result = await send(load(direct: true));
      expect(result!.stock, {
        'tea': {'Godown': 2, 'Shop': 10},
      });
      sync.setOnline(true);
      await pumpEventQueue(times: 60);
      expect(await places(), {'Godown': 2, 'Shop': 10});
    });

    test('taking it back is only a matter of this phone', () async {
      await send(load());
      final back = await parcels.takeBack('p1', userId: 'u1', userName: 'Ravi');
      expect(back!.parcel.status, TransferOrderStatus.cancelled);
      expect(parcels.isWaiting('p1'), isFalse);
      sync.setOnline(true);
      await pumpEventQueue(times: 60);
      expect(await stored(), 0);
      expect(await places(), {'Godown': 12});
    });

    test('one that cannot go in says why, and is not lost', () async {
      await send(load());
      await shop.collection('products').doc('tea').update({'unit': 'box'});
      sync.setOnline(true);
      await pumpEventQueue(times: 60);
      expect(parcels.isWaiting('p1'), isTrue);
      expect(parcels.problemOf('p1'), contains('now counted in box, not pcs'));
    });
  });

  group('Check the numbers', () {
    ProductModel tea(Map<String, int> places) => ProductModel(
      id: 'tea',
      name: 'Tea',
      categoryId: '',
      categoryName: '',
      quantity: places.values.fold(0, (a, b) => a + b),
      locationQuantities: places,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    TransferOrderModel sent(int many, {int came = 0, bool closed = false}) =>
        TransferOrderModel(
          id: 'p',
          fromLocation: 'Godown',
          toLocation: 'Shop',
          status: closed
              ? TransferOrderStatus.received
              : TransferOrderStatus.dispatched,
          lines: [
            TransferOrderLine(
              productId: 'tea',
              quantity: many,
              dispatchedQuantity: many,
              receivedQuantity: came,
            ),
          ],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        );

    List<DataHealthFinding>? found(
      Map<String, int> places,
      List<TransferOrderModel>? parcels,
    ) => const DataHealthService()
        .scan(
          products: [tea(places)],
          holds: const [],
          invoices: const [],
          salesOrders: const [],
          parcels: parcels,
        )
        .where((c) => c.id == DataHealthService.inNoParcel)
        .firstOrNull
        ?.findings;

    test('finds the pieces an old "No more will come" left on the road', () {
      final lost = found(
        {'Shop': 8, roadPlace: 2},
        [sent(10, came: 8, closed: true)],
      )!.single;
      expect((lost.entityId, lost.pieces), ('tea', 2));
      expect(lost.detail, contains('2 pcs did not come'));
    });

    test('says nothing of what is really on its way', () {
      expect(found({'Shop': 8, roadPlace: 2}, [sent(2)]), isEmpty);
      expect(found({'Shop': 8, roadPlace: 2}, [sent(10, came: 8)]), isEmpty);
      expect(found({'Shop': 8}, []), isEmpty);
    });

    test('and nothing at all while the parcels are not known', () {
      expect(found({'Shop': 8, roadPlace: 2}, null), isNull);
    });
  });
}
