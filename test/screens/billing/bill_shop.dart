import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/quotation_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/quotation_provider.dart';
import 'package:stock_management/providers/return_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/shop_day_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/services/slip_service.dart';

import '../../helpers/open_shift.dart';
import '../../helpers/book_shop.dart';
import '../../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
  @override
  String get askOwner => 'Ask Ramesh';
}

class _Settings extends SettingsProvider {
  _Settings(this.places);
  final List<String> places;
  @override
  String get companyId => 'c1';
  @override
  List<String> get locations => places;
  @override
  String get mainPlace => places.first;
}

class _Bills extends BillingSettingsProvider {
  _Bills(this.shop);
  final BillShop shop;
  @override
  BillingSettings get settings => shop.settings;
  @override
  bool get billingEnabled => true;
}

class _Customers extends CustomerProvider {
  _Customers(this.shop);
  final BillShop shop;
  @override
  List<CustomerModel> get customers => shop.people;
  @override
  List<CustomerModel> get activeCustomers => shop.people;
  @override
  CustomerModel? getCustomerById(String id) =>
      shop.people.where((c) => c.id == id).firstOrNull;
  @override
  Future<CustomerModel?> addCustomer(CustomerModel customer) async {
    final added = customer.copyWith(id: 'new-${shop.people.length}');
    shop.people = [...shop.people, added];
    notifyListeners();
    return added;
  }

  @override
  Future<bool> updateCustomer(CustomerModel customer) async {
    shop.people = [
      for (final one in shop.people) one.id == customer.id ? customer : one,
    ];
    notifyListeners();
    return true;
  }
}

class _Stock extends StockProvider {
  _Stock(this.shop);
  final BillShop shop;
  @override
  List<StockHoldModel> get stockHolds => shop.holds;
  @override
  List<StockHoldModel> get activeHolds => shop.holds;
}

class _Quotations extends QuotationProvider {
  _Quotations(this.shop);
  final BillShop shop;
  @override
  List<QuotationModel> get quotations => shop.quotations;
  @override
  QuotationModel? byId(String id) =>
      shop.quotations.where((q) => q.id == id).firstOrNull;
}

class _Suppliers extends VendorProvider {
  _Suppliers(this.all);
  final List<VendorModel> all;
  @override
  List<VendorModel> get vendors => all;
  @override
  List<VendorModel> get activeVendors => all;
  @override
  VendorModel? getVendorById(String id) =>
      all.where((v) => v.id == id).firstOrNull;
  @override
  Map<String, VendorModel> getVendorIdMap() => {for (final v in all) v.id: v};
}

/// A shop with a counter, a godown and a pretend database. What a page writes goes
/// there, and the page hears of it from there, as in the app.
class BillShop {
  BillShop({
    UserModel? user,
    this.settings = const BillingSettings(
      businessName: 'Gupta Kirana',
      upiId: 'gupta@upi',
      enableTax: false,
      autoCreateSalesOrderForStandaloneSales: false,
    ),
    this.places = const ['Shop'],
  }) : user = user ?? testOwner();

  final UserModel user;
  BillingSettings settings;
  List<String> places;
  List<CustomerModel> people = [
    person('asha', 'Asha Stores'),
    person('mehta', 'Mehta & Sons'),
  ];
  List<StockHoldModel> holds = const [];
  List<QuotationModel> quotations = const [];
  List<VendorModel> suppliers = const [];

  /// The shift that is open at the till.
  RegisterSessionModel? shift;

  final books = BookShop();
  final queue = OfflineQueueService();
  late final products = ProductProvider(database: books.data);
  late final sync = PosSyncProvider(
    queue: queue,
    serviceFor: (_) => books.data.bills,
  );
  late final khatas = KhataProvider(
    queue: queue,
    serviceFor: (id) => KhataService(companyId: id, firestore: books.db),
  );
  late final slips = SlipService(companyId: 'c1', firestore: books.db);

  /// Pages that were opened from the one under test.
  final opened = <(String, Object?)>[];

  static final day = DateTime(2026);

  static CustomerModel person(
    String id,
    String name, {
    String phone = '9811100001',
    double limit = 0,
    bool stopped = false,
    int payDay = 0,
    String address = '',
    String state = '',
  }) => CustomerModel(
    id: id,
    name: name,
    phone: phone,
    creditLimit: limit,
    creditHold: stopped,
    payDay: payDay,
    address: address,
    state: state,
    createdAt: day,
    updatedAt: day,
  );

  /// Somebody with these rights and no others.
  static UserModel helper(Map<String, bool> permissions) => UserModel(
    uid: 'raju',
    name: 'Raju',
    email: 'raju@shop.test',
    role: 'staff',
    roleId: 'staff',
    companyId: 'c1',
    createdAt: day,
    permissions: permissions,
  );

  /// Somebody with a role as the app makes it for every shop.
  static UserModel withRole(String id) => helper(
    RoleModel.defaultRoles('c1').firstWhere((r) => r.id == id).permissions,
  );

  /// A product for sale at [price].
  Future<void> product(
    String id, {
    String? name,
    double price = 100,
    Map<String, int> at = const {'Shop': 100},
    int box = 1,
    Map<String, Object?> more = const {},
  }) => books.product(
    id,
    name: name,
    at: at,
    cost: price * .8,
    more: {
      'sellingPrice': price,
      'unitsPerPack': box,
      'packUnit': 'box',
      'updatedAt': Timestamp.fromDate(day),
      ...more,
    },
  );

  /// A bill of [ago] days before today.
  Future<InvoiceModel> sold(
    String who,
    Map<String, (int, double)> goods, {
    int ago = 3,
    String way = '',
    double? listPrice,
  }) async {
    final now = DateTime.now();
    final on = DateTime(now.year, now.month, now.day - ago, 11);
    final total = goods.values.fold(0.0, (sum, g) => sum + g.$1 * g.$2);
    final bill = InvoiceModel(
      id: '$who-$ago',
      invoiceNumber: 'INV-$ago',
      customerId: who,
      customerName: people.where((c) => c.id == who).firstOrNull?.name ?? who,
      customerPhone: '9811100001',
      status: way.isEmpty ? InvoiceStatus.sent : InvoiceStatus.paid,
      items: [
        for (final MapEntry(key: id, value: (many, price)) in goods.entries)
          InvoiceItem(
            productId: id,
            productName: id,
            quantity: many,
            unitPrice: price,
            listPrice: listPrice,
          ),
      ],
      grandTotal: total,
      amountPaid: way.isEmpty ? 0 : total,
      amountDue: way.isEmpty ? total : 0,
      payments: [
        if (way.isNotEmpty)
          PaymentRecord(id: 'p', amount: total, date: on, method: way),
      ],
      invoiceDate: on,
      dueDate: on,
      createdAt: on,
      updatedAt: on,
    );
    await books.col('invoices').doc(bill.id).set(bill.toMap());
    return bill;
  }

  Future<void> lookAtHolds() async => holds = [
    for (final doc in (await books.col('stockHolds').get()).docs)
      StockHoldModel.fromMap(doc.data(), doc.id),
  ];

  var _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    SharedPreferences.setMockInitialValues({
      'whatsapp_share_language': 'english',
    });
    khatas.attach(sync);
    await sync.bind(companyId: 'c1', userId: user.uid, userName: user.name);
    khatas.initialize(companyId: 'c1', userId: user.uid, userName: user.name);
    books.billing.initialize(companyId: 'c1');
    books.promises.initialize(companyId: 'c1');
    await products.initialize(companyId: 'c1');
  }

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
    bool still = true,
    // Stands in the place of the app and of [page], with the same shop.
    Widget? app,
  }) async {
    await tester.runAsync(start);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<CustomerProvider>(
            create: (_) => _Customers(this),
          ),
          ChangeNotifierProvider<VendorProvider>(
            create: (_) => _Suppliers(suppliers),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _Bills(this),
          ),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(places),
          ),
          ChangeNotifierProvider(create: (_) => PriceListProvider()),
          ChangeNotifierProvider<ShopDayProvider>(
            create: (_) => OneShift(() => shift),
          ),
          ChangeNotifierProvider<StockProvider>(create: (_) => _Stock(this)),
          ChangeNotifierProvider<QuotationProvider>(
            create: (_) => _Quotations(this),
          ),
          ChangeNotifierProvider<ReturnProvider>.value(value: books.returns),
          ChangeNotifierProvider<PurchaseOrderProvider>.value(
            value: books.orders,
          ),
          ChangeNotifierProvider<SalesOrderProvider>.value(
            value: books.promises,
          ),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<BillingProvider>.value(value: books.billing),
          ChangeNotifierProvider<PosSyncProvider>.value(value: sync),
          ChangeNotifierProvider<KhataProvider>.value(value: khatas),
        ],
        child:
            app ??
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(text),
                  disableAnimations: still,
                ),
                child: child!,
              ),
              onGenerateRoute: (route) {
                if (route.name == '/') {
                  return MaterialPageRoute<void>(
                    settings: route,
                    builder: (context) => Scaffold(
                      body: Center(
                        child: TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(builder: (_) => page),
                          ),
                          child: const Text('open the page'),
                        ),
                      ),
                    ),
                  );
                }
                opened.add((route.name!, route.arguments));
                return MaterialPageRoute<void>(
                  settings: route,
                  builder: (_) => const Scaffold(body: Text('another page')),
                );
              },
            ),
      ),
    );
    if (app != null) return tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.text('open the page'));
    await tester.pumpAndSettle();
  }

  /// The bills there are, the newest last.
  Future<List<InvoiceModel>> bills() async => [
    for (final doc in (await books.col('invoices').get()).docs)
      InvoiceModel.fromMap(doc.data(), doc.id),
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}
