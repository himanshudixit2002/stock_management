import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/place_work.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/stock_take_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/screens/shelves/shelves_screen.dart';
import 'package:stock_management/services/bring_list.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/place_service.dart';
import 'package:stock_management/utils/place_names.dart';
import 'package:stock_management/widgets/brand/toy_house.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';

class _Person extends AuthProvider {
  _Person(this.rights);
  final Set<String>? rights;

  @override
  String get askOwner => 'Ask Ramesh';

  @override
  UserModel? get currentUser => UserModel(
    uid: 'u1',
    name: 'Asha',
    email: 'asha@shop.test',
    // Without [rights] it is the owner.
    role: rights == null ? 'admin' : 'staff',
    roleId: rights == null ? 'owner' : 'helper',
    companyId: 'c1',
    createdAt: DateTime(2026),
    permissions: {
      if (rights case final rights?)
        for (final key in AppPermissions.allKeys) key: rights.contains(key),
    },
  );
}

class _Stock extends StockProvider {
  List<StockTransactionModel> moves = [];
  @override
  List<StockTransactionModel> get allTransactions => moves;
  List<StockHoldModel> holds = [];
  @override
  List<StockHoldModel> get activeHolds => holds;
}

/// A line on which each step takes its time.
class _Slow extends ExactFirestore {
  Duration? each;

  /// Somebody whose rights do not reach.
  bool refuses = false;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    if (each case final each?) await Future<void>.delayed(each);
    if (refuses) {
      throw FirebaseException(plugin: 'x', code: 'permission-denied');
    }
    return super.runTransaction(
      transactionHandler,
      timeout: timeout,
      maxAttempts: maxAttempts,
    );
  }
}

void main() {
  setUpAll(setupFirebaseForTests);

  late _Slow db;
  late DocumentReference<Map<String, dynamic>> shop;
  late SettingsProvider settings;
  late ProductProvider products;
  late TransferOrderProvider parcels;
  late StockTakeProvider counts;
  late _Stock stock;
  final opened = <(String?, Object?)>[];
  final day = DateTime(2026, 12, 25);

  CollectionReference<Map<String, dynamic>> col(String name) =>
      shop.collection(name);
  Future<Object?> lies(String id) async =>
      (await col('products').doc(id).get()).data()?['locationQuantities'];

  tearDown(() {
    PlaceNames.now = PlaceNames(const {}, const []);
    PlaceNames.onLearned = null;
    opened.clear();
  });

  Future<void> show(
    WidgetTester tester, {
    List<String> places = const ['Main Store', 'Godown', 'Shop 2'],
    String? main,
    Map<String, Map<String, int>> goods = const {
      'Tea': {'Main Store': 10, 'Godown': 40},
      'Salt': {'Godown': 7},
      'Soap': {'Main Store': 5, 'Shop 2': 2},
    },
    Future<void> Function()? before,
    List<StockTransactionModel> moves = const [],
    Set<String>? rights,
    Size size = const Size(390, 844),
    double text = 1,
    bool night = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = _Slow();
    shop = db.collection('companies').doc('c1');
    await shop.set({
      'name': 'My Shop',
      'settings': {'locations': places, 'mainPlace': main ?? places.first},
    });
    for (final MapEntry(key: name, value: at) in goods.entries) {
      await col('products').doc(name).set({
        'name': name,
        'unit': 'pcs',
        'baseUnit': 'pcs',
        'quantity': at.values.fold<int>(0, (all, n) => all + n),
        'locationQuantities': at,
        'sellingPrice': 10,
      });
    }
    await before?.call();
    final data = DatabaseService.on(db, companyId: 'c1');
    settings = SettingsProvider(firestore: db);
    await settings.initialize('c1');
    products = ProductProvider(database: data);
    await products.initialize(companyId: 'c1');
    await products.loadAnalytics(force: true);
    settings.learnPlacesFrom(
      history: () => const [],
      goods: () => products.piecesByPlace,
      onNames: products.readPlacesAnew,
    );
    parcels = TransferOrderProvider(databaseService: data)
      ..watchOpen(companyId: 'c1');
    counts = StockTakeProvider(databaseService: data)
      ..initialize(companyId: 'c1');
    addTearDown(parcels.dispose);
    addTearDown(counts.dispose);
    stock = _Stock()
      ..moves = moves
      ..holds = [
        for (final d in (await col('stockHolds').get()).docs)
          StockHoldModel.fromMap(d.data(), d.id),
      ];
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Person(rights)),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<TransferOrderProvider>.value(value: parcels),
          ChangeNotifierProvider<StockTakeProvider>.value(value: counts),
          ChangeNotifierProvider<StockProvider>.value(value: stock),
          ChangeNotifierProvider(create: (_) => SalesOrderProvider()),
          ChangeNotifierProvider(create: (_) => CategoryProvider()),
          ChangeNotifierProvider(create: (_) => VendorProvider()),
          ChangeNotifierProvider(create: (_) => PurchaseOrderProvider()),
          ChangeNotifierProvider(
            create: (_) => BillingSettingsProvider(firestore: db),
          ),
          ChangeNotifierProvider(
            create: (_) => PlaceWork(
              settings: settings,
              products: products,
              serviceFor: (id) => PlaceService(companyId: id, firestore: db),
            ),
          ),
        ],
        child: MaterialApp(
          theme: night ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(text),
            ),
            child: child!,
          ),
          onGenerateRoute: (route) {
            opened.add((route.name, route.arguments));
            return MaterialPageRoute<void>(
              settings: route,
              builder: (_) => Scaffold(body: Text('page ${route.name}')),
            );
          },
          home: const ShelvesScreen(view: ShelvesView.places),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Object what) async {
    final it = what is Key ? find.byKey(what) : find.text('$what');
    await tester.ensureVisible(it);
    await tester.pumpAndSettle();
    await tester.tap(it);
    await tester.pumpAndSettle();
  }

  /// Taps, and lets it do its work. Settled, the line that says what was done is
  /// gone again.
  Future<void> act(WidgetTester tester, Object what) async {
    final it = what is Key ? find.byKey(what) : find.text('$what');
    await tester.ensureVisible(it);
    await tester.pump();
    await tester.tap(it);
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> house(WidgetTester tester, String place) =>
      tap(tester, Key('place-$place'));

  Future<void> parcel(String id, {String from = 'Godown', String to = ''}) =>
      col('transferOrders')
          .doc(id)
          .set(
            TransferOrderModel(
              id: id,
              fromLocation: from,
              toLocation: to,
              status: TransferOrderStatus.dispatched,
              lines: const [
                TransferOrderLine(
                  productId: 'Tea',
                  productName: 'Tea',
                  quantity: 4,
                  dispatchedQuantity: 4,
                ),
              ],
              createdAt: day,
              updatedAt: day,
            ).toMap(),
          );

  Future<void> hold(String id, String name, int many, String place) =>
      col('stockHolds')
          .doc(id)
          .set(
            StockHoldModel(
              id: id,
              productId: 'Soap',
              productName: 'Soap',
              location: place,
              quantity: many,
              sourceType: StockHoldSourceType.slip,
              sourceId: 'slip-$id',
              customerName: name,
              createdAt: day,
              updatedAt: day,
            ).toMap(),
          );

  group('another name', () {
    testWidgets('one field, and it is everywhere, with a way back', (
      tester,
    ) async {
      await show(tester);
      await house(tester, 'Godown');
      expect(find.text('47 pieces of 2 products'), findsOneWidget);
      await tap(tester, const Key('rename-place'));
      expect(find.text('What do you call it?'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('place-new-name')),
        'Back room',
      );
      await act(tester, const Key('place-save'));
      // The page goes on with the same house.
      expect(find.text('Godown is called Back room now.'), findsOneWidget);
      expect(find.text('47 pieces of 2 products'), findsOneWidget);
      expect(find.byKey(const Key('place-Godown')), findsNothing);
      expect(await lies('Tea'), {'Main Store': 10, 'Back room': 40});

      await act(tester, 'Undo');
      expect(settings.locations, ['Main Store', 'Godown', 'Shop 2']);
      expect(await lies('Tea'), {'Main Store': 10, 'Godown': 40});
    });

    testWidgets('nothing written, or the same: nothing happens', (
      tester,
    ) async {
      await show(tester);
      await tap(tester, const Key('rename-place'));
      await tap(tester, const Key('place-save'));
      expect(find.text('What do you call it?'), findsNothing);
      expect(settings.closedPlaces, isEmpty);
      expect(PlaceNames.now.isOld('Main Store'), isFalse);
    });

    testWidgets('a name that cannot be says why, and keeps what was typed', (
      tester,
    ) async {
      await show(tester);
      await house(tester, 'Godown');
      await tap(tester, const Key('rename-place'));
      await tester.enterText(
        find.byKey(const Key('place-new-name')),
        'Up, down',
      );
      await tap(tester, const Key('place-save'));
      expect(
        find.text('Leave out the signs , ; and : in the name.'),
        findsOneWidget,
      );
      expect(find.text('Up, down'), findsOneWidget);
    });

    testWidgets('one that is there already leads to closing one of the two', (
      tester,
    ) async {
      await show(tester);
      await house(tester, 'Shop 2');
      await tap(tester, const Key('rename-place'));
      await tester.enterText(find.byKey(const Key('place-new-name')), 'godown');
      await tap(tester, const Key('place-save'));
      expect(
        find.text('You have Godown already. Are the two one place?'),
        findsOneWidget,
      );
      await tap(tester, 'Yes, put them together');
      expect(find.text('Close Shop 2?'), findsOneWidget);
      expect(
        find.text('2 pieces of 1 product lie there. They go to Godown.'),
        findsOneWidget,
      );
      await tap(tester, 'Close it');
      expect(await lies('Soap'), {'Main Store': 5, 'Godown': 2});
      expect(settings.locations, ['Main Store', 'Godown']);
    });
  });

  group('closing', () {
    testWidgets('says what lies there and where it goes, and how to undo it', (
      tester,
    ) async {
      await show(tester);
      await house(tester, 'Godown');
      await tap(tester, const Key('close-this-place'));
      expect(find.text('Close Godown?'), findsOneWidget);
      // The main place is the likeliest one.
      expect(
        find.text('47 pieces of 2 products lie there. They go to Main Store.'),
        findsOneWidget,
      );
      await act(tester, const Key('close-place'));
      expect(
        find.text('Godown is closed. 47 pieces are in Main Store now.'),
        findsOneWidget,
      );
      expect(await lies('Tea'), {'Main Store': 50});
      expect(await lies('Salt'), {'Main Store': 7});

      await act(tester, 'Undo');
      expect(await lies('Tea'), {'Main Store': 10, 'Godown': 40});
      expect(await lies('Salt'), {'Godown': 7});
      expect(
        find.text('Godown is open again, with all that was in it.'),
        findsOneWidget,
      );
    });

    testWidgets('another place can take them', (tester) async {
      await show(tester);
      await house(tester, 'Shop 2');
      await tap(tester, const Key('close-this-place'));
      await tester.tap(find.byKey(const Key('place-Godown')).last);
      await tester.pumpAndSettle();
      await tap(tester, 'Close it');
      expect(await lies('Soap'), {'Main Store': 5, 'Godown': 2});
    });

    testWidgets('a count that is open stops it, with the way there', (
      tester,
    ) async {
      await show(
        tester,
        before: () => col('stockTakes')
            .doc('n1')
            .set(
              StockTakeModel(
                id: 'n1',
                name: 'Friday',
                status: StockTakeStatus.inProgress,
                locationFilter: 'Shop 2',
                startedAt: day,
                items: [
                  StockTakeItem(productId: 'Soap', counted: true),
                  StockTakeItem(productId: 'Tea'),
                ],
              ).toMap(),
            ),
      );
      await house(tester, 'Shop 2');
      await tap(tester, const Key('close-this-place'));
      expect(
        find.textContaining('A count of Shop 2 is not finished: 1 of 2'),
        findsOneWidget,
      );
      await tap(tester, const Key('close-place'));
      expect(settings.locations, contains('Shop 2'));
      expect(find.text('Close Shop 2?'), findsOneWidget);
      await tap(tester, 'Open it');
      expect(opened.single.$1, AppRoutes.stockTakeCount);
      expect((opened.single.$2! as StockTakeModel).id, 'n1');
    });

    testWidgets('parcels and bundles go along, and can be looked at', (
      tester,
    ) async {
      await show(
        tester,
        before: () async {
          await parcel('p1', to: 'Shop 2');
          await hold('h1', 'Sharma ji', 1, 'Shop 2');
        },
      );
      await house(tester, 'Shop 2');
      await tap(tester, const Key('close-this-place'));
      expect(
        find.textContaining('A parcel with 4 pieces is on its way there.'),
        findsOneWidget,
      );
      expect(
        find.text(
          '1 piece is kept aside there for Sharma ji. The bundle goes to Main '
          'Store too, with its slip.',
        ),
        findsOneWidget,
      );
      final look = find.descendant(
        of: find.byKey(const Key('close-parcel')),
        matching: find.text('Look'),
      );
      await tester.ensureVisible(look);
      await tester.tap(look);
      await tester.pumpAndSettle();
      expect(opened.single.$1, AppRoutes.transferOrderDetail);
    });

    testWidgets('the house stays with its shutter down, and opens again', (
      tester,
    ) async {
      await show(tester);
      await house(tester, 'Godown');
      await tap(tester, const Key('close-this-place'));
      await tap(tester, const Key('close-place'));
      await house(tester, 'Godown');
      expect(
        find.text('Closed today. Its goods are in Main Store.'),
        findsOneWidget,
      );
      await tap(tester, const Key('open-again'));
      expect(find.text('Do the goods go back to Godown?'), findsOneWidget);
      await tap(tester, const Key('goods-stay'));
      expect(settings.locations, ['Main Store', 'Godown', 'Shop 2']);
      expect(await lies('Tea'), {'Main Store': 50});
      expect(find.text('Nothing lies here'), findsOneWidget);
    });

    testWidgets('its goods come back when they are there again', (
      tester,
    ) async {
      await show(tester);
      await house(tester, 'Godown');
      await tap(tester, const Key('close-this-place'));
      await tap(tester, const Key('close-place'));
      await house(tester, 'Godown');
      await tap(tester, const Key('open-again'));
      await act(tester, const Key('goods-back'));
      expect(
        find.text('Godown is open again, with all that was in it.'),
        findsOneWidget,
      );
      expect(find.text('47 pieces of 2 products'), findsOneWidget);
      expect(await lies('Tea'), {'Main Store': 10, 'Godown': 40});
    });

    testWidgets('the only place cannot be closed', (tester) async {
      await show(
        tester,
        places: ['Shop'],
        goods: {
          'Tea': {'Shop': 1},
        },
      );
      expect(find.byKey(const Key('rename-place')), findsOneWidget);
      expect(find.byKey(const Key('close-this-place')), findsNothing);
    });
  });

  testWidgets('a big shop: how far it is, stopped and carried on', (
    tester,
  ) async {
    await show(
      tester,
      goods: {
        for (var i = 0; i < 130; i++) 'Thing $i': {'Godown': 1},
      },
    );
    await house(tester, 'Godown');
    await tap(tester, const Key('rename-place'));
    await tester.enterText(find.byKey(const Key('place-new-name')), 'Shed');
    db.each = const Duration(milliseconds: 300);
    await tester.tap(find.byKey(const Key('place-save')));
    final stop = find.byKey(const Key('place-work-stop'));
    for (var i = 0; i < 40 && stop.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(stop, findsOneWidget);
    expect(find.textContaining('of 130 products written over'), findsOneWidget);
    await tester.ensureVisible(stop);
    await tester.pump();
    await tester.tap(stop);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('still have the old name'), findsOneWidget);
    db.each = null;
    // The numbers are right all the same.
    expect(find.text('130 pieces of 130 products'), findsOneWidget);
    await tap(tester, const Key('place-work-go-on'));
    expect(find.textContaining('still have the old name'), findsNothing);
    expect(await lies('Thing 129'), {'Shed': 1});
  });

  testWidgets('so many come back: how far, stopped and carried on', (
    tester,
  ) async {
    await show(
      tester,
      goods: {
        for (var i = 0; i < 130; i++) 'Thing $i': {'Godown': 1},
      },
    );
    await house(tester, 'Godown');
    await tap(tester, const Key('close-this-place'));
    await tap(tester, const Key('close-place'));
    await house(tester, 'Godown');
    await tap(tester, const Key('open-again'));
    db.each = const Duration(milliseconds: 300);
    await tester.tap(find.byKey(const Key('goods-back')));
    final stop = find.byKey(const Key('place-work-stop'));
    for (var i = 0; i < 60 && stop.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(
      find.textContaining('of 130 products are back in Godown'),
      findsOneWidget,
    );
    expect(find.text('Its products are on their way back'), findsOneWidget);
    expect(find.text('Nothing lies here'), findsNothing);
    await tester.ensureVisible(stop);
    await tester.pump();
    await tester.tap(stop);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(
      find.text('Some products are not back in Godown yet'),
      findsOneWidget,
    );
    db.each = null;
    await tap(tester, const Key('place-work-go-on'));
    expect(find.textContaining('not back in Godown'), findsNothing);
    expect(find.text('130 pieces of 130 products'), findsOneWidget);
    expect(await lies('Thing 129'), {'Godown': 1});
  });

  testWidgets('who has not all the rights it takes reads whom to ask', (
    tester,
  ) async {
    await show(tester);
    await house(tester, 'Godown');
    await tap(tester, const Key('close-this-place'));
    await tap(tester, const Key('close-place'));
    // Open again, but a slip or a rack there is not for this person to change.
    await settings.openPlaceAgain('Godown', userId: 'u', userName: 'Asha');
    db.refuses = true;
    await tester.pumpAndSettle();
    await tap(tester, const Key('place-work-go-on'));
    expect(find.textContaining('the app: it goes on there'), findsOneWidget);
    expect(find.byKey(const Key('place-work-go-on')), findsNothing);
    expect(await lies('Tea'), {'Main Store': 50});
  });

  testWidgets('what is nearly finished in a place, and lies in another', (
    tester,
  ) async {
    final moves = [
      for (var ago = 1; ago < 20; ago++)
        StockTransactionModel(
          id: '$ago',
          productId: 'Tea',
          type: TransactionType.stockOut,
          quantity: 5,
          location: 'Main Store',
          userId: 'u',
          date: DateTime.now().subtract(Duration(days: ago)),
        ),
    ];
    await show(tester, moves: moves);
    expect(
      find.text('Tea is nearly finished in Main Store, and Godown has 40 pcs'),
      findsOneWidget,
    );
    await tap(tester, 'Look');
    expect(opened.single.$1, AppRoutes.bringGoods);
    expect((opened.single.$2! as BringStart).to, 'Main Store');

    await show(tester, moves: moves);
    await house(tester, 'Godown');
    expect(find.byKey(const Key('place-bring')), findsNothing);
    await show(tester, moves: moves, rights: {AppPermissions.viewProducts});
    expect(find.byKey(const Key('place-bring')), findsNothing);
  });

  /// The houses, from left to right.
  List<String> street(WidgetTester tester) {
    double at(ToyHouse house) => tester.getCenter(find.byWidget(house)).dx;
    final houses = tester.widgetList<ToyHouse>(find.byType(ToyHouse)).toList()
      ..sort((a, b) => at(a).compareTo(at(b)));
    return [for (final house in houses) house.name];
  }

  testWidgets('a house never jumps: not for a new name, not for the elephant, '
      'not when it is closed', (tester) async {
    await show(
      tester,
      places: ['Shop 2', 'Main Store', 'Warehouse', 'Attic'],
      main: 'Main Store',
    );
    // The one bills take goods from first, the others as they came.
    expect(street(tester), ['Main Store', 'Shop 2', 'Warehouse', 'Attic']);

    await house(tester, 'Warehouse');
    await tap(tester, const Key('rename-place'));
    await tester.enterText(find.byKey(const Key('place-new-name')), 'Bhandar');
    await act(tester, const Key('place-save'));
    expect(street(tester), ['Main Store', 'Shop 2', 'Bhandar', 'Attic']);

    await act(tester, 'Take goods for bills from here');
    expect(street(tester), ['Main Store', 'Shop 2', 'Bhandar', 'Attic']);

    await house(tester, 'Shop 2');
    await tap(tester, const Key('close-this-place'));
    await tap(tester, const Key('close-place'));
    expect(street(tester), ['Main Store', 'Shop 2', 'Bhandar', 'Attic']);

    // Opened anew: the main one first, a closed one at the end. It goes back to
    // its own spot when it opens again.
    await tap(tester, 'Categories');
    await tap(tester, 'Places');
    expect(street(tester), ['Bhandar', 'Main Store', 'Attic', 'Shop 2']);
    await house(tester, 'Shop 2');
    await tap(tester, const Key('open-again'));
    await act(tester, const Key('goods-back'));
    expect(settings.locations, ['Bhandar', 'Shop 2', 'Main Store', 'Attic']);
  });

  testWidgets('whoever hears the page can go from house to house', (
    tester,
  ) async {
    final heard = tester.ensureSemantics();
    await show(tester);
    final godown = find.semantics.byLabel(RegExp(r'^Godown\. '));
    expect(godown, findsOne);
    tester.semantics.tap(godown);
    await tester.pumpAndSettle();
    expect(find.text('Take goods for bills from here'), findsOneWidget);
    heard.dispose();
  });

  testWidgets('a helper reads whom to ask', (tester) async {
    await show(
      tester,
      rights: {AppPermissions.viewProducts, AppPermissions.transfer},
    );
    expect(find.byKey(const Key('rename-place')), findsNothing);
    expect(find.byKey(const Key('close-this-place')), findsNothing);
    expect(
      find.text('Ask Ramesh to give it another name or to close it.'),
      findsOneWidget,
    );
  });

  testWidgets('fits', (tester) async {
    const long = 'Godown near the old railway station';
    for (final (size, text, night) in const [
      (Size(360, 640), 1.0, false),
      (Size(360, 640), 1.3, true),
      (Size(360, 640), 2.0, false),
      (Size(1028, 700), 1.0, true),
      (Size(1216, 800), 1.0, false),
      (Size(1696, 1000), 1.0, false),
    ]) {
      await show(
        tester,
        places: const [long, 'Shop', 'Home', 'दुकान', 'Rack 1.2/A'],
        goods: const {
          'Parle-G Gold biscuits with a very long name, family pack': {
            long: 12000,
            'Shop': 1,
          },
        },
        before: () async {
          await parcel('p1', to: long);
          await parcel('p2', to: long);
          await hold('h1', 'Sharma ji of the big house', 1, long);
          await hold('h2', 'Meena', 1, long);
          await col('stockTakes').doc('n1').set({
            'name': 'Friday',
            'status': 'inProgress',
            'locationFilter': long,
          });
        },
        size: size,
        text: text,
        night: night,
      );
      final reason = '$size $text';
      expect(tester.takeException(), isNull, reason: reason);
      await tap(tester, const Key('close-this-place'));
      expect(tester.takeException(), isNull, reason: 'close $reason');
      await tap(tester, 'Keep it open');
      await tap(tester, const Key('rename-place'));
      expect(tester.takeException(), isNull, reason: 'rename $reason');
    }
  });
}
