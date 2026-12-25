import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/goods_in_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/screens/goods_in/goods_in_screen.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/goods_in_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/utils/desk.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/goods_shop.dart';

export '../../helpers/goods_shop.dart';

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class PretendProducts extends ProductProvider {
  PretendProducts(this._first, this._rest, FirebaseFirestore db)
    : super(database: DatabaseService.on(db, companyId: 'c1')) {
    debugLoad(_first);
  }

  final List<ProductModel> _first;

  /// The products that are not on this phone yet.
  final List<ProductModel> _rest;
  bool _cameToo = false;

  /// Too slow for the rest.
  bool lineIsSlow = false;

  @override
  bool get isOnlyPart => _rest.isNotEmpty && !_cameToo;
  @override
  Future<void> loadAnalytics({bool force = false}) async {
    if (lineIsSlow || !isOnlyPart) return;
    _cameToo = true;
    debugLoad([..._first, ..._rest]);
  }

  /// What was loaded again after something went in.
  final loadedAgain = <String>{};

  @override
  String get companyId => 'c1';
  @override
  Future<void> bringIn(Iterable<String> ids) async => loadedAgain.addAll(ids);
}

class _Stock extends StockProvider {
  _Stock(this.rows);
  final List<StockTransactionModel> rows;
  @override
  List<StockTransactionModel> get allTransactions => rows;
  @override
  List<StockTransactionModel> get history => rows;
}

class _Settings extends SettingsProvider {
  _Settings(this.places);
  final List<String> places;
  @override
  String get companyId => 'c1';
  @override
  List<String> get locations => places;
  @override
  bool get pricingEnabled => true;
}

class _Categories extends CategoryProvider {
  @override
  List<CategoryModel> get categories => [
    for (final name in const ['Snacks', 'Personal Care', 'Household'])
      CategoryModel(id: name.toLowerCase(), name: name, createdAt: shopDay),
  ];
}

class _Vendors extends VendorProvider {
  _Vendors(this.list);
  final List<VendorModel> list;
  @override
  List<VendorModel> get vendors => list;
  @override
  VendorModel addByName(
    String name, {
    required String userId,
    required String userName,
  }) {
    final vendor = shopVendor(name.toLowerCase(), name);
    list.add(vendor);
    notifyListeners();
    return vendor;
  }
}

class _Orders extends PurchaseOrderProvider {
  _Orders(this.list);
  final List<PurchaseOrderModel> list;
  @override
  List<PurchaseOrderModel> get orders => list;
  @override
  PurchaseOrderModel? getOrderById(String id) =>
      list.where((o) => o.id == id).firstOrNull;
}

class _Billing extends BillingSettingsProvider {
  _Billing(this.now);
  final BillingSettings now;
  @override
  BillingSettings get settings => now;
  @override
  bool get billingEnabled => now.billingEnabled;
}

/// Somebody with only the rights in [may].
UserModel person({
  String name = 'Asha',
  Map<String, bool> may = const {},
  bool owner = false,
}) => UserModel(
  uid: 'u1',
  name: name,
  email: 'asha@example.com',
  role: owner ? 'admin' : 'staff',
  roleId: owner ? 'admin' : 'staff',
  companyId: 'c1',
  permissions: {
    for (final key in AppPermissions.allTrue().keys)
      key: owner || (may[key] ?? false),
  },
  createdAt: shopDay,
);

/// "Goods came in" in a pretend shop, with the real service behind it: what stands
/// in the stock afterwards is what a person typed.
class GoodsApp {
  GoodsApp({
    List<ProductModel>? products,
    List<StockTransactionModel>? history,
    List<VendorModel>? vendors,
    this.late = const [],
    this.orders = const [],
    this.places = const ['Shop', 'Godown'],
    BillingSettings? billing,
    UserModel? user,
  }) : items = products ?? [lux, vim, oil, salt],
       history = history ?? PretendShop().history,
       vendors = vendors ?? PretendShop().vendors,
       billing =
           billing ??
           const BillingSettings(billingEnabled: true, enableTax: false),
       user = user ?? person(owner: true) {
    products_ = PretendProducts(
      [
        for (final item in items)
          if (!late.contains(item)) item,
      ],
      late,
      db,
    );
    sync = PosSyncProvider(
      serviceFor: (id) => CounterSaleService(companyId: id, firestore: db),
    );
    goods = GoodsInProvider(
      serviceFor: (id) => GoodsInService(companyId: id, firestore: db),
    )..attach(sync);
  }

  final List<ProductModel> items;
  final List<StockTransactionModel> history;
  final List<VendorModel> vendors;
  final List<PurchaseOrderModel> orders;
  final List<String> places;
  final BillingSettings billing;
  final UserModel user;

  /// Of [items], those that are not on this phone yet: the shop is big and the line
  /// is slow.
  final List<ProductModel> late;
  final db = ExactFirestore();
  // ignore: non_constant_identifier_names
  late final PretendProducts products_;
  late final GoodsInProvider goods;

  /// The line to the internet: `app.sync.setOnline(false)` pulls it out.
  late final PosSyncProvider sync;

  /// Pages opened, with what was handed over.
  final opened = <(String, Object?)>[];

  DocumentReference<Map<String, dynamic>> get company =>
      db.collection('companies').doc('c1');

  Future<Map<String, dynamic>> saved(String product) async =>
      (await company.collection('products').doc(product).get()).data() ?? {};

  Future<List<Map<String, dynamic>>> all(String name) async => [
    for (final doc in (await company.collection(name).get()).docs) doc.data(),
  ];

  /// Puts the shop into the database, as the app finds it.
  Future<void> _fill() async {
    await company.set({'plan': 'pro'});
    for (final product in items) {
      await company.collection('products').doc(product.id).set(product.toMap());
    }
    for (final order in orders) {
      await company
          .collection('purchaseOrders')
          .doc(order.id)
          .set(order.toMap());
    }
  }

  /// [page] stands on "the page before", as it does in the app, where it goes back
  /// to after saving one thing.
  Future<void> pump(
    WidgetTester tester, {
    Widget page = const GoodsInScreen(),
    Size size = const Size(390, 844),
    double letters = 1,
    bool dark = false,
    bool? desk,
    bool still = true,
    bool fresh = true,
    // Stands in the place of the app and of [page], with the same shop.
    Widget? app,
  }) async {
    if (fresh) {
      SharedPreferences.setMockInitialValues({});
      OfflineQueueService.debugNewLock();
      await _fill();
      // Looks into the storage of the device right away, so not before it is there.
      goods.initialize(
        companyId: 'c1',
        userId: user.uid,
        userName: user.name,
        mayMakeBills: true,
        seesCosts: user.seesCosts,
      );
      await sync.bind(companyId: 'c1', userId: user.uid, userName: user.name);
    }
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = letters;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    if (still) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        // Another app of the same test starts from nothing.
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<ProductProvider>.value(value: products_),
          ChangeNotifierProvider<StockProvider>(create: (_) => _Stock(history)),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(places),
          ),
          ChangeNotifierProvider<CategoryProvider>(
            create: (_) => _Categories(),
          ),
          ChangeNotifierProvider<VendorProvider>(
            create: (_) => _Vendors(vendors),
          ),
          ChangeNotifierProvider<PurchaseOrderProvider>(
            create: (_) => _Orders(orders),
          ),
          ChangeNotifierProvider(create: (_) => BillingProvider()),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _Billing(billing),
          ),
          ChangeNotifierProvider<GoodsInProvider>.value(value: goods),
        ],
        child:
            app ??
            MaterialApp(
              navigatorKey: navigator,
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              home: const Scaffold(
                body: Center(child: Text('the page before')),
              ),
              onGenerateRoute: (settings) {
                opened.add((settings.name!, settings.arguments));
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => const Scaffold(body: Text('another page')),
                );
              },
            ),
      ),
    );
    if (app != null) return tester.pump();
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            DeskScope(menu: desk ?? size.width >= Desk.menuFrom, child: page),
      ),
    );
    await tester.pumpAndSettle();
  }
}

/// Types [number] on the pad of the page, one key after the other.
Future<void> pad(WidgetTester tester, String number) async {
  for (final key in number.characters) {
    await tester.tap(find.text(key).hitTestable().last);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, String words) async {
  final found = find.text(words).hitTestable();
  if (found.evaluate().isEmpty) {
    final there = [
      for (final one in find.byType(Text).hitTestable().evaluate())
        (one.widget as Text).data ??
            (one.widget as Text).textSpan!.toPlainText(),
    ];
    fail('There is no "$words" to tap, but $there');
  }
  await tester.tap(found.last);
  await tester.pumpAndSettle();
}

/// "+ 1 box" beside [product]: as much of it as the last time.
Future<void> asLastTime(WidgetTester tester, String product) async {
  await tester.tap(
    find
        .descendant(
          of: find.byKey(ValueKey('usual-$product')),
          matching: find.textContaining('+ '),
        )
        .hitTestable(),
  );
  await tester.pumpAndSettle();
}

/// A second goes by. For what is on the screen only for a while.
Future<void> shortly(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Looks for [words] in the field at the bottom and takes the first one found.
Future<void> look(WidgetTester tester, String words) async {
  await tester.enterText(find.byKey(const Key('goods-in-words')), words);
  await tester.pumpAndSettle();
}
