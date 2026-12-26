import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/screens/transfers/parcel_list_screen.dart';
import 'package:stock_management/screens/transfers/parcel_screen.dart';
import 'package:stock_management/screens/transfers/send_parcel_screen.dart';
import 'package:stock_management/screens/transfers/widgets/parcel_card.dart';
import 'package:stock_management/screens/transfers/widgets/parcel_road.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/services/parcel_service.dart';
import 'package:stock_management/utils/stock_places.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'orders_test_app.dart';

/// The pages of the parcels with everything behind them: what is tapped is what
/// stands in the pretend database afterwards.
void main() {
  late ExactFirestore db;
  late OrdersShop shop;
  late CollectionReference<Map<String, dynamic>> products;
  late CollectionReference<Map<String, dynamic>> parcels;
  late _PhoneQueue phone;
  late PosSyncProvider sync;
  var online = true;

  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  Future<void> put(ProductModel product) =>
      products.doc(product.id).set(product.toMap());

  ProductModel goods(
    String id,
    String name,
    Map<String, int> places, {
    int box = 1,
    Map<String, int> kept = const {},
  }) => ProductModel(
    id: id,
    name: name,
    categoryId: '',
    categoryName: '',
    unit: 'pcs',
    baseUnit: 'pcs',
    packUnit: box > 1 ? 'box' : '',
    unitsPerPack: box,
    costPrice: 10,
    quantity: places.values.fold(0, (a, b) => a + b),
    locationQuantities: places,
    heldQuantity: kept.values.fold(0, (a, b) => a + b),
    heldLocationQuantities: kept,
    createdAt: day(9),
    updatedAt: day(9),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = ExactFirestore();
    online = true;
    phone = _PhoneQueue();
    sync = PosSyncProvider(queue: phone);
    final company = db.collection('companies').doc('c1');
    products = company.collection('products');
    parcels = company.collection('transferOrders');
    shop = OrdersShop()
      ..products = [
        goods('tea', 'Masala Chai 250g', {'Warehouse': 12, 'Main Store': 1}),
        goods('soap', 'Soap', {'Warehouse': 40}, box: 12),
        goods('oil', 'Oil 1L', {'Main Store': 5}),
      ]
      ..parcels = () => TransferOrderProvider(
        databaseService: DatabaseService.on(db, companyId: 'c1'),
        serviceFor: (_) => ParcelService(companyId: 'c1', firestore: db),
        queue: phone,
      )..attach(sync..setOnline(online));
    for (final p in shop.products) {
      await put(p);
    }
  });

  Future<Object?> places(String id) async =>
      (await products.doc(id).get()).data()!['locationQuantities'];
  Future<List<TransferOrderModel>> stored() async => [
    for (final doc in (await parcels.get()).docs)
      TransferOrderModel.fromMap(doc.data(), doc.id),
  ];

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what.first);
    await tester.pumpAndSettle();
    await tester.tap(what.first);
    await tester.pumpAndSettle();
  }

  final search = find.byKey(const Key('goods-search'));
  final send = find.byKey(const Key('send-parcel'));
  final open = find.byKey(const Key('open-parcel'));

  Future<void> pick(WidgetTester tester, String words) async {
    await tester.enterText(search, words);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  /// A person who may do only [rights].
  UserModel helper(List<String> rights) => testOwner().copyWith(
    role: 'staff',
    roleId: 'staff',
    permissions: {
      for (final key in AppPermissions.allTrue().keys)
        key: rights.contains(key),
    },
  );

  group('sending', () {
    testWidgets('one thing from its page is three taps', (tester) async {
      await shop.show(tester, SendParcelScreen(product: shop.products.first));
      // It lies in the warehouse, so that is where it leaves.
      expect(find.text('Warehouse'), findsOneWidget);
      expect(find.text('Main Store'), findsOneWidget);
      expect(find.text('12 pcs in Warehouse'), findsOneWidget);
      await tap(tester, find.byTooltip('One more Masala Chai 250g'));
      await tap(tester, find.byTooltip('One more Masala Chai 250g'));
      await tap(tester, send);

      expect(find.text('On the way to Main Store'), findsOneWidget);
      expect(await places('tea'), {
        'Warehouse': 9,
        'Main Store': 1,
        roadPlace: 3,
      });
      final parcel = (await stored()).single;
      expect(parcel.status, TransferOrderStatus.dispatched);
      expect(find.text(parcel.code), findsOneWidget);
      // The lists on this phone know it at once.
      expect(shop.products.first.onTheRoad, 3);
    });

    testWidgets('a load, with boxes, to a place next door', (tester) async {
      await shop.show(tester, const SendParcelScreen());
      // The alphabet does not decide: goods leave the warehouse for the store.
      expect(find.text('Send it to Main Store'), findsOneWidget);
      await pick(tester, 'soap');
      expect(find.text('1 box'), findsOneWidget);
      await tap(tester, find.byTooltip('One more Soap'));
      expect(find.text('2 box'), findsOneWidget);
      await pick(tester, 'chai');
      await tap(tester, find.text('It is there already'));
      expect(find.text('Who takes it? (optional)'), findsNothing);
      await tap(tester, find.text('Put it in Main Store'));

      expect(find.text('It is in Main Store now'), findsOneWidget);
      expect(await places('soap'), {'Warehouse': 16, 'Main Store': 24});
      expect(await places('tea'), {'Warehouse': 11, 'Main Store': 2});
      expect((await stored()).single.direct, isTrue);

      // The next one goes the same way, and is again there at once.
      await tap(tester, find.text('Send more'));
      expect(find.text('Put it in Main Store'), findsOneWidget);
    });

    testWidgets('a number is typed, and all of it is one tap', (tester) async {
      await shop.show(tester, SendParcelScreen(product: shop.products.first));
      await tap(tester, find.text('1'));
      await tap(tester, find.text('All 12 pcs'));
      expect(find.text('12'), findsOneWidget);
      await tap(tester, send);
      expect(await places('tea'), {'Main Store': 1, roadPlace: 12});
    });

    testWidgets('too many, nothing, and nothing there say so', (tester) async {
      await shop.show(tester, const SendParcelScreen());
      await tap(tester, send);
      expect(find.text('Put something in the parcel first.'), findsOneWidget);

      // Oil is only in the store.
      await pick(tester, 'oil');
      expect(
        find.text('Oil 1L: none in Warehouse. There are 5 pcs in Main Store.'),
        findsOneWidget,
      );
      await pick(tester, 'chai');
      await tap(tester, find.text('1'));
      await tester.enterText(find.byType(TextField).last, '99');
      await tap(tester, find.text('Done'));
      expect(find.text('Only 12 pcs in Warehouse'), findsOneWidget);
      await tap(tester, send);
      expect(
        find.text('Masala Chai 250g: only 12 pcs can leave Warehouse.'),
        findsOneWidget,
      );
      expect(await stored(), isEmpty);
      // What was packed is still there to be put right.
      expect(find.text('99'), findsOneWidget);
    });

    testWidgets('what somebody kept aside stays', (tester) async {
      final kept = goods(
        'tea',
        'Masala Chai 250g',
        {'Warehouse': 12},
        kept: {kUnassignedHoldLocation: 10},
      );
      shop.products = [kept];
      await put(kept);
      await shop.show(tester, SendParcelScreen(product: kept));
      expect(
        find.text('12 pcs in Warehouse, 10 pcs kept aside'),
        findsOneWidget,
      );
    });

    testWidgets('two quick taps send it once', (tester) async {
      await shop.show(tester, SendParcelScreen(product: shop.products.first));
      await tester.tap(send);
      await tester.tap(send, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect((await stored()).length, 1);
      expect(await places('tea'), {
        'Warehouse': 11,
        'Main Store': 1,
        roadPlace: 1,
      });
    });

    testWidgets('an answer that was lost does not send it twice', (
      tester,
    ) async {
      db.losesAnswer = true;
      await shop.show(tester, SendParcelScreen(product: shop.products.first));
      await tap(tester, send);
      // It did arrive, but this phone cannot know that. It keeps it and tries
      // again by itself, and finds the first one then.
      expect(find.text('On the way to Main Store'), findsOneWidget);
      expect((await stored()).length, 1);
      expect(phone.items.single.id, (await stored()).single.id);
      expect(shop.products.first.onTheRoad, 1);
      sync.dispose();
    });

    testWidgets('without internet it leaves all the same', (tester) async {
      online = false;
      await shop.show(tester, SendParcelScreen(product: shop.products.first));
      await tap(tester, send);
      expect(find.text('On the way to Main Store'), findsOneWidget);
      expect(find.textContaining('kept on this phone'), findsOneWidget);
      expect(await stored(), isEmpty);
      expect(shop.products.first.onTheRoad, 1);
      // Nobody can open what the books do not know yet.
      expect(find.text('It is there already'), findsNothing);
      await tap(tester, find.text('Take it back'));
      expect(find.text('It is back in Warehouse'), findsOneWidget);
    });

    testWidgets('it can be taken back at once', (tester) async {
      await shop.show(tester, SendParcelScreen(product: shop.products.first));
      await tap(tester, send);
      await tap(tester, find.text('Take it back'));
      expect(find.text('It is back in Warehouse'), findsOneWidget);
      expect(await places('tea'), {'Warehouse': 12, 'Main Store': 1});
    });

    testWidgets('the other way round, and packed for later', (tester) async {
      await shop.show(tester, SendParcelScreen(product: shop.products.last));
      expect(find.text('Send it to Warehouse'), findsOneWidget);
      await tap(tester, find.byTooltip('The other way round'));
      expect(find.text('Send it to Main Store'), findsOneWidget);
      expect(find.text('None in Warehouse'), findsOneWidget);
      await tap(tester, find.byTooltip('The other way round'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Who takes it? (optional)'),
        'Raju',
      );
      await tap(tester, find.text('Only pack it, send it later'));
      final packed = (await stored()).single;
      expect(
        (packed.status, packed.carrier),
        (TransferOrderStatus.draft, 'Raju'),
      );
      expect(await places('oil'), {'Main Store': 5});
    });

    testWidgets('leaving with something in it asks first', (tester) async {
      await shop.show(tester, const SendParcelScreen());
      await pick(tester, 'chai');
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
    });
  });

  group('opening', () {
    late TransferOrderModel parcel;

    setUp(() async {
      parcel = (await ParcelService(companyId: 'c1', firestore: db).send(
        TransferOrderModel(
          id: 'p1',
          fromLocation: 'Warehouse',
          toLocation: 'Main Store',
          carrier: 'Raju',
          lines: const [
            TransferOrderLine(
              productId: 'tea',
              productName: 'Masala Chai 250g',
              unit: 'pcs',
              quantity: 10,
            ),
            TransferOrderLine(
              productId: 'soap',
              productName: 'Soap',
              unit: 'pcs',
              quantity: 24,
            ),
          ],
          createdAt: day(1),
          updatedAt: day(1),
        ),
        userId: 'u9',
        userName: 'Ravi',
      )).parcel;
    });

    double elephant(WidgetTester tester) =>
        tester.widget<ParcelRoad>(find.byType(ParcelRoad)).at;

    testWidgets('all of it is one tap, and can be undone', (tester) async {
      await shop.show(tester, const ParcelScreen(parcelId: 'p1'));
      expect(find.text('Parcel ${parcel.code}'), findsOneWidget);
      expect(find.text('2 box'), findsOneWidget);
      expect(elephant(tester), .5);
      await tester.tap(open);
      // The bar with "Undo" goes by itself, so nothing may wait here.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      expect(await places('tea'), {'Warehouse': 2, 'Main Store': 11});
      expect(await places('soap'), {'Warehouse': 16, 'Main Store': 24});
      expect(elephant(tester), 1);
      expect(find.text('Arrived'), findsOneWidget);
      expect(find.text('It is on the shelf in Main Store.'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await places('tea'), {
        'Warehouse': 2,
        'Main Store': 1,
        roadPlace: 10,
      });
      expect(find.text('All of it is there'), findsOneWidget);
    });

    testWidgets('a missing one is asked for, line by line', (tester) async {
      await shop.show(tester, const ParcelScreen(parcelId: 'p1'));
      await tap(tester, find.text('Masala Chai 250g'));
      await tap(tester, find.byTooltip('One less Masala Chai 250g, came'));
      expect(find.text('Where is the other one?'), findsOneWidget);
      await tap(tester, find.byTooltip('One less Masala Chai 250g, came'));
      expect(find.text('Where are the other 2 pcs?'), findsOneWidget);
      expect(find.text('8 pcs came, 2 come later'), findsOneWidget);

      // One is broken, and the other will come.
      await tap(tester, find.text('Not all the same'));
      await tap(tester, find.byTooltip('One more Masala Chai 250g, broken'));
      expect(find.text('8 pcs came, 1 broken, 1 comes later'), findsOneWidget);
      await tap(tester, find.text('Put what came on the shelf'));

      expect(await places('tea'), {
        'Warehouse': 2,
        'Main Store': 9,
        roadPlace: 1,
      });
      expect(await places('soap'), {'Warehouse': 16, 'Main Store': 24});
      final half = (await stored()).single;
      expect(half.status, TransferOrderStatus.dispatched);
      expect((half.totalInTransit, half.totalBroken), (1, 1));
      // A loss is written down, so this is not undone with a tap.
      expect(find.text('Undo'), findsNothing);
      expect(find.textContaining('1 still comes'), findsOneWidget);
      expect(find.text('A part is there'), findsOneWidget);
      // One tap too many does not take in the one that still comes.
      expect(open, findsNothing);
      await tap(tester, find.text('Count the rest'));
      // The line that is through is not counted again.
      expect(find.text('Soap'), findsNothing);
      await tap(tester, open);
      expect(await places('tea'), {'Warehouse': 2, 'Main Store': 10});
      expect((await stored()).single.status, TransferOrderStatus.received);
    });

    testWidgets('all that is missing has one answer with one tap', (
      tester,
    ) async {
      await shop.show(tester, const ParcelScreen(parcelId: 'p1'));
      await tap(tester, find.text('Soap'));
      await tap(tester, find.text('2 box').last);
      final fields = find.descendant(
        of: find.byType(Dialog).evaluate().isEmpty
            ? find.byType(BottomSheet)
            : find.byType(Dialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.first, '1');
      await tap(tester, find.text('Done'));
      await tap(tester, find.text('Still in Warehouse'));
      expect(find.text('1 box came, 12 still in Warehouse'), findsOneWidget);
      await tap(tester, open);
      expect(await places('soap'), {'Warehouse': 28, 'Main Store': 12});
      expect((await stored()).single.status, TransferOrderStatus.received);
    });

    testWidgets('somebody else was first: nothing is counted twice', (
      tester,
    ) async {
      await shop.show(tester, const ParcelScreen(parcelId: 'p1'));
      final service = ParcelService(companyId: 'c1', firestore: db);
      await service.open(
        parcel,
        openingId: 'other phone',
        answers: {
          for (final (i, line) in parcel.lines.indexed)
            i: ParcelAnswer.all(line),
        },
        userId: 'u2',
        userName: 'Meena',
      );
      await tap(tester, open);
      expect(
        find.textContaining('Meena opened this parcel already'),
        findsOneWidget,
      );
      expect(await places('tea'), {'Warehouse': 2, 'Main Store': 11});
      // And the page shows how it is now.
      expect(find.text('Arrived'), findsOneWidget);
    });

    testWidgets('a helper who may only look has no button', (tester) async {
      shop.user = helper([AppPermissions.viewTransferOrders]);
      await shop.show(tester, const ParcelScreen(parcelId: 'p1'));
      expect(open, findsNothing);
      expect(find.textContaining('Ask the owner'), findsOneWidget);
      expect(find.textContaining('Take it back'), findsNothing);
    });

    testWidgets('one who may receive opens it, and cannot send', (
      tester,
    ) async {
      shop.user = helper([AppPermissions.receiveTransferOrders]);
      await shop.show(tester, const ParcelScreen(parcelId: 'p1'));
      await tap(tester, open);
      expect(await places('tea'), {'Warehouse': 2, 'Main Store': 11});
      await shop.show(tester, const SendParcelScreen());
      expect(send, findsNothing);
      expect(find.text('This room is closed'), findsOneWidget);
    });

    testWidgets('it is taken back after one question', (tester) async {
      await shop.show(tester, const ParcelScreen(parcelId: 'p1'));
      await tap(tester, find.text('Take it back to Warehouse'));
      expect(find.textContaining('go back on the shelf'), findsOneWidget);
      await tap(tester, find.text('Take it back'));
      expect(await places('tea'), {'Warehouse': 12, 'Main Store': 1});
    });
  });

  testWidgets('where parcels are switched off goods only change place', (
    tester,
  ) async {
    shop.hidden = {'transferOrders'};
    await shop.show(tester, SendParcelScreen(product: shop.products.first));
    expect(find.text('It goes now'), findsNothing);
    await tap(tester, find.text('Put it in Main Store'));
    expect(await places('tea'), {'Warehouse': 11, 'Main Store': 2});
  });

  testWidgets('a list that did not load is not an empty one', (tester) async {
    shop.parcels = () => _Refused();
    await shop.show(tester, const ParcelListScreen());
    expect(find.text('Nothing on the way'), findsNothing);
    expect(find.text('The parcels did not load'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('the list has what waits on top, late ones first', (
    tester,
  ) async {
    TransferOrderModel one(
      String id,
      TransferOrderStatus status, {
      DateTime? due,
      int ago = 1,
    }) => TransferOrderModel(
      id: id,
      fromLocation: 'Warehouse',
      toLocation: 'Main Store',
      status: status,
      expectedAt: due,
      dispatchedAt: day(ago),
      receivedAt: status == TransferOrderStatus.received ? day(0) : null,
      lines: [
        TransferOrderLine(
          productId: 'tea',
          productName: id,
          quantity: 1,
          dispatchedQuantity: 1,
          receivedQuantity: status == TransferOrderStatus.received ? 1 : 0,
        ),
      ],
      createdAt: day(ago),
      updatedAt: day(ago),
    );
    shop
      ..parcels = null
      ..transfers = [
        one('came', TransferOrderStatus.received),
        one('packed', TransferOrderStatus.draft),
        one('young', TransferOrderStatus.dispatched),
        one('old', TransferOrderStatus.dispatched, ago: 5),
        one('late', TransferOrderStatus.dispatched, due: day(2)),
      ];
    await shop.show(tester, const ParcelListScreen());
    expect(
      [
        for (final card in tester.widgetList<ParcelCard>(
          find.byType(ParcelCard),
        ))
          card.parcel.id,
      ],
      ['late', 'old', 'young', 'packed', 'came'],
    );
    expect(find.text('On the way 3'), findsOneWidget);
    await tap(tester, find.text('Packed 1'));
    expect(find.byType(ParcelCard), findsOneWidget);

    await tap(tester, find.byType(ParcelCard));
    expect(shop.opened.single.$1, '/transfers/detail');
  });

  testWidgets('everything fits: small, large letters, night, and wide', (
    tester,
  ) async {
    final full = OrdersShop.full();
    for (final (page, words) in [
      (() => const ParcelListScreen(), 'For Main Store'),
      (() => const ParcelScreen(parcelId: 't1'), 'All of it is there'),
      (() => const ParcelScreen(parcelId: 't2'), 'Arrived'),
      (() => const ParcelScreen(parcelId: 't3'), 'Send it to Main Store'),
      (() => SendParcelScreen(product: full.products.first), 'It goes now'),
      (() => SendParcelScreen(parcel: full.transfers.last), 'It goes now'),
      (() => const SendParcelScreen(), 'It goes now'),
    ]) {
      for (final (size, text, dark) in const [
        (Size(360, 640), 1.0, false),
        (Size(360, 2400), 1.3, true),
        (Size(360, 3600), 2.0, false),
        (Size(1028, 800), 1.0, false),
        (Size(1216, 800), 1.3, true),
        (Size(1696, 1000), 1.0, false),
      ]) {
        await full.show(tester, page(), size: size, text: text, dark: dark);
        final look = '$words at $size, letters x$text';
        expect(tester.takeException(), isNull, reason: look);
        if (size.height > 640 && size.width < 1000) {
          expect(find.textContaining(words), findsWidgets, reason: look);
        }
      }
    }
  });
}

/// The server said no.
class _Refused extends TransferOrderProvider {
  @override
  String get loadError => 'You are not allowed to do this.';
  @override
  void initialize({required String companyId}) {}
}

/// What waits on this phone, without the storage of a real one.
class _PhoneQueue extends OfflineQueueService {
  final List<QueuedMutation> items = [];
  @override
  Future<List<QueuedMutation>> loadAll() async => [...items];
  @override
  Future<void> enqueue(QueuedMutation item) async => items
    ..removeWhere((i) => i.id == item.id)
    ..add(item);
  @override
  Future<void> remove(String id) async => items.removeWhere((i) => i.id == id);
}
