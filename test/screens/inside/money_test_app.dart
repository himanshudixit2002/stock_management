import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/budget_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/commission_plan_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/price_list_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/recurring_invoice_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/budget_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/commission_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/expense_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/recurring_invoice_provider.dart';
import 'package:stock_management/providers/register_session_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/shop_day_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/commission_calculator.dart';
import 'package:stock_management/services/expense_summary_service.dart';
import 'package:stock_management/services/register_tally_service.dart';

import '../../helpers/firebase_test_setup.dart';

/// Sixty letters, as firms in India really are called.
const longName =
    'Shree Ganesh Wholesale Traders & Distributors Private Limited';
const longProduct =
    'Extra Long Product Name Premium Assorted Dry Fruit Gift Box 1kg';

/// Twelve crore. No till takes it, but a page must not break on it.
const hugeAmount = 123456789.5;

class _Auth extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _Settings extends SettingsProvider {
  @override
  String get companyId => '';
  @override
  List<String> get locations => const ['Counter 1'];
  @override
  bool get vendorsEnabled => true;
}

class _BillSettings extends BillingSettingsProvider {
  _BillSettings(this.shop);
  final MoneyShop shop;
  @override
  BillingSettings get settings => shop.billSettings;
  @override
  bool get billingEnabled => true;
}

class _Bills extends BillingProvider {
  _Bills(this.shop);
  final MoneyShop shop;

  @override
  List<InvoiceModel> get invoices => shop.bills;
  @override
  InvoiceModel? getInvoiceById(String id) =>
      shop.bills.where((b) => b.id == id).firstOrNull;
  @override
  bool get hasLoaded => shop.billsHaveCome;
  @override
  String? get errorMessage => shop.refuses;
  @override
  Future<bool> markAsCancelled(
    String id, {
    String userId = '',
    String userName = '',
    String defaultLocation = '',
    bool leaveGoods = false,
    bool mayMoveStock = true,
    bool mayKeepAside = false,
  }) => shop.save('cancelled $id');
  @override
  Future<String?> addInvoice(
    InvoiceModel incoming, {
    String userId = '',
    String userName = '',
    String defaultLocation = 'Main',
    bool autoCreateStandaloneSalesOrder = false,
    bool autoCreateStandalonePurchaseOrder = false,
    bool costsHaveGst = false,
    bool mayMoveStock = true,
    String prefix = '',
    bool isNew = true,
  }) async => await shop.save(incoming) ? 'new' : null;
  @override
  Future<bool> recordPayment(String invoiceId, PaymentRecord payment) =>
      shop.save(payment);
}

class _Customers extends CustomerProvider {
  _Customers(this.shop);
  final MoneyShop shop;
  @override
  List<CustomerModel> get customers => shop.customers;
  @override
  List<CustomerModel> get activeCustomers => shop.customers;
  @override
  Future<bool> updateCustomer(CustomerModel customer) => shop.save(customer);
}

class _Vendors extends VendorProvider {
  _Vendors(this.shop);
  final MoneyShop shop;
  @override
  List<VendorModel> get vendors => shop.vendors;
  @override
  List<VendorModel> get activeVendors => shop.vendors;
}

class _Products extends ProductProvider {
  _Products(this.shop);
  final MoneyShop shop;
  @override
  List<ProductModel> get allProducts => shop.products;
  @override
  List<ProductModel> get analyticsProducts => shop.products;
}

class _Categories extends CategoryProvider {
  @override
  List<CategoryModel> get categories => [
    for (final name in ['Biscuits and namkeen', 'Soap', 'Cold drinks'])
      CategoryModel(id: name, name: name, createdAt: DateTime(2026)),
  ];
}

class _Schedules extends RecurringInvoiceProvider {
  _Schedules(this.shop);
  final MoneyShop shop;
  @override
  List<RecurringInvoiceModel> get schedules => shop.schedules;
  @override
  List<RecurringInvoiceModel> get due => [
    for (final s in shop.schedules)
      if (s.isDue()) s,
  ];
  @override
  Future<String?> add(RecurringInvoiceModel schedule) async =>
      await shop.save(schedule) ? 'new' : null;
  @override
  Future<bool> update(RecurringInvoiceModel schedule) => shop.save(schedule);
  @override
  Future<RecurringRunResult> generateAllDue({
    required ScheduleShop shop,
    required String userId,
    required String userName,
  }) async {
    final made = [for (final s in due) s.id];
    await this.shop.save('made $made');
    return RecurringRunResult(generated: made, skipped: 0, failures: const {});
  }
}

class _PriceLists extends PriceListProvider {
  _PriceLists(this.shop);
  final MoneyShop shop;
  @override
  List<PriceListModel> get lists => shop.priceLists;
  @override
  List<PriceListModel> get active => [
    for (final l in shop.priceLists)
      if (l.isApplicable) l,
  ];
  @override
  Future<String?> add(PriceListModel list) async =>
      await shop.save(list) ? 'new' : null;
  @override
  Future<bool> update(PriceListModel list) => shop.save(list);
}

class _Expenses extends ExpenseProvider {
  _Expenses(this.shop);
  final MoneyShop shop;
  @override
  List<ExpenseModel> get expenses => shop.expenses;
  @override
  ExpenseSummary summaryFor({DateTime? from, DateTime? to}) =>
      ExpenseSummaryService.summarise(shop.expenses, from: from, to: to);
  @override
  Future<String?> addExpense(ExpenseModel expense) async =>
      await shop.save(expense) ? 'new' : null;
  @override
  Future<bool> updateExpense(ExpenseModel expense) => shop.save(expense);
}

class _Budgets extends BudgetProvider {
  _Budgets(this.shop);
  final MoneyShop shop;
  @override
  List<BudgetModel> get budgets => shop.budgets;
  @override
  List<BudgetModel> get current => [
    for (final b in shop.budgets)
      if (b.isCurrent) b,
  ];
  @override
  BudgetModel? byId(String id) =>
      shop.budgets.where((b) => b.id == id).firstOrNull;
  @override
  Future<String?> addBudget(BudgetModel budget) async =>
      await shop.save(budget) ? 'new' : null;
}

class _Orders extends PurchaseOrderProvider {
  @override
  List<PurchaseOrderModel> get orders => const [];
}

class _Tills extends RegisterSessionProvider {
  _Tills(this.shop);
  final MoneyShop shop;
  @override
  List<RegisterSessionModel> get sessions => shop.shifts;
  @override
  List<RegisterSessionModel> get openSessions => [
    for (final s in shop.shifts)
      if (s.isOpen) s,
  ];
  @override
  RegisterSessionModel? byId(String id) =>
      shop.shifts.where((s) => s.id == id).firstOrNull;
  @override
  Future<RegisterSessionModel?> openSession({
    required String registerName,
    required double openingFloat,
    required String userId,
    required String userName,
    String notes = '',
  }) async {
    final shift = RegisterSessionModel(
      id: 'new',
      registerName: registerName,
      openingFloat: openingFloat,
      openedAt: DateTime.now(),
    );
    return await shop.save(shift) ? shift : null;
  }

  @override
  Future<bool> recordCashMovement({
    required RegisterSessionModel session,
    required double amount,
    required String reason,
    required String userId,
    required String userName,
  }) => shop.save('moved $amount $reason');
  @override
  Future<bool> closeSession({
    required RegisterSessionModel session,
    required double countedCash,
    required RegisterTally tally,
    required String userId,
    required String userName,
    Map<int, int> pad = const {},
    String notes = '',
  }) => shop.save('counted $countedCash, expected ${tally.expectedCash}');
}

class _Day extends ShopDayProvider {
  _Day(this.shop);
  final MoneyShop shop;
  final _written = <DrawerMove>[];
  @override
  List<DrawerMove> get notes => _written;
  @override
  void ensureLoaded({required String companyId, required bool mayRead}) {}
  @override
  String newNoteId() => '${DrawerMove.idPrefix}${_written.length}';
  @override
  String newExpenseId() => 'expense';
  @override
  Future<bool> write(DrawerMove note) async {
    if (!await shop.save(note)) return false;
    _written.add(note);
    notifyListeners();
    return true;
  }

  @override
  Future<bool> takeBack(DrawerMove note) async {
    _written.remove(note);
    notifyListeners();
    return true;
  }

  @override
  Future<bool> writeExpense(ExpenseModel expense) => shop.save(expense);
}

class _Commissions extends CommissionProvider {
  _Commissions(this.shop);
  final MoneyShop shop;
  @override
  List<CommissionPlanModel> get plans => shop.plans;
  @override
  List<CommissionPlanModel> get activePlans => shop.plans;
  @override
  Future<bool> updatePlan(CommissionPlanModel plan) => shop.save(plan);
  @override
  CommissionRun runFor({
    required List<InvoiceModel> invoices,
    required List<ProductModel> products,
    required DateTime from,
    required DateTime to,
    Map<String, String> userNames = const {},
  }) => CommissionCalculator.run(
    invoices: invoices,
    plans: shop.plans,
    products: products,
    from: from,
    to: to,
    userNames: userNames,
  );
}

/// A shop whose books hold what can stretch a page: a name of sixty letters,
/// twelve crore, a customer without a name, bills of every kind.
class MoneyShop {
  MoneyShop({
    this.billSettings = const BillingSettings(
      businessName: 'Verma Kirana',
      businessState: '27',
      defaultTaxRate: 18,
      defaultPaymentTermDays: 15,
    ),
  });

  final BillingSettings billSettings;
  bool billsHaveCome = true;

  /// Why nothing can be saved, or null while everything can.
  String? refuses;

  /// Everything the pages wrote, in order: a model, or a few words about it.
  final saved = <Object>[];

  /// Cash out of the drawer, and how the days ended.
  late ShopDayProvider dayEnd = _Day(this);

  Future<bool> save(Object what) async {
    if (refuses != null) return false;
    saved.add(what);
    return true;
  }

  static final _now = DateTime.now();
  static DateTime day(int ago, [int hour = 10]) =>
      DateTime(_now.year, _now.month, _now.day - ago, hour, 5);

  static InvoiceModel bill(
    String id, {
    InvoiceType type = InvoiceType.sales,
    InvoiceStatus status = InvoiceStatus.sent,
    String customer = 'Asha',
    String name = 'Asha Tea Stall',
    double total = 1180,
    double paid = 0,
    double credited = 0,
    double? due,
    int ago = 2,
    int dueIn = 15,
    String order = '',
    String till = '',
    List<InvoiceItem>? items,
    List<PaymentRecord>? payments,
  }) {
    final supplier =
        type == InvoiceType.purchase || type == InvoiceType.debitNote;
    return InvoiceModel(
      id: id,
      invoiceType: type,
      invoiceNumber: id,
      customerId: supplier ? '' : customer,
      customerName: supplier ? '' : name,
      customerPhone: supplier ? '' : '9811100001',
      vendorId: supplier ? customer : '',
      vendorName: supplier ? name : '',
      status: status,
      items:
          items ??
          [
            InvoiceItem(
              productId: 'tea',
              productName: 'Assam Tea 250g',
              quantity: 4,
              unitPrice: total / 4 / 1.18,
              taxRate: 18,
            ),
          ],
      subtotal: total / 1.18,
      totalTax: total - total / 1.18,
      cgstTotal: (total - total / 1.18) / 2,
      sgstTotal: (total - total / 1.18) / 2,
      grandTotal: total,
      amountPaid: paid,
      amountDue: due ?? total - paid - credited,
      creditedAmount: credited,
      payments:
          payments ??
          [
            if (paid > 0)
              PaymentRecord(
                id: 'p$id',
                amount: paid,
                date: day(ago),
                method: 'upi',
              ),
          ],
      invoiceDate: day(ago),
      dueDate: day(ago - dueIn),
      linkedSalesOrderId: order,
      registerSessionId: till,
      createdBy: 'u1',
      createdByName: 'Asha Kulkarni',
      createdAt: day(ago),
      updatedAt: day(ago),
    );
  }

  late List<InvoiceModel> bills = [
    bill('INV-1', status: InvoiceStatus.paid, paid: 1180),
    bill('INV-2', status: InvoiceStatus.partiallyPaid, paid: 500.5),
    bill('INV-3', status: InvoiceStatus.overdue, ago: 16),
    bill('INV-4', status: InvoiceStatus.overdue, ago: 40),
    bill('INV-5', status: InvoiceStatus.draft),
    bill('INV-6', status: InvoiceStatus.cancelled),
    bill(
      'INV-2026-27/000007',
      name: longName,
      customer: 'long',
      total: hugeAmount,
      paid: 23456789.25,
      status: InvoiceStatus.partiallyPaid,
      items: [
        InvoiceItem(
          productId: 'gift',
          productName: longProduct,
          quantity: 100000,
          unit: 'cartons',
          unitPrice: hugeAmount / 118000,
          taxRate: 18,
          discountPercent: 12.5,
        ),
      ],
    ),
    bill('INV-8', name: '', customer: ''),
    bill('PUR-1', type: InvoiceType.purchase, name: longName, customer: 'v1'),
    bill(
      'CN-1',
      type: InvoiceType.creditNote,
      total: 400,
      due: 0,
      order: 'INV-1',
    ),
    bill('DC-1', type: InvoiceType.deliveryChallan, due: 0),
  ];

  late List<CustomerModel> customers = [
    for (final (id, name, limit, hold) in [
      ('Asha', 'Asha Tea Stall', 5000.0, false),
      ('long', longName, 20000.0, false),
      ('held', 'Om Sai Canteen', 0.0, true),
    ])
      CustomerModel(
        id: id,
        name: name,
        phone: '9811100001',
        creditLimit: limit,
        creditHold: hold,
        createdAt: day(300),
        updatedAt: day(300),
      ),
  ];

  late List<VendorModel> vendors = [
    VendorModel(
      id: 'v1',
      name: longName,
      phone: '9811100002',
      createdAt: day(300),
      updatedAt: day(300),
    ),
  ];

  late List<ProductModel> products = [
    for (final (id, name, price) in [
      ('tea', 'Assam Tea 250g', 118.0),
      ('salt', 'Tata Salt 1kg', 28.0),
      ('gift', longProduct, 1150000.0),
    ])
      ProductModel(
        id: id,
        name: name,
        categoryId: 'c',
        quantity: 40,
        sellingPrice: price,
        costPrice: price * .8,
        createdAt: day(300),
        updatedAt: day(300),
      ),
  ];

  late List<RecurringInvoiceModel> schedules = [
    for (final (id, title, next, status) in [
      ('s1', 'Tea every month', day(1), RecurringInvoiceStatus.active),
      ('s2', longName, day(-12), RecurringInvoiceStatus.paused),
      ('s3', '', day(3), RecurringInvoiceStatus.ended),
    ])
      RecurringInvoiceModel(
        id: id,
        title: title,
        customerId: 'long',
        customerName: longName,
        items: [
          InvoiceItem(
            productId: 'tea',
            productName: 'Assam Tea 250g',
            quantity: 2,
            unitPrice: id == 's2' ? hugeAmount : 118,
          ),
        ],
        cadence: RecurrenceCadence.quarterly,
        status: status,
        startDate: day(400),
        nextRunAt: next,
        generatedCount: 2,
        createdAt: day(400),
        updatedAt: day(1),
      ),
  ];

  late List<PriceListModel> priceLists = [
    PriceListModel(
      id: 'l1',
      name: longName,
      description: 'For shops that buy a full carton each time and pay in cash',
      defaultDiscountPercent: 12.5,
      customerIds: const ['Asha'],
      entries: const [
        PriceListEntry(productId: 'tea', productName: 'Assam Tea', value: 5),
      ],
      createdAt: day(9),
      updatedAt: day(9),
    ),
    PriceListModel(
      id: 'l2',
      name: 'Old rates',
      validUntil: day(30),
      createdAt: day(90),
      updatedAt: day(90),
    ),
  ];

  late List<ExpenseModel> expenses = [
    for (final (id, kind, amount, paid) in [
      ('e1', ExpenseCategory.rent, 12000.0, true),
      ('e2', ExpenseCategory.utilities, 2140.55, false),
      ('e3', ExpenseCategory.professionalFees, hugeAmount, false),
      ('e4', ExpenseCategory.freightOut, 850.0, true),
    ])
      ExpenseModel(
        id: id,
        category: kind,
        amount: amount,
        status: paid ? ExpenseStatus.paid : ExpenseStatus.unpaid,
        vendorName: id == 'e3' ? longName : '',
        reference: id == 'e2' ? 'MSEB 4471' : '',
        expenseDate: DateTime(_now.year, _now.month, 1, 9),
        createdAt: day(1),
        updatedAt: day(1),
      ),
  ];

  late List<BudgetModel> budgets = [
    BudgetModel(
      id: 'b1',
      name: longName,
      period: BudgetPeriod.quarter,
      periodStart: BudgetModel.normalizeStart(_now, BudgetPeriod.quarter),
      lines: const [
        BudgetLine(type: BudgetLineType.revenue, amount: hugeAmount),
        BudgetLine(type: BudgetLineType.purchases, amount: 5000.5),
        BudgetLine(
          type: BudgetLineType.expense,
          categoryKey: 'professionalFees',
          label: 'Professional fees',
          amount: 1000,
        ),
        BudgetLine(
          type: BudgetLineType.expense,
          categoryKey: 'utilities',
          label: 'Utilities',
          amount: 2500,
        ),
      ],
      createdAt: day(20),
      updatedAt: day(20),
    ),
  ];

  late List<RegisterSessionModel> shifts = [
    RegisterSessionModel(
      id: 'open',
      registerName: 'Counter 1',
      openingFloat: 2000,
      openedBy: 'u1',
      openedByName: 'Asha Kulkarni',
      openedAt: day(0, 0),
      movements: [
        CashMovement(id: 'm', amount: -150, reason: longName, at: day(0, 0)),
      ],
    ),
    RegisterSessionModel(
      id: 'right',
      registerName: longName,
      status: RegisterSessionStatus.closed,
      openingFloat: 1000,
      expectedCash: hugeAmount,
      countedCash: hugeAmount,
      invoiceCount: 1,
      salesTotal: hugeAmount,
      openedAt: day(2, 9),
      closedAt: day(2, 21),
      closedByName: longName,
    ),
    RegisterSessionModel(
      id: 'short',
      registerName: 'Counter 2',
      status: RegisterSessionStatus.closed,
      expectedCash: 5000,
      countedCash: 4900,
      invoiceCount: 12,
      salesTotal: 6000,
      openedAt: day(4, 9),
      closedAt: day(3, 1),
    ),
  ];

  late List<CommissionPlanModel> plans = [
    CommissionPlanModel(
      id: 'c1',
      name: longName,
      defaultPercent: 2.5,
      includeUnpaid: true,
      categoryRates: const [
        CommissionRate(
          categoryId: 'b',
          categoryName: 'Biscuits and namkeen',
          percent: 4,
        ),
        CommissionRate(categoryId: 's', categoryName: 'Soap', percent: 1.5),
      ],
      createdAt: day(60),
      updatedAt: day(60),
    ),
  ];

  /// Every page that was opened from the one under test, with what it was given.
  final opened = <(String, Object?)>[];

  void empty() {
    bills = [];
    customers = [];
    vendors = [];
    schedules = [];
    priceLists = [];
    expenses = [];
    budgets = [];
    shifts = [];
    plans = [];
  }

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        // Each page starts in a new app, not in the one before with its state.
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
          ChangeNotifierProvider<SettingsProvider>(create: (_) => _Settings()),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillSettings(this),
          ),
          ChangeNotifierProvider<BillingProvider>(create: (_) => _Bills(this)),
          ChangeNotifierProvider<CustomerProvider>(
            create: (_) => _Customers(this),
          ),
          ChangeNotifierProvider<VendorProvider>(create: (_) => _Vendors(this)),
          ChangeNotifierProvider<ProductProvider>(
            create: (_) => _Products(this),
          ),
          ChangeNotifierProvider<CategoryProvider>(
            create: (_) => _Categories(),
          ),
          ChangeNotifierProvider<RecurringInvoiceProvider>(
            create: (_) => _Schedules(this),
          ),
          ChangeNotifierProvider<PriceListProvider>(
            create: (_) => _PriceLists(this),
          ),
          ChangeNotifierProvider<ExpenseProvider>(
            create: (_) => _Expenses(this),
          ),
          ChangeNotifierProvider<BudgetProvider>(create: (_) => _Budgets(this)),
          ChangeNotifierProvider<PurchaseOrderProvider>(
            create: (_) => _Orders(),
          ),
          ChangeNotifierProvider<SalesOrderProvider>(
            create: (_) => SalesOrderProvider(),
          ),
          ChangeNotifierProvider<RegisterSessionProvider>(
            create: (_) => _Tills(this),
          ),
          ChangeNotifierProvider<CommissionProvider>(
            create: (_) => _Commissions(this),
          ),
          // One for all pages that are shown, so the app must not throw it away.
          ChangeNotifierProvider<ShopDayProvider>.value(value: dayEnd),
        ],
        child: MaterialApp(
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
              return MaterialPageRoute(builder: (_) => page, settings: route);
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
