import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../config/feature_visibility.dart';
import '../models/billing_settings_model.dart';
import '../models/product_model.dart';
import '../models/user_model.dart';
import '../providers/auth_provider.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/category_provider.dart';
import '../providers/home_customization_provider.dart';
import '../providers/notification_provider.dart';
import '../providers/product_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/theme_provider.dart';
import '../utils/hidden_amounts.dart';
import '../utils/signup_defaults.dart';
import 'unsent_changes.dart';
import 'workspace_needs.dart';

/// Every place a setting lives, behind one door.
///
/// An owner thinks of "my settings". The app keeps them in the shop's own
/// settings, the bill settings, the category list, and on the phone itself.
/// Setup and Nova read and change them all through here, so neither has to
/// know which is which. Each change goes through the same provider the Settings
/// screens use, under the person's own permissions.
class ShopSettings {
  const ShopSettings({
    required this.auth,
    required this.settings,
    required this.billing,
    required this.categories,
    required this.products,
    required this.alerts,
    required this.theme,
    required this.home,
    required this.visibility,
  });

  final AuthProvider auth;
  final SettingsProvider settings;
  final BillingSettingsProvider billing;
  final CategoryProvider categories;
  final ProductProvider products;
  final NotificationProvider alerts;
  final ThemeProvider theme;
  final HomeCustomizationProvider home;
  final FeatureVisibility visibility;

  factory ShopSettings.read(BuildContext context) =>
      ShopSettings._from(context, listen: false);

  /// Rebuilds the caller when any of them changes.
  factory ShopSettings.watch(BuildContext context) =>
      ShopSettings._from(context, listen: true);

  factory ShopSettings._from(BuildContext context, {required bool listen}) {
    T get<T>() => Provider.of<T>(context, listen: listen);
    return ShopSettings(
      auth: get<AuthProvider>(),
      settings: get<SettingsProvider>(),
      billing: get<BillingSettingsProvider>(),
      categories: get<CategoryProvider>(),
      products: get<ProductProvider>(),
      alerts: get<NotificationProvider>(),
      theme: get<ThemeProvider>(),
      home: get<HomeCustomizationProvider>(),
      visibility: listen
          ? FeatureVisibility.watch(context)
          : FeatureVisibility.read(context),
    );
  }

  BillingSettings get bill => billing.settings;
  WorkspaceNeeds get needs => WorkspaceNeeds(settings, billing);
  UserModel? get user => auth.currentUser;

  bool hasNeed(String id) => needs.active.contains(id);

  /// Reads the shop's settings again: another phone may have changed them since
  /// the app was opened here. While something of ours is still on its way, that
  /// is the newer one.
  Future<void> refresh() async {
    if (UnsentChanges.instance.value > 0) return;
    final fresh = await settings.refresh();
    if (fresh == null) return;
    final bill = fresh['billing'];
    billing.refresh(bill is Map ? Map<String, dynamic>.from(bill) : null);
  }

  Future<bool> changeBill(BillingSettings Function(BillingSettings now) edit) =>
      billing.change(edit);

  /// The name on bills, and on the workspace too while it still has the
  /// stand-in it was given at sign-up. One people already work in keeps its
  /// own name: other members hold a copy of it.
  Future<bool> rename(String name) async {
    final standIn =
        user?.companyName == kDefaultSignupCompanyName && name.isNotEmpty;
    final saved = await Future.wait([
      if (standIn) auth.renameWorkspace(name),
      changeBill((now) => now.copyWith(businessName: name)),
    ]);
    return saved.every((ok) => ok);
  }

  /// Adds the names the shop does not have yet. True when none failed.
  Future<bool> addCategories(Iterable<String> names) async {
    final added = <String>{};
    final made = await Future.wait([
      for (final name in names)
        if (categories.validateCategoryName(name) == null &&
            added.add(name.trim().toLowerCase()))
          categories.addCategory(
            name,
            userId: user?.uid ?? '',
            userName: user?.name ?? '',
          ),
    ]);
    return made.every((category) => category != null);
  }

  /// Takes a category off the list, only when it is sure to be empty: with
  /// more products than are loaded here, one of them could be in it.
  Future<bool> removeCategory(String name) async {
    final found = categories.categories
        .where((c) => c.name.trim().toLowerCase() == name.trim().toLowerCase())
        .firstOrNull;
    if (found == null) return true;
    final loaded = products.analyticsProducts;
    if (loaded.length < products.totalProducts ||
        loaded.any((p) => p.categoryId == found.id)) {
      return false;
    }
    return categories.deleteCategory(found.id);
  }

  bool get amountsHidden => HiddenAmounts.instance.value;

  Future<bool> hideAmounts(bool hide) async {
    if (amountsHidden != hide) await HiddenAmounts.instance.toggle();
    return true;
  }

  /// Up to [count] of the shop's own products with a price, for previews.
  List<ProductModel> pricedProducts(int count) => [
    for (final p in products.analyticsProducts)
      if (p.sellingPrice > 0) p,
  ].take(count).toList();
}
