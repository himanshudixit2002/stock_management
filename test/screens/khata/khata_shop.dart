import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/shop_day_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';

import '../../helpers/open_shift.dart';
import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';

/// Sixty letters, as some firms are really called.
const longName =
    'Shree Ganesh Wholesale Traders & Distributors Private Limited';

final _made = DateTime(2025, 1, 1);

/// So many days ago, at [hour].
DateTime ago(int days, [int hour = 11]) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days, hour);
}

CustomerModel person(
  String id,
  String name, {
  String phone = '9811100001',
  String address = '',
  double creditLimit = 0,
  bool creditHold = false,
}) => CustomerModel(
  id: id,
  name: name,
  phone: phone,
  address: address,
  creditLimit: creditLimit,
  creditHold: creditHold,
  createdAt: _made,
  updatedAt: _made,
);

InvoiceModel sale(
  String id,
  double total, {
  String customer = 'sharma',
  String name = 'Sharma ji',
  required int daysAgo,
  int? dueIn,
  double paid = 0,
  InvoiceType type = InvoiceType.sales,
  List<(String, int)> goods = const [('Rice', 2), ('Oil', 1)],
}) {
  final day = ago(daysAgo);
  final supplier = type == InvoiceType.purchase;
  return InvoiceModel(
    id: id,
    invoiceNumber: 'INV-$id',
    invoiceType: type,
    customerId: supplier ? '' : customer,
    customerName: supplier ? '' : name,
    vendorId: supplier ? customer : '',
    vendorName: supplier ? name : '',
    status: paid <= 0
        ? InvoiceStatus.sent
        : paid >= total
        ? InvoiceStatus.paid
        : InvoiceStatus.partiallyPaid,
    items: [
      for (final (what, many) in goods)
        InvoiceItem(
          productId: '',
          productName: what,
          quantity: many,
          unitPrice: total / goods.length / many,
        ),
    ],
    grandTotal: total,
    amountPaid: paid,
    amountDue: total - paid,
    payments: [
      if (paid > 0)
        PaymentRecord(id: 'p$id', amount: paid, date: day, method: 'cash'),
    ],
    invoiceDate: day,
    dueDate: ago(daysAgo - (dueIn ?? 0)),
    createdAt: day,
    updatedAt: day,
  );
}

UserModel helper(Map<String, bool> permissions) => UserModel(
  uid: 'raju',
  name: 'Raju',
  email: 'raju@shop.test',
  role: 'staff',
  roleId: 'staff',
  companyId: 'c1',
  createdAt: _made,
  permissions: permissions,
);

/// Somebody with a role as the app makes it for every shop.
UserModel withRole(String id) => helper(
  RoleModel.defaultRoles('c1').firstWhere((r) => r.id == id).permissions,
);

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class _Customers extends CustomerProvider {
  _Customers(this.shop);
  final KhataShop shop;
  List<CustomerModel> get list => shop.people;
  @override
  List<CustomerModel> get customers => list;
  @override
  List<CustomerModel> get activeCustomers => [
    for (final c in list)
      if (c.isActive) c,
  ];
  @override
  Future<bool> setHidden(String id, {required bool hidden}) async {
    shop.people = [
      for (final c in list) c.id == id ? c.copyWith(isActive: !hidden) : c,
    ];
    notifyListeners();
    return true;
  }

  @override
  CustomerModel? getCustomerById(String id) =>
      list.where((c) => c.id == id).firstOrNull;
}

class _Vendors extends VendorProvider {
  _Vendors(this.list);
  final List<VendorModel> list;
  @override
  List<VendorModel> get vendors => list;
  @override
  VendorModel? getVendorById(String id) =>
      list.where((v) => v.id == id).firstOrNull;
}

class _Settings extends BillingSettingsProvider {
  _Settings(this.mine);
  final BillingSettings mine;
  @override
  BillingSettings get settings => mine;
  @override
  bool get billingEnabled => mine.billingEnabled;
  @override
  bool get isInitialized => true;
}

class _Orders extends SalesOrderProvider {
  @override
  List<SalesOrderModel> get orders => const [];
}

class _Workspace extends SettingsProvider {
  @override
  String get companyId => 'c1';
}

/// A shop whose khatas are real: what a page writes goes into a pretended
/// database, and the page hears of it from there, as in the app.
class KhataShop {
  KhataShop({
    UserModel? user,
    this.people = const [],
    this.settings = const BillingSettings(
      billingEnabled: true,
      businessName: 'Verma Kirana',
      upiId: 'verma@upi',
    ),
  }) : user = user ?? testOwner();

  final UserModel user;
  List<CustomerModel> people;
  List<VendorModel> suppliers = const [];

  /// The shift that is open at the counter.
  RegisterSessionModel? shift;
  final BillingSettings settings;

  final store = ExactFirestore();
  final queue = OfflineQueueService();
  late final database = DatabaseService.on(store, companyId: 'c1');
  late final bills = BillingProvider(databaseService: database);
  late final sync = PosSyncProvider(
    queue: queue,
    serviceFor: (id) => CounterSaleService(
      companyId: id,
      firestore: store,
      plan: const CompanyPlan(),
    ),
  );
  late final khatas = KhataProvider(
    queue: queue,
    serviceFor: (id) => KhataService(companyId: id, firestore: store),
  );

  /// Pages that were opened from the one under test.
  final opened = <(String, Object?)>[];

  CollectionReference<Map<String, dynamic>> of(String name) =>
      store.collection('companies').doc('c1').collection(name);

  Future<void> has(List<InvoiceModel> papers) async {
    for (final bill in papers) {
      await of('invoices').doc(bill.id).set(bill.toMap());
    }
  }

  Future<Map<String, dynamic>> read(String collection, String id) async =>
      (await of(collection).doc(id).get()).data() ?? const {};

  var _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    SharedPreferences.setMockInitialValues({
      'whatsapp_share_language': 'english',
    });
    await store.collection('companies').doc('c1').set({'companyName': 'Shop'});
    khatas.attach(sync);
    await sync.bind(companyId: 'c1', userId: user.uid, userName: user.name);
    khatas.initialize(companyId: 'c1', userId: user.uid, userName: user.name);
    bills.initialize(companyId: 'c1');
  }

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    double width = 390,
    double height = 844,
    double text = 1,
    bool dark = false,
    bool still = true,
    // Stands in the place of the app and of [page], with the same shop.
    Widget? app,
  }) async {
    await start();
    tester.view.physicalSize = Size(width, height);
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
            create: (_) => _Vendors(suppliers),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _Settings(settings),
          ),
          ChangeNotifierProvider<SettingsProvider>(create: (_) => _Workspace()),
          ChangeNotifierProvider<SalesOrderProvider>(create: (_) => _Orders()),
          ChangeNotifierProvider<ProductProvider>(
            create: (_) => ProductProvider(),
          ),
          ChangeNotifierProvider<ShopDayProvider>(
            create: (_) => OneShift(() => shift),
          ),
          ChangeNotifierProvider<BillingProvider>.value(value: bills),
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
                    builder: (_) => page,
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
    app == null ? await tester.pumpAndSettle() : await tester.pump();
  }
}
