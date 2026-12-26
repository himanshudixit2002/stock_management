import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/app_notification_model.dart';
import 'package:stock_management/models/audit_log_model.dart';
import 'package:stock_management/models/batch_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/models/workspace_member_model.dart';
import 'package:stock_management/providers/audit_log_provider.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/batch_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/notification_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/role_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/key_service.dart';
import 'package:stock_management/services/notification_engine.dart';

import '../../helpers/firebase_test_setup.dart';

/// Sixty letters, as some firms are really called.
const longName =
    'Shree Ganesh Wholesale Traders & Distributors Private Limited';

final _made = DateTime(2026, 10, 25);

/// So many hours and minutes ago, but never on another day than [daysAgo].
DateTime ago(int daysAgo, [int hour = 9, int minute = 5]) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - daysAgo, hour, minute);
}

ProductModel goods(
  String id,
  String name, {
  int left = 40,
  int limit = 10,
  String kind = 'Beverages',
  String vendor = '',
}) => ProductModel(
  id: id,
  name: name,
  categoryId: kind,
  categoryName: kind,
  quantity: left,
  locationQuantities: {'Main': left},
  lowStockThreshold: limit,
  sellingPrice: 100,
  costPrice: 70,
  barcode: '890$id',
  preferredVendorId: vendor,
  createdAt: _made,
  updatedAt: _made,
);

CustomerModel customer(
  String id,
  String name, {
  String company = '',
  String phone = '9811100003',
  double spent = 0,
  int orders = 0,
  bool active = true,
}) => CustomerModel(
  id: id,
  name: name,
  company: company,
  phone: phone,
  totalSpent: spent,
  totalOrders: orders,
  isActive: active,
  createdAt: _made,
  updatedAt: _made,
);

InvoiceModel bill(
  String id, {
  String customer = '',
  String vendor = '',
  required double total,
  double paid = 0,
  InvoiceStatus status = InvoiceStatus.sent,
}) => InvoiceModel(
  id: id,
  invoiceNumber: '${vendor.isEmpty ? 'INV' : 'PUR'}-$id',
  invoiceType: vendor.isEmpty ? InvoiceType.sales : InvoiceType.purchase,
  customerId: customer,
  vendorId: vendor,
  customerName: customer,
  vendorName: vendor,
  status: status,
  grandTotal: total,
  amountPaid: paid,
  amountDue: total - paid,
  invoiceDate: ago(3),
  dueDate: ago(-20),
  createdAt: ago(3),
  updatedAt: ago(3),
);

/// Not signed in anywhere: it answers from what the shop below holds.
class PeopleAuth extends AuthProvider {
  PeopleAuth(this.user);

  UserModel user;
  List<UserModel> staff = [];
  List<WorkspaceMember> elsewhere = [];
  Map<String, String> codes = {'c1': 'DEMO42'};

  /// The shops this account opened itself.
  Set<String> opened = {'c1'};

  /// Nobody answers whose the shops are.
  bool whoseIsUnknown = false;

  /// How many times somebody started listening to the staff.
  int staffAsked = 0;
  bool staffFails = false;
  final calls = <String>[];

  @override
  UserModel? get currentUser => user;

  final _staffNow = StreamController<List<UserModel>>.broadcast();

  @override
  Stream<List<UserModel>> getAllUsers() {
    staffAsked++;
    return staffFails ? Stream.error(Exception('no internet')) : _goesOn(staff);
  }

  Stream<List<UserModel>> _goesOn(List<UserModel> first) async* {
    yield first;
    yield* _staffNow.stream;
  }

  @override
  Stream<List<WorkspaceMember>> getWorkspaceMembers() =>
      Stream.value(elsewhere);

  @override
  Future<({Map<String, String> joinCodes, Set<String> creatorCompanyIds})>
  getCompanySwitcherMeta(Iterable<String> companyIds) async => whoseIsUnknown
      ? throw Exception('no internet')
      : (joinCodes: codes, creatorCompanyIds: opened);

  @override
  Future<String?> generateInviteCode({
    String roleId = RoleModel.staffRoleId,
    RoleModel? newRole,
    String? ownPassword,
  }) async {
    calls.add(
      'invite $roleId${newRole == null ? '' : ', a new role'}'
      '${ownPassword == null ? '' : ', said $ownPassword'}',
    );
    return 'WMQ8W4';
  }

  /// The keys that are out, by whose they are.
  Map<String, HelperKey> keys = {};

  /// Why the next thing is refused.
  String? noKey;

  @override
  String? get errorMessage => noKey;

  @override
  void clearError() => noKey = null;

  @override
  Future<HelperKey?> giveKey({
    required String name,
    required String roleId,
    String roleName = '',
    RoleModel? newRole,
    String? ownPassword,
  }) async {
    calls.add(
      'key $name $roleId${newRole == null ? '' : ', a new role'}'
      '${ownPassword == null ? '' : ', said $ownPassword'}',
    );
    if (noKey != null) return null;
    return keys['new'] = HelperKey(
      uid: 'new',
      number: 'KX7M2QPA',
      digits: '471902',
      name: name,
    );
  }

  @override
  Future<({HelperKey? key, bool loaded})> keyOf(String uid) async =>
      (key: keys[uid], loaded: true);

  @override
  Future<HelperKey?> newDigits(HelperKey key) async {
    calls.add('digits ${key.uid}');
    return HelperKey(
      uid: key.uid,
      number: key.number,
      digits: '208331',
      name: key.name,
    );
  }

  @override
  Future<bool> updateProfile({String? name, String? phone}) async {
    calls.add('name $name');
    user = user.copyWith(name: name);
    notifyListeners();
    return true;
  }

  @override
  Future<bool> changePassword(String current, String next) async {
    calls.add('password $current $next');
    return true;
  }

  @override
  Future<bool> giveJob({
    required String uid,
    required String name,
    required String roleId,
    String roleName = '',
    RoleModel? newRole,
    Map<String, bool> special = const {},
    String? ownPassword,
  }) async {
    calls.add(
      'role $uid $roleId${special.isEmpty ? '' : ' $special'}'
      '${newRole == null ? '' : ', a new role'}'
      '${ownPassword == null ? '' : ', said $ownPassword'}',
    );
    return noKey == null;
  }

  @override
  Future<bool> changeRights({
    required String uid,
    required String name,
    required Map<String, bool> changes,
    String? ownPassword,
  }) async {
    calls.add(
      'rights $uid $changes'
      '${ownPassword == null ? '' : ', said $ownPassword'}',
    );
    return noKey == null;
  }

  @override
  Future<bool> changeRole({
    required String roleId,
    required String name,
    String? newName,
    String? description,
    Map<String, bool> changes = const {},
    String? ownPassword,
  }) async {
    calls.add(
      'change $roleId ${newName ?? '-'} $changes'
      '${ownPassword == null ? '' : ', said $ownPassword'}',
    );
    return noKey == null;
  }

  /// Who has a role, by its id.
  Map<String, List<String>> withRole = {};

  @override
  Future<List<String>?> peopleWith(String roleId) async =>
      withRole[roleId] ?? [];

  @override
  Future<bool> deleteRole({
    required String roleId,
    required String name,
    required String moveTo,
  }) async {
    calls.add('delete $roleId, $moveTo instead');
    return true;
  }

  Removal removal = Removal.done;

  @override
  Future<Removal> removeMember({
    required String uid,
    String name = '',
    String email = '',
  }) async {
    calls.add('remove $uid');
    if (removal != Removal.failed) {
      staff = [
        for (final user in staff)
          if (user.uid != uid) user,
      ];
      _staffNow.add(staff);
      // As the database: the page hears it before the answer is here.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return removal;
  }

  Hiring hiring = Hiring.done;

  @override
  Future<Hiring> addStaffUser({
    required String name,
    required String email,
    required String password,
    required String adminPassword,
    String roleId = '',
    RoleModel? newRole,
  }) async {
    calls.add('add $name $email $roleId');
    return hiring;
  }
}

class PeopleCustomers extends CustomerProvider {
  PeopleCustomers(this.list);
  List<CustomerModel> list;
  final saved = <CustomerModel>[];
  final deleted = <String>[];

  @override
  List<CustomerModel> get customers => list;
  @override
  CustomerModel? getCustomerById(String id) =>
      list.where((c) => c.id == id).firstOrNull;
  @override
  Future<CustomerModel?> addCustomer(CustomerModel customer) async {
    saved.add(customer);
    return customer.copyWith(id: 'new');
  }

  @override
  Future<bool> updateCustomer(CustomerModel customer) async {
    saved.add(customer);
    return true;
  }

  @override
  Future<bool> deleteCustomer(String id) async {
    deleted.add(id);
    return true;
  }
}

class PeopleVendors extends VendorProvider {
  PeopleVendors(this.list, this.history);
  List<VendorModel> list;
  List<StockTransactionModel> history;
  final saved = <VendorModel>[];

  @override
  List<VendorModel> get vendors => list;
  @override
  VendorModel? getVendorById(String id) =>
      list.where((v) => v.id == id).firstOrNull;
  final deleted = <String>[];
  @override
  Future<bool> deleteVendor(String vendorId) async {
    deleted.add(vendorId);
    return true;
  }

  @override
  Future<bool> setHidden(String id, {required bool hidden}) async {
    list = [
      for (final v in list) v.id == id ? v.copyWith(isActive: !hidden) : v,
    ];
    notifyListeners();
    return true;
  }

  @override
  Future<VendorModel?> addVendor(VendorModel vendor) async {
    saved.add(vendor);
    return vendor.copyWith(id: 'new');
  }
}

class PeopleProducts extends ProductProvider {
  PeopleProducts(List<ProductModel> items) {
    debugLoad(items);
  }
  @override
  Future<void> loadAnalytics({bool force = false}) async {}
}

class _Stock extends StockProvider {
  _Stock(this.rows);
  final List<StockTransactionModel> rows;
  @override
  List<StockTransactionModel> get allTransactions => rows;
}

class _Bills extends BillingProvider {
  _Bills(this.bills);
  final List<InvoiceModel> bills;
  @override
  List<InvoiceModel> get invoices => bills;
  @override
  List<InvoiceModel> invoicesForCustomer(String customerId) =>
      bills.where((i) => i.customerId == customerId && i.isSales).toList();
  @override
  List<InvoiceModel> invoicesForVendor(String vendorId) =>
      bills.where((i) => i.vendorId == vendorId && i.isPurchase).toList();
}

class _BillSettings extends BillingSettingsProvider {
  @override
  bool get billingEnabled => true;
  @override
  bool get isInitialized => true;
}

class _Orders extends SalesOrderProvider {
  _Orders(this.list);
  final List<SalesOrderModel> list;
  @override
  List<SalesOrderModel> get orders => list;
}

class _Settings extends SettingsProvider {
  @override
  String get companyId => 'c1';
}

class PeopleRoles extends RoleProvider {
  final list = [
    ...RoleModel.defaultRoles('c1'),
    RoleModel(
      id: 'cashier',
      name: 'Cashier at the counter near the main door of the shop',
      description: 'Sells at the counter and counts the money in the drawer.',
      permissions: const {AppPermissions.viewProducts: true},
      companyId: 'c1',
      createdAt: _made,
      updatedAt: _made,
    ),
  ];
  @override
  List<RoleModel> get roles => list;
  @override
  RoleModel? getRoleById(String roleId) =>
      list.where((r) => r.id == roleId).firstOrNull;

  /// The jobs that were made.
  final made = <RoleModel>[];

  @override
  Future<bool> addRole(RoleModel role) async {
    made.add(role);
    return true;
  }

  @override
  Future<RoleModel?> duplicateRole(RoleModel source, String newName) async {
    final copy = source.copyWith(id: 'copy', name: newName, isSystem: false);
    made.add(copy);
    list.add(copy);
    return copy;
  }
}

class PeopleAlerts extends NotificationProvider {
  PeopleAlerts(this.list);
  List<AppNotificationModel> list;
  final read = <String>[];
  final deleted = <String>[];

  @override
  List<AppNotificationModel> get notifications => list;
  @override
  int get unreadCount => list.where((n) => !n.isRead).length;
  @override
  List<String> get presentTypes => {for (final n in list) n.type}.toList();
  @override
  Map<String, int> get unreadByType => {
    for (final type in presentTypes)
      type: list.where((n) => n.type == type && !n.isRead).length,
  };
  @override
  List<AppNotificationModel> filtered({
    String? type,
    bool unreadOnly = false,
  }) => [
    for (final n in list)
      if ((type == null || n.type == type) && !(unreadOnly && n.isRead)) n,
  ];
  @override
  Future<void> markRead(String id) async => read.add(id);
  @override
  Future<bool> delete(String id) async {
    deleted.add(id);
    list = [
      for (final n in list)
        if (n.id != id) n,
    ];
    notifyListeners();
    return true;
  }
}

class _Batches extends BatchProvider {
  @override
  List<BatchModel> get batches => const [];
}

class _PurchaseOrders extends PurchaseOrderProvider {
  @override
  List<PurchaseOrderModel> get orders => const [];
}

/// The shop's log, which can fail to come.
class PretendLog extends Fake implements DatabaseService {
  PretendLog(this.entries);

  List<AuditLogModel> entries;
  bool fails = false;

  /// For which shops it was asked, once for each time.
  final asked = <String>[];
  String _companyId = '';

  @override
  void setCompanyId(String companyId) => _companyId = companyId;

  @override
  Stream<List<AuditLogModel>> getAuditLogs({int limit = 200}) {
    asked.add(_companyId);
    return fails
        ? Stream.error(Exception('no internet'))
        : Stream.value(entries);
  }
}

AuditLogModel logged(
  String action,
  String kind,
  String name, {
  int daysAgo = 0,
  String by = 'Asha Kulkarni',
  Map<String, dynamic> changes = const {},
}) => AuditLogModel(
  id: '$action$name',
  action: action,
  entityType: kind,
  entityId: name,
  entityName: name,
  userName: by,
  changes: changes,
  timestamp: ago(daysAgo),
);

AppNotificationModel alert(
  String id,
  String type,
  String title, {
  String message = '',
  String about = '',
  String aboutId = '',
  bool read = false,
  int daysAgo = 0,
  AlertSeverity severity = AlertSeverity.warning,
}) => AppNotificationModel(
  id: id,
  type: type,
  title: title,
  message: message,
  entityType: about,
  entityId: aboutId,
  isRead: read,
  severity: severity,
  timestamp: ago(daysAgo),
);

/// The pages about people, on a pretend shop with ordinary, very long and
/// missing data.
class PeopleShop {
  PeopleShop({UserModel? user}) : auth = PeopleAuth(user ?? testOwner()) {
    auth.staff = [
      auth.user,
      _person('u2', 'Ravi Menon', 'staff'),
      _person('u3', longName, 'cashier', email: 'a.very.long.address@$_mail'),
      _person('u4', '', 'gone', email: ''),
    ];
    auth.elsewhere = const [
      WorkspaceMember(uid: 'u5', name: 'Sunita Pawar', email: 's@demo.test'),
    ];
  }

  static const _mail = 'shree-ganesh-wholesale-traders.example.test';

  static UserModel _person(
    String uid,
    String name,
    String role, {
    String? email,
  }) => UserModel(
    uid: uid,
    name: name,
    email: email ?? '$uid@demo.test',
    role: 'staff',
    roleId: role,
    companyId: 'c1',
    companyName: 'My Shop',
    createdAt: _made,
    permissions: uid == 'u2'
        ? const {AppPermissions.adjustStock: true}
        : const {},
  );

  final PeopleAuth auth;
  final roles = PeopleRoles();
  final log = PretendLog([
    logged(
      'stock_in',
      'Product',
      'Masala Chai 250g',
      changes: {'quantityChange': 24, 'location': 'Main', 'vendorName': ''},
    ),
    logged(
      'counter_sale',
      'Invoice',
      'INV-0051',
      by: '',
      changes: {'number': 'INV-0051', 'total': 708, 'items': 3, 'soldBy': ''},
    ),
    logged(
      'transfer_dispatch',
      'TransferOrder',
      longName,
      daysAgo: 1,
      by: longName,
      changes: {'units': 40, 'lines': 2, 'route': '$longName to Main'},
    ),
    logged(
      'unit_conversion_added',
      'Settings',
      '',
      daysAgo: 9,
      changes: {'conversion': '1 box = 24 pcs', 'scope': 'Snacks'},
    ),
  ]);
  late final audit = AuditLogProvider(database: log);

  final products = PeopleProducts([
    goods('chai', 'Masala Chai 250g', vendor: 'v1'),
    goods('coffee', 'Filter Coffee 500g', left: 4, vendor: 'v1'),
    goods('mango', 'Mango Drink 1L', left: 0, limit: 12, vendor: 'v1'),
    goods(
      'long',
      'Extra Long Product Name For Layout Testing Premium Assorted Dry Fruit '
          'Gift Box 1kg',
      left: 128200,
      kind: '',
      vendor: 'v2',
    ),
  ]);

  final customers = PeopleCustomers([
    CustomerModel(
      id: 'c1',
      name: 'Cafe Aroma',
      company: 'cafe aroma ',
      phone: '9811100003',
      email: 'orders@cafe.test',
      address: 'FC Road, Shivajinagar, Pune 411005',
      gstin: '27ABCFA1234F1Z0',
      state: '27',
      totalSpent: 15117.28,
      totalOrders: 1,
      createdAt: _made,
      updatedAt: _made,
    ),
    CustomerModel(
      id: 'c2',
      name: longName,
      company: 'Shree Ganesh Tea Stall And General Provision Stores Group',
      phone: '9811100002',
      email: 'a.very.long.address@$_mail',
      address: '$longName, Shop 14, Second Floor, Old Market Road, Nagpur',
      notes: 'Pays on the first of the month. Wants the bill on WhatsApp.',
      totalSpent: 123456789.5,
      totalOrders: 1234,
      isActive: false,
      createdAt: _made,
      updatedAt: _made,
    ),
    customer('c3', '', phone: ''),
  ]);

  final bills = [
    bill('0051', customer: 'c1', total: 2708, paid: 2708).paidUp,
    bill('0003', customer: 'c1', total: 1411.28),
    bill('0004', customer: 'c2', total: 98765432.1),
    bill('0008', vendor: 'v1', total: 8537.4),
    bill('0009', vendor: 'v2', total: 98765432.1),
  ];

  late final orders = [
    SalesOrderModel(
      id: 'so1abcdef',
      customerId: 'c1',
      status: SOStatus.confirmed,
      items: [
        SOItem(productId: 'coffee', productName: 'Coffee 500g', quantity: 2),
        SOItem(productId: 'chai', productName: 'Chai 250g', quantity: 1),
        SOItem(productId: 'x', productName: 'Soap', quantity: 1),
      ],
      totalAmount: 3474,
      createdAt: ago(1),
      updatedAt: ago(1),
    ),
    SalesOrderModel(
      id: 'so2abcdef',
      customerId: 'c2',
      items: [SOItem(productId: 'long', productName: longName, quantity: 1)],
      totalAmount: 98765432.1,
      createdAt: ago(1),
      updatedAt: ago(1),
    ),
  ];

  static final history = [
    for (final (vendor, id, name, type, many) in const [
      ('v1', 'chai', 'Masala Chai 250g', TransactionType.stockIn, 24),
      ('v1', 'chai', 'Masala Chai 250g', TransactionType.stockOut, 2),
      ('v2', 'long', longName, TransactionType.stockIn, 128200),
    ])
      StockTransactionModel(
        id: '$vendor$id${type.name}',
        productId: id,
        productName: name,
        type: type,
        quantity: many,
        userId: 'u1',
        vendorId: vendor,
        date: ago(1),
      ),
  ];

  final vendors = PeopleVendors([
    VendorModel(
      id: 'v1',
      name: 'Konkan Foods',
      contactName: 'Imran Qureshi',
      phone: '9820022222',
      leadTimeDays: 1,
      rating: 3,
      createdAt: _made,
      updatedAt: _made,
    ),
    VendorModel(
      id: 'v2',
      name: longName,
      contactName: longName,
      phone: '9820022223',
      email: 'a.very.long.address@$_mail',
      address: '$longName, Shop 14, Second Floor, Old Market Road, Nagpur',
      notes: 'Send the order before 4 pm.',
      leadTimeDays: 120,
      rating: 5,
      isActive: false,
      createdAt: _made,
      updatedAt: _made,
    ),
    VendorModel(id: 'v3', name: '', createdAt: _made, updatedAt: _made),
  ], history);

  final alerts = PeopleAlerts([
    alert(
      'n1',
      AlertType.lowStock,
      '$longName is running low',
      message: '4 pcs left · limit 5',
      about: 'product',
      aboutId: 'coffee',
    ),
    alert(
      'n2',
      AlertType.outOfStock,
      'Mango Drink 1L is out of stock',
      message: 'No stock to sell or send.',
      about: 'product',
      aboutId: 'mango',
      severity: AlertSeverity.critical,
    ),
    alert(
      'n3',
      AlertType.invoiceOverdue,
      'INV-0003 is 12 days late',
      message: '$longName owes ₹98,76,54,321.00',
      about: 'invoice',
      aboutId: '0003',
      daysAgo: 1,
    ),
    alert('n4', 'register', 'Main counter closed', read: true, daysAgo: 1),
  ]);

  /// Routes opened, with what was handed over.
  final opened = <(String, Object?)>[];

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    double width = 390,
    double height = 800,
    double text = 1,
    bool dark = false,
    // Stands in the place of the app and of [page], with the same shop.
    Widget? app,
    // What lies on the device.
    Map<String, Object> stored = const {},
    // Without it the first picture is there, and no time has gone by.
    bool settles = true,
  }) async {
    SharedPreferences.setMockInitialValues(stored);
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        // A new tree for every page shown in the same test.
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<RoleProvider>.value(value: roles),
          ChangeNotifierProvider<AuditLogProvider>.value(value: audit),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<CustomerProvider>.value(value: customers),
          ChangeNotifierProvider<VendorProvider>.value(value: vendors),
          ChangeNotifierProvider<NotificationProvider>.value(value: alerts),
          ChangeNotifierProvider<StockProvider>(create: (_) => _Stock(history)),
          ChangeNotifierProvider<BillingProvider>(create: (_) => _Bills(bills)),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillSettings(),
          ),
          ChangeNotifierProvider<SalesOrderProvider>(
            create: (_) => _Orders(orders),
          ),
          ChangeNotifierProvider<SettingsProvider>(create: (_) => _Settings()),
          ChangeNotifierProvider<BatchProvider>(create: (_) => _Batches()),
          ChangeNotifierProvider<PurchaseOrderProvider>(
            create: (_) => _PurchaseOrders(),
          ),
        ],
        child:
            app ??
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(text),
                  disableAnimations: true,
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
    settles ? await tester.pumpAndSettle() : await tester.pump();
  }
}

extension on InvoiceModel {
  InvoiceModel get paidUp => copyWith(status: InvoiceStatus.paid, amountDue: 0);
}
