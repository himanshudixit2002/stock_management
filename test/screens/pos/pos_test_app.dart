import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/favorites_provider.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/register_session_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/slip_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/screens/pos/fast_pos_screen.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/slip_service.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class FakeProducts extends ProductProvider {
  FakeProducts(this.items);
  List<ProductModel> items;

  /// Reads a product anew. Set by the shop it belongs to.
  Future<ProductModel?> Function(String id)? read;

  @override
  ProductModel? productById(String id) =>
      items.where((p) => p.id == id).firstOrNull;
  @override
  Future<void> refreshProductsByIds(Iterable<String> ids) async {
    final now = {for (final id in ids) id: await read?.call(id)};
    items = [for (final p in items) now[p.id] ?? p];
    notifyListeners();
  }

  @override
  List<ProductModel> get analyticsProducts => items;
  @override
  bool get isLoadingAnalytics => false;
  @override
  Future<void> loadAnalytics({bool force = false}) async {}
  @override
  void applyStock(Map<String, Map<String, int>> counts) {
    items = [
      for (final p in items)
        counts[p.id] == null
            ? p
            : p.copyWith(
                quantity: counts[p.id]!.values.fold<int>(0, (a, b) => a + b),
                locationQuantities: counts[p.id],
              ),
    ];
    notifyListeners();
  }
}

class _Workspace extends SettingsProvider {
  _Workspace(this.places);
  final List<String> places;
  @override
  String get companyId => 'c1';
  @override
  List<String> get locations => places;
}

class _BillingSettings extends BillingSettingsProvider {
  _BillingSettings(this.value);
  final BillingSettings value;
  @override
  BillingSettings get settings => value;
}

class FakeBilling extends BillingProvider {
  FakeBilling(this.bills, {super.databaseService});
  List<InvoiceModel> bills;
  @override
  List<InvoiceModel> get invoices => bills;
  @override
  List<InvoiceModel> get salesInvoices => [
    for (final bill in bills)
      if (bill.isSales) bill,
  ];
  @override
  InvoiceModel? getInvoiceById(String id) =>
      bills.where((bill) => bill.id == id).firstOrNull;

  /// The list of the shop has heard of [bill].
  void heardOf(InvoiceModel bill) {
    bills = [...bills, bill];
    notifyListeners();
  }
}

class FakeCustomers extends CustomerProvider {
  FakeCustomers(this.people);
  final List<CustomerModel> people;
  @override
  List<CustomerModel> get customers => people;
  @override
  List<CustomerModel> get activeCustomers => [
    for (final c in people)
      if (c.isActive) c,
  ];

  /// Who was hidden, or brought back.
  final hides = <String, bool>{};
  @override
  Future<bool> setHidden(String id, {required bool hidden}) async {
    hides[id] = hidden;
    return true;
  }

  @override
  CustomerModel? getCustomerById(String id) =>
      people.where((c) => c.id == id).firstOrNull;
}

class _Shifts extends RegisterSessionProvider {
  @override
  void initialize({required String companyId}) {}
}

final _day = DateTime(2026);

ProductModel posProduct(
  String id,
  String name, {
  double price = 40,
  Map<String, int> at = const {'Main': 20},
  String barcode = '',
  String category = '',
  double? taxRate,
}) => ProductModel(
  id: id,
  name: name,
  categoryId: category,
  categoryName: category,
  quantity: at.values.fold(0, (a, b) => a + b),
  locationQuantities: at,
  sellingPrice: price,
  barcode: barcode,
  taxRate: taxRate,
  createdAt: _day,
  updatedAt: _day,
);

final posProducts = [
  posProduct('tea', 'Assam Tea', barcode: '8901000000011', category: 'Drinks'),
  posProduct('soap', 'Neem Soap', price: 25.5, category: 'Care', taxRate: 5),
  posProduct('oil', 'Mustard Oil 1L', price: 180, at: {'Main': 2}),
  posProduct('out', 'Mango Drink', price: 70, at: {}),
  posProduct(
    'long',
    'Extra Long Product Name For Layout Testing Premium Assorted Dry Fruit '
        'Gift Box 1kg',
    price: 1150,
  ),
];

/// What is kept aside, as it is in the pretended database now.
class _Holds extends StockProvider {
  _Holds(this._stored);

  final CollectionReference<Map<String, dynamic>> _stored;
  StreamSubscription<Object?>? _sub;
  List<StockHoldModel> _now = const [];

  @override
  List<StockTransactionModel> get allTransactions => const [];
  @override
  List<StockHoldModel> get stockHolds => _now;

  @override
  void addListener(VoidCallback listener) {
    _sub ??= _stored.snapshots().listen((all) {
      _now = [
        for (final doc in all.docs) StockHoldModel.fromMap(doc.data(), doc.id),
      ];
      notifyListeners();
    });
    super.addListener(listener);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

class _NoOrders extends SalesOrderProvider {
  @override
  List<SalesOrderModel> get orders => const [];
  @override
  SalesOrderModel? getOrderById(String id) => null;
}

/// The counter on a fake workspace, with everything a sale writes to in [db].
class PosTestApp {
  PosTestApp({
    List<ProductModel>? products,
    this.settings = const BillingSettings(),
    this.places = const ['Main'],
    this.bills = const [],
    this.customers = const [],
    PriceListProvider? prices,
    UserModel? user,
  }) : prices = prices ?? PriceListProvider(),
       products = FakeProducts(products ?? posProducts),
       user = user ?? testOwner();

  final FakeProducts products;
  final BillingSettings settings;
  final List<String> places;
  final List<InvoiceModel> bills;
  final List<CustomerModel> customers;
  final PriceListProvider prices;
  final UserModel user;
  final db = ExactFirestore();
  late final sync = PosSyncProvider(
    serviceFor: (id) => CounterSaleService(companyId: id, firestore: db),
  );

  /// The khatas, in the same pretended database.
  late final khatas = KhataProvider(
    serviceFor: (id) => KhataService(companyId: id, firestore: db),
  );

  late final billing = FakeBilling(
    bills,
    databaseService: DatabaseService.on(db, companyId: 'c1'),
  );

  /// Goods that are tied up for somebody.
  late final slips = SlipService(companyId: 'c1', firestore: db);

  /// The pages that were opened from here, and with what.
  final opened = <(String?, Object?)>[];

  DocumentReference<Map<String, dynamic>> get company =>
      db.collection('companies').doc('c1');

  Future<List<Map<String, dynamic>>> stored(String name) async => [
    for (final d in (await company.collection(name).get()).docs) d.data(),
  ];

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double textScale = 1,
    ThemeMode theme = ThemeMode.light,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await company.set({
      'counts': {'invoices': 0},
    });
    for (final p in products.items) {
      await company.collection('products').doc(p.id).set(p.toMap());
    }
    for (final bill in bills) {
      await company.collection('invoices').doc(bill.id).set(bill.toMap());
    }
    await sync.bind(companyId: 'c1', userId: user.uid, userName: user.name);
    khatas
      ..attach(sync)
      ..initialize(companyId: 'c1', userId: user.uid, userName: user.name);

    products.read = (id) async {
      final now = await company.collection('products').doc(id).get();
      return now.exists ? ProductModel.fromMap(now.data()!, id) : null;
    };

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<StockProvider>(
            create: (_) => _Holds(company.collection('stockHolds')),
          ),
          ChangeNotifierProvider<SalesOrderProvider>(
            create: (_) => _NoOrders(),
          ),
          ChangeNotifierProvider<SlipProvider>(
            create: (_) => SlipProvider(serviceFor: (_) => slips)..bind('c1'),
          ),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Workspace(places),
          ),
          ChangeNotifierProvider<RegisterSessionProvider>(
            create: (_) => _Shifts(),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillingSettings(settings),
          ),
          ChangeNotifierProvider<BillingProvider>.value(value: billing),
          ChangeNotifierProvider<CustomerProvider>(
            create: (_) => FakeCustomers(customers),
          ),
          ChangeNotifierProvider(create: (_) => FavoritesProvider()),
          ChangeNotifierProvider<PriceListProvider>.value(value: prices),
          ChangeNotifierProvider<PosSyncProvider>.value(value: sync),
          ChangeNotifierProvider<KhataProvider>.value(value: khatas),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: theme,
          home: const FastPosScreen(),
          onGenerateRoute: (route) {
            opened.add((route.name, route.arguments));
            return MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('another page')),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}
