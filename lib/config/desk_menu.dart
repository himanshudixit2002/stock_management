import 'package:flutter/material.dart';

import '../widgets/floating_bottom_nav.dart' show FloatingNavTabKind;
import 'feature_map.dart';
import 'feature_visibility.dart';
import 'permissions.dart';
import 'routes.dart';

/// One line in the menu of a computer.
class DeskMenuItem {
  const DeskMenuItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.route,
    this.about = '',
    this.tab,
  });

  DeskMenuItem.of(FeatureEntry entry)
    : this(
        id: entry.id,
        label: entry.label,
        icon: entry.icon,
        route: entry.route,
        about: entry.subtitle,
      );

  final String id;
  final String label;
  final IconData icon;
  final String route;

  /// What it does, for a page with room for that.
  final String about;

  /// One of the four pages that are always there, instead of a [route].
  final FloatingNavTabKind? tab;
}

/// Lines that belong together, under a name that folds them away.
class DeskMenuGroup {
  const DeskMenuGroup(this.id, this.title, this.icon, this.items);

  final String id;
  final String title;
  final IconData icon;
  final List<DeskMenuItem> items;
}

/// What the menu of a computer shows, by what somebody wants to do.
///
/// `FeatureMap` says what there is and who may see it; this says where to look
/// for it. `test/config/desk_menu_test.dart` fails when a feature is in neither
/// a group nor [_elsewhere].
abstract final class DeskMenu {
  static const products = DeskMenuItem(
    id: 'products',
    label: 'Products',
    icon: Icons.inventory_2_rounded,
    route: AppRoutes.productList,
    about: 'Everything you sell, with its price and stock',
    tab: FloatingNavTabKind.products,
  );
  static const reports = DeskMenuItem(
    id: 'reports',
    label: 'Reports',
    icon: Icons.analytics_rounded,
    route: AppRoutes.reports,
    about: 'Sales, money and stock of any days',
    tab: FloatingNavTabKind.reports,
  );
  static const suppliers = DeskMenuItem(
    id: 'suppliers',
    label: 'Suppliers',
    icon: Icons.storefront_rounded,
    route: AppRoutes.vendors,
    about: 'Who brings your goods, and what you owe them',
  );

  static const groupIds = <(String, String, IconData, List<String>)>[
    (
      'sell',
      'Sell',
      Icons.point_of_sale_rounded,
      [
        'fastPos',
        'invoices',
        'customers',
        'quotations',
        'salesOrders',
        'shipments',
        'returns',
        'serviceJobs',
        'recurringInvoices',
        'priceLists',
        'registerSessions',
      ],
    ),
    (
      'stock',
      'Stock',
      Icons.inventory_2_rounded,
      [
        'products',
        'lowStock',
        'stockTake',
        'batchTracking',
        'expiryAlerts',
        'categories',
        'whereIsIt',
        'serials',
        'boms',
        'jobWork',
        'changePrices',
        'labelPrint',
        'barcodeScanner',
        'shopScan',
        'variantGenerator',
        'productTidy',
      ],
    ),
    (
      'move',
      'Move stock',
      Icons.swap_horiz_rounded,
      [
        'stockIn',
        'goodsCame',
        'stockOut',
        'transfer',
        'transferOrders',
        'damage',
        'adjust',
        'stockHolds',
        'hold',
      ],
    ),
    (
      'buy',
      'Buy',
      Icons.shopping_cart_rounded,
      [
        'purchaseOrders',
        'suppliers',
        'stockForecast',
        'requisitions',
        'landedCosts',
      ],
    ),
    (
      'money',
      'Money',
      Icons.account_balance_wallet_rounded,
      [
        'paymentsLedger',
        'aging',
        'dayBook',
        'closeDay',
        'expenses',
        'profitLoss',
        'taxSummary',
        'budgets',
        'commissions',
      ],
    ),
    (
      'reports',
      'Reports',
      Icons.analytics_rounded,
      [
        'reports',
        'dashboard',
        'salesBy',
        'billingReports',
        'abcAnalysis',
        'deadStock',
        'valuationTrends',
        'stockLedger',
        'transactionHistory',
        'damageHistory',
        'priceHistory',
        'vendorScorecard',
        'auditLog',
        'activityTimeline',
      ],
    ),
  ];

  /// Reached from Settings, or from a button of its own in the menu.
  static const elsewhere = {
    'aiAssistant',
    'dataHealth',
    'release',
    'excelImport',
    'excelExport',
    'userManagement',
    'roles',
  };

  /// The groups with what [vis] lets this person see. Empty ones are left out.
  static List<DeskMenuGroup> groupsFor(FeatureVisibility vis) => [
    for (final (id, title, icon, ids) in groupIds)
      if (_items(ids, vis) case final items when items.isNotEmpty)
        DeskMenuGroup(id, title, icon, items),
  ];

  static List<DeskMenuItem> _items(List<String> ids, FeatureVisibility vis) => [
    for (final id in ids)
      if (id == products.id) ...[
        if (vis.has(AppPermissions.viewProducts)) products,
      ] else if (id == reports.id) ...[
        if (vis.has(AppPermissions.viewReports)) reports,
      ] else if (id == suppliers.id) ...[
        if (vis.gates.vendors && vis.has(AppPermissions.viewVendors)) suppliers,
      ] else if (FeatureMap.getById(id) case final entry?)
        if (vis.lists(entry)) DeskMenuItem.of(entry),
  ];

  /// Which line stands for the page called [route]: the one with that very
  /// address, or else the longest one it begins with, so that
  /// `/billing/invoices/detail` still lights up Billing.
  static DeskMenuItem? itemFor(String? route, Iterable<DeskMenuItem> items) {
    if (route == null) return null;
    DeskMenuItem? best;
    for (final item in items) {
      if (item.route == route) return item;
      if (route.startsWith('${item.route}/') &&
          item.route.length > (best?.route.length ?? 0)) {
        best = item;
      }
    }
    return best;
  }

  /// New things to make, with the key for each after `N`.
  static List<(DeskMenuItem, String)> newThings(FeatureVisibility vis) {
    final billing = vis.allowsId('invoices');
    return [
      if (billing && vis.has(AppPermissions.createInvoices))
        (
          const DeskMenuItem(
            id: 'new-bill',
            label: 'Bill',
            icon: Icons.receipt_long_rounded,
            route: AppRoutes.createInvoice,
          ),
          'B',
        ),
      if (vis.allowsId('fastPos'))
        (DeskMenuItem.of(FeatureMap.getById('fastPos')!), 'F'),
      if (vis.has(AppPermissions.addProducts))
        (
          const DeskMenuItem(
            id: 'new-product',
            label: 'Product',
            icon: Icons.inventory_2_rounded,
            route: AppRoutes.addProduct,
          ),
          'P',
        ),
      if (vis.has(AppPermissions.addCustomers))
        (
          const DeskMenuItem(
            id: 'new-customer',
            label: 'Customer',
            icon: Icons.person_add_rounded,
            route: AppRoutes.addCustomer,
          ),
          'C',
        ),
      if (vis.gates.vendors && vis.has(AppPermissions.addVendors))
        (
          const DeskMenuItem(
            id: 'new-supplier',
            label: 'Supplier',
            icon: Icons.storefront_rounded,
            route: AppRoutes.addVendor,
          ),
          'S',
        ),
      if (vis.allowsId('stockIn'))
        (DeskMenuItem.of(FeatureMap.getById('stockIn')!), 'I'),
      if (vis.allowsId('stockOut'))
        (DeskMenuItem.of(FeatureMap.getById('stockOut')!), 'O'),
      if (vis.allowsId('purchaseOrders') &&
          vis.has(AppPermissions.createPurchaseOrders))
        (
          const DeskMenuItem(
            id: 'new-purchase-order',
            label: 'Something to buy',
            icon: Icons.shopping_cart_rounded,
            route: AppRoutes.createPurchaseOrder,
          ),
          'U',
        ),
    ];
  }

  /// Pages that need the whole window: the camera, setting up, signing in, and
  /// the console of the platform, which has a menu of its own.
  static bool wholeWindow(String? route) =>
      route != null &&
      (const {
            AppRoutes.landing,
            AppRoutes.login,
            AppRoutes.register,
            AppRoutes.barcodeScanner,
            AppRoutes.onboarding,
          }.contains(route) ||
          route.startsWith(AppRoutes.setupGuide) ||
          route.startsWith(AppRoutes.superAdmin) ||
          route.startsWith(AppRoutes.shopScan));

  /// The counter wants every inch, so there the menu is always the small one.
  static bool smallMenu(String? route) => route == AppRoutes.fastPos;
}
