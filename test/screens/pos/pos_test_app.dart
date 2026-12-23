import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/favorites_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/register_session_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/screens/pos/fast_pos_screen.dart';
import 'package:stock_management/services/counter_sale_service.dart';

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

class _Billing extends BillingProvider {
  _Billing(this.bills);
  final List<InvoiceModel> bills;
  @override
  List<InvoiceModel> get invoices => bills;
}

class _Customers extends CustomerProvider {
  _Customers(this.people);
  final List<CustomerModel> people;
  @override
  List<CustomerModel> get activeCustomers => people;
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

/// The counter on a fake workspace, with everything a sale writes to in [db].
class PosTestApp {
  PosTestApp({
    List<ProductModel>? products,
    this.settings = const BillingSettings(),
    this.places = const ['Main'],
    this.bills = const [],
    this.customers = const [],
    UserModel? user,
  }) : products = FakeProducts(products ?? posProducts),
       user = user ?? testOwner();

  final FakeProducts products;
  final BillingSettings settings;
  final List<String> places;
  final List<InvoiceModel> bills;
  final List<CustomerModel> customers;
  final UserModel user;
  final db = FakeFirebaseFirestore();
  late final sync = PosSyncProvider(
    serviceFor: (id) => CounterSaleService(companyId: id, firestore: db),
  );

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
    await sync.bind(companyId: 'c1', userId: user.uid, userName: user.name);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Workspace(places),
          ),
          ChangeNotifierProvider<RegisterSessionProvider>(
            create: (_) => _Shifts(),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillingSettings(settings),
          ),
          ChangeNotifierProvider<BillingProvider>(
            create: (_) => _Billing(bills),
          ),
          ChangeNotifierProvider<CustomerProvider>(
            create: (_) => _Customers(customers),
          ),
          ChangeNotifierProvider(create: (_) => FavoritesProvider()),
          ChangeNotifierProvider(create: (_) => PriceListProvider()),
          ChangeNotifierProvider<PosSyncProvider>.value(value: sync),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: theme,
          home: const FastPosScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}
