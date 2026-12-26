import 'package:flutter/material.dart';

import '../models/company_plan_model.dart';
import '../utils/stock_rights.dart';
import 'home_actions.dart' show HomeActionFeatureGate;
import 'permissions.dart';
import 'routes.dart';
import 'theme.dart';

/// What somebody wants to do: the headings over the features, everywhere in the
/// app.
///
/// The groups are the ones of the menu of a computer, `DeskMenu.groupIds`, so that
/// a page is under the same name wherever somebody looks for it. [more] holds what
/// that menu keeps outside of them.
enum FeatureCategory { sell, stock, move, buy, money, reports, more }

/// Where a feature's primary entry point lives. This is the single source of
/// truth so a feature is surfaced in exactly one canonical place (avoiding the
/// previous duplicate entry points), while remaining reachable everywhere via
/// the catalog queries below.
enum FeaturePlacement {
  /// Surfaced in the raised "Quick actions" sheet (daily, high-frequency).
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

  /// The id of the page this has become a part of. It keeps its address, its
  /// right and its switch, and has no line of its own in a menu any more: only
  /// for somebody who may not open the other page.
  final String? partOf;

  /// Rights that are enough without [permissionKey]: whoever may move goods also
  /// sees them on their way.
  final List<String> orPermissions;

  /// The page is about what goods cost and what they earn, so it also asks for
  /// [AppPermissions.viewCosts].
  final bool aboutCosts;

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
    this.partOf,
    this.orPermissions = const [],
    this.aboutCosts = false,
    this.featureGates = const [],
    this.sortOrder = 0,
  });

  /// Whether somebody with these [permissions] may open it.
  bool isAllowedBy(Map<String, bool> permissions) =>
      permissionKey == null ||
      [permissionKey, ...orPermissions].any((key) => permissions[key] == true);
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
    FeatureCategory.sell: FeatureCategoryMeta(
      title: 'Sell',
      subtitle: 'The counter, bills, customers and orders',
      icon: Icons.point_of_sale_rounded,
    ),
    FeatureCategory.stock: FeatureCategoryMeta(
      title: 'Stock',
      subtitle: 'What you have, counting it, and what runs low',
      icon: Icons.inventory_2_rounded,
    ),
    FeatureCategory.move: FeatureCategoryMeta(
      title: 'Move stock',
      subtitle: 'What comes in, goes out or is kept for somebody',
      icon: Icons.swap_horiz_rounded,
    ),
    FeatureCategory.buy: FeatureCategoryMeta(
      title: 'Buy',
      subtitle: 'What to buy, and from whom',
      icon: Icons.shopping_cart_rounded,
    ),
    FeatureCategory.money: FeatureCategoryMeta(
      title: 'Money',
      subtitle: 'What came in, what was spent and who owes',
      icon: Icons.account_balance_wallet_rounded,
    ),
    FeatureCategory.reports: FeatureCategoryMeta(
      title: 'Reports',
      subtitle: 'How the shop is doing, and what happened before',
      icon: Icons.analytics_rounded,
    ),
    FeatureCategory.more: FeatureCategoryMeta(
      title: 'More',
      subtitle: 'Nova, your lists and the people of the shop',
      icon: Icons.apps_rounded,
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
      category: FeatureCategory.more,
      placement: FeaturePlacement.homeSecondary,
      sortOrder: -1,
    ),
    FeatureEntry(
      id: 'stockIn',
      label: 'Goods came in',
      subtitle: 'What a supplier brought, one thing or a whole van',
      icon: Icons.local_shipping_rounded,
      route: AppRoutes.goodsIn,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.stockIn,
      orPermissions: goodsInRights,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'goodsCame',
      label: 'Old deliveries',
      subtitle: 'Earlier deliveries, their prices and what was wrong',
      icon: Icons.fact_check_rounded,
      route: AppRoutes.goodsCame,
      category: FeatureCategory.move,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.stockIn,
      orPermissions: goodsInRights,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'stockOut',
      label: 'Goods went out',
      subtitle: 'Sold without a bill, used in the shop, given back',
      icon: Icons.remove_circle_rounded,
      route: AppRoutes.stockOut,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.stockOut,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'transfer',
      label: 'Send to another place',
      subtitle: 'From the godown to the shop, or to your second shop',
      icon: Icons.outbox_rounded,
      route: AppRoutes.stockTransfer,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.transfer,
      orPermissions: [AppPermissions.createTransferOrders],
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'damage',
      label: 'Damage',
      subtitle: 'Broken, spoiled or lost goods',
      icon: Icons.broken_image_rounded,
      route: AppRoutes.damageReport,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.damage,
      sortOrder: 3,
    ),
    FeatureEntry(
      id: 'adjust',
      label: 'Correct stock',
      subtitle: 'The shelf has more or less than the app says',
      icon: Icons.tune_rounded,
      route: AppRoutes.stockAdjustment,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.adjustStock,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'hold',
      label: 'Keep for someone',
      subtitle: 'Tie it up with their name, until they come for it',
      icon: Icons.loyalty_rounded,
      route: AppRoutes.stockHold,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.holdStock,
      sortOrder: 5,
    ),
    // A page of its own once. Now it is a button on every slip of Kept aside,
    // which this opens. Who searches for it still finds it.
    FeatureEntry(
      id: 'release',
      label: 'Put back what is kept',
      subtitle: 'Nobody came for it? Back on the shelf',
      icon: Icons.undo_rounded,
      route: AppRoutes.stockRelease,
      category: FeatureCategory.more,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.releaseStock,
      sortOrder: 6,
    ),
    FeatureEntry(
      id: 'fastPos',
      label: 'Fast POS',
      subtitle: 'Make a bill while the customer waits',
      icon: Icons.point_of_sale_rounded,
      route: AppRoutes.fastPos,
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homePrimary,
      permissionKey: AppPermissions.useFastPos,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 7,
    ),

    // ---------------- Orders & Customers (Home grid) ----------------
    FeatureEntry(
      id: 'purchaseOrders',
      label: 'To buy',
      subtitle: 'A list for each supplier. Send it, and see what is on the way',
      icon: Icons.shopping_cart_rounded,
      route: AppRoutes.purchaseOrders,
      category: FeatureCategory.buy,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewPurchaseOrders,
      orPermissions: [AppPermissions.viewReorderSuggestions],
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'salesOrders',
      label: 'Customer orders',
      subtitle: 'What customers asked for, and what is still to send',
      icon: Icons.local_shipping,
      route: AppRoutes.salesOrders,
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewSalesOrders,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'returns',
      label: 'Returns',
      subtitle: 'What customers bring back, and what goes back to suppliers',
      icon: Icons.assignment_return,
      route: AppRoutes.returns,
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewReturns,
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'customers',
      label: 'Customers',
      subtitle: 'Who buys from you, and what they owe',
      icon: Icons.people,
      route: AppRoutes.customers,
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewCustomers,
      sortOrder: 3,
    ),

    // ---------------- Billing (Home grid) ----------------
    FeatureEntry(
      id: 'invoices',
      label: 'Billing',
      subtitle: 'Make a bill, or find any old one',
      icon: Icons.receipt_long_rounded,
      route: AppRoutes.invoices,
      category: FeatureCategory.sell,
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
      category: FeatureCategory.reports,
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
      category: FeatureCategory.stock,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.addProducts,
      sortOrder: -1,
    ),
    FeatureEntry(
      id: 'barcodeScanner',
      label: 'Scan a code',
      subtitle: 'Point the camera at a code, see the product',
      icon: Icons.qr_code_scanner,
      route: AppRoutes.barcodeScanner,
      category: FeatureCategory.stock,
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
      category: FeatureCategory.stock,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.manageBatches,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'stockForecast',
      label: 'How long stock lasts',
      subtitle: 'When each thing will be finished (stock forecast)',
      icon: Icons.trending_up,
      route: AppRoutes.stockForecast,
      category: FeatureCategory.buy,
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
      category: FeatureCategory.stock,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.manageStockTakes,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'stockHolds',
      label: 'Kept aside',
      subtitle: 'Whose goods are tied up, and till when',
      icon: Icons.sell_rounded,
      route: AppRoutes.stockHolds,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewStockHolds,
      sortOrder: 5,
    ),

    // ---------------- Products tab shortcuts ----------------
    FeatureEntry(
      id: 'lowStock',
      label: 'Low stock',
      subtitle: 'What is running out',
      icon: Icons.warning_amber_rounded,
      route: AppRoutes.lowStock,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.viewProducts,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'categories',
      label: 'Your shelves',
      subtitle: 'Categories, companies and places, and what stands on them',
      icon: Icons.shelves,
      route: AppRoutes.categories,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.manageCategories,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'whereIsIt',
      label: 'Where is it?',
      subtitle: 'The place and the rack of a product',
      icon: Icons.pin_drop_rounded,
      route: AppRoutes.whereIsIt,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.viewProducts,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'expiryAlerts',
      label: 'Expiring soon',
      subtitle: 'Batches that will expire soon',
      icon: Icons.timer_rounded,
      route: AppRoutes.expiryAlerts,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.viewExpiryAlerts,
      sortOrder: 2,
    ),

    FeatureEntry(
      id: 'changePrices',
      label: 'Change prices',
      subtitle:
          'New prices for one company, one kind, or all, and the way back',
      icon: Icons.sell_rounded,
      route: AppRoutes.changePrices,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.editProducts,
      featureGates: [HomeActionFeatureGate.pricing],
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'productTidy',
      label: 'Fix your list',
      subtitle: 'Missing prices and categories, one at a time',
      icon: Icons.task_alt_rounded,
      route: AppRoutes.productTidy,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.editProducts,
      sortOrder: 3,
    ),

    // ---------------- Reports tab shortcuts ----------------
    FeatureEntry(
      id: 'dashboard',
      label: 'Stock today',
      subtitle: 'How much is there, what moves and what runs low',
      icon: Icons.dashboard_rounded,
      route: AppRoutes.dashboard,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewDashboard,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'transactionHistory',
      label: 'Stock changes',
      subtitle: 'Everything that came in, went out or was put right',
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
      subtitle: 'Also by customer, helper, company, bill and hour',
      icon: Icons.bar_chart_rounded,
      route: AppRoutes.salesBy,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 1,
    ),
    FeatureEntry(
      id: 'profitLoss',
      label: 'Profit and loss',
      subtitle: 'What you kept after goods, damage and shop expenses',
      icon: Icons.account_balance_wallet_rounded,
      route: AppRoutes.profitLoss,
      category: FeatureCategory.money,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewReports,
      aboutCosts: true,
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
      aboutCosts: true,
      sortOrder: 5,
    ),
    FeatureEntry(
      id: 'aging',
      label: 'Who owes',
      subtitle: 'Who has to pay you, whom to ask today, and what you owe',
      icon: Icons.hourglass_bottom_rounded,
      route: AppRoutes.aging,
      category: FeatureCategory.money,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewCreditControl,
      // The reports say what is still to collect, and from whom.
      orPermissions: [AppPermissions.viewReports],
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 8,
    ),
    FeatureEntry(
      id: 'paymentsLedger',
      label: 'Payments',
      subtitle: 'Every payment received and paid out',
      icon: Icons.payments_rounded,
      route: AppRoutes.paymentsLedger,
      partOf: 'dayBook',
      category: FeatureCategory.money,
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
      label: 'Who did what',
      subtitle: 'Who changed what, and when',
      icon: Icons.history_edu_rounded,
      route: AppRoutes.auditLog,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewAuditLog,
      sortOrder: 6,
    ),
    FeatureEntry(
      id: 'activityTimeline',
      label: 'Latest changes',
      subtitle: 'Everything that came in, went out or was put right',
      icon: Icons.timeline_rounded,
      route: AppRoutes.activityTimeline,
      partOf: 'transactionHistory',
      category: FeatureCategory.reports,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewActivityTimeline,
      sortOrder: 8,
    ),
    FeatureEntry(
      id: 'priceHistory',
      label: 'What was changed',
      subtitle: 'New prices and more, by whom, and how to put them back',
      icon: Icons.history_rounded,
      route: AppRoutes.priceHistory,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewReports,
      sortOrder: 7,
    ),

    // ---------------- Admin & Tools (Settings) ----------------
    FeatureEntry(
      id: 'dataHealth',
      label: 'Check the numbers',
      subtitle: 'Finds stock and bills where the numbers do not match',
      icon: Icons.health_and_safety_rounded,
      route: AppRoutes.dataHealth,
      category: FeatureCategory.more,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.manageCompanySettings,
      sortOrder: 90,
    ),
    FeatureEntry(
      id: 'excelImport',
      label: 'Bring your list',
      subtitle: 'From Excel, Tally, Vyapar, WhatsApp or a notebook',
      icon: Icons.upload_file_rounded,
      route: AppRoutes.excelImport,
      category: FeatureCategory.more,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.importData,
      sortOrder: 0,
    ),
    FeatureEntry(
      id: 'excelExport',
      label: 'Take your list out',
      subtitle: 'Products, customers or bills as an Excel file',
      icon: Icons.download_rounded,
      route: AppRoutes.excelExport,
      category: FeatureCategory.more,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.exportData,
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'userManagement',
      label: 'People',
      subtitle: 'Who works here, and what each may do',
      icon: Icons.people_rounded,
      route: AppRoutes.userManagement,
      category: FeatureCategory.more,
      placement: FeaturePlacement.settingsOnly,
      permissionKey: AppPermissions.manageUsers,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'roles',
      label: 'What people do',
      subtitle: 'Each job opens the same rooms for everybody who has it',
      icon: Icons.badge_rounded,
      route: AppRoutes.roles,
      category: FeatureCategory.more,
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
      category: FeatureCategory.stock,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewBoms,
      sortOrder: 6,
    ),
    FeatureEntry(
      id: 'serials',
      label: 'Serial numbers',
      subtitle: 'Follow each unit for warranty and returns',
      icon: Icons.qr_code_2_rounded,
      route: AppRoutes.serials,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewSerials,
      sortOrder: 7,
    ),
    FeatureEntry(
      id: 'transferOrders',
      label: 'On the way',
      subtitle: 'Parcels between your places. Count and open what came',
      icon: Icons.local_shipping_rounded,
      route: AppRoutes.transferOrders,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewTransferOrders,
      orPermissions: [
        AppPermissions.transfer,
        AppPermissions.receiveTransferOrders,
      ],
      sortOrder: 8,
    ),
    FeatureEntry(
      id: 'labelPrint',
      label: 'Print labels',
      subtitle: 'Barcodes and prices to stick on your goods',
      icon: Icons.local_offer_rounded,
      route: AppRoutes.labelPrint,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.tabShortcut,
      permissionKey: AppPermissions.printLabels,
      featureGates: [HomeActionFeatureGate.barcode],
      sortOrder: 3,
    ),

    // ---------------- Orders & Customers (later additions) ----------------
    FeatureEntry(
      id: 'requisitions',
      label: 'Stock requests',
      subtitle: 'Helpers ask, you say yes, then it is bought',
      icon: Icons.assignment_rounded,
      route: AppRoutes.requisitions,
      category: FeatureCategory.buy,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewRequisitions,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'landedCosts',
      label: 'Freight and duty',
      subtitle: 'Share freight and duty out over the goods',
      icon: Icons.local_shipping_outlined,
      route: AppRoutes.landedCosts,
      category: FeatureCategory.buy,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewLandedCosts,
      featureGates: [HomeActionFeatureGate.pricing],
      sortOrder: 5,
    ),

    // ---------------- Billing (later additions) ----------------
    FeatureEntry(
      id: 'recurringInvoices',
      label: 'Bills that repeat',
      subtitle:
          'Make the same invoice again every month, without typing it again',
      icon: Icons.event_repeat_rounded,
      route: AppRoutes.recurringInvoices,
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewRecurringInvoices,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 2,
    ),
    FeatureEntry(
      id: 'priceLists',
      label: 'Price lists',
      subtitle: 'Give some customers their own prices and discounts',
      icon: Icons.sell_rounded,
      route: AppRoutes.priceLists,
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewPriceLists,
      featureGates: [HomeActionFeatureGate.pricing],
      sortOrder: 3,
    ),

    // ---------------- Insights & Reports (later additions) ----------------
    FeatureEntry(
      id: 'taxSummary',
      label: 'Tax summary',
      subtitle: 'Tax you collected and paid, by rate',
      icon: Icons.receipt_long_rounded,
      route: AppRoutes.taxSummary,
      category: FeatureCategory.money,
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
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewQuotations,
      sortOrder: 6,
    ),
    FeatureEntry(
      id: 'shipments',
      label: 'Pack and send',
      subtitle: 'Pick the goods, pack them, send them off',
      icon: Icons.inventory_rounded,
      route: AppRoutes.shipments,
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewShipments,
      sortOrder: 7,
    ),
    FeatureEntry(
      id: 'serviceJobs',
      label: 'Repairs',
      subtitle: 'Take things in, fit parts, give them back',
      icon: Icons.build_circle_rounded,
      route: AppRoutes.serviceJobs,
      category: FeatureCategory.sell,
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
      category: FeatureCategory.money,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewExpenses,
      sortOrder: 4,
    ),
    FeatureEntry(
      id: 'registerSessions',
      label: 'Shifts',
      subtitle:
          'Start the day with cash in the drawer, and count it at the end',
      icon: Icons.savings_rounded,
      route: AppRoutes.registerSessions,
      partOf: 'dayBook',
      category: FeatureCategory.sell,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewRegisterSessions,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 5,
    ),
    FeatureEntry(
      id: 'closeDay',
      label: 'Close the day',
      subtitle: 'Count the cash and pull the shutter',
      icon: Icons.nights_stay_rounded,
      route: AppRoutes.closeDay,
      category: FeatureCategory.money,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.manageRegisterSessions,
      featureGates: [HomeActionFeatureGate.billing],
      sortOrder: 5,
    ),

    // ---------------- Second wave: inventory ----------------
    FeatureEntry(
      id: 'jobWork',
      label: 'Job work',
      subtitle: 'Send material outside for work and get finished goods back',
      icon: Icons.handyman_rounded,
      route: AppRoutes.jobWork,
      category: FeatureCategory.stock,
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
      category: FeatureCategory.money,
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
      category: FeatureCategory.money,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewBudgets,
      sortOrder: 13,
    ),
    FeatureEntry(
      id: 'dayBook',
      label: 'Day book',
      subtitle: 'What every day sold, the money in and out, the cash count',
      icon: Icons.menu_book_rounded,
      route: AppRoutes.dayBook,
      category: FeatureCategory.money,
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
      category: FeatureCategory.stock,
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
    if (isHidden(entry.id, hiddenFeatures)) return false;
    if (plan != null && !isInPlan(entry.id, plan)) return false;
    if (!entry.isAllowedBy(permissions)) return false;
    if (entry.aboutCosts && permissions[AppPermissions.viewCosts] == false) {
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
    bool sees(FeatureEntry e) => isVisible(
      e,
      permissions,
      billingEnabled: billingEnabled,
      barcodeEnabled: barcodeEnabled,
      vendorsEnabled: vendorsEnabled,
      pricingEnabled: pricingEnabled,
      plan: plan,
      hiddenFeatures: hiddenFeatures,
    );
    return entriesFor(placement).where((e) => hasOwnLine(e, sees)).toList();
  }

  /// Whether [entry] stands in menus for somebody who [sees] it. What is a part
  /// of another page is found there, and by itself only where that page is
  /// closed.
  static bool hasOwnLine(
    FeatureEntry entry,
    bool Function(FeatureEntry entry) sees,
  ) {
    if (!sees(entry)) return false;
    final page = entry.partOf == null ? null : getById(entry.partOf!);
    return page == null || !sees(page);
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
    bool sees(FeatureEntry e) => isVisible(
      e,
      permissions,
      billingEnabled: billingEnabled,
      barcodeEnabled: barcodeEnabled,
      vendorsEnabled: vendorsEnabled,
      pricingEnabled: pricingEnabled,
      plan: plan,
      hiddenFeatures: hiddenFeatures,
    );
    final list = all
        .where(
          (e) =>
              e.category == category &&
              (placement == null || e.placement == placement) &&
              hasOwnLine(e, sees),
        )
        .toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  /// Features an admin may switch off for the whole workspace.
  ///
  /// Everything a member reaches from Home, the Quick Actions sheet or a tab's
  /// shortcuts, except the assistant pseudo-entry (the plan governs that one).
  /// Settings-only and search-only tools stay: they are already out of the way.
  static List<FeatureEntry> get switchable => [...all, ...parts]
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
    'variantGenerator',
  };

  /// Parts of a page that a plan, a right or the shop can switch off by
  /// themselves. They are no pages: menus and search do not name them. Plans and
  /// saved choices from the time when they were still know them by their id.
  static const List<FeatureEntry> parts = [
    // On "Who owes" and in the khata.
    FeatureEntry(
      id: 'creditControl',
      label: 'Udhaar limits',
      subtitle: 'How much each customer may owe, and who gets no more',
      icon: Icons.credit_score_rounded,
      route: AppRoutes.creditControl,
      category: FeatureCategory.money,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.viewCreditControl,
      orPermissions: [AppPermissions.manageCreditLimits],
      featureGates: [HomeActionFeatureGate.billing],
    ),
  ];

  static const String billPhotos = 'billPhotos';

  /// What costs the platform money each time it is used, so that a plan decides
  /// about it and not the shop: there is no switch for it in the shop's own
  /// settings, and it is no page.
  static const List<FeatureEntry> paid = [
    // On "Goods came in" and wherever products are added.
    FeatureEntry(
      id: billPhotos,
      label: 'Bills from photos',
      subtitle: 'A photo of a supplier\'s bill fills in the goods',
      icon: Icons.document_scanner_rounded,
      route: AppRoutes.goodsIn,
      category: FeatureCategory.move,
      placement: FeaturePlacement.homeSecondary,
      permissionKey: AppPermissions.stockIn,
      orPermissions: goodsInRights,
    ),
  ];

  /// Who helps on the way. No page of the daily work, so no menu names them, and the
  /// shop itself has no switch for them.
  static const List<FeatureEntry> helpers = [
    FeatureEntry(
      id: 'novaVoice',
      label: 'Nova\'s voice',
      subtitle: 'She says her answers out loud',
      icon: Icons.volume_up_rounded,
      route: AppRoutes.home,
      category: FeatureCategory.more,
      placement: FeaturePlacement.searchOnly,
    ),
    FeatureEntry(
      id: 'guide',
      label: 'Chiku, the guide',
      subtitle: 'He listens, goes to the right page and shows how it works',
      icon: Icons.pets_rounded,
      route: AppRoutes.help,
      category: FeatureCategory.more,
      placement: FeaturePlacement.searchOnly,
    ),
    FeatureEntry(
      id: 'setupGuide',
      label: 'Set up your shop',
      subtitle:
          'The talk with a new shop: one question at a time, with pictures',
      icon: Icons.checklist_rounded,
      route: AppRoutes.setupGuide,
      category: FeatureCategory.more,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.manageCompanySettings,
    ),
  ];

  /// What the menus, Home and the phone show by themselves, so that [all] has no line for
  /// it. The owner of a shop has their own words for some of it in the settings.
  static const List<FeatureEntry> around = [
    FeatureEntry(
      id: 'suppliers',
      label: 'Suppliers',
      subtitle: 'Who brings the goods, and what the shop owes them',
      icon: Icons.storefront_rounded,
      route: AppRoutes.vendors,
      category: FeatureCategory.buy,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewVendors,
      featureGates: [HomeActionFeatureGate.vendors],
    ),
    FeatureEntry(
      id: 'changeTogether',
      label: 'Change together',
      subtitle: 'One category, company, supplier or limit for many products',
      icon: Icons.edit_note_rounded,
      route: AppRoutes.bulkEdit,
      category: FeatureCategory.stock,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.bulkEdit,
    ),
    FeatureEntry(
      id: 'reports',
      label: 'Reports',
      subtitle: 'The page with sales, money and stock of any days',
      icon: Icons.analytics_rounded,
      route: AppRoutes.reports,
      category: FeatureCategory.reports,
      placement: FeaturePlacement.searchOnly,
      permissionKey: AppPermissions.viewReports,
    ),
    FeatureEntry(
      id: 'alerts',
      label: 'Alerts',
      subtitle: 'The bell: low stock, late bills and what expires',
      icon: Icons.notifications_rounded,
      route: AppRoutes.notifications,
      category: FeatureCategory.more,
      placement: FeaturePlacement.searchOnly,
    ),
    FeatureEntry(
      id: 'dayList',
      label: 'For today',
      subtitle: 'The list on Home with what waits today',
      icon: Icons.checklist_rtl_rounded,
      route: AppRoutes.home,
      category: FeatureCategory.more,
      placement: FeaturePlacement.searchOnly,
    ),
    FeatureEntry(
      id: 'eveningMessage',
      label: 'Message in the evening',
      subtitle: 'Android: what came in today, and "Close the day?"',
      icon: Icons.nights_stay_rounded,
      route: AppRoutes.notificationSettings,
      category: FeatureCategory.more,
      placement: FeaturePlacement.searchOnly,
    ),
    FeatureEntry(
      id: 'todayTile',
      label: 'Tile on the home screen',
      subtitle: 'Android: what was sold today, and a button for a new bill',
      icon: Icons.widgets_rounded,
      route: AppRoutes.home,
      category: FeatureCategory.more,
      placement: FeaturePlacement.searchOnly,
    ),
  ];

  /// Everything that can be switched off in super admin, for all shops or for one. A
  /// plan can lock the same.
  static List<FeatureEntry> get lockable => [
    ...all,
    ...parts,
    ...paid,
    ...around,
    ...helpers,
  ];

  static final Map<String, FeatureEntry> _byId = {
    for (final entry in lockable) entry.id: entry,
  };

  static FeatureEntry? getById(String id) => _byId[nowCalled(id)];

  /// Pages of a feature whose address does not begin with the one of the feature.
  static const Map<String, String> _alsoPagesOf = {
    AppRoutes.stockIn: 'stockIn',
    AppRoutes.bulkStockIn: 'stockIn',
    AppRoutes.billReview: 'stockIn',
    AppRoutes.createTransferOrder: 'transfer',
    AppRoutes.bringGoods: 'transfer',
    AppRoutes.reorderSuggestions: 'purchaseOrders',
    AppRoutes.giveBack: 'returns',
    AppRoutes.excelUpdate: 'excelImport',
    AppRoutes.staffPermissions: 'userManagement',
    AppRoutes.commissionPlans: 'commissions',
    AppRoutes.commissionPlanEditor: 'commissions',
    AppRoutes.setupGuide: 'setupGuide',
    AppRoutes.setupTalk: 'setupGuide',
  };

  /// Pages that show one saved thing.
  static const Set<String> _ofOneThing = {
    AppRoutes.nameSlip,
    AppRoutes.vendorKhata,
  };

  /// Features without a page of their own. Their address is the one of Home or of a page
  /// in the settings.
  static const Set<String> _withoutPage = {
    'aiAssistant',
    'dayList',
    'eveningMessage',
    'todayTile',
  };

  /// The feature the page at [route] belongs to, or null when it belongs to none.
  ///
  /// A page that shows one saved thing belongs to none: what a shop has saved it can always
  /// look at. What it has begun it can finish, see `goesOn` in `feature_visibility.dart`.
  static String? ofRoute(String? route) {
    if (route == null || _ofOneThing.contains(route)) return null;
    if (route.endsWith('/detail')) return null;
    if (_alsoPagesOf[route] case final id?) return id;
    final pages = [
      ...all,
      ...around,
    ].where((e) => !_withoutPage.contains(e.id));
    return (pages.where((e) => e.route == route).firstOrNull ??
            pages.where((e) => route.startsWith('${e.route}/')).firstOrNull)
        ?.id;
  }

  /// Features that became a part of another one, by the id they had. Blocks on
  /// Home, switches and plans were saved with it, and Nova still says it.
  static const Map<String, String> joined = {'reorder': 'purchaseOrders'};

  static String nowCalled(String id) => joined[id] ?? id;

  /// [id] and what became a part of it.
  static Set<String> partsOf(String id) => {
    id,
    for (final MapEntry(key: old, value: now) in joined.entries)
      if (now == id) old,
  };

  /// Hidden only when all of its parts are. A shop that had switched off one of
  /// two pages still used the other.
  static bool isHidden(String id, Set<String> hiddenFeatures) =>
      partsOf(id).every(hiddenFeatures.contains);

  /// The feature that [id] cannot do without. When that one goes, [id] goes with it.
  static String? needs(String id) => switch (id) {
    // The same page once more, which has a line of its own only for whoever may not open
    // the other one.
    'activityTimeline' => 'transactionHistory',
    'release' => 'stockHolds',
    // What stands on the bill goes on the list of a delivery.
    billPhotos => 'stockIn',
    // It asks "Close the day?".
    'eveningMessage' => 'closeDay',
    'todayTile' => 'invoices',
    'novaVoice' => 'aiAssistant',
    'suppliers' => null,
    _
        when getById(
              id,
            )?.featureGates.contains(HomeActionFeatureGate.vendors) ??
            false =>
      'suppliers',
    _ => null,
  };

  /// Whether a shop with [plan] has it. A plan that was saved with the old names locks it
  /// only with all of them. What we switch off goes by the name it has now.
  static bool isInPlan(String id, CompanyPlan plan) {
    if (plan.isSwitchedOff(id) || !partsOf(id).any(plan.allowsFeature)) {
      return false;
    }
    final base = needs(id);
    return base == null || isInPlan(base, plan);
  }

  /// Whether we switched it off, for the company of [plan] or for all.
  static bool isSwitchedOff(String id, CompanyPlan plan) {
    if (plan.isSwitchedOff(id)) return true;
    final base = needs(id);
    return base != null && isSwitchedOff(base, plan);
  }

  /// The colour of a group, on every page that shows it.
  static Color categoryColor(FeatureCategory category, BuildContext context) =>
      switch (category) {
        FeatureCategory.sell => AppTheme.primary(context),
        FeatureCategory.stock => AppTheme.success(context),
        FeatureCategory.move => AppTheme.indigo(context),
        FeatureCategory.buy => AppTheme.info(context),
        FeatureCategory.money => AppTheme.violet(context),
        FeatureCategory.reports => AppTheme.warning(context),
        FeatureCategory.more => AppTheme.textSec(context),
      };
}
