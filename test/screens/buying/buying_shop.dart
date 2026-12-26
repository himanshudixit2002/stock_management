import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/return_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/change_book.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/utils/desk.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../helpers/book_shop.dart';
import '../../helpers/firebase_test_setup.dart';

final _today = DateTime.now();

/// [days] ago, in the morning.
DateTime ago(int days) =>
    DateTime(_today.year, _today.month, _today.day - days, 9, 5);

ProductModel thing(
  String id, {
  String? name,
  int left = 4,
  int pack = 1,
  double cost = 40,
  String from = 'gupta',
  String company = '',
  Map<String, double> prices = const {},
  DateTime? finished,
}) => ProductModel(
  id: id,
  name: name ?? id,
  categoryId: 'c',
  company: company,
  quantity: left,
  locationQuantities: {if (left > 0) 'Shop': left},
  unitsPerPack: pack,
  costPrice: cost,
  sellingPrice: cost * 1.2,
  preferredVendorId: from,
  vendorPrices: prices,
  finishedAt: finished,
  finishedByName: finished == null ? '' : 'Raju',
  createdAt: ago(200),
  updatedAt: ago(1),
);

/// So many went each day for a month.
List<StockTransactionModel> goes(String id, int aDay) => [
  for (var d = 1; d <= 30; d++)
    StockTransactionModel(
      id: '$id$d',
      productId: id,
      type: TransactionType.stockOut,
      quantity: aDay,
      userId: 'u',
      date: ago(d),
    ),
];

/// Everybody's rights but [without].
UserModel person({String name = 'Asha', Set<String> without = const {}}) =>
    UserModel(
        uid: name.toLowerCase(),
        name: name,
        email: '$name@shop.test',
        role: 'staff',
        companyId: 'c1',
        companyName: 'Sharma Store',
        createdAt: ago(300),
      )
      ..resolvedPermissions = {
        for (final right in AppPermissions.allTrue().keys)
          right: !without.contains(right),
      };

/// What a helper has in a new shop: may look at orders, and at no prices.
UserModel helper() => person(name: 'Raju')
  ..resolvedPermissions = {
    ...AppPermissions.allFalse(),
    AppPermissions.viewProducts: true,
    AppPermissions.viewPurchaseOrders: true,
    AppPermissions.stockIn: true,
    AppPermissions.stockOut: true,
  };

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class _Settings extends SettingsProvider {
  _Settings(this.places);
  final List<String> places;
  @override
  String get companyId => 'c1';
  @override
  bool get vendorsEnabled => true;
  @override
  List<String> get locations => places;
}

class _BillSettings extends BillingSettingsProvider {
  @override
  BillingSettings get settings =>
      const BillingSettings(businessName: 'Sharma Store');
  @override
  bool get billingEnabled => true;
}

class _Vendors extends VendorProvider {
  _Vendors(this.all);
  final List<VendorModel> all;
  @override
  List<VendorModel> get vendors => all;
  @override
  List<VendorModel> get activeVendors => [
    for (final v in all)
      if (v.isActive) v,
  ];
  @override
  VendorModel? getVendorById(String id) =>
      all.where((v) => v.id == id).firstOrNull;
  @override
  Map<String, VendorModel> getVendorIdMap() => {for (final v in all) v.id: v};
}

class PretendProducts extends ProductProvider {
  PretendProducts(this.items);
  List<ProductModel> items;
  final changes = <String>[];
  @override
  List<ProductModel> get analyticsProducts => items;
  @override
  List<ProductModel> get allProducts => items;
  @override
  bool get isLoadingAnalytics => false;
  @override
  ProductModel? productById(String id) =>
      items.where((p) => p.id == id).firstOrNull;
  @override
  Future<void> loadAnalytics({bool force = false}) async {}
  @override
  Future<void> refreshProductsByIds(Iterable<String> ids) async {}
  @override
  void applyStock(Map<String, Map<String, int>> locationsByProduct) {
    items = [
      for (final p in items)
        switch (locationsByProduct[p.id]) {
          final places? => p.copyWith(
            quantity: places.values.fold<int>(0, (a, b) => a + b),
            locationQuantities: places,
          ),
          null => p,
        },
    ];
    notifyListeners();
  }

  @override
  Future<ChangeOutcome?> changeMany({
    required String kind,
    required String title,
    required Iterable<String> productIds,
    required Map<String, Object?>? Function(String id, Map<String, dynamic> now)
    next,
    required String userId,
    required String userName,
    String? changeId,
    void Function(int done, int all)? onStep,
  }) async {
    changes.add('$title: ${productIds.join(', ')}');
    items = [
      for (final p in items)
        productIds.contains(p.id)
            ? ProductModel.fromMap({
                ...p.toMap(),
                ...?next(p.id, p.toMap()),
              }, p.id)
            : p,
    ];
    notifyListeners();
    return const ChangeOutcome(id: 'change');
  }
}

class _Stock extends StockProvider {
  _Stock(this.rows);
  final List<StockTransactionModel> rows;
  @override
  List<StockTransactionModel> get allTransactions => rows;
}

/// Catches what would open outside the app.
class OpenedLinks extends UrlLauncherPlatform {
  final opened = <Uri>[];
  bool works = true;

  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> canLaunch(String url) async => works;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (works) opened.add(Uri.parse(url));
    return works;
  }
}

/// A shop with suppliers: products and their sales are pretended, the lists are
/// really written, on a pretend database.
class BuyingShop {
  BuyingShop({
    List<ProductModel>? products,
    List<StockTransactionModel>? history,
    List<VendorModel>? suppliers,
    UserModel? user,
    this.places = const ['Shop'],
  }) : products = PretendProducts(products ?? _goods()),
       history = [...(history ?? _sales())]
         ..sort((a, b) => b.date.compareTo(a.date)),
       suppliers = suppliers ?? [gupta(), verma()],
       user = user ?? person() {
    UrlLauncherPlatform.instance = links;
  }

  final PretendProducts products;
  final List<StockTransactionModel> history;
  final List<VendorModel> suppliers;
  final List<String> places;
  UserModel user;
  final books = BookShop();
  final links = OpenedLinks();
  late final khatas = KhataProvider(
    serviceFor: (id) => KhataService(companyId: id, firestore: books.db),
  );

  /// Every page that was opened from the one under test.
  final opened = <(String, Object?)>[];

  static VendorModel gupta({String phone = '9811100001'}) => VendorModel(
    id: 'gupta',
    name: 'Gupta Traders',
    contactName: 'Suresh Gupta',
    phone: phone,
    leadTimeDays: 3,
    createdAt: ago(300),
    updatedAt: ago(300),
  );
  static VendorModel verma() => VendorModel(
    id: 'verma',
    name: 'Verma Agency',
    phone: '9811100002',
    createdAt: ago(300),
    updatedAt: ago(300),
  );

  static List<ProductModel> _goods() => [
    thing('oil', name: 'Oil 1 L', left: 2, pack: 12, cost: 142),
    thing('salt', name: 'Tata Salt 1 kg', left: 3, cost: 22),
    thing('tea', name: 'Tea 250 g', from: 'verma', left: 1, cost: 118),
    thing('soap', name: 'Lux Soap 100g', from: '', left: 2, cost: 30),
    thing('sugar', name: 'Sugar 1 kg', left: 900, cost: 41),
  ];
  static List<StockTransactionModel> _sales() => [
    ...goes('oil', 3),
    ...goes('salt', 2),
    ...goes('tea', 1),
    ...goes('soap', 1),
    ...goes('sugar', 1),
  ];

  /// The text of the chat that was opened last, and with whom.
  (String phone, String text) get chat {
    final uri = links.opened.last;
    return (uri.pathSegments.firstOrNull ?? '', uri.queryParameters['text']!);
  }

  Future<List<String>> orders() async => [
    for (final order in await books.all('purchaseOrders'))
      '${order['vendorId']} ${order['status']}: '
          '${[for (final l in order['items'] as List) '${l['productId']} ${l['quantity']}'].join(', ')}',
  ];

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 2400),
    double letters = 1,
    bool dark = false,
    bool desk = false,
    // Stands in the place of the app and of [page], with the same shop.
    Widget? app,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    books.orders.initialize(companyId: 'c1');
    books.returns.initialize(companyId: 'c1');
    khatas.initialize(companyId: 'c1', userId: user.uid, userName: user.name);
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(places),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillSettings(),
          ),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<StockProvider>(create: (_) => _Stock(history)),
          ChangeNotifierProvider<VendorProvider>(
            create: (_) => _Vendors(suppliers),
          ),
          ChangeNotifierProvider<PurchaseOrderProvider>.value(
            value: books.orders,
          ),
          ChangeNotifierProvider<BillingProvider>.value(value: books.billing),
          ChangeNotifierProvider<ReturnProvider>.value(value: books.returns),
          ChangeNotifierProvider<KhataProvider>.value(value: khatas),
        ],
        child:
            app ??
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(letters)),
                child: DeskScope(menu: desk, child: child!),
              ),
              onGenerateRoute: (settings) {
                if (settings.name == '/') {
                  return MaterialPageRoute<void>(
                    settings: settings,
                    builder: (_) => page,
                  );
                }
                opened.add((settings.name!, settings.arguments));
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) =>
                      Scaffold(appBar: AppBar(), body: const Text('…')),
                );
              },
            ),
      ),
    );
    app == null ? await tester.pumpAndSettle() : await tester.pump();
  }
}

Future<void> setUpBuying({String language = 'english'}) async {
  await setupFirebaseForTests();
  SharedPreferences.setMockInitialValues({
    if (language.isNotEmpty) 'supplier_list_language': language,
  });
}

Future<void> tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}
