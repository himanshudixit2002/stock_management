import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/return_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/give_back_service.dart';

import '../../helpers/firebase_test_setup.dart';
import '../products/product_test_app.dart';

/// 60 letters, as long as a name gets in a real shop.
const longName = 'Premium Assorted Dry Fruit And Nut Gift Box With Ribbon 1 kg';
const longPlace = 'Second Warehouse Near The Station';

/// A product of the shop, kept in boxes when [perPack] is more than one, and
/// with [aside] of it kept aside without a place, as the app does it.
ProductModel movesProduct(
  String id,
  String name, {
  Map<String, int> at = const {'Main Store': 28},
  int aside = 0,
  int perPack = 1,
  int limit = 10,
  String category = 'Snacks',
  String vendor = '',
}) => ProductModel(
  id: id,
  name: name,
  categoryId: category.toLowerCase(),
  categoryName: category,
  quantity: at.values.fold(0, (a, b) => a + b),
  locationQuantities: at,
  heldQuantity: aside,
  heldLocationQuantities: aside > 0
      ? {kUnassignedHoldLocation: aside}
      : const {},
  unitsPerPack: perPack,
  lowStockThreshold: limit,
  preferredVendorId: vendor,
  preferredVendorName: vendor.isEmpty ? '' : 'Supplier $vendor',
  createdAt: shopDay,
  updatedAt: shopDay,
);

StockHoldModel movesHold(
  String id,
  ProductModel product,
  int quantity, {
  String challan = '',
  String place = '',
  String order = '',
}) => StockHoldModel(
  id: id,
  productId: product.id,
  productName: product.name,
  location: place,
  quantity: quantity,
  sourceType: order.isEmpty
      ? StockHoldSourceType.manual
      : StockHoldSourceType.salesOrder,
  sourceId: order,
  challanNumber: challan,
  createdAt: shopDay,
  updatedAt: shopDay,
);

StockTransactionModel movesChange(
  String id,
  ProductModel product,
  TransactionType type,
  int quantity, {
  int? delta,
  String place = 'Main Store',
  String reason = '',
  String user = 'Asha Kulkarni',
  String vendor = '',
  DateTime? date,
}) => StockTransactionModel(
  id: id,
  productId: product.id,
  productName: product.name,
  type: type,
  quantity: quantity,
  quantityDelta: delta,
  location: place,
  reason: reason,
  userId: 'u1',
  userName: user,
  vendorName: vendor,
  date: date ?? DateTime.now(),
);

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

/// Loads again the way the real one does: for a moment there is nothing.
class MovesProducts extends TestProducts {
  MovesProducts(super.items);

  bool _loading = false;
  int refreshed = 0;

  @override
  bool get isLoading => _loading;

  @override
  Future<void> refreshProducts() async {
    refreshed++;
    final items = analyticsProducts;
    _loading = true;
    debugLoad(const []);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _loading = false;
    debugLoad(items);
  }
}

/// Writes down what would be sent.
class MovesStock extends StockProvider {
  MovesStock(this.rows, this.holds);

  List<StockTransactionModel> rows;
  List<StockHoldModel> holds;
  final calls = <String>[];

  /// What goes wrong, for every change or only for those of one product.
  String? failWith;
  String? failFor;

  void show(List<StockHoldModel> now) {
    holds = now;
    notifyListeners();
  }

  bool _send(String call, [String product = '']) {
    if (failWith != null && (failFor == null || failFor == product)) {
      return false;
    }
    calls.add(call);
    return true;
  }

  @override
  String? get errorMessage => failWith;
  @override
  bool get isLoading => false;
  @override
  List<StockTransactionModel> get history => rows;
  @override
  List<StockTransactionModel> get allTransactions =>
      StockTransactionModel.withoutUndone(rows);
  @override
  List<StockHoldModel> get stockHolds => holds;
  @override
  List<StockHoldModel> get activeHolds => holds;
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
  }) async => _send('in $productId $quantity $location', productId);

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
  }) async => _send('out $productId $quantity $location', productId);

  @override
  Future<bool> recordDamage({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    required String reason,
    String? expectedBaseUnit,
  }) async => _send('damage $productId $quantity $location', productId);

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
  }) async => _send('count $productId $countedQuantity $location');
}

class _Settings extends SettingsProvider {
  _Settings(this.places);
  final List<String> places;
  @override
  String get companyId => 'c1';
  @override
  List<String> get locations => places;
  @override
  bool get vendorsEnabled => true;
  @override
  List<String> get companies => const ['Haldiram', 'Tata'];
  @override
  List<String> get sizes => const ['Small', 'Large'];
}

class _Categories extends CategoryProvider {
  @override
  List<CategoryModel> get categories => [
    for (final name in const ['Snacks', 'Beverages'])
      CategoryModel(id: name.toLowerCase(), name: name, createdAt: shopDay),
  ];
}

class _Vendors extends VendorProvider {
  @override
  List<VendorModel> get activeVendors => [
    for (final id in const ['v1', 'v2'])
      VendorModel(
        id: id,
        name: 'Supplier $id',
        createdAt: shopDay,
        updatedAt: shopDay,
      ),
  ];
  @override
  VendorModel? getVendorById(String id) =>
      activeVendors.where((v) => v.id == id).firstOrNull;
  @override
  Map<String, VendorModel> getVendorIdMap() => {
    for (final v in activeVendors) v.id: v,
  };
}

/// What goes on the pile of a supplier, written down beside the other moves.
class _Returns extends ReturnProvider {
  _Returns(this.calls);
  final List<String> calls;
  String? failWith;
  @override
  String? get errorMessage => failWith;
  @override
  String newLineId() => 's:1';
  @override
  Future<bool> layDown({
    required String supplierId,
    required String supplierName,
    required List<ToGiveBack> things,
    required String startPlace,
    required String userId,
    required String userName,
  }) async {
    for (final t in things) {
      calls.add(
        'back ${t.productId} ${t.quantity} ${t.place} to $supplierId, '
        '${t.why.name}${t.note.trim().isEmpty ? '' : ', ${t.note.trim()}'}',
      );
    }
    return true;
  }

  @override
  Future<bool> takeOff({
    required String supplierId,
    required String supplierName,
    required String lineId,
    required int pieces,
    required String startPlace,
    required String userId,
    required String userName,
    bool throwAway = false,
  }) async {
    calls.add('$pieces of $lineId on the shelf again');
    return true;
  }
}

class _Orders extends SalesOrderProvider {
  _Orders(this.list, this.calls, {required this.isLoading});
  final List<SalesOrderModel> list;
  final List<String> calls;
  @override
  final bool isLoading;

  @override
  SalesOrderModel? getOrderById(String id) =>
      list.where((o) => o.id == id).firstOrNull;

  @override
  Future<bool> dispatchOrderItems({
    required SalesOrderModel order,
    required Map<int, int> dispatchByItemIndex,
    required String userId,
    required String userName,
    required String location,
    required DatabaseService db,
  }) async {
    calls.add('dispatch ${order.id} $dispatchByItemIndex $location');
    return true;
  }
}

class _Bills extends BillingProvider {
  @override
  InvoiceModel? getInvoiceByInvoiceNumber(String raw) => InvoiceModel(
    id: 'id of $raw',
    invoiceNumber: raw,
    customerId: '',
    invoiceDate: shopDay,
    dueDate: shopDay,
    createdAt: shopDay,
    updatedAt: shopDay,
  );
}

class _BillingOn extends BillingSettingsProvider {
  @override
  bool get billingEnabled => true;
}

/// A camera that starts and never sees anything.
void _pretendCamera(WidgetTester tester) {
  const scanner = 'dev.steenbakker.mobile_scanner/scanner';
  final phone = tester.binding.defaultBinaryMessenger;
  for (final channel in const [
    EventChannel('$scanner/event'),
    EventChannel('$scanner/deviceOrientation'),
  ]) {
    phone.setMockStreamHandler(
      channel,
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
  }
  phone.setMockMethodCallHandler(
    const MethodChannel('$scanner/method'),
    (call) async => switch (call.method) {
      'state' => 1,
      _ => null,
    },
  );
}

/// The stock pages in a pretend shop.
class MovesApp {
  MovesApp(
    List<ProductModel> items, {
    List<StockTransactionModel> rows = const [],
    List<StockHoldModel> holds = const [],
    this.orders = const [],
    this.ordersLoading = false,
    this.places = const ['Main Store', longPlace],
    UserModel? user,
  }) : products = MovesProducts(items),
       stock = MovesStock(rows, holds),
       user = user ?? testOwner();

  final MovesProducts products;
  final MovesStock stock;
  final List<SalesOrderModel> orders;
  final bool ordersLoading;
  final List<String> places;
  final UserModel user;

  /// Pages opened, with what was handed over.
  final opened = <(String, Object?)>[];

  /// [screen] stands on a page called "the page before", as it does in the app,
  /// where it goes back to after saving.
  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(390, 844),
    double textScale = 1,
    bool dark = false,
    bool still = false,
    // Stands in the place of the app and of [screen], with the same shop.
    Widget? app,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    if (still) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    _pretendCamera(tester);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        // Another app of the same test starts from nothing.
        key: ObjectKey(this),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<StockProvider>.value(value: stock),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(places),
          ),
          ChangeNotifierProvider<CategoryProvider>(
            create: (_) => _Categories(),
          ),
          ChangeNotifierProvider<VendorProvider>(create: (_) => _Vendors()),
          ChangeNotifierProvider<ReturnProvider>(
            create: (_) => _Returns(stock.calls),
          ),
          ChangeNotifierProvider(create: (_) => PurchaseOrderProvider()),
          // Nothing is on its way. How long goods last looks at that as well.
          ChangeNotifierProvider<SalesOrderProvider>(
            create: (_) =>
                _Orders(orders, stock.calls, isLoading: ordersLoading),
          ),
          ChangeNotifierProvider<BillingProvider>(create: (_) => _Bills()),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillingOn(),
          ),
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
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    await tester.pumpAndSettle();
  }
}
