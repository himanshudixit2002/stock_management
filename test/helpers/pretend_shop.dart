import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/providers/notification_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/services/shop_settings.dart';

import 'exact_firestore.dart';
import 'firebase_test_setup.dart';

class PretendAuth extends AuthProvider {
  PretendAuth({this.companyName = 'My Shop'});

  String companyName;

  @override
  UserModel? get currentUser => testOwner(companyName: companyName);

  @override
  Future<bool> renameWorkspace(String name) async {
    companyName = name;
    return true;
  }
}

class PretendCategories extends CategoryProvider {
  final list = <CategoryModel>[];

  @override
  List<CategoryModel> get categories => list;

  @override
  String? validateCategoryName(String name, {String? excludeId}) =>
      list.any((c) => c.name.toLowerCase() == name.trim().toLowerCase())
      ? 'exists'
      : null;

  @override
  Future<CategoryModel?> addCategory(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) async {
    final made = CategoryModel(
      id: 'cat-${list.length + 1}',
      name: name,
      createdAt: DateTime(2026),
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

/// The internet, which can go away. A save then does what it does in the real
/// database: the change is here at once, and only the answer is late.
class PretendLine {
  Completer<void>? _away;
  bool _takes = true;

  void cut() => _away = Completer<void>();

  /// Back again. With [taken] false the server refuses what was kept for it.
  void back({bool taken = true}) {
    _takes = taken;
    _away?.complete();
    _away = null;
  }

  Future<bool> send(Future<bool> save) async {
    final away = _away;
    final ok = await save;
    if (away == null) return ok;
    await away.future;
    return ok && _takes;
  }
}

class PretendSettings extends SettingsProvider {
  PretendSettings(this.line, {super.firestore});
  final PretendLine line;

  @override
  Future<bool> applyNeeds(
    Set<String> needs, {
    required bool billingOn,
    bool fromScratch = false,
    WorkspaceSetupRecord? setup,
    List<String> locations = const [],
    List<String> sizes = const [],
    List<String> brands = const [],
    List<String> units = const [],
  }) => line.send(
    super.applyNeeds(
      needs,
      billingOn: billingOn,
      fromScratch: fromScratch,
      setup: setup,
      locations: locations,
      sizes: sizes,
      brands: brands,
      units: units,
    ),
  );

  @override
  Future<bool> addCompany(String name) => line.send(super.addCompany(name));

  @override
  Future<bool> setLowStockDefault(int limit) =>
      line.send(super.setLowStockDefault(limit));
}

class PretendBilling extends BillingSettingsProvider {
  PretendBilling(this.line, {super.firestore});
  final PretendLine line;

  @override
  Future<bool> change(BillingSettings Function(BillingSettings now) edit) =>
      line.send(super.change(edit));

  @override
  Future<bool> updateSwitches({
    required bool billingEnabled,
    required bool enableTax,
  }) => line.send(
    super.updateSwitches(billingEnabled: billingEnabled, enableTax: enableTax),
  );
}

class PretendProducts extends ProductProvider {
  final list = <ProductModel>[];

  @override
  List<ProductModel> get allProducts => list;
  @override
  List<ProductModel> get analyticsProducts => list;
  @override
  int get totalProducts => list.length;

  /// Somebody puts a product in.
  void put(String name) {
    final now = DateTime(2026);
    list.add(
      ProductModel(
        id: name,
        name: name,
        categoryId: 'c',
        categoryName: 'c',
        quantity: 1,
        createdAt: now,
        updatedAt: now,
        createdBy: '',
        createdByName: '',
        updatedBy: '',
        updatedByName: '',
      ),
    );
    notifyListeners();
  }
}

/// A shop whose settings are the app's own providers saving into a pretend
/// database, so a test sees what a real save would leave behind.
class PretendShop {
  PretendShop._(this.db, this.line, this.settings, this.billing);

  final FakeFirebaseFirestore db;
  final PretendLine line;
  final SettingsProvider settings;
  final BillingSettingsProvider billing;
  final auth = PretendAuth();
  final categories = PretendCategories();
  final products = PretendProducts();
  final alerts = NotificationProvider();
  final theme = ThemeProvider();
  final home = HomeCustomizationProvider();

  static const companyId = 'c1';

  static Future<PretendShop> open({
    Set<String> needs = const {'billing'},
    Map<String, Object?> settings = const {},
  }) async {
    SharedPreferences.setMockInitialValues({});
    final db = ExactFirestore();
    await db.collection('companies').doc(companyId).set({
      'name': 'My Shop',
      'settings': {...settings},
    });
    final line = PretendLine();
    final shop = PretendShop._(
      db,
      line,
      PretendSettings(line, firestore: db),
      PretendBilling(line, firestore: db),
    );
    await shop.settings.initialize(companyId);
    await shop.billing.initialize(
      companyId,
      companySettings: shop.settings.rawSettings,
    );
    await shop.home.setCompanyId(companyId);
    await shop.now.needs.save(needs);
    return shop;
  }

  /// The settings as they stand.
  ShopSettings get now => ShopSettings(
    auth: auth,
    settings: settings,
    billing: billing,
    categories: categories,
    products: products,
    alerts: alerts,
    theme: theme,
    home: home,
    visibility: FeatureVisibility(
      permissions: {for (final key in AppPermissions.allKeys) key: true},
      gates: FeatureGateState(
        billing: billing.billingEnabled,
        barcode: settings.barcodeEnabled,
        vendors: settings.vendorsEnabled,
        pricing: settings.pricingEnabled,
        hiddenFeatures: settings.hiddenFeatures,
      ),
      plan: settings.plan,
      tailored: settings.isSetUp,
    ),
  );

  /// What the database holds under `settings`.
  Future<Map<String, dynamic>> saved() async {
    final doc = await db.collection('companies').doc(companyId).get();
    return Map<String, dynamic>.from(doc.data()!['settings'] as Map);
  }

  List<SingleChildWidget> get providers => [
    ChangeNotifierProvider<AuthProvider>.value(value: auth),
    ChangeNotifierProvider<SettingsProvider>.value(value: settings),
    ChangeNotifierProvider<BillingSettingsProvider>.value(value: billing),
    ChangeNotifierProvider<CategoryProvider>.value(value: categories),
    ChangeNotifierProvider<ProductProvider>.value(value: products),
    ChangeNotifierProvider<NotificationProvider>.value(value: alerts),
    ChangeNotifierProvider<ThemeProvider>.value(value: theme),
    ChangeNotifierProvider<HomeCustomizationProvider>.value(value: home),
  ];
}

/// [child] without endless movement, which would keep pumpAndSettle waiting.
Widget stillApp({
  required List<SingleChildWidget> providers,
  required Widget child,
  ThemeData? theme,
  Map<String, WidgetBuilder> routes = const {},
  double textScale = 1,
}) => MultiProvider(
  providers: providers,
  child: MaterialApp(
    theme: theme,
    routes: routes,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: true,
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    home: child,
  ),
);
