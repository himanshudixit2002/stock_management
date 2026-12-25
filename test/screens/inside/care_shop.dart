import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/batch_model.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/serial_model.dart';
import 'package:stock_management/models/service_job_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/models/warehouse_zone_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/batch_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/favorites_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/serial_provider.dart';
import 'package:stock_management/providers/service_job_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/stock_take_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/providers/warehouse_zone_provider.dart';
import 'package:stock_management/services/database_service.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';

/// A name of more than 60 letters, as somebody will type one day.
const longName =
    'Shree Ganesh Premium Assorted Dry Fruit Gift Box With Ribbon 1kg';
const longPlace = 'Godown Behind The Old Market Near The Railway Station';

final DateTime _now = DateTime.now();

/// [days] on the calendar from today, at the start of the day, which is what a
/// date picker gives.
DateTime dayFromNow(int days) =>
    DateTime(_now.year, _now.month, _now.day + days);

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class _Settings extends SettingsProvider {
  _Settings(this.places);
  final List<String> places;
  @override
  String get companyId => 'c1';
  @override
  List<String> get locations => places;
}

class _Bills extends BillingSettingsProvider {
  @override
  BillingSettings get settings =>
      const BillingSettings(businessName: 'Verma Kirana');
  @override
  bool get billingEnabled => true;
}

class _Products extends ProductProvider {
  _Products(List<ProductModel> items, {this.busy = false}) {
    debugLoad(items);
  }
  final bool busy;
  @override
  bool get isLoading => busy;
  @override
  Future<void> loadAnalytics({bool force = false}) async {}
}

class _Stock extends StockProvider {
  _Stock(this.rows);
  final List<StockTransactionModel> rows;
  @override
  List<StockTransactionModel> get allTransactions => rows;
  @override
  bool get transactionsTruncated => false;
}

class _Vendors extends VendorProvider {
  _Vendors(this.list);
  final List<VendorModel> list;
  @override
  List<VendorModel> get vendors => list;
  @override
  List<VendorModel> get activeVendors => list;
}

class _Orders extends PurchaseOrderProvider {
  _Orders(this.made);
  final List<PurchaseOrderModel> made;
  @override
  List<PurchaseOrderModel> get orders => made;
  @override
  Future<String?> addOrder(PurchaseOrderModel order) async {
    made.add(order);
    return 'po-1';
  }
}

class PretendBatches extends BatchProvider {
  PretendBatches(this.list, this.problem);
  final List<BatchModel> list;
  String? problem;
  int loads = 0;

  /// Why the next batch is not saved.
  String? refuses;
  final saved = <BatchModel>[];
  @override
  List<BatchModel> get batches => problem == null ? list : const [];
  @override
  String? get errorMessage => problem;

  // The sums of the real one, over this list.
  @override
  List<BatchModel> getExpiringBatches(int days) {
    final now = DateTime.now();
    return [
      for (final b in batches)
        if (b.status == BatchStatus.active &&
            b.expiryDate.isAfter(now) &&
            b.expiryDate.isBefore(now.add(Duration(days: days))))
          b,
    ];
  }

  @override
  List<BatchModel> get expiredBatches => [
    for (final b in batches)
      if (b.status == BatchStatus.active &&
          b.expiryDate.isBefore(DateTime.now()))
        b,
  ];

  @override
  Future<bool> addBatch(BatchModel batch) async {
    problem = refuses;
    notifyListeners();
    if (refuses != null) return false;
    saved.add(batch);
    return true;
  }

  @override
  void clearError() {
    problem = null;
    notifyListeners();
  }

  @override
  void initialize({required String companyId}) {
    loads++;
    problem = null;
    notifyListeners();
  }
}

class _Categories extends CategoryProvider {
  _Categories(this.list);
  final List<CategoryModel> list;
  @override
  List<CategoryModel> get categories => list;

  @override
  String? validateCategoryName(String name, {String? excludeId}) =>
      list.any((c) => c.id != excludeId && c.name == name.trim())
      ? 'A category with this name already exists'
      : null;

  @override
  Future<CategoryModel?> addCategory(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) async {
    final made = CategoryModel(
      id: name,
      name: name,
      description: description,
      createdAt: _now,
    );
    list.add(made);
    notifyListeners();
    return made;
  }

  @override
  Future<bool> deleteCategory(String categoryId) async {
    list.removeWhere((c) => c.id == categoryId);
    notifyListeners();
    return true;
  }
}

class PretendSerials extends SerialProvider {
  PretendSerials(this.list, this.problem);
  final List<SerialModel> list;
  String? problem;
  final saved = <SerialModel>[];
  int loads = 0;
  @override
  List<SerialModel> get serials => problem == null ? list : const [];
  @override
  Map<SerialStatus, int> get statusCounts => {
    for (final s in serials)
      s.status: serials.where((other) => other.status == s.status).length,
  };
  @override
  String? get errorMessage => problem;
  @override
  void initialize({required String companyId}) => loads++;
  @override
  void clearError() {
    problem = null;
    notifyListeners();
  }

  @override
  Future<int> register(List<SerialModel> serials) async {
    saved.addAll(serials);
    return serials.length;
  }

  /// Why the next change of a unit is not saved.
  String? refuses;
  final marked = <(SerialStatus, String)>[];

  @override
  Future<bool> changeStatus({
    required SerialModel serial,
    required SerialStatus status,
    required String userId,
    required String userName,
    String note = '',
    String referenceType = '',
    String referenceId = '',
    String referenceLabel = '',
  }) async {
    if (refuses != null) return false;
    marked.add((status, note));
    return true;
  }
}

class _Jobs extends ServiceJobProvider {
  _Jobs(this.list);
  final List<ServiceJobModel> list;
  @override
  List<ServiceJobModel> get jobs => list;
  @override
  List<ServiceJobModel> forSerial(String serialId) => list;
  @override
  void initialize({required String companyId}) {}
}

/// The database behind the two providers these pages bring: zones and counts.
/// Both lists wait until they are sent, so that a page can be seen loading.
class PretendStore implements DatabaseService {
  /// Where a count writes into.
  final db = ExactFirestore();
  @override
  FirebaseFirestore get firestore => db;

  var _zones = StreamController<List<WarehouseZoneModel>>();
  final _takes = <(bool open, StreamController<List<StockTakeModel>>)>[];

  /// How often a page asked for its list.
  int zonesAsked = 0;
  int takesAsked = 0;

  /// What the next save says no with.
  Object? refuses;
  final savedZones = <WarehouseZoneModel>[];
  final gone = <String>[];

  void sendZones(List<WarehouseZoneModel> zones) => _zones.add(zones);
  void sendTakes(List<StockTakeModel> takes) {
    for (final (open, list) in _takes) {
      list.add([
        for (final take in takes)
          if (!open || !take.isDone) take,
      ]);
    }
  }

  void breakZones() => _zones.addError(StateError('no line'));
  void breakTakes() {
    for (final (open, list) in [..._takes]) {
      if (!open) list.addError(StateError('no line'));
    }
  }

  void _maybeRefuse() {
    if (refuses case final no?) throw no;
  }

  @override
  void setCompanyId(String companyId) {}

  @override
  Stream<List<WarehouseZoneModel>> getWarehouseZones() {
    zonesAsked++;
    _zones = StreamController<List<WarehouseZoneModel>>();
    return _zones.stream;
  }

  @override
  Future<String> addWarehouseZone(WarehouseZoneModel z) async {
    _maybeRefuse();
    savedZones.add(z);
    return 'z-new';
  }

  @override
  Future<void> updateWarehouseZone(WarehouseZoneModel z) async {
    _maybeRefuse();
    savedZones.add(z);
  }

  @override
  Future<void> deleteWarehouseZone(String id) async {
    _maybeRefuse();
    gone.add(id);
  }

  @override
  Stream<List<StockTakeModel>> getStockTakes({bool open = false}) {
    if (!open) takesAsked++;
    final list = StreamController<List<StockTakeModel>>();
    _takes.add((open, list));
    list.onCancel = () => _takes.removeWhere((t) => identical(t.$2, list));
    return list.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

ProductModel product(
  String id,
  String name, {
  int left = 24,
  Map<String, int>? at,
  int limit = 10,
  int inPack = 1,
  String kind = 'Snacks',
  double cost = 40,
  String barcode = '',
}) => ProductModel(
  id: id,
  name: name,
  categoryId: kind,
  categoryName: kind,
  quantity: at?.values.fold<int>(0, (a, b) => a + b) ?? left,
  locationQuantities: at ?? {'Main Store': left},
  baseUnit: 'pcs',
  packUnit: 'box',
  unitsPerPack: inPack,
  lowStockThreshold: limit,
  costPrice: cost,
  sellingPrice: cost * 1.2,
  barcode: barcode,
  createdAt: dayFromNow(-90),
  updatedAt: dayFromNow(-1),
);

BatchModel batch(
  String number,
  DateTime ends, {
  String of = 'Salted Peanuts 200g',
  String productId = 'nuts',
  int quantity = 15,
  String location = 'Main Store',
  BatchStatus status = BatchStatus.active,
}) => BatchModel(
  id: number,
  productId: productId,
  productName: of,
  batchNumber: number,
  expiryDate: ends,
  quantity: quantity,
  location: location,
  status: status,
  createdAt: dayFromNow(-20),
  updatedAt: dayFromNow(-20),
);

WarehouseZoneModel zone(
  String name, {
  String at = 'Main Store',
  int fits = 100,
  int holds = 40,
  String bin = 'A-01',
  String about = '',
  bool used = true,
}) => WarehouseZoneModel(
  id: name,
  locationName: at,
  zoneName: name,
  binCode: bin,
  description: about,
  capacity: fits,
  currentStock: holds,
  isActive: used,
  createdAt: dayFromNow(-20),
  updatedAt: dayFromNow(-20),
);

StockTakeModel take(
  String name, {
  StockTakeStatus status = StockTakeStatus.inProgress,
  String at = '',
  List<StockTakeItem>? items,
}) => StockTakeModel(
  id: name,
  name: name,
  status: status,
  locationFilter: at,
  startedAt: dayFromNow(-1),
  items:
      items ??
      [
        StockTakeItem(
          productId: 'nuts',
          productName: 'Salted Peanuts 200g',
          expectedQty: 24,
        ),
      ],
);

SerialModel serial(
  String number, {
  String of = 'Mixer Grinder 500W',
  SerialStatus status = SerialStatus.inStock,
  String at = 'Main Store',
  String batchNumber = '',
  DateTime? warranty,
  List<SerialEvent> history = const [],
}) => SerialModel(
  id: number,
  serialNumber: number,
  productId: 'mixer',
  productName: of,
  batchNumber: batchNumber,
  location: at,
  status: status,
  warrantyUntil: warranty,
  history: history,
  createdAt: dayFromNow(-20),
  updatedAt: dayFromNow(-20),
);

/// The shop behind the pages that look after the goods. Change what it holds,
/// then [pump] a page.
class CareShop {
  List<ProductModel> products = [
    product('nuts', 'Salted Peanuts 200g'),
    product('mixer', 'Mixer Grinder 500W', left: 3, kind: 'Kitchen'),
    product('gift', longName, left: 0, kind: 'A kind with quite a long name'),
  ];
  List<String> places = const ['Main Store', longPlace];
  List<BatchModel> batches = [];
  List<CategoryModel> categories = [];
  List<SerialModel> serials = [];
  List<ServiceJobModel> jobs = [];
  List<VendorModel> vendors = [];
  List<StockTransactionModel> sold = [];
  Set<String> hearts = {};

  /// Why the list of batches, or of serial numbers, did not arrive.
  String? problem;
  bool productsLoading = false;

  final store = PretendStore();

  CollectionReference<Map<String, dynamic>> col(String name) =>
      store.db.collection('companies').doc('c1').collection(name);

  /// Puts a count into the database, with the products of the shop.
  Future<void> has(StockTakeModel count) async {
    for (final p in products) {
      await col('products').doc(p.id).set(p.toMap());
    }
    await col('stockTakes').doc(count.id).set(count.toMap());
  }

  Future<StockTakeModel> kept(String id) async => StockTakeModel.fromMap(
    (await col('stockTakes').doc(id).get()).data()!,
    id,
  );

  /// How many of a product there are, in the database.
  Future<int> stock(String id) async =>
      (await col('products').doc(id).get()).data()!['quantity'] as int;

  final orders = <PurchaseOrderModel>[];
  final opened = <(String, Object?)>[];
  late PretendBatches batchList;
  late PretendSerials serialList;
  late WarehouseZoneProvider zones;
  late StockTakeProvider takes;

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
    Set<String> without = const {},
  }) async {
    SharedPreferences.setMockInitialValues({});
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
    batchList = PretendBatches(batches, problem);
    serialList = PretendSerials(serials, problem);
    zones = WarehouseZoneProvider(databaseService: store);
    takes = StockTakeProvider(databaseService: store)
      ..initialize(companyId: 'c1');
    final favorites = FavoritesProvider();
    hearts.forEach(favorites.toggle);
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(places),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _Bills(),
          ),
          ChangeNotifierProvider<ProductProvider>(
            create: (_) => _Products(products, busy: productsLoading),
          ),
          ChangeNotifierProvider<StockProvider>(create: (_) => _Stock(sold)),
          ChangeNotifierProvider<VendorProvider>(
            create: (_) => _Vendors(vendors),
          ),
          ChangeNotifierProvider<PurchaseOrderProvider>(
            create: (_) => _Orders(orders),
          ),
          ChangeNotifierProvider<BatchProvider>(create: (_) => batchList),
          ChangeNotifierProvider<CategoryProvider>(
            create: (_) => _Categories(categories),
          ),
          ChangeNotifierProvider<SerialProvider>(create: (_) => serialList),
          ChangeNotifierProvider<ServiceJobProvider>(
            create: (_) => _Jobs(jobs),
          ),
          ChangeNotifierProvider<WarehouseZoneProvider>(create: (_) => zones),
          ChangeNotifierProvider<StockTakeProvider>(create: (_) => takes),
          ChangeNotifierProvider<FavoritesProvider>(create: (_) => favorites),
        ],
        child: MaterialApp(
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
    await tester.pump(const Duration(milliseconds: 400));
  }
}
