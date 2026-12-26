/// Every setting the app has, as data.
///
/// Settings used to be a single screen that built forty-odd rows inline, which
/// made two things impossible. Search could only ever match the rows that
/// happened to be built, so "currency", "gst" and "expiry" — all real settings,
/// all living one page deeper — returned nothing. And gating was hand-written
/// per row, which had already drifted from [FeatureMap]: Import and Export
/// ignored their permission keys entirely, and three team destinations sat
/// behind an `isAdmin` check that made the permissions granting them
/// unreachable.
///
/// Declaring the settings as a `const` catalog fixes both at the root. Search
/// indexes leaves, not widgets, so it finds a setting wherever it lives; and a
/// leaf pointing at a catalogued feature states no permissions of its own, so
/// it cannot disagree with the rest of the app.
///
/// This file is deliberately free of widgets and `BuildContext` (it holds
/// `IconData` and `Color` the same way [FeatureMap] does) so the whole thing is
/// unit-testable without a widget tree. It also must stay out of any deferred
/// library: the router, the hub and every sub-page all read it.
library;

import 'package:flutter/material.dart';

import '../models/company_plan_model.dart';
import '../utils/stock_rights.dart';
import 'feature_access.dart';
import 'feature_map.dart';
import 'home_actions.dart' show HomeActionFeatureGate;
import 'permissions.dart';
import 'routes.dart';
import 'theme.dart';

// -----------------------------------------------------------------------------
// Categories
// -----------------------------------------------------------------------------

/// The hub rows. One category is one row on the Settings tab and one page
/// behind it, except [account], [notifications], [billing] and [plan], which
/// point at screens that already existed.
enum SettingsCategoryId {
  account,
  appearance,
  notifications,
  features,
  billing,
  catalog,
  people,
  team,
  data,
  plan,
  help,
}

/// The headings the hub rows sit under, in order.
enum SettingsHubGroup {
  business('Your business'),
  you('For you'),
  more('More');

  const SettingsHubGroup(this.title);
  final String title;
}

class SettingsCategory {
  const SettingsCategory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.route,
    this.group = SettingsHubGroup.you,
    this.sortOrder = 0,
  });

  final SettingsCategoryId id;
  final SettingsHubGroup group;
  final String title;

  /// Shown while the providers backing the live summary are still loading.
  final String subtitle;
  final IconData icon;
  final Color accent;
  final String route;
  final int sortOrder;
}

// -----------------------------------------------------------------------------
// Destinations
// -----------------------------------------------------------------------------

/// Where tapping a setting goes.
///
/// [anchor] is handed to the destination as its route argument so the page can
/// scroll to and flash the group the search hit named. Anchors are per group,
/// not per field: a page has five or six, and adding a field never needs a new
/// one.
sealed class SettingsDestination {
  const SettingsDestination();
}

/// A plain named route.
class RouteTarget extends SettingsDestination {
  const RouteTarget(this.route, {this.anchor});

  final String route;
  final String? anchor;
}

/// A destination catalogued in [FeatureMap]. The route *and* the gating both
/// come from the [FeatureEntry], so nothing is restated here and nothing can
/// drift.
class FeatureTarget extends SettingsDestination {
  const FeatureTarget(this.featureId, {this.anchor});

  final String featureId;
  final String? anchor;
}

/// Opens a sheet on the destination page rather than pushing a route of its
/// own — the three "manage this list" editors.
class SheetTarget extends SettingsDestination {
  const SheetTarget(this.route, this.actionId);

  final String route;
  final String actionId;
}

/// A legal page: the marketing site on web, the in-app screen on native. The
/// branch used to be repeated at all four call sites.
class LinkTarget extends SettingsDestination {
  const LinkTarget({required this.url, required this.nativeRoute});

  final String url;
  final String nativeRoute;
}

/// A control that lives on the destination page itself — the theme switch, a
/// company toggle, the tax rate field. Search still navigates to page+anchor.
class InlineTarget extends SettingsDestination {
  const InlineTarget(this.route, this.anchor);

  final String route;
  final String anchor;
}

/// The route a destination leads to, native-side.
String routeOf(SettingsDestination destination) => switch (destination) {
  RouteTarget(:final route) => route,
  SheetTarget(:final route) => route,
  InlineTarget(:final route) => route,
  LinkTarget(:final nativeRoute) => nativeRoute,
  FeatureTarget(:final featureId) =>
    FeatureMap.getById(featureId)?.route ?? AppRoutes.settings,
};

/// The anchor a destination carries, if any.
String? anchorOf(SettingsDestination destination) => switch (destination) {
  RouteTarget(:final anchor) => anchor,
  FeatureTarget(:final anchor) => anchor,
  InlineTarget(:final anchor) => anchor,
  SheetTarget(:final actionId) => actionId,
  LinkTarget() => null,
};

// -----------------------------------------------------------------------------
// Visibility
// -----------------------------------------------------------------------------

/// Platforms a setting exists on. The notification tray is Android-only, and
/// the legal pages differ between web and native.
enum SettingsPlatform { any, webOnly, nativeOnly }

/// Why a setting is or is not shown — as data, not a closure, so the catalog
/// stays `const` and every rule is testable without building a widget.
class SettingsVisibility {
  const SettingsVisibility({
    this.featureId,
    this.alsoOpen = const [],
    this.permissionAny = const [],
    this.permissionAll = const [],
    this.gates = const <HomeActionFeatureGate>[],
    this.platform = SettingsPlatform.any,
  });

  /// Delegate the whole decision to [FeatureMap.isVisible]. Set implicitly for
  /// a [FeatureTarget], so those leaves declare no permissions at all.
  final String? featureId;

  /// Features that must not be switched off in super admin either. Whether the shop
  /// itself has put them away does not matter.
  final List<String> alsoOpen;

  /// Any one of these permissions is enough.
  final List<String> permissionAny;

  /// All of these permissions are required.
  final List<String> permissionAll;

  /// Company feature switches that must all be on.
  final List<HomeActionFeatureGate> gates;

  final SettingsPlatform platform;

  static const SettingsVisibility visible = SettingsVisibility();
}

/// Everything [isSettingVisible] needs, gathered once per build.
class SettingsVisibilityContext {
  const SettingsVisibilityContext({
    required this.permissions,
    required this.gates,
    required this.isWeb,
    this.plan,
  });

  /// `UserModel.effectivePermissions` — already `allTrue()` for admins, which
  /// is why nothing in this file needs an `isAdmin` concept.
  final Map<String, bool> permissions;

  final FeatureGateState gates;
  final bool isWeb;
  final CompanyPlan? plan;

  bool has(String key) => permissions[key] == true;
}

/// True when [leaf] should be shown to the user described by [ctx].
bool isSettingVisible(SettingsLeaf leaf, SettingsVisibilityContext ctx) {
  final v = leaf.visibility;

  switch (v.platform) {
    case SettingsPlatform.webOnly:
      if (!ctx.isWeb) return false;
    case SettingsPlatform.nativeOnly:
      if (ctx.isWeb) return false;
    case SettingsPlatform.any:
      break;
  }

  final destination = leaf.destination;
  final featureId =
      v.featureId ??
      (destination is FeatureTarget ? destination.featureId : null);
  if (featureId != null) {
    final entry = FeatureMap.getById(featureId);
    // Fail closed. A catalogue test asserts no id ever reaches this.
    if (entry == null) return false;
    final visible = FeatureMap.isVisible(
      entry,
      ctx.permissions,
      // All four passed explicitly: isVisible defaults billing to false and
      // the other three to true, so omitting any of them silently shows rows
      // for a switch that is off.
      billingEnabled: ctx.gates.billing,
      barcodeEnabled: ctx.gates.barcode,
      vendorsEnabled: ctx.gates.vendors,
      pricingEnabled: ctx.gates.pricing,
      plan: ctx.plan,
      hiddenFeatures: ctx.gates.hiddenFeatures,
    );
    if (!visible) return false;
  }

  if (ctx.plan case final plan?) {
    // A row that leads to a page of a feature goes with it.
    final page = destination is RouteTarget
        ? FeatureMap.ofRoute(destination.route)
        : null;
    if (![...v.alsoOpen, ?page].every((id) => FeatureMap.isInPlan(id, plan))) {
      return false;
    }
  }
  for (final key in v.permissionAll) {
    if (!ctx.has(key)) return false;
  }
  if (v.permissionAny.isNotEmpty && !v.permissionAny.any(ctx.has)) {
    return false;
  }
  for (final gate in v.gates) {
    if (!ctx.gates.isOn(gate)) return false;
  }
  return true;
}

// -----------------------------------------------------------------------------
// Leaves
// -----------------------------------------------------------------------------

/// One setting: a row a user can tap, or a control they can change.
class SettingsLeaf {
  const SettingsLeaf({
    required this.id,
    required this.category,
    required this.title,
    required this.icon,
    required this.accent,
    required this.destination,
    this.group,
    this.subtitle,
    this.keywords = const [],
    this.visibility = SettingsVisibility.visible,
    this.sortOrder = 0,
  });

  /// Stable dotted id, e.g. `billing.taxRate`. Tests pin behaviour to these,
  /// so renaming one is a breaking change.
  final String id;

  final SettingsCategoryId category;
  final String title;

  /// Second breadcrumb crumb, e.g. `Tax` in "Billing & invoicing · Tax". Also
  /// the anchor's human name.
  final String? group;

  final String? subtitle;

  /// Words a user might search that appear in neither title nor subtitle —
  /// "gst" for the tax rate, "symbol" for the currency, "sso" for roles.
  final List<String> keywords;

  final IconData icon;
  final Color accent;
  final SettingsDestination destination;
  final SettingsVisibility visibility;
  final int sortOrder;
}

// -----------------------------------------------------------------------------
// The catalog
// -----------------------------------------------------------------------------

class SettingsCatalog {
  SettingsCatalog._();

  static const List<SettingsCategory> categories = [
    SettingsCategory(
      id: SettingsCategoryId.account,
      group: SettingsHubGroup.you,
      title: 'Your account',
      subtitle: 'Name, password and account removal',
      icon: Icons.person_rounded,
      accent: AppTheme.primaryColor,
      route: AppRoutes.profile,
      sortOrder: 0,
    ),
    SettingsCategory(
      id: SettingsCategoryId.billing,
      group: SettingsHubGroup.business,
      title: 'Bills and GST',
      subtitle: 'Business name, GST, bill numbers and UPI',
      icon: Icons.receipt_long_rounded,
      accent: AppTheme.successColor,
      route: AppRoutes.billingSettings,
      sortOrder: 1,
    ),
    SettingsCategory(
      id: SettingsCategoryId.features,
      group: SettingsHubGroup.business,
      title: 'What the app shows',
      subtitle: 'Choose what your business needs',
      icon: Icons.toggle_on_rounded,
      accent: AppTheme.infoColor,
      route: AppRoutes.settingsFeatures,
      sortOrder: 2,
    ),
    SettingsCategory(
      id: SettingsCategoryId.catalog,
      group: SettingsHubGroup.business,
      title: 'Product lists',
      subtitle: 'Categories, units, brands and places',
      icon: Icons.sell_rounded,
      accent: AppTheme.indigoColor,
      route: AppRoutes.settingsCatalog,
      sortOrder: 3,
    ),
    SettingsCategory(
      id: SettingsCategoryId.people,
      group: SettingsHubGroup.business,
      title: 'People',
      subtitle: 'Who works here, and what each may do',
      icon: Icons.people_rounded,
      accent: AppTheme.primaryColor,
      route: AppRoutes.userManagement,
      sortOrder: 4,
    ),
    SettingsCategory(
      id: SettingsCategoryId.team,
      group: SettingsHubGroup.business,
      title: 'Customers and suppliers',
      subtitle: 'Who you trade with',
      icon: Icons.handshake_rounded,
      accent: AppTheme.indigoColor,
      route: AppRoutes.settingsTeam,
      sortOrder: 5,
    ),
    SettingsCategory(
      id: SettingsCategoryId.appearance,
      group: SettingsHubGroup.you,
      title: 'Look and home screen',
      subtitle: 'Light or dark, and what is on Home',
      icon: Icons.palette_rounded,
      accent: AppTheme.accentColor,
      route: AppRoutes.settingsAppearance,
      sortOrder: 6,
    ),
    SettingsCategory(
      id: SettingsCategoryId.notifications,
      group: SettingsHubGroup.you,
      title: 'Alerts',
      subtitle: 'Low stock, expiry and late bills',
      icon: Icons.notifications_active_rounded,
      accent: AppTheme.warningColor,
      route: AppRoutes.notificationSettings,
      sortOrder: 7,
    ),
    SettingsCategory(
      id: SettingsCategoryId.data,
      group: SettingsHubGroup.more,
      title: 'Lists and tools',
      subtitle: 'Bring a list, take one out, change many',
      icon: Icons.dataset_rounded,
      accent: AppTheme.violetColor,
      route: AppRoutes.settingsData,
      sortOrder: 8,
    ),
    SettingsCategory(
      id: SettingsCategoryId.plan,
      group: SettingsHubGroup.more,
      title: 'What you can use',
      subtitle: 'Every feature, and what it costs',
      icon: Icons.redeem_rounded,
      accent: AppTheme.infoColor,
      route: AppRoutes.planFeatures,
      sortOrder: 9,
    ),
    SettingsCategory(
      id: SettingsCategoryId.help,
      group: SettingsHubGroup.more,
      title: 'Help and about',
      subtitle: 'Ask how it works, policies and app version',
      icon: Icons.help_outline_rounded,
      accent: AppTheme.cyanColor,
      route: AppRoutes.settingsHelp,
      sortOrder: 10,
    ),
  ];

  /// Every setting in the app, flat. Order within a category is [sortOrder].
  static const List<SettingsLeaf> leaves = [
    // ------------------------------------------------------------------ account
    SettingsLeaf(
      id: 'account.profile',
      category: SettingsCategoryId.account,
      group: 'Profile',
      title: 'Name and phone',
      subtitle: 'Your display name and contact number',
      keywords: ['profile', 'edit profile', 'display name', 'contact'],
      icon: Icons.badge_rounded,
      accent: AppTheme.primaryColor,
      destination: RouteTarget(AppRoutes.profile, anchor: 'account.profile'),
    ),
    SettingsLeaf(
      id: 'account.email',
      category: SettingsCategoryId.account,
      group: 'Profile',
      title: 'Email address',
      subtitle: 'The address you sign in with — cannot be changed',
      keywords: ['email', 'sign in', 'login', 'username'],
      icon: Icons.alternate_email_rounded,
      accent: AppTheme.infoColor,
      destination: RouteTarget(AppRoutes.profile, anchor: 'account.info'),
      sortOrder: 1,
    ),
    SettingsLeaf(
      id: 'account.password',
      category: SettingsCategoryId.account,
      group: 'Security',
      title: 'Change password',
      subtitle: 'Update the password for this account',
      keywords: ['password', 'security', 'credentials', 'reset'],
      icon: Icons.lock_rounded,
      accent: AppTheme.warningColor,
      destination: RouteTarget(AppRoutes.profile, anchor: 'account.security'),
      sortOrder: 2,
    ),
    SettingsLeaf(
      id: 'account.delete',
      category: SettingsCategoryId.account,
      group: 'Danger zone',
      title: 'Delete account',
      subtitle: 'Permanently remove your account and its data',
      keywords: ['delete', 'remove', 'close account', 'danger', 'erase'],
      icon: Icons.delete_forever_rounded,
      accent: AppTheme.dangerColor,
      destination: RouteTarget(AppRoutes.profile, anchor: 'account.danger'),
      sortOrder: 3,
    ),

    // --------------------------------------------------------------- appearance
    SettingsLeaf(
      id: 'appearance.theme',
      category: SettingsCategoryId.appearance,
      group: 'Theme',
      title: 'Theme',
      subtitle: 'Follow the system, or force light or dark',
      keywords: [
        'dark',
        'light',
        'night mode',
        'colour',
        'color',
        'appearance',
      ],
      icon: Icons.dark_mode_rounded,
      accent: AppTheme.accentColor,
      destination: InlineTarget(
        AppRoutes.settingsAppearance,
        'appearance.theme',
      ),
    ),
    SettingsLeaf(
      id: 'appearance.textSize',
      category: SettingsCategoryId.appearance,
      group: 'Words',
      title: 'Size of the words',
      subtitle: 'Make everything easier to read',
      keywords: ['text size', 'font', 'big', 'large', 'letters', 'bada'],
      icon: Icons.format_size_rounded,
      accent: AppTheme.accentColor,
      destination: InlineTarget(
        AppRoutes.settingsAppearance,
        'appearance.textSize',
      ),
    ),
    SettingsLeaf(
      id: 'appearance.hideAmounts',
      category: SettingsCategoryId.appearance,
      group: 'Privacy',
      title: 'Hide amounts',
      subtitle: 'Keep sales and profit off the screen',
      keywords: ['privacy', 'hide', 'private', 'eye', 'secret'],
      icon: Icons.visibility_off_rounded,
      accent: AppTheme.accentColor,
      destination: InlineTarget(
        AppRoutes.settingsAppearance,
        'appearance.hideAmounts',
      ),
    ),
    SettingsLeaf(
      id: 'appearance.quickActions',
      category: SettingsCategoryId.appearance,
      group: 'Home screen',
      title: 'Change Home',
      subtitle: 'Choose the sections and shortcuts on Home',
      keywords: [
        'home',
        'shortcut',
        'quick action',
        'customize',
        'dashboard',
        'section',
        'hide',
      ],
      icon: Icons.dashboard_customize_rounded,
      accent: AppTheme.primaryColor,
      destination: RouteTarget(AppRoutes.homeCustomization),
      sortOrder: 1,
    ),

    // ------------------------------------------------------------ notifications
    SettingsLeaf(
      id: 'notifications.tray',
      category: SettingsCategoryId.notifications,
      group: 'Delivery',
      title: 'Show alerts in the notification tray',
      subtitle: 'System notifications on this device',
      keywords: ['push', 'tray', 'system', 'android', 'banner', 'sound'],
      icon: Icons.notifications_rounded,
      accent: AppTheme.warningColor,
      destination: InlineTarget(
        AppRoutes.notificationSettings,
        'notifications.delivery',
      ),
      visibility: SettingsVisibility(
        featureId: 'alerts',
        platform: SettingsPlatform.nativeOnly,
      ),
    ),
    SettingsLeaf(
      id: 'notifications.evening',
      category: SettingsCategoryId.notifications,
      group: 'Delivery',
      title: 'Message in the evening',
      subtitle: 'What came in today, and "Close the day?"',
      keywords: [
        'evening',
        'remind',
        'reminder',
        'closing time',
        'close the day',
        'shaam',
        'yaad dilao',
      ],
      icon: Icons.nights_stay_rounded,
      accent: AppTheme.primaryColor,
      destination: InlineTarget(
        AppRoutes.notificationSettings,
        'notifications.delivery',
      ),
      visibility: SettingsVisibility(
        featureId: 'closeDay',
        alsoOpen: ['eveningMessage'],
        platform: SettingsPlatform.nativeOnly,
      ),
    ),
    SettingsLeaf(
      id: 'notifications.types',
      category: SettingsCategoryId.notifications,
      group: 'Alert me about',
      title: 'Alert types',
      subtitle: 'Out of stock, low stock, expiry, late invoices and orders',
      keywords: [
        'low stock',
        'out of stock',
        'overdue',
        'invoice',
        'purchase order',
        'alerts',
      ],
      icon: Icons.tune_rounded,
      accent: AppTheme.infoColor,
      destination: InlineTarget(
        AppRoutes.notificationSettings,
        'notifications.types',
      ),
      visibility: SettingsVisibility(featureId: 'alerts'),
      sortOrder: 1,
    ),
    SettingsLeaf(
      id: 'notifications.expiryWindow',
      category: SettingsCategoryId.notifications,
      group: 'Expiry warning window',
      title: 'Expiry warning window',
      subtitle: 'How many days ahead a batch counts as nearing expiry',
      keywords: ['expiry', 'expiring', 'batch', 'shelf life', 'days', 'window'],
      icon: Icons.event_busy_rounded,
      accent: AppTheme.dangerColor,
      destination: InlineTarget(
        AppRoutes.notificationSettings,
        'notifications.expiry',
      ),
      visibility: SettingsVisibility(
        featureId: 'alerts',
        alsoOpen: ['expiryAlerts'],
      ),
      sortOrder: 2,
    ),

    // ------------------------------------------------------------------ features
    SettingsLeaf(
      id: 'features.pricing',
      category: SettingsCategoryId.features,
      group: 'Money and reports',
      title: 'Show prices',
      subtitle: 'Cost and selling prices across the app',
      keywords: ['price', 'cost', 'selling', 'margin', 'money'],
      icon: Icons.attach_money_rounded,
      accent: AppTheme.successColor,
      destination: InlineTarget(AppRoutes.settingsFeatures, 'features.pricing'),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
      ),
    ),
    SettingsLeaf(
      id: 'features.vendors',
      category: SettingsCategoryId.features,
      group: 'Stock and buying',
      title: 'Order from suppliers',
      subtitle: 'Suppliers, and a list to buy for each',
      keywords: ['vendor', 'supplier', 'purchase', 'source'],
      icon: Icons.local_shipping_rounded,
      accent: AppTheme.indigoColor,
      destination: InlineTarget(AppRoutes.settingsFeatures, 'features.vendors'),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 1,
    ),
    SettingsLeaf(
      id: 'features.barcode',
      category: SettingsCategoryId.features,
      group: 'Stock and buying',
      title: 'Use barcodes',
      subtitle: 'Find products with the camera and print labels',
      keywords: ['barcode', 'scan', 'qr', 'camera', 'sku'],
      icon: Icons.qr_code_scanner_rounded,
      accent: AppTheme.infoColor,
      destination: InlineTarget(AppRoutes.settingsFeatures, 'features.barcode'),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 2,
    ),
    SettingsLeaf(
      id: 'features.billing',
      category: SettingsCategoryId.features,
      group: 'Selling',
      title: 'Make bills for customers',
      subtitle: 'Invoices, payments and counter sales',
      keywords: ['invoice', 'billing', 'payment', 'pos', 'sales'],
      icon: Icons.point_of_sale_rounded,
      accent: AppTheme.successColor,
      destination: InlineTarget(AppRoutes.settingsFeatures, 'features.billing'),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 3,
    ),
    SettingsLeaf(
      id: 'features.modules',
      category: SettingsCategoryId.features,
      group: 'One by one',
      title: 'Choose features one by one',
      subtitle: 'Show or hide a single screen for everyone',
      keywords: [
        'module',
        'feature',
        'credit',
        'udhaar',
        'repair',
        'manufacturing',
        'commission',
        'forecast',
        'budget',
        'hide',
        'show',
        'declutter',
        'quotation',
        'expenses',
        'serial',
        'bill of materials',
      ],
      icon: Icons.widgets_rounded,
      accent: AppTheme.accentColor,
      destination: InlineTarget(AppRoutes.settingsFeatures, 'features.modules'),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 4,
    ),

    // ------------------------------------------------------------------- billing
    // Every billing setting is saved on the company document, which only
    // admins and holders of Manage company settings may write. Gating these on
    // View invoices showed Staff a form whose Save was always refused.
    SettingsLeaf(
      id: 'billing.businessProfile',
      category: SettingsCategoryId.billing,
      group: 'Business profile',
      title: 'Business name and address',
      subtitle: 'What prints at the top of an invoice',
      keywords: ['business', 'company', 'address', 'phone', 'letterhead'],
      icon: Icons.storefront_rounded,
      accent: AppTheme.successColor,
      destination: RouteTarget(
        AppRoutes.billingSettings,
        anchor: 'billing.business',
      ),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
        gates: [HomeActionFeatureGate.billing],
      ),
    ),
    SettingsLeaf(
      id: 'billing.taxId',
      category: SettingsCategoryId.billing,
      group: 'Tax',
      title: 'Tax ID',
      subtitle: 'GSTIN, VAT or tax registration number',
      // Deliberately not 'gst': that word belongs to the rate below, which is
      // what someone typing it is nearly always after. The registration number
      // is 'gstin'.
      keywords: ['gstin', 'vat number', 'tin', 'tax id', 'registration'],
      icon: Icons.badge_rounded,
      accent: AppTheme.infoColor,
      destination: RouteTarget(
        AppRoutes.billingSettings,
        anchor: 'billing.tax',
      ),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
        gates: [HomeActionFeatureGate.billing],
      ),
      sortOrder: 1,
    ),
    SettingsLeaf(
      id: 'billing.taxRate',
      category: SettingsCategoryId.billing,
      group: 'Tax',
      title: 'Default tax rate',
      subtitle: 'Tax label, percentage and whether prices include it',
      keywords: [
        'gst',
        'vat',
        'tax',
        'rate',
        'percent',
        'inclusive',
        'sales tax',
      ],
      icon: Icons.percent_rounded,
      accent: AppTheme.warningColor,
      destination: RouteTarget(
        AppRoutes.billingSettings,
        anchor: 'billing.tax',
      ),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
        gates: [HomeActionFeatureGate.billing],
      ),
      sortOrder: 2,
    ),
    SettingsLeaf(
      id: 'billing.currency',
      category: SettingsCategoryId.billing,
      group: 'Invoice numbering',
      title: 'Currency symbol',
      subtitle: 'The symbol shown against every amount in the app',
      keywords: [
        'currency',
        'symbol',
        'rupee',
        'dollar',
        'money',
        'inr',
        'usd',
      ],
      icon: Icons.currency_exchange_rounded,
      accent: AppTheme.successColor,
      destination: RouteTarget(
        AppRoutes.billingSettings,
        anchor: 'billing.numbering',
      ),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
        gates: [HomeActionFeatureGate.billing],
      ),
      sortOrder: 3,
    ),
    SettingsLeaf(
      id: 'billing.invoiceNumbering',
      category: SettingsCategoryId.billing,
      group: 'Invoice numbering',
      title: 'Invoice prefix and next number',
      subtitle: 'How new invoice and bill numbers are made',
      keywords: [
        'invoice prefix',
        'numbering',
        'sequence',
        'next number',
        'bill',
      ],
      icon: Icons.tag_rounded,
      accent: AppTheme.infoColor,
      destination: RouteTarget(
        AppRoutes.billingSettings,
        anchor: 'billing.numbering',
      ),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
        gates: [HomeActionFeatureGate.billing],
      ),
      sortOrder: 4,
    ),
    SettingsLeaf(
      id: 'billing.terms',
      category: SettingsCategoryId.billing,
      group: 'Terms & notes',
      title: 'Payment terms and footer',
      subtitle: 'Default due days, invoice footer and standing notes',
      keywords: ['terms', 'due date', 'footer', 'notes', 'payment days'],
      icon: Icons.notes_rounded,
      accent: AppTheme.violetColor,
      destination: RouteTarget(
        AppRoutes.billingSettings,
        anchor: 'billing.terms',
      ),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
        gates: [HomeActionFeatureGate.billing],
      ),
      sortOrder: 5,
    ),
    SettingsLeaf(
      id: 'billing.upi',
      category: SettingsCategoryId.billing,
      group: 'Payments',
      title: 'UPI ID',
      subtitle: 'VPA used for invoice QR codes and payment reminders',
      keywords: ['upi', 'vpa', 'qr', 'gpay', 'phonepe', 'paytm', 'collect'],
      icon: Icons.qr_code_rounded,
      accent: AppTheme.successColor,
      destination: RouteTarget(
        AppRoutes.billingSettings,
        anchor: 'billing.bank',
      ),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
        gates: [HomeActionFeatureGate.billing],
      ),
      sortOrder: 6,
    ),

    // ------------------------------------------------------------------- catalog
    SettingsLeaf(
      id: 'catalog.categories',
      category: SettingsCategoryId.catalog,
      group: 'Your shelves',
      title: 'Categories',
      subtitle: 'What you sell: biscuits, soap, oil',
      keywords: ['category', 'group', 'classification', 'tag', 'shelves'],
      icon: Icons.shelves,
      accent: AppTheme.primaryColor,
      destination: FeatureTarget('categories'),
    ),
    SettingsLeaf(
      id: 'catalog.companies',
      category: SettingsCategoryId.catalog,
      group: 'Your shelves',
      title: 'Companies',
      subtitle: 'Who makes what you sell: Tata, Parle',
      keywords: ['company', 'brand', 'manufacturer', 'maker'],
      icon: Icons.factory_rounded,
      accent: AppTheme.infoColor,
      destination: RouteTarget(AppRoutes.categories, anchor: 'companies'),
      visibility: SettingsVisibility(
        permissionAny: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 1,
    ),
    SettingsLeaf(
      id: 'catalog.subCategories',
      category: SettingsCategoryId.catalog,
      group: 'Your shelves',
      title: 'Sizes or types',
      subtitle: 'XL, 500 g, red: what one product comes in',
      keywords: [
        'size',
        'type',
        'colour',
        'variant',
        'sub category',
        'subcategory',
        'sub-categories',
      ],
      icon: Icons.straighten_rounded,
      accent: AppTheme.accentColor,
      destination: SheetTarget(AppRoutes.settingsCatalog, 'sizes'),
      visibility: SettingsVisibility(
        permissionAny: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 2,
    ),
    SettingsLeaf(
      id: 'catalog.locations',
      category: SettingsCategoryId.catalog,
      group: 'Your shelves',
      title: 'Places',
      subtitle: 'Where your goods lie: the shop, a godown',
      keywords: [
        'location',
        'shelf',
        'store',
        'branch',
        'rack',
        'godown',
        'warehouse',
        'zone',
      ],
      icon: Icons.location_on_rounded,
      accent: AppTheme.warningColor,
      destination: RouteTarget(AppRoutes.categories, anchor: 'places'),
      visibility: SettingsVisibility(
        permissionAny: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 3,
    ),
    SettingsLeaf(
      id: 'catalog.units',
      category: SettingsCategoryId.catalog,
      group: 'Units',
      title: 'Units',
      subtitle: 'The units you count in, like pcs, box, kg',
      keywords: ['unit', 'uom', 'measure', 'pcs', 'kg', 'litre', 'nos'],
      icon: Icons.straighten_rounded,
      accent: AppTheme.successColor,
      destination: SheetTarget(AppRoutes.settingsCatalog, 'units'),
      visibility: SettingsVisibility(
        permissionAny: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 5,
    ),
    SettingsLeaf(
      id: 'catalog.lowStock',
      category: SettingsCategoryId.catalog,
      group: 'Stock',
      title: 'When stock counts as low',
      subtitle: 'Where the low stock limit of a new product starts',
      keywords: ['low stock', 'limit', 'minimum', 'reorder', 'threshold'],
      icon: Icons.trending_down_rounded,
      accent: AppTheme.warningColor,
      destination: InlineTarget(AppRoutes.settingsCatalog, 'catalog.lowStock'),
      visibility: SettingsVisibility(
        permissionAny: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 7,
    ),
    SettingsLeaf(
      id: 'catalog.unitConversions',
      category: SettingsCategoryId.catalog,
      group: 'Units',
      title: 'Unit conversions',
      subtitle: 'Set 1 box = 10 pcs once for a category, brand or size',
      keywords: [
        'conversion',
        'convert',
        'pack',
        'box',
        'pieces',
        'carton',
        'dozen',
        'units per pack',
      ],
      icon: Icons.autorenew_rounded,
      accent: AppTheme.violetColor,
      destination: RouteTarget(AppRoutes.unitConversions),
      visibility: SettingsVisibility(
        permissionAny: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 6,
    ),

    // ---------------------------------------------------------------------- team
    SettingsLeaf(
      id: 'team.users',
      category: SettingsCategoryId.people,
      group: 'People',
      title: 'People',
      subtitle: 'Give a key, and choose what each may do',
      keywords: [
        'user', 'user management', 'staff', 'team', 'invite', 'member', //
        'employee', 'helper', 'key', 'digits', 'special permission',
        'override', 'exception', 'per user', 'grant', 'remove staff',
      ],
      icon: Icons.people_rounded,
      accent: AppTheme.primaryColor,
      destination: FeatureTarget('userManagement'),
    ),
    SettingsLeaf(
      id: 'team.roles',
      category: SettingsCategoryId.people,
      group: 'People',
      title: 'What people do',
      subtitle: 'Each job opens the same rooms for everybody who has it',
      keywords: [
        'role', 'job', 'permission', 'access', 'rbac', 'rights', //
        'privilege',
      ],
      icon: Icons.badge_rounded,
      accent: AppTheme.primaryColor,
      destination: FeatureTarget('roles'),
      sortOrder: 1,
    ),
    SettingsLeaf(
      id: 'team.vendors',
      category: SettingsCategoryId.team,
      group: 'Partners',
      title: 'Suppliers',
      subtitle: 'Add and change suppliers, and see how they are doing',
      keywords: ['vendor', 'supplier', 'partner', 'purchase'],
      icon: Icons.local_shipping_rounded,
      accent: AppTheme.indigoColor,
      destination: RouteTarget(AppRoutes.vendors),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.viewVendors],
        gates: [HomeActionFeatureGate.vendors],
      ),
      sortOrder: 3,
    ),
    SettingsLeaf(
      id: 'team.customers',
      category: SettingsCategoryId.team,
      group: 'Partners',
      title: 'Customers',
      subtitle: 'View and manage the people you sell to',
      keywords: ['customer', 'client', 'buyer', 'contact', 'partner'],
      icon: Icons.people_alt_rounded,
      accent: AppTheme.primaryColor,
      destination: RouteTarget(AppRoutes.customers),
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.viewCustomers],
      ),
      sortOrder: 4,
    ),

    // ---------------------------------------------------------------------- data
    SettingsLeaf(
      id: 'data.import',
      category: SettingsCategoryId.data,
      group: 'Spreadsheets',
      title: 'Bring your list',
      subtitle: 'From Excel, Tally, Vyapar, WhatsApp or a notebook',
      keywords: [
        'import',
        'update',
        'bulk',
        'excel',
        'csv',
        'spreadsheet',
        'upload',
        'xlsx',
        'tally',
        'vyapar',
        'khatabook',
        'whatsapp',
        'paste',
      ],
      icon: Icons.upload_file_rounded,
      accent: AppTheme.infoColor,
      destination: FeatureTarget('excelImport'),
    ),
    SettingsLeaf(
      id: 'data.export',
      category: SettingsCategoryId.data,
      group: 'Spreadsheets',
      title: 'Take your list out',
      subtitle: 'Products, customers or bills as an Excel file',
      keywords: [
        'export',
        'excel',
        'csv',
        'download',
        'backup',
        'xlsx',
        'ca',
        'accountant',
      ],
      icon: Icons.download_rounded,
      accent: AppTheme.successColor,
      destination: FeatureTarget('excelExport'),
      sortOrder: 2,
    ),
    SettingsLeaf(
      id: 'data.health',
      category: SettingsCategoryId.data,
      group: 'Maintenance',
      title: 'Check the numbers',
      subtitle: 'Find stock and bills where the numbers do not match',
      keywords: [
        'data health',
        'health',
        'diagnostic',
        'reconcile',
        'integrity',
        'repair',
      ],
      icon: Icons.health_and_safety_rounded,
      accent: AppTheme.dangerColor,
      destination: FeatureTarget('dataHealth'),
      sortOrder: 3,
    ),
    SettingsLeaf(
      id: 'data.bulkStockIn',
      category: SettingsCategoryId.data,
      group: 'Bulk actions',
      title: 'Goods came in',
      subtitle: 'A whole delivery at once: tap, scan or type it',
      keywords: [
        'bulk stock in',
        'stock in',
        'receive',
        'many',
        'delivery',
        'maal aaya',
      ],
      icon: Icons.local_shipping_rounded,
      accent: AppTheme.successColor,
      destination: RouteTarget(AppRoutes.bulkStockIn),
      visibility: SettingsVisibility(permissionAny: goodsInRights),
      sortOrder: 4,
    ),
    SettingsLeaf(
      id: 'data.bulkEdit',
      category: SettingsCategoryId.data,
      group: 'Bulk actions',
      title: 'Change together',
      subtitle: 'New category, company, supplier or low stock limit for many',
      keywords: ['bulk', 'edit', 'bulk edit', 'mass update', 'many products'],
      icon: Icons.edit_note_rounded,
      accent: AppTheme.infoColor,
      destination: RouteTarget(AppRoutes.bulkEdit),
      visibility: SettingsVisibility(permissionAll: [AppPermissions.bulkEdit]),
      sortOrder: 5,
    ),
    SettingsLeaf(
      id: 'data.companySwitcher',
      category: SettingsCategoryId.data,
      group: 'Business',
      title: 'Your shops',
      subtitle: 'Open another shop, join one with a code, or start one more',
      keywords: [
        'switch',
        'switch business',
        'switch shop',
        'company',
        'business',
        'join',
        'code',
        'shop code',
        'invite',
        'leave',
      ],
      icon: Icons.swap_horiz_rounded,
      accent: AppTheme.primaryColor,
      destination: RouteTarget(AppRoutes.companySwitcher),
      sortOrder: 6,
    ),
    SettingsLeaf(
      id: 'features.setup',
      category: SettingsCategoryId.features,
      title: 'Set up with AI',
      subtitle: 'One question at a time, with pictures',
      keywords: [
        'guide',
        'talk',
        'onboarding',
        'wizard',
        'setup',
        'getting started',
        'business type',
        'simple',
        'ai',
      ],
      icon: Icons.checklist_rounded,
      accent: AppTheme.accentColor,
      destination: RouteTarget(AppRoutes.setupGuide),
      // Setup saves workspace settings.
      visibility: SettingsVisibility(
        featureId: 'setupGuide',
        permissionAll: [AppPermissions.manageCompanySettings],
      ),
      sortOrder: 7,
    ),

    // ---------------------------------------------------------------------- plan
    SettingsLeaf(
      id: 'plan.features',
      category: SettingsCategoryId.plan,
      group: 'Features',
      title: 'What you can use',
      subtitle: 'Every feature, and what it costs',
      keywords: [
        'plan',
        'tier',
        'upgrade',
        'subscription',
        'limits',
        'quota',
        'free',
        'price',
        'cost',
        'features',
      ],
      icon: Icons.redeem_rounded,
      accent: AppTheme.infoColor,
      destination: RouteTarget(AppRoutes.planFeatures),
      // The plan is the owner's business; a member cannot change it, and the
      // page's sixty-odd rows only told Staff what they could not have.
      visibility: SettingsVisibility(
        permissionAll: [AppPermissions.manageCompanySettings],
      ),
    ),

    // ---------------------------------------------------------------------- help
    SettingsLeaf(
      id: 'help.guides',
      category: SettingsCategoryId.help,
      group: 'Help',
      title: 'Help & support',
      subtitle: 'Ask how it works, or write to us',
      keywords: [
        'help', 'support', 'faq', 'guide', 'how to', 'contact', 'chiku', //
      ],
      icon: Icons.help_outline_rounded,
      accent: AppTheme.infoColor,
      destination: RouteTarget(AppRoutes.help),
    ),
    SettingsLeaf(
      id: 'help.activity',
      category: SettingsCategoryId.help,
      group: 'Help',
      title: 'Stock changes',
      subtitle: 'Everything that came in, went out or was put right',
      keywords: ['activity', 'timeline', 'history', 'log', 'audit'],
      icon: Icons.timeline_rounded,
      accent: AppTheme.violetColor,
      destination: FeatureTarget('activityTimeline'),
      sortOrder: 1,
    ),
    SettingsLeaf(
      id: 'help.about',
      category: SettingsCategoryId.help,
      group: 'About',
      title: 'About this app',
      subtitle: 'Version, licences and credits',
      keywords: ['about', 'version', 'build', 'licence', 'license', 'credits'],
      icon: Icons.info_outline_rounded,
      accent: AppTheme.primaryColor,
      destination: RouteTarget(AppRoutes.about),
      sortOrder: 2,
    ),
    SettingsLeaf(
      id: 'help.privacy',
      category: SettingsCategoryId.help,
      group: 'Legal',
      title: 'Privacy policy',
      subtitle: 'What we collect and how it is used',
      keywords: ['privacy', 'policy', 'gdpr', 'data', 'legal'],
      icon: Icons.privacy_tip_rounded,
      accent: AppTheme.infoColor,
      destination: LinkTarget(
        url: 'https://smartshelfkart.com/privacy-policy',
        nativeRoute: AppRoutes.privacyPolicy,
      ),
      sortOrder: 3,
    ),
    SettingsLeaf(
      id: 'help.terms',
      category: SettingsCategoryId.help,
      group: 'Legal',
      title: 'Terms of service',
      subtitle: 'The agreement covering your use of the app',
      keywords: ['terms', 'conditions', 'agreement', 'legal', 'tos'],
      icon: Icons.gavel_rounded,
      accent: AppTheme.textSecondary,
      destination: LinkTarget(
        url: 'https://smartshelfkart.com/terms',
        nativeRoute: AppRoutes.terms,
      ),
      sortOrder: 4,
    ),
    SettingsLeaf(
      id: 'help.support',
      category: SettingsCategoryId.help,
      group: 'Legal',
      title: 'Contact support',
      subtitle: 'Reach the team behind the app',
      keywords: ['support', 'contact', 'email', 'help desk', 'ticket'],
      icon: Icons.support_agent_rounded,
      accent: AppTheme.successColor,
      destination: LinkTarget(
        url: 'https://smartshelfkart.com/support',
        nativeRoute: AppRoutes.support,
      ),
      sortOrder: 5,
    ),
    SettingsLeaf(
      id: 'help.dataDeletion',
      category: SettingsCategoryId.help,
      group: 'Legal',
      title: 'Data deletion',
      subtitle: 'How to have your data removed',
      keywords: [
        'data deletion',
        'erase',
        'remove data',
        'gdpr',
        'right to be forgotten',
      ],
      icon: Icons.delete_sweep_rounded,
      accent: AppTheme.dangerColor,
      destination: LinkTarget(
        url: 'https://smartshelfkart.com/data-deletion',
        nativeRoute: AppRoutes.dataDeletion,
      ),
      sortOrder: 6,
    ),
  ];

  // ---------------------------------------------------------------------------
  // Queries
  // ---------------------------------------------------------------------------

  static SettingsCategory categoryById(SettingsCategoryId id) =>
      categories.firstWhere((c) => c.id == id);

  static String categoryTitle(SettingsCategoryId id) => categoryById(id).title;

  /// Every leaf in [id], in `sortOrder` then declaration order.
  static List<SettingsLeaf> leavesIn(SettingsCategoryId id) {
    final list = leaves.where((l) => l.category == id).toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  /// [leavesIn] filtered to what [ctx] may see.
  static List<SettingsLeaf> visibleLeavesIn(
    SettingsCategoryId id,
    SettingsVisibilityContext ctx,
  ) => leavesIn(id).where((l) => isSettingVisible(l, ctx)).toList();

  /// Categories with at least one visible leaf, in `sortOrder`.
  ///
  /// A category row that leads to an empty page is worse than no row: it reads
  /// as something broken rather than something the user has no access to.
  static List<SettingsCategory> visibleCategories(
    SettingsVisibilityContext ctx,
  ) {
    final list = categories
        .where((c) => leavesIn(c.id).any((l) => isSettingVisible(l, ctx)))
        .toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  /// The categories that get their own row on the hub.
  ///
  /// [SettingsCategoryId.account] is excluded: the profile card at the top of
  /// the hub already *is* that row, and listing the category underneath it put
  /// two controls opening the same screen directly above one another. It stays
  /// in [visibleCategories] and in the leaf list so search still finds
  /// "password" and "delete account".
  static List<SettingsCategory> hubRowCategories(
    SettingsVisibilityContext ctx,
  ) => visibleCategories(
    ctx,
  ).where((c) => c.id != SettingsCategoryId.account).toList();

  static SettingsLeaf? leafById(String id) {
    for (final leaf in leaves) {
      if (leaf.id == id) return leaf;
    }
    return null;
  }
}
