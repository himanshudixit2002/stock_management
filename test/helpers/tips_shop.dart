import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/models/batch_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/batch_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';

import 'firebase_test_setup.dart';

class _Products extends ProductProvider {
  _Products(this.shop) {
    debugLoad(shop.products);
  }
  final TipsShop shop;

  @override
  bool get isLoading => false;
  @override
  bool get isLoadingAnalytics => shop.loading;
  @override
  bool get isAnalyticsLoaded => !shop.letGo;
  @override
  Future<void> loadAnalytics({bool force = false}) async {
    shop.loads.add(force);
    shop.loading = true;
    notifyListeners();
  }
}

class _Stock extends StockProvider {
  _Stock(this.shop);
  final TipsShop shop;
  @override
  List<StockTransactionModel> get allTransactions => shop.sold;
  @override
  bool get isLoading => shop.loading;
  @override
  bool get transactionsTruncated => false;
  void changed() => notifyListeners();
}

class _Orders extends PurchaseOrderProvider {
  _Orders(this.shop);
  final TipsShop shop;
  @override
  List<PurchaseOrderModel> get orders => shop.orders;
}

class _Owner extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _Batches extends BatchProvider {
  _Batches(this.shop);
  final TipsShop shop;
  @override
  List<BatchModel> get batches => shop.batches;
}

/// What the tips on Home go by. Change it, call [tell], and they hear of it.
///
/// Needs `setupFirebaseForTests`.
class TipsShop {
  TipsShop(this.products);

  static final DateTime _now = DateTime.now();

  static DateTime day(int fromToday) =>
      DateTime(_now.year, _now.month, _now.day + fromToday);

  static ProductModel product(
    String name, {
    Map<String, int> at = const {'Main Store': 40},
    double cost = 8,
    double price = 10,
  }) => ProductModel(
    id: name,
    name: name,
    categoryId: 'c',
    quantity: at.values.fold(0, (a, b) => a + b),
    locationQuantities: at,
    costPrice: cost,
    sellingPrice: price,
    createdAt: day(-200),
    updatedAt: _now,
  );

  /// [quantity] of [name] sold every day for two months.
  static List<StockTransactionModel> sells(
    String name,
    int quantity, {
    String at = 'Main Store',
  }) => [
    for (var ago = 1; ago <= 60; ago++)
      StockTransactionModel(
        id: '$name$ago',
        productId: name,
        type: TransactionType.stockOut,
        quantity: quantity,
        location: at,
        userId: 'u',
        date: day(-ago).add(const Duration(hours: 11)),
      ),
  ];

  static BatchModel batch(String of, int quantity, int expiresIn) => BatchModel(
    id: '$of$expiresIn',
    productId: of,
    batchNumber: '$expiresIn',
    quantity: quantity,
    expiryDate: day(expiresIn),
    createdAt: day(-60),
    updatedAt: day(-60),
  );

  List<ProductModel> products;
  List<StockTransactionModel> sold = [];
  List<PurchaseOrderModel> orders = [];
  List<BatchModel> batches = [];

  /// The list of products, or the history, is still being read.
  bool loading = false;

  /// A page dropped the list of products after it changed the stock.
  bool letGo = false;

  /// Every time the list of products was asked for, and whether it had to be a
  /// new one.
  final loads = <bool>[];

  late final _productList = _Products(this);
  late final _stock = _Stock(this);

  void tell() {
    _productList.debugLoad(products);
    _stock.changed();
  }

  Widget around(Widget child) => MultiProvider(
    providers: [
      // What is sold for less than it cost is only for those who see costs.
      ChangeNotifierProvider<AuthProvider>(create: (_) => _Owner()),
      ChangeNotifierProvider<ProductProvider>.value(value: _productList),
      ChangeNotifierProvider<StockProvider>.value(value: _stock),
      ChangeNotifierProvider<PurchaseOrderProvider>(
        create: (_) => _Orders(this),
      ),
      ChangeNotifierProvider<BatchProvider>(create: (_) => _Batches(this)),
      ChangeNotifierProvider(create: (_) => VendorProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
      // For the chat that a tap opens.
      ChangeNotifierProvider(create: (_) => SalesOrderProvider()),
    ],
    child: child,
  );
}
