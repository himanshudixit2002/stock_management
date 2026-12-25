import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/price_history_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/expense_provider.dart';
import 'package:stock_management/providers/price_history_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/register_session_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/screens/reports/report_data.dart';
import 'package:stock_management/utils/hidden_amounts.dart';
import 'package:stock_management/utils/report_range.dart';

import '../../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class _Settings extends SettingsProvider {
  _Settings(this.locations);
  @override
  String get companyId => 'c1';
  @override
  final List<String> locations;
}

class _Bills extends BillingProvider {
  _Bills(this.bills);
  final List<InvoiceModel> bills;
  @override
  List<InvoiceModel> get invoices => bills;
  @override
  bool get isLoading => false;
  @override
  bool get hasLoaded => true;
}

class TestBillSettings extends BillingSettingsProvider {
  TestBillSettings(this.now);
  BillingSettings now;
  bool fails = false;
  int saves = 0;

  @override
  BillingSettings get settings => now;
  @override
  bool get isInitialized => true;
  @override
  bool get billingEnabled => true;
  @override
  String? get errorMessage => fails ? 'No internet' : null;

  @override
  Future<bool> change(
    BillingSettings Function(BillingSettings now) edit,
  ) async {
    if (fails) return false;
    saves++;
    now = edit(now);
    notifyListeners();
    return true;
  }
}

class _Stock extends StockProvider {
  _Stock(this.shop);
  final ReportShop shop;
  @override
  List<StockTransactionModel> get allTransactions => shop.stock;
  @override
  List<StockTransactionModel> get history => shop.stock;
  @override
  bool get transactionsTruncated => shop.knownFrom != null;
  @override
  DateTime? get knownFrom => shop.knownFrom;
  @override
  Future<bool> loadOlder(DateTime from) async {
    shop.lookedBackTo = from;
    return true;
  }
}

class _Products extends ProductProvider {
  _Products(List<ProductModel> items) {
    debugLoad(items);
  }
  @override
  Future<void> loadAnalytics({bool force = false}) async {}
}

class _Expenses extends ExpenseProvider {
  _Expenses(this.rows);
  final List<ExpenseModel> rows;
  @override
  List<ExpenseModel> get expenses => rows;
  @override
  void initialize({required String companyId}) {}
}

class _Prices extends PriceHistoryProvider {
  _Prices(this.rows);
  final List<PriceHistoryModel> rows;
  @override
  List<PriceHistoryModel> get history => rows;
}

class _Vendors extends VendorProvider {
  @override
  void initialize({required String companyId}) {}
}

class _Orders extends PurchaseOrderProvider {
  _Orders(this.list);
  final List<PurchaseOrderModel> list;
  @override
  List<PurchaseOrderModel> get orders => list;
  @override
  void initialize({required String companyId}) {}
}

class _Tills extends RegisterSessionProvider {
  @override
  void initialize({required String companyId}) {}
}

/// A shop with everything that can stretch a page: long names, big amounts,
/// losses, returns, credit, damage, and an item that never sold.
class ReportShop {
  ReportShop() {
    final today = DateTime.now();
    DateTime day(int ago, [int hour = 10]) =>
        DateTime(today.year, today.month, today.day - ago, hour, 5);
    ProductModel item(
      String id,
      String name,
      double cost,
      double price,
      int left, {
      String kind = 'Snacks',
    }) => ProductModel(
      id: id,
      name: name,
      categoryId: kind,
      categoryName: kind,
      company: 'Parle',
      quantity: left,
      locationQuantities: {'Shop': left},
      costPrice: cost,
      sellingPrice: price,
      createdAt: day(200),
      updatedAt: day(1),
    );
    products = [
      item('a', 'Parle-G Biscuit 70g', 8.5, 10, 83),
      item(
        'b',
        'Extra Long Product Name For Layout Testing Premium Assorted Dry '
            'Fruit Gift Box 1kg',
        780000,
        1150000,
        3,
        kind: 'A Category With Quite A Long Name As Well',
      ),
      item('c', 'Tata Salt 1kg', 24, 28, 0),
      item('d', 'Diwali Gift Box', 420, 599, 30),
    ];
    InvoiceModel bill(
      String id,
      List<(String, int, double, double)> lines, {
      required DateTime at,
      InvoiceType type = InvoiceType.sales,
      double? paid,
      String customer = '',
      String credits = '',
      String method = 'cash',
    }) {
      final items = [
        for (final (p, q, price, cost) in lines)
          InvoiceItem(
            productId: p,
            productName: products.firstWhere((x) => x.id == p).name,
            quantity: q,
            unitPrice: price,
            unitCostAtSale: cost,
            taxRate: 18,
          ),
      ];
      final total = items.fold(0.0, (a, i) => a + i.lineTaxable);
      final got = paid ?? total;
      return InvoiceModel(
        id: id,
        invoiceNumber: '${type == InvoiceType.purchase ? 'PUR' : 'INV'}-$id',
        invoiceType: type,
        customerId: customer,
        customerName: customer,
        customerPhone: '9811100001',
        vendorId: type == InvoiceType.purchase ? 'v' : '',
        vendorName: type == InvoiceType.purchase
            ? 'Shree Ganesh Wholesale Traders And Distributors Private Limited'
            : '',
        status: got >= total ? InvoiceStatus.paid : InvoiceStatus.overdue,
        items: items,
        subtotal: total,
        totalTax: total - total / 1.18,
        taxInclusive: true,
        grandTotal: total,
        amountPaid: got,
        amountDue: total - got,
        payments: got <= 0
            ? const []
            : [PaymentRecord(id: 'p', amount: got, date: at, method: method)],
        linkedSalesOrderId: credits,
        createdBy: 'u1',
        createdByName: 'Owner',
        invoiceDate: at,
        dueDate: at.subtract(const Duration(days: 40)),
        createdAt: at,
        updatedAt: at,
      );
    }

    bills = [
      for (var i = 0; i < 20; i++)
        bill(
          '10$i',
          [('a', 2 + i % 3, 10, 8.5)],
          at: day(i % 6, 9 + i % 11),
          method: ['cash', 'upi', 'card', 'bank_transfer'][i % 4],
        ),
      bill('200', [('b', 1, 1150000, 780000)], at: day(1)),
      bill(
        '201',
        [('c', 3, 20, 24)],
        at: day(2),
        paid: 10,
        customer:
            'Shree Ganesh Tea Stall And General Provision Store, Market Road',
      ),
      bill(
        '202',
        [('a', 1, 10, 8.5)],
        at: day(1, 15),
        type: InvoiceType.creditNote,
        credits: '100',
      ),
      bill('203', [('a', 9, 10, 8.5)], at: day(9)),
      bill(
        '300',
        [('b', 2, 780000, 0)],
        at: day(3),
        type: InvoiceType.purchase,
        paid: 0,
      ),
    ];
    stock = [
      for (final b in bills)
        if (b.isSales)
          for (final i in b.items)
            StockTransactionModel(
              id: '${b.id}${i.productId}',
              productId: i.productId,
              productName: i.productName,
              type: TransactionType.stockOut,
              quantity: i.quantity,
              reason: 'INV #${b.invoiceNumber}',
              userId: 'u1',
              userName: 'Owner',
              unitCostAtSale: i.unitCostAtSale,
              date: b.invoiceDate,
            ),
      StockTransactionModel(
        id: 'dmg',
        productId: 'b',
        productName: products[1].name,
        type: TransactionType.damage,
        quantity: 1,
        reason: 'Fell off the top shelf while the boxes were being moved',
        userId: 'u1',
        userName: 'Owner',
        unitCostAtSale: 780000,
        date: day(2),
      ),
    ];
    expenses = [
      ExpenseModel(
        id: 'rent',
        category: ExpenseCategory.rent,
        amount: 8000,
        expenseDate: day(2),
        createdAt: day(2),
        updatedAt: day(2),
      ),
    ];
    prices = [
      PriceHistoryModel(
        id: 'h1',
        productId: 'b',
        productName: products[1].name,
        field: 'sellingPrice',
        oldValue: 1100000,
        newValue: 1150000,
        changedByName: 'Owner With A Long Name',
        timestamp: day(3),
      ),
    ];
  }

  late List<ProductModel> products;
  late List<InvoiceModel> bills;
  late List<StockTransactionModel> stock;
  late List<ExpenseModel> expenses;
  late List<PriceHistoryModel> prices;
  List<PurchaseOrderModel> orders = [];

  /// Since when all stock changes are loaded, in a shop with more than that.
  DateTime? knownFrom;
  DateTime? lookedBackTo;
  final opened = <(String, Object?)>[];
  late TestBillSettings settings;

  void empty() {
    bills = [];
    stock = [];
    expenses = [];
    prices = [];
  }

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
    ReportPreset days = ReportPreset.last7,
    BillingSettings billing = const BillingSettings(
      businessName: 'Verma Kirana',
      taxInclusive: true,
      defaultTaxRate: 18,
      costIncludesTax: true,
    ),
    Set<String> without = const {},
    List<String> places = const ['Shop'],
    // Stands in the place of the app and of [page], with the same shop.
    Widget? app,
  }) async {
    SharedPreferences.setMockInitialValues({});
    if (HiddenAmounts.instance.value) await HiddenAmounts.instance.toggle();
    ReportDays.instance.select(days);
    settings = TestBillSettings(billing);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final user = testOwner().copyWith(
      role: without.isEmpty ? 'admin' : 'staff',
      roleId: without.isEmpty ? 'owner' : 'staff',
      permissions: {
        for (final key in AppPermissions.allTrue().keys)
          key: !without.contains(key),
      },
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(places),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>.value(
            value: settings,
          ),
          ChangeNotifierProvider<BillingProvider>(create: (_) => _Bills(bills)),
          ChangeNotifierProvider<StockProvider>(create: (_) => _Stock(this)),
          ChangeNotifierProvider<ProductProvider>(
            create: (_) => _Products(products),
          ),
          ChangeNotifierProvider<ExpenseProvider>(
            create: (_) => _Expenses(expenses),
          ),
          ChangeNotifierProvider<PriceHistoryProvider>(
            create: (_) => _Prices(prices),
          ),
          ChangeNotifierProvider<VendorProvider>(create: (_) => _Vendors()),
          ChangeNotifierProvider<PurchaseOrderProvider>(
            create: (_) => _Orders(orders),
          ),
          ChangeNotifierProvider<RegisterSessionProvider>(
            create: (_) => _Tills(),
          ),
          ChangeNotifierProvider(create: (_) => CategoryProvider()),
        ],
        child:
            app ??
            MaterialApp(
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
