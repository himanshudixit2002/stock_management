import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/favorites_provider.dart';
import 'package:stock_management/providers/price_history_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/return_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';

final shopDay = DateTime.now().subtract(const Duration(days: 40));

ProductModel shopProduct(
  String id,
  String name, {
  String category = 'bev',
  String categoryName = 'Beverages',
  String brand = '',
  Map<String, int> at = const {'Main': 40},
  int held = 0,
  int limit = 10,
  double price = 100,
  double cost = 70,
  double mrp = 0,
  String barcode = '',
}) => ProductModel(
  id: id,
  name: name,
  categoryId: category,
  categoryName: category.isEmpty ? '' : categoryName,
  company: brand,
  quantity: at.values.fold(0, (a, b) => a + b),
  locationQuantities: at,
  heldQuantity: held,
  heldLocationQuantities: held > 0 ? {at.keys.first: held} : const {},
  lowStockThreshold: limit,
  sellingPrice: price,
  costPrice: cost,
  mrp: mrp,
  barcode: barcode,
  createdAt: shopDay,
  updatedAt: shopDay,
);

List<ProductModel> shopProducts() => [
  shopProduct('chai', 'Masala Chai 250g', price: 140, cost: 95),
  shopProduct('coffee', 'Filter Coffee 500g', at: {'Main': 6}, price: 299),
  shopProduct('mango', 'mango Drink 1L', at: {'Main': 0}, price: 70, cost: 48),
  // All of it promised to somebody: nothing to sell.
  shopProduct('held', 'Kept Aside Cola', at: {'Main': 30}, held: 30),
  shopProduct(
    'long',
    'Extra Long Product Name For Layout Testing Premium Assorted Dry Fruit '
        'Gift Box 1kg',
    category: 'snk',
    categoryName: 'Snacks',
    brand: 'A Company With A Rather Long Name Too',
    at: {'Main': 125000, 'Second Warehouse Near The Station': 3200},
    price: 1234567.5,
    cost: 999999,
  ),
];

/// Everything except [without].
UserModel staffWithout(Set<String> without) => testOwner().copyWith(
  role: 'staff',
  roleId: 'staff',
  permissions: {
    for (final key in AppPermissions.allTrue().keys)
      key: !without.contains(key),
  },
);

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

/// The real provider with its writes kept here instead of sent.
class TestProducts extends ProductProvider {
  TestProducts(List<ProductModel> items, {super.database}) {
    debugLoad(items);
  }

  final created = <(ProductModel, bool)>[];
  final updated = <ProductModel>[];
  final deleted = <String>[];
  String? failWith;

  @override
  String? get errorMessage => failWith ?? super.errorMessage;

  void replace(ProductModel product) => debugLoad([
    for (final p in analyticsProducts) p.id == product.id ? product : p,
  ]);

  @override
  Future<void> loadAnalytics({bool force = false}) async {}

  @override
  Future<String?> createProduct(
    ProductModel product, {
    bool recordOpeningStock = false,
  }) async {
    if (failWith != null) return null;
    created.add((product, recordOpeningStock));
    final saved = product.copyWith(id: 'new${created.length}');
    debugLoad([...analyticsProducts, saved]);
    return saved.id;
  }

  @override
  Future<bool> updateProduct(
    ProductModel product, {
    ProductModel? original,
  }) async {
    if (failWith != null) return false;
    updated.add(product);
    replace(product);
    return true;
  }

  @override
  Future<bool> deleteProduct(
    String productId, {
    required String userId,
    required String userName,
  }) async {
    if (failWith != null) return false;
    deleted.add(productId);
    debugLoad([
      for (final p in analyticsProducts)
        if (p.id != productId) p,
    ]);
    return true;
  }
}

class TestStock extends StockProvider {
  TestStock(this.history);

  List<StockTransactionModel> history;
  final calls = <String>[];
  int streams = 0;
  String? failWith;

  /// The history of the shop is still being read.
  bool reading = false;

  /// Its oldest part was not read.
  bool cut = false;

  void change(void Function() how) {
    how();
    notifyListeners();
  }

  @override
  bool get isLoading => reading;
  @override
  bool get transactionsTruncated => cut;

  @override
  String? get errorMessage => failWith;

  @override
  List<StockTransactionModel> get allTransactions =>
      reading ? const [] : history;

  @override
  Stream<List<StockTransactionModel>> getProductTransactions(String id) {
    streams++;
    return Stream.value([
      for (final t in history)
        if (t.productId == id) t,
    ]);
  }

  @override
  Future<bool> addStock({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    String reason = '',
    String vendorId = '',
    String vendorName = '',
    String? expectedBaseUnit,
  }) async {
    if (failWith != null) return false;
    calls.add('in $productId $quantity $location');
    return true;
  }

  @override
  Future<bool> removeStock({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    String reason = '',
    String vendorId = '',
    String vendorName = '',
    String? expectedBaseUnit,
  }) async {
    if (failWith != null) return false;
    calls.add('out $productId $quantity $location');
    return true;
  }

  @override
  Future<bool> recordAdjustment({
    required String productId,
    required String productName,
    int? adjustmentDelta,
    int? countedQuantity,
    required String location,
    required String userId,
    required String userName,
    String reason = '',
    String? expectedBaseUnit,
  }) async {
    if (failWith != null) return false;
    calls.add(
      'count $productId ${countedQuantity ?? 'by $adjustmentDelta'} $location',
    );
    return true;
  }
}

class _Workspace extends SettingsProvider {
  _Workspace(this.places, this.usualLimit);
  final List<String> places;
  final int usualLimit;
  @override
  int get lowStockDefault => usualLimit;
  @override
  String get companyId => 'c1';
  @override
  List<String> get locations => places;
  @override
  List<String> get companies => const ['Acme', 'Tata'];
  @override
  List<String> get units => const ['pcs', 'box', 'kg'];
}

class _Categories extends CategoryProvider {
  @override
  List<CategoryModel> get categories => [
    for (final (id, name) in const [('bev', 'Beverages'), ('snk', 'Snacks')])
      CategoryModel(id: id, name: name, createdAt: shopDay, updatedAt: shopDay),
  ];
}

class _Vendors extends VendorProvider {
  _Vendors(this.suppliers);
  final List<VendorModel> suppliers;
  @override
  List<VendorModel> get vendors => suppliers;
  @override
  List<VendorModel> get activeVendors => suppliers;
}

class _Buying extends PurchaseOrderProvider {
  _Buying(this.buying);
  final List<PurchaseOrderModel> buying;
  @override
  List<PurchaseOrderModel> get orders => buying;
}

/// Product screens on a pretend shop.
class ProductTestApp {
  ProductTestApp({
    List<ProductModel>? items,
    TestProducts? products,
    List<StockTransactionModel> history = const [],
    List<String> places = const ['Main', 'Second Warehouse Near The Station'],
    List<VendorModel> suppliers = const [],
    List<PurchaseOrderModel> buying = const [],
    int usualLimit = 10,
    UserModel? user,
  }) : this._(
         ExactFirestore(),
         items: items,
         products: products,
         history: history,
         places: places,
         suppliers: suppliers,
         buying: buying,
         usualLimit: usualLimit,
         user: user ?? testOwner(),
       );

  ProductTestApp._(
    this.db, {
    required List<ProductModel>? items,
    required TestProducts? products,
    required List<StockTransactionModel> history,
    required this.places,
    required this.suppliers,
    required this.buying,
    required this.usualLimit,
    required this.user,
  }) : products =
           products ??
           TestProducts(
             items ?? shopProducts(),
             database: DatabaseService.on(db, companyId: 'c1'),
           ),
       stock = TestStock(history);

  /// The database behind changes to many products. Empty until [store].
  final ExactFirestore db;
  CollectionReference<Map<String, dynamic>> col(String name) =>
      db.collection('companies').doc('c1').collection(name);

  /// Puts the products of the list into the database.
  Future<void> store() async {
    for (final p in products.analyticsProducts) {
      await col('products').doc(p.id).set(p.toMap());
    }
  }

  Future<Map<String, dynamic>> stored(String id) async =>
      (await col('products').doc(id).get()).data()!;

  final TestProducts products;
  final TestStock stock;
  final List<String> places;
  final List<VendorModel> suppliers;
  final List<PurchaseOrderModel> buying;

  /// The low stock limit a new product gets.
  final int usualLimit;
  final UserModel user;

  /// Routes opened, with what was handed over.
  final opened = <(String, Object?)>[];

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(390, 844),
    double textScale = 1,
    bool dark = false,
    // Stands in the place of the app and of [screen], with the same shop.
    Widget? app,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MultiProvider(
        // A new tree for every page shown in the same test.
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<StockProvider>.value(value: stock),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Workspace(places, usualLimit),
          ),
          ChangeNotifierProvider<CategoryProvider>(
            create: (_) => _Categories(),
          ),
          ChangeNotifierProvider<VendorProvider>(
            create: (_) => _Vendors(suppliers),
          ),
          ChangeNotifierProvider<PurchaseOrderProvider>(
            create: (_) => _Buying(buying),
          ),
          // Nothing waits here for a supplier's van.
          ChangeNotifierProvider(create: (_) => ReturnProvider()),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider(
            create: (_) => PriceHistoryProvider(
              database: DatabaseService.on(db, companyId: 'c1'),
            ),
          ),
          ChangeNotifierProvider(create: (_) => FavoritesProvider()),
        ],
        child:
            app ??
            MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              onGenerateRoute: (settings) {
                if (settings.name == '/') {
                  return MaterialPageRoute<void>(
                    settings: settings,
                    builder: (_) => screen,
                  );
                }
                opened.add((settings.name!, settings.arguments));
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => const Scaffold(body: Text('another screen')),
                );
              },
            ),
      ),
    );
    app == null ? await tester.pumpAndSettle() : await tester.pump();
  }
}
