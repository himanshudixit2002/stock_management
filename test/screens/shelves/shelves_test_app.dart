import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/place_work.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/screens/shelves/shelves_screen.dart';
import 'package:stock_management/services/shelf_book.dart';
import 'package:stock_management/utils/category_tree.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/pretend_shop.dart';

/// Somebody with the rights a test gives them.
class _Person extends AuthProvider {
  _Person(this.rights);
  final Set<String>? rights;

  @override
  UserModel? get currentUser => UserModel(
    uid: 'u1',
    name: 'Raju',
    email: 'raju@shop.test',
    // Without [rights] it is the owner.
    role: rights == null ? 'admin' : 'staff',
    roleId: rights == null ? 'owner' : 'helper',
    companyId: ShelvesTestApp.company,
    companyName: 'My Shop',
    createdAt: DateTime(2026),
    permissions: {
      if (rights case final rights?)
        for (final key in AppPermissions.allKeys) key: rights.contains(key),
    },
  );
}

/// The categories of the pretend database, as they change.
/// The real database tells whoever listens at once, and answers later.
class _Book extends ShelfBook {
  _Book(this.app) : super(companyId: ShelvesTestApp.company, firestore: app.db);
  final ShelvesTestApp app;

  @override
  Future<ShelvesChanged> change({
    required String title,
    Iterable<String> productIds = const [],
    Map<String, Object?> fields = const {},
    Map<String, Object?>? Function(String id, Map<String, dynamic> now)?
    fieldsOf,
    Beside beside = const Beside(),
    required String userId,
    required String userName,
    String? changeId,
    void Function(int done, int all)? onStep,
  }) async {
    final done = await super.change(
      title: title,
      productIds: productIds,
      fields: fields,
      fieldsOf: fieldsOf,
      beside: beside,
      userId: userId,
      userName: userName,
      changeId: changeId,
      onStep: onStep,
    );
    if (app.answersAfter case final late?) await Future<void>.delayed(late);
    return done;
  }
}

class _Categories extends CategoryProvider {
  _Categories(this.app) {
    _listens = app.col('categories').snapshots().listen((all) {
      list = [for (final d in all.docs) CategoryModel.fromMap(d.data(), d.id)];
      CategoryTree.now = CategoryTree(list);
      notifyListeners();
    });
  }
  final ShelvesTestApp app;
  late final StreamSubscription<Object?> _listens;
  List<CategoryModel> list = [];
  var _made = 0;

  @override
  List<CategoryModel> get categories => list;

  @override
  CategoryModel fresh(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) => CategoryModel(
    id: 'new-${++_made}',
    name: name,
    createdAt: DateTime(2026),
  );

  @override
  void dispose() {
    _listens.cancel();
    super.dispose();
  }
}

class _Products extends ProductProvider {
  List<ProductModel> list = [];

  @override
  bool get isLoading => false;
  @override
  List<ProductModel> get analyticsProducts => list;
  @override
  Future<void> loadAnalytics({bool force = false}) async {}
  @override
  Map<String, int> get piecesByPlace => {
    for (final p in list) ...p.locationQuantities,
  };

  @override
  void applyFields(Map<String, Map<String, Object?>> changes) {
    if (changes.isEmpty) return;
    list = [
      for (final p in list)
        if (changes[p.id] case final fields?)
          ProductModel.fromMap({...p.toMap(), ...fields}, p.id)
        else
          p,
    ];
    notifyListeners();
  }
}

/// The shelves page over a shop in a pretend database that behaves like the
/// real one.
class ShelvesTestApp {
  ShelvesTestApp._(this.db, this.settings);

  static const company = PretendShop.companyId;

  final ExactFirestore db;

  /// How long an answer takes when those who listen know already.
  Duration? answersAfter;
  final SettingsProvider settings;
  late final _Categories categories = _Categories(this);
  final products = _Products();

  dynamic col(String name) =>
      db.collection('companies').doc(company).collection(name);

  /// [goods]: name, category, company, and pieces in each place. [small]: the
  /// name of a small shelf and the big one it hangs on.
  static Future<ShelvesTestApp> open({
    List<String> categories = const [],
    Map<String, String> small = const {},
    Map<String, String> sizes = const {},
    List<String> companies = const [],
    List<String> places = const ['Shop'],
    List<(String name, String on, String by)> goods = const [],
    Map<String, Map<String, int>> lies = const {},
  }) async {
    final db = ExactFirestore();
    await db.collection('companies').doc(company).set({
      'name': 'My Shop',
      'settings': {
        'companies': companies,
        'locations': places,
        'sizes': {...sizes.values}.toList(),
      },
    });
    final shop = db.collection('companies').doc(company);
    for (final name in categories) {
      await shop.collection('categories').doc(name.toLowerCase()).set({
        'name': name,
        'parentId': ?small[name]?.toLowerCase(),
      });
    }
    for (final (name, on, by) in goods) {
      final at = lies[name] ?? {places.first: 5};
      await shop.collection('products').doc(name).set({
        'name': name,
        'categoryId': on.toLowerCase(),
        'categoryName': on,
        'company': by,
        'size': sizes[name] ?? '',
        'quantity': at.values.fold<int>(0, (all, n) => all + n),
        'locationQuantities': at,
        'sellingPrice': 10,
        'lowStockThreshold': 1,
      });
    }
    final settings = PretendSettings(PretendLine(), firestore: db);
    await settings.initialize(company);
    final app = ShelvesTestApp._(db, settings);
    await app.load();
    return app;
  }

  Future<void> load() async {
    final docs = await db
        .collection('companies')
        .doc(company)
        .collection('products')
        .get();
    products.list = [
      for (final d in docs.docs) ProductModel.fromMap(d.data(), d.id),
    ];
  }

  /// The pages that were opened: address and argument.
  final opened = <(String?, Object?)>[];

  Future<void> show(
    WidgetTester tester, {
    Widget? page,
    ShelvesView view = ShelvesView.categories,
    Set<String>? rights,
    Size size = const Size(390, 844),
    double text = 1,
    bool night = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: _Person(rights)),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<CategoryProvider>.value(value: categories),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider(
            create: (_) => BillingSettingsProvider(firestore: db),
          ),
          ChangeNotifierProvider(
            create: (_) => PlaceWork(settings: settings, products: products),
          ),
          ChangeNotifierProvider(create: (_) => StockProvider()),
          ChangeNotifierProvider(create: (_) => VendorProvider()),
          ChangeNotifierProvider(create: (_) => PurchaseOrderProvider()),
        ],
        child: MaterialApp(
          theme: night ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(text),
            ),
            child: child!,
          ),
          onGenerateRoute: (route) {
            opened.add((route.name, route.arguments));
            return MaterialPageRoute<void>(
              settings: route,
              builder: (_) => Scaffold(body: Text('page ${route.name}')),
            );
          },
          home:
              page ??
              ShelvesScreen(key: UniqueKey(), view: view, book: _Book(this)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// What the database says about a product now.
  Future<(String, String, String)> stands(String product) async {
    final p =
        (await db
                .collection('companies')
                .doc(company)
                .collection('products')
                .doc(product)
                .get())
            .data()!;
    return (
      '${p['categoryId']}',
      '${p['categoryName']}',
      '${p['company'] ?? ''}',
    );
  }

  Future<List<String>> shelves() async => [
    for (final d
        in (await db
                .collection('companies')
                .doc(company)
                .collection('categories')
                .get())
            .docs)
      '${d.data()['name']}',
  ]..sort();

  /// The address that leads to a product.
  static const productPage = AppRoutes.productDetail;
}

/// The rights of a helper who writes products down.
const writesProducts = {
  AppPermissions.viewProducts,
  AppPermissions.addProducts,
  AppPermissions.editProducts,
};
