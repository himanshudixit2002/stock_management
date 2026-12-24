import 'package:flutter/material.dart';

import '../models/company_plan_model.dart';
import 'home_actions.dart' show HomeActionFeatureGate;
import 'permissions.dart';
import 'routes.dart';
import 'theme.dart';

/// High-level grouping a feature belongs to. Drives the categorized Home grid
/// and the section headers / subtitles across the app.
enum FeatureCategory { dailyOps, orders, inventory, billing, reports, admin }

/// Where a feature's primary entry point lives. This is the single source of
/// truth so a feature is surfaced in exactly one canonical place (avoiding the
/// previous duplicate entry points), while remaining reachable everywhere via
/// the catalog queries below.
enum FeaturePlacement {
  /// Surfaced in the raised "Quick Actions" sheet (daily, high-frequency).
  homePrimary,

  /// Surfaced in the categorized Home grid, grouped by [FeatureCategory].
  homeSecondary,

  /// Surfaced as a chip in a tab's contextual sub-header.
  tabShortcut,

  /// Reached from the Settings tab.
  settingsOnly,

  /// Reached primarily through global search / deep links.
  searchOnly,
}

/// A single catalogued feature. Routes + permission keys are reused verbatim
/// from [AppRoutes] / [AppPermissions] so this stays a faithful catalog and
/// never invents destinations.
class FeatureEntry {
  final String id;

  /// What the page calls itself at the top, word for word. When it changes, the
  /// old name goes to the search words in `feature_visibility.dart` and
  /// `nova_open.dart`.
  final String label;

  /// One-line description so users know what the feature does.
  final String subtitle;
  final IconData icon;
  final String route;
  final FeatureCategory category;
  final FeaturePlacement placement;
  final String? permissionKey;

  /// Company-level feature toggles (all must pass) required for visibility.
  final List<HomeActionFeatureGate> featureGates;
  final int sortOrder;

  const FeatureEntry({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.route,
    required this.category,
    required this.placement,
    this.permissionKey,
    this.featureGates = const [],
    this.sortOrder = 0,
  });
}

/// Display metadata for a [FeatureCategory] (used by section headers).
class FeatureCategoryMeta {
  final String title;
  final String subtitle;
  final IconData icon;

  const FeatureCategoryMeta({
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

/// Single source of truth describing where every feature lives in the app's
/// information architecture. UI-only: it never mutates permissions or routes.
class FeatureMap {
  FeatureMap._();

  static const Map<FeatureCategory, FeatureCategoryMeta> categoryMeta = {
    FeatureCategory.dailyOps: FeatureCategoryMeta(
      title: 'Daily work',
      subtitle: 'Move stock, keep it aside, put wrong numbers right',
      icon: Icons.bolt_rounded,
    ),
    FeatureCategory.orders: FeatureCategoryMeta(
      title: 'Orders & Customers',
      subtitle: 'Purchases, sales, returns and contacts',
      icon: Icons.receipt_long_rounded,
    ),
    FeatureCategory.inventory: FeatureCategoryMeta(
      title: 'Smart Stock',
      subtitle: 'Batches, counting, buying again, how long stock lasts',
      icon: Icons.layers_rounded,
    ),
    FeatureCategory.billing: FeatureCategoryMeta(
      title: 'Billing',
      subtitle: 'Invoices, payments and point of sale',
      icon: Icons.point_of_sale_rounded,
    ),
    FeatureCategory.reports: FeatureCategoryMeta(
      title: 'Reports',
      subtitle: 'Dashboards and old records',
      icon: Icons.analytics_rounded,
    ),
    FeatureCategory.admin: FeatureCategoryMeta(
      title: 'Admin & Tools',
      subtitle: 'Data, zones and team management',
      icon: Icons.admin_panel_settings_rounded,
    ),
  };

  /// The full catalog. Each feature appears once with a single canonical
  /// [placement]; queries below re-surface them where needed.
  static const List<FeatureEntry> all = [
    // ---------------- Daily operations (Quick Actions sheet) ----------------
    FeatureEntry(
      id: 'aiAssistant',
      label: 'Nova, the assistant',
      subtitle: 'Ask about your stock and your sales',
      icon: Icons.forum_rounded,
      route: AppRoutes.home,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homeSecondary,
      sortOrder: -1,
    ),
    FeatureEntry(
      id: 'stockIn',
      label: 'Stock In',
      subtitle: 'Receive and add stock to products',
      icon: Icons.add_circle_rounded,
      route: AppRoutes.stockIn,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.stockIn,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'stockOut',
      label: 'Stock Out',
      subtitle: 'Remove or issue stock from products',
      icon: Icons.remove_circle_rounded,
      route: AppRoutes.stockOut,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.stockOut,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'transfer',
      label: 'Transfer',
      subtitle: 'Move stock between locations',
      icon: Icons.swap_horiz_rounded,
      route: AppRoutes.stockTransfer,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.transfer,
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'damage',
      label: 'Damage',
      subtitle: 'Record damaged or written-off stock',
      icon: Icons.broken_image_rounded,
      route: AppRoutes.damageReport,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.damage,
      sortOrder: 3,
    ),
    FeatureEntry(
      id: 'adjust',
      label: 'Correct stock',
      subtitle: 'Adjust a number that is wrong',
      icon: Icons.tune_rounded,
      route: AppRoutes.stockAdjustment,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.adjustStock,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'hold',
      label: 'Keep stock aside',
      subtitle: 'Hold it until the customer takes it',
      icon: Icons.pause_circle_rounded,
      route: AppRoutes.stockHold,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.holdStock,
      sortOrder: 5,
    ),
    FeatureEntry(
      id: 'release',
      label: 'Free or send',
      subtitle: 'Release kept-aside stock, or send it',
      icon: Icons.play_circle_rounded,
      route: AppRoutes.stockRelease,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.releaseStock,
      sortOrder: 6,
    ),
    FeatureEntry(
      id: 'fastPos',
      label: 'Fast POS',
      subtitle: 'Quick checkout and point of sale',
      icon: Icons.point_of_sale_rounded,
      route: AppRoutes.fastPos,
      category: FeatureCategory.dailyOps,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.useFastPos,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 7,
    ),

    // ---------------- Orders & Customers (Home grid) ----------------
    FeatureEntry(
      id: 'purchaseOrders',
      label: 'Purchase Orders',
      subtitle: 'Raise and track supplier orders',
      icon: Icons.receipt_long,
      route: AppRoutes.purchaseOrders,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewPurchaseOrders,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'salesOrders',
      label: 'Sales Orders',
      subtitle: 'Manage customer sales orders',
      icon: Icons.local_shipping,
      route: AppRoutes.salesOrders,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewSalesOrders,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'returns',
      label: 'Returns',
      subtitle: 'Process customer and supplier returns',
      icon: Icons.assignment_return,
      route: AppRoutes.returns,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewReturns,
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'customers',
      label: 'Customers',
      subtitle: 'View and manage customer records',
      icon: Icons.people,
      route: AppRoutes.customers,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewCustomers,
      sortOrder: 3,
    ),

    // ---------------- Billing (Home grid) ----------------
    FeatureEntry(
      id: 'invoices',
      label: 'Billing',
      subtitle: 'Create and manage invoices',
      icon: Icons.receipt_long_rounded,
      route: AppRoutes.invoices,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewInvoices,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'billingReports',
      label: 'Bills and payments',
      subtitle: 'What was billed, paid and is still to come',
      icon: Icons.bar_chart_rounded,
      route: AppRoutes.billingReports,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewInvoices,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 1,
    ),

    // ---------------- Smart Inventory (Home grid) ----------------
    FeatureEntry(
      id: 'shopScan',
      label: 'Add products by video',
      subtitle: 'Make a video of your shelves and say the prices',
      icon: Icons.videocam_rounded,
      route: AppRoutes.shopScan,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.addProducts,
      sortOrder: -1,
    ),
    FeatureEntry(
      id: 'barcodeScanner',
      label: 'Barcode Scanner',
      subtitle: 'Scan barcodes to find products',
      icon: Icons.qr_code_scanner,
      route: AppRoutes.barcodeScanner,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      featureGates: [HomeActionFeatureGate.barcode],
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'batchTracking',
      label: 'Batches and expiry',
      subtitle: 'Batches, and when they expire',
      icon: Icons.layers,
      route: AppRoutes.batches,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.manageBatches,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'reorder',
      label: 'Buy again',
      subtitle: 'What to reorder, and how many',
      icon: Icons.shopping_cart_checkout,
      route: AppRoutes.reorderSuggestions,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewReorderSuggestions,
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'stockForecast',
      label: 'How long stock lasts',
      subtitle: 'When each thing will be finished (stock forecast)',
      icon: Icons.trending_up,
      route: AppRoutes.stockForecast,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewStockForecast,
      sortOrder: 3,
    ),
    FeatureEntry(
      id: 'stockTake',
      label: 'Count stock',
      subtitle: 'Count the shelf and fix the numbers (stock take)',
      icon: Icons.fact_check,
      route: AppRoutes.stockTakes,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.manageStockTakes,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'stockHolds',
      label: 'Kept aside',
      subtitle: 'What is on hold, for whom and where',
      icon: Icons.lock_clock_rounded,
      route: AppRoutes.stockHolds,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewStockHolds,
      sortOrder: 5,
    ),

    // ---------------- Products tab shortcuts ----------------
    FeatureEntry(
      id: 'lowStock',
      label: 'Low Stock',
      subtitle: 'Products below their low stock limit',
      icon: Icons.warning_amber_rounded,
      route: AppRoutes.lowStock,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.viewProducts,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'categories',
      label: 'Categories',
      subtitle: 'Put products into categories',
      icon: Icons.category_rounded,
      route: AppRoutes.categories,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.manageCategories,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'expiryAlerts',
      label: 'Expiry Alerts',
      subtitle: 'Batches that will expire soon',
      icon: Icons.timer_rounded,
      route: AppRoutes.expiryAlerts,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.viewExpiryAlerts,
      sortOrder: 2,
    ),

    FeatureEntry(
      id: 'productTidy',
      label: 'Fix your list',
      subtitle: 'Missing prices and categories, one at a time',
      icon: Icons.task_alt_rounded,
      route: AppRoutes.productTidy,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.editProducts,
      sortOrder: 3,
    ),

    // ---------------- Reports tab shortcuts ----------------
    FeatureEntry(
      id: 'dashboard',
      label: 'Dashboard',
      subtitle: 'See how your stock is doing',
      icon: Icons.dashboard_rounded,
      route: AppRoutes.dashboard,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewDashboard,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'transactionHistory',
      label: 'Full History',
      subtitle: 'Every stock change in one place',
      icon: Icons.history_rounded,
      route: AppRoutes.transactionHistory,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'damageHistory',
      label: 'Damage report',
      subtitle: 'What was spoiled, and what it cost you',
      icon: Icons.report_problem_rounded,
      route: AppRoutes.damageHistory,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.damage,
      sortOrder: 2,
    ),

    // ---------------- Reports (search / deep reports) ----------------
    FeatureEntry(
      id: 'salesBy',
      label: 'Sales by item',
      subtitle: 'Also by customer, helper, brand, bill and hour',
      icon: Icons.bar_chart_rounded,
      route: AppRoutes.salesBy,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'profitLoss',
      label: 'Profit & Loss',
      subtitle: 'What you kept after goods, damage and shop expenses',
      icon: Icons.account_balance_wallet_rounded,
      route: AppRoutes.profitLoss,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 3,
    ),
    FeatureEntry(
      id: 'abcAnalysis',
      label: 'Best sellers',
      subtitle: 'The few products that bring most of your money',
      icon: Icons.stacked_bar_chart_rounded,
      route: AppRoutes.abcAnalysis,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'valuationTrends',
      label: 'Stock value',
      subtitle: 'What the goods in your shop are worth',
      icon: Icons.trending_up_rounded,
      route: AppRoutes.valuationTrends,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 5,
    ),
    FeatureEntry(
      id: 'aging',
      label: 'Late payments',
      subtitle: 'Who has to pay you, whom you have to pay, and how late it is',
      icon: Icons.hourglass_bottom_rounded,
      route: AppRoutes.aging,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewInvoices,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 8,
    ),
    FeatureEntry(
      id: 'paymentsLedger',
      label: 'Payments',
      subtitle: 'Every payment received and paid out',
      icon: Icons.payments_rounded,
      route: AppRoutes.paymentsLedger,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewInvoices,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 9,
    ),
    FeatureEntry(
      id: 'stockLedger',
      label: 'Stock history',
      subtitle: 'Every change of a product and what was left',
      icon: Icons.receipt_long_rounded,
      route: AppRoutes.stockLedger,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 7,
    ),
    FeatureEntry(
      id: 'auditLog',
      label: 'Audit Log',
      subtitle: 'Every change made in the system',
      icon: Icons.history_edu_rounded,
      route: AppRoutes.auditLog,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewAuditLog,
      sortOrder: 6,
    ),
    FeatureEntry(
      id: 'activityTimeline',
      label: 'Activity Timeline',
      subtitle: 'See what happened, newest first',
      icon: Icons.timeline_rounded,
      route: AppRoutes.activityTimeline,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewActivityTimeline,
      sortOrder: 8,
    ),
    FeatureEntry(
      id: 'priceHistory',
      label: 'Price changes',
      subtitle: 'Which prices changed, when and by whom',
      icon: Icons.price_change_rounded,
      route: AppRoutes.priceHistory,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 7,
    ),

    // ---------------- Admin & Tools (Settings) ----------------
    FeatureEntry(
      id: 'dataHealth',
      label: 'Data Health',
      subtitle: 'Find stock and invoices where the numbers do not match',
      icon: Icons.health_and_safety_rounded,
      route: AppRoutes.dataHealth,
      category: FeatureCategory.admin,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.manageCompanySettings,
      sortOrder: 90,
    ),
    FeatureEntry(
      id: 'excelImport',
      label: 'Import from Excel',
      subtitle: 'Bulk import products from a spreadsheet',
      icon: Icons.upload_file_rounded,
      route: AppRoutes.excelImport,
      category: FeatureCategory.admin,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.importData,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'excelUpdate',
      label: 'Update from Excel',
      subtitle: 'Update existing products in bulk',
      icon: Icons.sync_rounded,
      route: AppRoutes.excelUpdate,
      category: FeatureCategory.admin,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.importData,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'excelExport',
      label: 'Export to Excel',
      subtitle: 'Export reports and data',
      icon: Icons.download_rounded,
      route: AppRoutes.excelExport,
      category: FeatureCategory.admin,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.exportData,
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'warehouseZones',
      label: 'Warehouse Zones',
      subtitle: 'Define and manage warehouse zones',
      icon: Icons.warehouse_rounded,
      route: AppRoutes.warehouseZones,
      category: FeatureCategory.admin,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.manageWarehouseZones,
      sortOrder: 3,
    ),
    FeatureEntry(
      id: 'userManagement',
      label: 'User Management',
      subtitle: 'Add team members and assign roles',
      icon: Icons.manage_accounts_rounded,
      route: AppRoutes.userManagement,
      category: FeatureCategory.admin,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.viewUsers,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'roles',
      label: 'Roles',
      subtitle: 'Create and edit permission roles',
      icon: Icons.admin_panel_settings_rounded,
      route: AppRoutes.roles,
      category: FeatureCategory.admin,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.manageRoles,
      sortOrder: 5,
    ),

    // ---------------- Smart Inventory (later additions) ----------------
    FeatureEntry(
      id: 'boms',
      label: 'Recipes',
      subtitle: 'Make finished goods from parts (bill of materials)',
      icon: Icons.account_tree_rounded,
      route: AppRoutes.boms,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewBoms,
      sortOrder: 6,
    ),
    FeatureEntry(
      id: 'serials',
      label: 'Serial Numbers',
      subtitle: 'Follow each unit for warranty and returns',
      icon: Icons.qr_code_2_rounded,
      route: AppRoutes.serials,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewSerials,
      sortOrder: 7,
    ),
    FeatureEntry(
      id: 'transferOrders',
      label: 'Transfer Orders',
      subtitle:
          'Move stock from one place to another and see what is on the way',
      icon: Icons.local_shipping_rounded,
      route: AppRoutes.transferOrders,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewTransferOrders,
      sortOrder: 8,
    ),
    FeatureEntry(
      id: 'labelPrint',
      label: 'Label Printing',
      subtitle: 'Print barcode and shelf labels for your products',
      icon: Icons.local_offer_rounded,
      route: AppRoutes.labelPrint,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.printLabels,
      featureGates: [HomeActionFeatureGate.barcode],
      sortOrder: 3,
    ),

    // ---------------- Orders & Customers (later additions) ----------------
    FeatureEntry(
      id: 'requisitions',
      label: 'Stock requests',
      subtitle: 'Request stock and route it through approval',
      icon: Icons.assignment_rounded,
      route: AppRoutes.requisitions,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewRequisitions,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'landedCosts',
      label: 'Landed Costs',
      subtitle: 'Spread freight and duty onto what the stock really cost',
      icon: Icons.local_shipping_outlined,
      route: AppRoutes.landedCosts,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewLandedCosts,
      featureGates: [HomeActionFeatureGate.pricing],
      sortOrder: 5,
    ),

    // ---------------- Billing (later additions) ----------------
    FeatureEntry(
      id: 'recurringInvoices',
      label: 'Billing Schedules',
      subtitle:
          'Make the same invoice again every month, without typing it again',
      icon: Icons.event_repeat_rounded,
      route: AppRoutes.recurringInvoices,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewRecurringInvoices,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'priceLists',
      label: 'Price Lists',
      subtitle: 'Give some customers their own prices and discounts',
      icon: Icons.sell_rounded,
      route: AppRoutes.priceLists,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewPriceLists,
      featureGates: [HomeActionFeatureGate.pricing],
      sortOrder: 3,
    ),

    // ---------------- Insights & Reports (later additions) ----------------
    FeatureEntry(
      id: 'taxSummary',
      label: 'Tax Summary',
      subtitle: 'Tax you collected and paid, by rate',
      icon: Icons.receipt_long_rounded,
      route: AppRoutes.taxSummary,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewTaxReports,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 9,
    ),
    FeatureEntry(
      id: 'deadStock',
      label: 'Stock not selling',
      subtitle: 'What sits on the shelf, and how much money is stuck in it',
      icon: Icons.hourglass_disabled_rounded,
      route: AppRoutes.deadStock,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewDeadStock,
      sortOrder: 10,
    ),

    // ---------------- Second wave: order-to-cash ----------------
    FeatureEntry(
      id: 'quotations',
      label: 'Quotations',
      subtitle:
          'Send a price offer. When the customer says yes, turn it into an order',
      icon: Icons.request_quote_rounded,
      route: AppRoutes.quotations,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewQuotations,
      sortOrder: 6,
    ),
    FeatureEntry(
      id: 'shipments',
      label: 'Pick, Pack & Ship',
      subtitle: 'Pick lists and packages behind every dispatch',
      icon: Icons.inventory_rounded,
      route: AppRoutes.shipments,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewShipments,
      sortOrder: 7,
    ),
    FeatureEntry(
      id: 'serviceJobs',
      label: 'Service & Repairs',
      subtitle: 'Book units in, fit parts, and hand them back',
      icon: Icons.build_circle_rounded,
      route: AppRoutes.serviceJobs,
      category: FeatureCategory.orders,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewServiceJobs,
      sortOrder: 8,
    ),

    // ---------------- Second wave: money ----------------
    FeatureEntry(
      id: 'expenses',
      label: 'Expenses',
      subtitle: 'Rent, wages and everything else that is not stock',
      icon: Icons.account_balance_wallet_rounded,
      route: AppRoutes.expenses,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewExpenses,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'registerSessions',
      label: 'Register Shifts',
      subtitle:
          'Start the day with cash in the drawer, and count it at the end',
      icon: Icons.savings_rounded,
      route: AppRoutes.registerSessions,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewRegisterSessions,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 5,
    ),
    FeatureEntry(
      id: 'creditControl',
      label: 'Credit Control',
      subtitle: 'Who owes what, against the limit you gave them',
      icon: Icons.credit_score_rounded,
      route: AppRoutes.creditControl,
      category: FeatureCategory.billing,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewCreditControl,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 6,
    ),

    // ---------------- Second wave: inventory ----------------
    FeatureEntry(
      id: 'jobWork',
      label: 'Job Work',
      subtitle: 'Send material outside for work and get finished goods back',
      icon: Icons.handyman_rounded,
      route: AppRoutes.jobWork,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewJobWork,
      sortOrder: 9,
    ),

    // ---------------- Second wave: insight ----------------
    FeatureEntry(
      id: 'vendorScorecard',
      label: 'Supplier report',
      subtitle: 'Which suppliers deliver on time, in full, at the price',
      icon: Icons.grading_rounded,
      route: AppRoutes.vendorScorecard,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewVendorScorecard,
      featureGates: [HomeActionFeatureGate.vendors],
      sortOrder: 11,
    ),
    FeatureEntry(
      id: 'commissions',
      label: 'Commissions',
      subtitle: 'What each salesperson earned, from the invoices',
      icon: Icons.workspace_premium_rounded,
      route: AppRoutes.commissionStatement,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewCommissions,
      sortOrder: 12,
    ),
    FeatureEntry(
      id: 'budgets',
      label: 'Budgets',
      subtitle: 'What you planned to earn and spend, against what happened',
      icon: Icons.donut_small_rounded,
      route: AppRoutes.budgets,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewBudgets,
      sortOrder: 13,
    ),
    FeatureEntry(
      id: 'dayBook',
      label: 'Day book',
      subtitle: 'Money in and out, day by day',
      icon: Icons.menu_book_rounded,
      route: AppRoutes.dayBook,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewReports,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 14,
    ),
    FeatureEntry(
      id: 'variantGenerator',
      label: 'Product sizes and colours',
      subtitle: 'Add many sizes and colours at once',
      icon: Icons.grid_view_rounded,
      route: AppRoutes.variantGenerator,
      category: FeatureCategory.inventory,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.addProducts,
      sortOrder: 10,
    ),
  ];

  // --------------------------------------------------------------------------
  // Query helpers (read-only; never mutate permissions).
  // --------------------------------------------------------------------------

  /// True when [entry] passes its plan, its permission key, and all company
  /// feature gates. Permissions are read exactly as elsewhere in the app (the
  /// effective permissions map from the current user).
  ///
  /// [plan] is optional so callers without one behave as before, but every
  /// navigation surface should pass it. Without it the plan was checked in
  /// exactly one place — the Plan & Features screen — so a tier-locked feature
  /// stayed listed and fully usable everywhere it actually mattered.
  ///
  /// [hiddenFeatures] are the features an admin switched off for the whole
  /// workspace (Settings → What the app shows). They are hidden for
  /// everyone, exactly like a feature the plan does not include.
  static bool isVisible(
    FeatureEntry entry,
    Map<String, bool> permissions, {
    bool billingEnabled = false,
    bool barcodeEnabled = true,
    bool vendorsEnabled = true,
    bool pricingEnabled = true,
    CompanyPlan? plan,
    Set<String> hiddenFeatures = const {},
  }) {
    if (hiddenFeatures.contains(entry.id)) return false;
    if (plan != null && !plan.allowsFeature(entry.id)) return false;
    if (entry.permissionKey != null &&
        permissions[entry.permissionKey] != true) {
      return false;
    }
    for (final gate in entry.featureGates) {
      switch (gate) {
        case HomeActionFeatureGate.billing:
          if (!billingEnabled) return false;
        case HomeActionFeatureGate.barcode:
          if (!barcodeEnabled) return false;
        case HomeActionFeatureGate.vendors:
          if (!vendorsEnabled) return false;
        case HomeActionFeatureGate.pricing:
          if (!pricingEnabled) return false;
      }
    }
    return true;
  }

  /// All entries with the given [placement], sorted by [FeatureEntry.sortOrder].
  static List<FeatureEntry> entriesFor(FeaturePlacement placement) {
    final list = all.where((e) => e.placement == placement).toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  /// Visible entries with the given [placement] filtered by permission + gates.
  static List<FeatureEntry> visibleEntriesFor(
    FeaturePlacement placement,
    Map<String, bool> permissions, {
    bool billingEnabled = false,
    bool barcodeEnabled = true,
    bool vendorsEnabled = true,
    bool pricingEnabled = true,
    CompanyPlan? plan,
    Set<String> hiddenFeatures = const {},
  }) {
    return entriesFor(placement)
        .where(
          (e) => isVisible(
            e,
            permissions,
            billingEnabled: billingEnabled,
            barcodeEnabled: barcodeEnabled,
            vendorsEnabled: vendorsEnabled,
            pricingEnabled: pricingEnabled,
            plan: plan,
            hiddenFeatures: hiddenFeatures,
          ),
        )
        .toList();
  }

  /// Visible entries in [category] (optionally restricted to a [placement]),
  /// filtered by permission + gates and sorted by [FeatureEntry.sortOrder].
  static List<FeatureEntry> entriesByCategory(
    FeatureCategory category,
    Map<String, bool> permissions, {
    FeaturePlacement? placement,
    bool billingEnabled = false,
    bool barcodeEnabled = true,
    bool vendorsEnabled = true,
    bool pricingEnabled = true,
    CompanyPlan? plan,
    Set<String> hiddenFeatures = const {},
  }) {
    final list = all
        .where(
          (e) =>
              e.category == category &&
              (placement == null || e.placement == placement) &&
              isVisible(
                e,
                permissions,
                billingEnabled: billingEnabled,
                barcodeEnabled: barcodeEnabled,
                vendorsEnabled: vendorsEnabled,
                pricingEnabled: pricingEnabled,
                plan: plan,
                hiddenFeatures: hiddenFeatures,
              ),
        )
        .toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  /// Ordered categories that have at least one visible [homeSecondary] entry,
  /// used to build the categorized Home grid.
  static List<FeatureCategory> homeGridCategories(
    Map<String, bool> permissions, {
    bool billingEnabled = false,
    bool barcodeEnabled = true,
    bool vendorsEnabled = true,
    bool pricingEnabled = true,
    CompanyPlan? plan,
    Set<String> hiddenFeatures = const {},
  }) {
    const order = [
      FeatureCategory.orders,
      FeatureCategory.billing,
      FeatureCategory.inventory,
      FeatureCategory.reports,
    ];
    return order
        .where(
          (c) => entriesByCategory(
            c,
            permissions,
            placement: FeaturePlacement.homeSecondary,
            billingEnabled: billingEnabled,
            barcodeEnabled: barcodeEnabled,
            vendorsEnabled: vendorsEnabled,
            pricingEnabled: pricingEnabled,
            plan: plan,
            hiddenFeatures: hiddenFeatures,
          ).isNotEmpty,
        )
        .toList();
  }

  /// Features an admin may switch off for the whole workspace.
  ///
  /// Everything a member reaches from Home, the Quick Actions sheet or a tab's
  /// shortcuts, except the assistant pseudo-entry (the plan governs that one).
  /// Settings-only and search-only tools stay: they are already out of the way.
  static List<FeatureEntry> get switchable => all
      .where(
        (e) =>
            e.id != 'aiAssistant' &&
            (e.placement == FeaturePlacement.homePrimary ||
                e.placement == FeaturePlacement.homeSecondary ||
                e.placement == FeaturePlacement.tabShortcut),
      )
      .toList();

  /// Modules a brand-new workspace starts with switched off.
  ///
  /// A new workspace is on the top plan with every switch on, so its owner
  /// used to land on 34 Home tiles, most of them for workflows a small shop
  /// never uses. These are the specialised modules: anyone who needs one turns
  /// it on in What the app shows. Existing workspaces keep what they have; this
  /// only seeds `settings.hiddenFeatures` at signup.
  static const Set<String> hiddenForNewWorkspaces = {
    'boms',
    'serials',
    'transferOrders',
    'requisitions',
    'recurringInvoices',
    'priceLists',
    'quotations',
    'shipments',
    'serviceJobs',
    'expenses',
    'registerSessions',
    'creditControl',
    'jobWork',
    'vendorScorecard',
    'commissions',
    'budgets',
    'stockForecast',
    'abcAnalysis',
    'valuationTrends',
    'dayBook',
    'variantGenerator',
  };

  static FeatureEntry? getById(String id) {
    final idx = all.indexWhere((e) => e.id == id);
    return idx == -1 ? null : all[idx];
  }

  /// Convenience accent color for a category (theme-aware [AppTheme] tokens).
  static Color categoryColor(FeatureCategory category, BuildContext context) {
    switch (category) {
      case FeatureCategory.dailyOps:
        return AppTheme.primary(context);
      case FeatureCategory.orders:
        return AppTheme.indigo(context);
      case FeatureCategory.inventory:
        return AppTheme.success(context);
      case FeatureCategory.billing:
        return AppTheme.info(context);
      case FeatureCategory.reports:
        return AppTheme.warning(context);
      case FeatureCategory.admin:
        return AppTheme.violet(context);
    }
  }
}
