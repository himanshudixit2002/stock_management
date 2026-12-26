import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/app_notification_model.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/day_closing_model.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/batch_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/expense_provider.dart';
import 'package:stock_management/providers/favorites_provider.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/providers/notification_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/register_session_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/shop_day_provider.dart';
import 'package:stock_management/services/drawer_service.dart' show OpenShift;
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/register_tally_service.dart';
import 'package:stock_management/utils/hidden_amounts.dart';
import 'package:stock_management/utils/shop_clock.dart';

import '../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
  @override
  Stream<List<UserModel>> getAllUsers() => Stream.value([user]);
}

class _Settings extends SettingsProvider {
  _Settings(this.shop);
  final DayShop shop;
  @override
  String get companyId => 'c1';
  @override
  List<String> get locations => shop.places;
  @override
  Set<String> get hiddenFeatures => shop.hidden;
}

class _BillSettings extends BillingSettingsProvider {
  @override
  BillingSettings get settings =>
      const BillingSettings(businessName: 'Gupta Kirana', taxInclusive: true);
  @override
  bool get isInitialized => true;
  @override
  bool get billingEnabled => true;
}

class _Parcels extends TransferOrderProvider {
  _Parcels(this.shop);
  final DayShop shop;
  @override
  List<TransferOrderModel> get orders => shop.parcels;
}

class DayBills extends BillingProvider {
  DayBills(this.shop);
  final DayShop shop;
  @override
  List<InvoiceModel> get invoices => shop.bills;
  @override
  bool get isLoading => false;
  @override
  bool get hasLoaded => shop.billsHaveCome;
  void tell() => notifyListeners();
}

class _Stock extends StockProvider {
  _Stock(this.shop);
  final DayShop shop;
  @override
  List<StockTransactionModel> get allTransactions => shop.moves;
  @override
  List<StockTransactionModel> get history => shop.moves;
  @override
  List<StockHoldModel> get stockHolds => shop.aside ?? const [];
  @override
  bool get knowsHolds => shop.aside != null;
}

class _Products extends ProductProvider {
  _Products(List<ProductModel> items) {
    debugLoad(items);
  }
  @override
  bool get isLoading => false;
  @override
  Future<void> loadAnalytics({bool force = false}) async {}
}

class _Expenses extends ExpenseProvider {
  _Expenses(this.shop);
  final DayShop shop;
  @override
  List<ExpenseModel> get expenses => shop.expenses;
  @override
  void initialize({required String companyId}) {}
  @override
  Future<String?> addExpense(ExpenseModel expense) async {
    shop.saved.add(expense);
    return 'new';
  }
}

class _Shifts extends RegisterSessionProvider {
  _Shifts(this.shop);
  final DayShop shop;
  @override
  List<RegisterSessionModel> get sessions => shop.shifts;
  @override
  void initialize({required String companyId}) {}
  @override
  Future<bool> closeSession({
    required RegisterSessionModel session,
    required double countedCash,
    required RegisterTally tally,
    required String userId,
    required String userName,
    Map<int, int> pad = const {},
    String notes = '',
  }) async {
    shop.saved.add(
      'shift ${session.id} closed with $countedCash of ${tally.expectedCash}',
    );
    return true;
  }
}

class DayEnds extends ShopDayProvider {
  DayEnds(this.shop);
  final DayShop shop;
  @override
  List<DrawerMove> get notes => shop.cashNotes;
  @override
  List<ExpenseModel> get knownExpenses => [
    for (final e in shop.expenses)
      if (e.fromDrawer == true) e,
  ];
  @override
  bool get knowsWhatWasPaidOut => shop.tellsWhatWasPaidOut;
  @override
  void askWhatWasPaidOut() {}
  @override
  List<DayClosing> get closings => shop.closings;
  @override
  DayClosing? closingOf(DateTime day) =>
      shop.closings.where((c) => c.day == day).firstOrNull;
  @override
  DayClosing? get lastCount =>
      shop.closings.where((c) => c.isCounted).firstOrNull;
  @override
  List<OpenShift> get openShifts => [
    for (final s in shop.shifts)
      if (s.isOpen)
        (id: s.id, counter: s.registerName, opened: s.openedAt, by: s.openedBy),
  ];
  @override
  bool get hasLoaded => true;
  @override
  void ensureLoaded({required String companyId, required bool mayRead}) {}
  @override
  String newNoteId() => '${DrawerMove.idPrefix}${shop.saved.length}';
  @override
  String newExpenseId() => 'expense${shop.saved.length}';
  @override
  Future<bool> write(DrawerMove note) async {
    shop.saved.add(note);
    shop.cashNotes = [note, ...shop.cashNotes];
    notifyListeners();
    return true;
  }

  @override
  Future<bool> takeBack(DrawerMove note) async {
    shop.cashNotes = [
      for (final n in shop.cashNotes)
        if (n.id != note.id) n,
    ];
    notifyListeners();
    return true;
  }

  @override
  Future<bool> writeExpense(ExpenseModel expense) async {
    shop.saved.add(expense);
    shop.expenses = [expense, ...shop.expenses];
    notifyListeners();
    return true;
  }

  @override
  Future<bool> closeDay(DayClosing closing) async {
    shop.saved.add(closing);
    return true;
  }

  @override
  bool knows(DateTime day) => true;

  @override
  Future<bool> writeDayNote(DateTime day, String note) async {
    shop.saved.add('${DayClosing.keyOf(day)}: $note');
    return true;
  }

  @override
  Future<bool> changeWay({
    required String billId,
    required String paymentId,
    required String way,
    required String by,
    required String byName,
  }) async {
    shop.saved.add('$billId/$paymentId is $way');
    shop.bills = [
      for (final b in shop.bills)
        b.id != billId
            ? b
            : b.copyWith(
                payments: [
                  for (final p in b.payments)
                    p.id != paymentId
                        ? p
                        : PaymentRecord(
                            id: p.id,
                            amount: p.amount,
                            date: p.date,
                            method: way,
                          ),
                ],
              ),
    ];
    notifyListeners();
    return true;
  }
}

class _Khatas extends KhataProvider {
  _Khatas(this.shop);
  final DayShop shop;
  @override
  List<ReceiptModel> get receipts => shop.slips;
  @override
  ReceiptModel? receiptById(String id) =>
      shop.slips.where((s) => s.id == id).firstOrNull;
  @override
  Iterable<KhataModel> get khatas => shop.khatas;
  @override
  KhataModel? khataOf(String partyId) =>
      shop.khatas.where((k) => k.partyId == partyId).firstOrNull;
  @override
  void remember(
    KhataParty party, {
    DateTime? askedAt,
    bool forgetAsked = false,
    DateTime? promisedOn,
    bool forgetPromise = false,
    String? language,
  }) {
    if (askedAt != null) shop.saved.add('asked ${party.name}');
  }
}

class _Sales extends SalesOrderProvider {
  _Sales(this.shop);
  final DayShop shop;
  @override
  List<SalesOrderModel> get orders => shop.toSend;
}

class _Purchases extends PurchaseOrderProvider {
  _Purchases(this.shop);
  final DayShop shop;
  @override
  List<PurchaseOrderModel> get orders => shop.toCome;
}

class _Waiting extends PosSyncProvider {
  _Waiting(this.shop);
  final DayShop shop;
  @override
  List<WaitingSale> get waiting => shop.waiting;
  @override
  int get attentionCount =>
      shop.waiting.where((sale) => sale.needsAttention).length;
}

class DayAlerts extends NotificationProvider {
  DayAlerts(this.shop);
  final DayShop shop;
  @override
  List<AppNotificationModel> get notifications => shop.alerts;
  @override
  List<AppNotificationModel> filtered({
    String? type,
    bool unreadOnly = false,
  }) => shop.alerts;
}

/// A shop on one evening, with everything the pages about the day read. Change
/// the lists, then [show] a page.
class DayShop {
  /// The evening the tests stand in.
  static final evening = DateTime(2026, 12, 25, 21, 10);

  static DateTime at(int hour, [int minute = 0, int daysAgo = 0]) =>
      DateTime(2026, 12, 25 - daysAgo, hour, minute);

  static ProductModel item(
    String name, {
    int left = 20,
    double cost = 8,
    double price = 10,
    String unit = 'pcs',
  }) => ProductModel(
    id: name,
    name: name,
    categoryId: 'c',
    categoryName: 'Kirana',
    quantity: left,
    locationQuantities: {'Shop': left},
    costPrice: cost,
    sellingPrice: price,
    baseUnit: unit,
    createdAt: at(9, 0, 200),
    updatedAt: at(9),
  );

  /// A bill of [amount], paid in [ways], or in cash when nothing is said.
  static InvoiceModel bill(
    String number,
    double amount, {
    DateTime? on,
    Map<String, double>? ways,
    DateTime? paidOn,
    String customer = '',
    String shift = '',
    String by = 'owner',
    InvoiceType type = InvoiceType.sales,
    DateTime? payBy,
    double cost = 0,
    String product = 'Soap',
  }) {
    final when = on ?? at(12);
    final paid = ways ?? {'cash': amount};
    final got = paid.values.fold(0.0, (a, b) => a + b);
    return InvoiceModel(
      id: number,
      invoiceNumber: number,
      invoiceType: type,
      customerId: type == InvoiceType.purchase ? '' : customer,
      customerName: type == InvoiceType.purchase ? '' : customer,
      vendorId: type == InvoiceType.purchase ? customer : '',
      vendorName: type == InvoiceType.purchase ? customer : '',
      status: got >= amount - .005
          ? InvoiceStatus.paid
          : got > 0
          ? InvoiceStatus.partiallyPaid
          : InvoiceStatus.sent,
      items: [
        InvoiceItem(
          productId: product,
          productName: product,
          quantity: 1,
          unitPrice: amount,
          unitCostAtSale: cost,
        ),
      ],
      subtotal: amount,
      grandTotal: amount,
      amountPaid: got,
      amountDue: type == InvoiceType.creditNote ? 0 : amount - got,
      payments: [
        for (final (i, MapEntry(key: way, value: sum)) in paid.entries.indexed)
          PaymentRecord(
            id: '$number-$i',
            amount: sum,
            date: paidOn ?? when,
            method: way,
          ),
      ],
      registerSessionId: shift,
      createdBy: by,
      createdByName: by,
      invoiceDate: when,
      dueDate: payBy ?? when,
      createdAt: when,
      updatedAt: when,
    );
  }

  List<ProductModel> products = [item('Soap'), item('Tea', left: 0)];
  List<InvoiceModel> bills = [];
  List<StockTransactionModel> moves = [];
  List<ExpenseModel> expenses = [];
  List<RegisterSessionModel> shifts = [];

  /// Money slips of the khata, and what else it knows.
  List<ReceiptModel> slips = [];
  List<KhataModel> khatas = [];

  /// The newest first, as the database gives them.
  List<DrawerMove> cashNotes = [];
  List<DayClosing> closings = [];
  List<SalesOrderModel> toSend = [];
  List<PurchaseOrderModel> toCome = [];
  List<TransferOrderModel> parcels = [];
  List<String> places = ['Shop'];

  /// What is kept aside. Null while the shop's list has not come.
  List<StockHoldModel>? aside;
  List<WaitingSale> waiting = [];
  List<AppNotificationModel> alerts = [];
  Set<String> hidden = {};
  bool billsHaveCome = true;

  /// Whether the database says what was paid out of the drawer to somebody who may
  /// not see the expenses.
  bool tellsWhatWasPaidOut = true;

  /// Everything the pages wrote, in order.
  final saved = <Object>[];

  /// Every page that was opened from the one under test.
  final opened = <(String, Object?)>[];

  late final DayBills billing = DayBills(this);

  /// One of the ready roles: `owner`, `manager`, `staff`, `viewer`. [without] are
  /// rights the owner has taken from them.
  static UserModel person(
    String role, {
    Set<String> without = const {},
    Set<String> plus = const {},
  }) {
    if (role == 'owner') return testOwner();
    final rights = RoleModel.defaultRoles(
      'c1',
    ).firstWhere((r) => r.id == role).permissions;
    return testOwner().copyWith(
      name: 'Ravi',
      role: 'staff',
      roleId: role,
      permissions: {
        for (final key in AppPermissions.allKeys)
          key:
              ((rights[key] ?? false) || plus.contains(key)) &&
              !without.contains(key),
      },
    );
  }

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
    String as = 'owner',
    Set<String> without = const {},
    Set<String> plus = const {},
    DateTime? now,
    // Stands in the place of the app and of [page], with the same shop.
    Widget? app,
  }) async {
    SharedPreferences.setMockInitialValues({});
    if (HiddenAmounts.instance.value) await HiddenAmounts.instance.toggle();
    ShopClock.pretend(() => now ?? evening);
    addTearDown(() => ShopClock.pretend(null));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        // Each page starts in a new app, not in the one before with its state.
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(
            create: (_) => _Auth(person(as, without: without, plus: plus)),
          ),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(this),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillSettings(),
          ),
          ChangeNotifierProvider<BillingProvider>.value(value: billing),
          ChangeNotifierProvider<StockProvider>(create: (_) => _Stock(this)),
          ChangeNotifierProvider<ProductProvider>(
            create: (_) => _Products(products),
          ),
          ChangeNotifierProvider<ExpenseProvider>(
            create: (_) => _Expenses(this),
          ),
          ChangeNotifierProvider<RegisterSessionProvider>(
            create: (_) => _Shifts(this),
          ),
          ChangeNotifierProvider<ShopDayProvider>(create: (_) => DayEnds(this)),
          ChangeNotifierProvider<KhataProvider>(create: (_) => _Khatas(this)),
          ChangeNotifierProvider<SalesOrderProvider>(
            create: (_) => _Sales(this),
          ),
          ChangeNotifierProvider<PurchaseOrderProvider>(
            create: (_) => _Purchases(this),
          ),
          ChangeNotifierProvider<TransferOrderProvider>(
            create: (_) => _Parcels(this),
          ),
          ChangeNotifierProvider<PosSyncProvider>(
            create: (_) => _Waiting(this),
          ),
          ChangeNotifierProvider<NotificationProvider>(
            create: (_) => DayAlerts(this),
          ),
          ChangeNotifierProvider(create: (_) => CustomerProvider()),
          ChangeNotifierProvider(create: (_) => VendorProvider()),
          ChangeNotifierProvider(create: (_) => BatchProvider()),
          ChangeNotifierProvider(create: (_) => CategoryProvider()),
          ChangeNotifierProvider(create: (_) => FavoritesProvider()),
          ChangeNotifierProvider(create: (_) => HomeCustomizationProvider()),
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
                  return MaterialPageRoute(
                    builder: (_) => page,
                    settings: route,
                  );
                }
                opened.add((route.name!, route.arguments));
                return MaterialPageRoute(builder: (_) => const Scaffold());
              },
            ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
  }
}
