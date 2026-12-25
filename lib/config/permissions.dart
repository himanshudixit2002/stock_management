import 'package:flutter/material.dart';

class PermissionDef {
  final String key;
  final String label;
  final String description;
  final String group;
  final IconData icon;

  const PermissionDef({
    required this.key,
    required this.label,
    required this.description,
    required this.group,
    required this.icon,
  });
}

class PermissionGroup {
  final String id;
  final String label;
  final IconData icon;

  const PermissionGroup({
    required this.id,
    required this.label,
    required this.icon,
  });
}

class AppPermissions {
  AppPermissions._();

  // ---------------------------------------------------------------------------
  // Permission Groups
  // ---------------------------------------------------------------------------
  static const List<PermissionGroup> groups = [
    PermissionGroup(
      id: 'dashboard',
      label: 'Reports',
      icon: Icons.dashboard_rounded,
    ),
    PermissionGroup(
      id: 'products',
      label: 'Products',
      icon: Icons.inventory_2_rounded,
    ),
    PermissionGroup(
      id: 'stock',
      label: 'Stock work',
      icon: Icons.swap_vert_rounded,
    ),
    PermissionGroup(
      id: 'purchaseOrders',
      label: 'To buy',
      icon: Icons.receipt_long_rounded,
    ),
    PermissionGroup(
      id: 'salesOrders',
      label: 'Customer orders',
      icon: Icons.local_shipping_rounded,
    ),
    PermissionGroup(
      id: 'returns',
      label: 'Returns',
      icon: Icons.assignment_return_rounded,
    ),
    PermissionGroup(
      id: 'customers',
      label: 'Customers',
      icon: Icons.people_rounded,
    ),
    PermissionGroup(
      id: 'vendors',
      label: 'Suppliers',
      icon: Icons.store_rounded,
    ),
    PermissionGroup(
      id: 'inventory',
      label: 'Counting and batches',
      icon: Icons.layers_rounded,
    ),
    PermissionGroup(
      id: 'manufacturing',
      label: 'Making goods',
      icon: Icons.precision_manufacturing_rounded,
    ),
    PermissionGroup(
      id: 'billing',
      label: 'Bills and money',
      icon: Icons.receipt_rounded,
    ),
    PermissionGroup(
      id: 'finance',
      label: 'Expenses and budgets',
      icon: Icons.account_balance_wallet_rounded,
    ),
    PermissionGroup(
      id: 'service',
      label: 'Repairs',
      icon: Icons.build_circle_rounded,
    ),
    PermissionGroup(
      id: 'importExport',
      label: 'Lists in and out',
      icon: Icons.import_export_rounded,
    ),
    PermissionGroup(
      id: 'users',
      label: 'People',
      icon: Icons.admin_panel_settings_rounded,
    ),
    PermissionGroup(
      id: 'settings',
      label: 'Settings',
      icon: Icons.settings_rounded,
    ),
  ];

  // ---------------------------------------------------------------------------
  // Permission Keys (constants for compile-time safety)
  // ---------------------------------------------------------------------------

  // Dashboard & Reports
  static const String viewDashboard = 'canViewDashboard';
  static const String viewReports = 'canViewReports';
  static const String viewAuditLog = 'canViewAuditLog';
  static const String viewActivityTimeline = 'canViewActivityTimeline';
  static const String viewTaxReports = 'canViewTaxReports';
  static const String viewDeadStock = 'canViewDeadStock';
  static const String viewVendorScorecard = 'canViewVendorScorecard';

  // Products & Categories
  static const String viewProducts = 'canViewProducts';

  /// What the shop pays for goods and earns on them, on every page. Ask
  /// `UserModel.seesCosts`.
  static const String viewCosts = 'canViewCosts';
  static const String addProducts = 'canAddProducts';
  static const String editProducts = 'canEditProducts';
  static const String deleteProducts = 'canDeleteProducts';
  static const String manageCategories = 'canManageCategories';
  static const String printLabels = 'canPrintLabels';

  // Stock Operations
  static const String stockIn = 'canStockIn';
  static const String stockOut = 'canStockOut';
  static const String damage = 'canDamage';
  static const String transfer = 'canTransfer';
  static const String adjustStock = 'canAdjustStock';
  static const String bulkStockIn = 'canBulkStockIn';
  static const String bulkEdit = 'canBulkEdit';
  static const String holdStock = 'canHoldStock';
  static const String releaseStock = 'canReleaseStock';
  static const String viewStockHolds = 'canViewStockHolds';
  static const String viewTransferOrders = 'canViewTransferOrders';
  static const String createTransferOrders = 'canCreateTransferOrders';
  static const String dispatchTransferOrders = 'canDispatchTransferOrders';
  static const String receiveTransferOrders = 'canReceiveTransferOrders';

  // Purchase Orders
  static const String viewPurchaseOrders = 'canViewPurchaseOrders';
  static const String createPurchaseOrders = 'canCreatePurchaseOrders';
  static const String editPurchaseOrders = 'canEditPurchaseOrders';
  static const String deletePurchaseOrders = 'canDeletePurchaseOrders';
  static const String approvePurchaseOrders = 'canApprovePurchaseOrders';
  static const String receivePurchaseOrders = 'canReceivePurchaseOrders';
  static const String cancelPurchaseOrders = 'canCancelPurchaseOrders';
  static const String viewRequisitions = 'canViewRequisitions';
  static const String createRequisitions = 'canCreateRequisitions';
  static const String approveRequisitions = 'canApproveRequisitions';
  static const String viewLandedCosts = 'canViewLandedCosts';
  static const String manageLandedCosts = 'canManageLandedCosts';

  // Sales Orders
  static const String viewQuotations = 'canViewQuotations';
  static const String manageQuotations = 'canManageQuotations';
  static const String convertQuotations = 'canConvertQuotations';
  static const String viewShipments = 'canViewShipments';
  static const String manageShipments = 'canManageShipments';
  static const String dispatchShipments = 'canDispatchShipments';
  static const String viewSalesOrders = 'canViewSalesOrders';
  static const String createSalesOrders = 'canCreateSalesOrders';
  static const String editSalesOrders = 'canEditSalesOrders';
  static const String deleteSalesOrders = 'canDeleteSalesOrders';
  static const String confirmSalesOrders = 'canConfirmSalesOrders';
  static const String dispatchSalesOrders = 'canDispatchSalesOrders';
  static const String deliverSalesOrders = 'canDeliverSalesOrders';
  static const String cancelSalesOrders = 'canCancelSalesOrders';

  // Returns
  static const String viewReturns = 'canViewReturns';
  static const String createReturns = 'canCreateReturns';
  static const String approveReturns = 'canApproveReturns';
  static const String rejectReturns = 'canRejectReturns';
  static const String processReturns = 'canProcessReturns';

  // Customers
  static const String viewCustomers = 'canViewCustomers';
  static const String addCustomers = 'canAddCustomers';
  static const String editCustomers = 'canEditCustomers';
  static const String deleteCustomers = 'canDeleteCustomers';
  static const String viewCreditControl = 'canViewCreditControl';
  static const String manageCreditLimits = 'canManageCreditLimits';

  // Vendors
  static const String viewVendors = 'canViewVendors';
  static const String addVendors = 'canAddVendors';
  static const String editVendors = 'canEditVendors';
  static const String deleteVendors = 'canDeleteVendors';

  // Inventory & Batches
  static const String manageBatches = 'canManageBatches';
  static const String manageStockTakes = 'canManageStockTakes';
  static const String viewExpiryAlerts = 'canViewExpiryAlerts';
  static const String viewReorderSuggestions = 'canViewReorderSuggestions';
  static const String viewStockForecast = 'canViewStockForecast';
  static const String viewSerials = 'canViewSerials';
  static const String manageSerials = 'canManageSerials';

  // Manufacturing
  static const String viewBoms = 'canViewBoms';
  static const String manageBoms = 'canManageBoms';
  static const String buildAssemblies = 'canBuildAssemblies';
  static const String viewJobWork = 'canViewJobWork';
  static const String manageJobWork = 'canManageJobWork';
  static const String issueJobWork = 'canIssueJobWork';
  static const String receiveJobWork = 'canReceiveJobWork';

  // Billing & Invoices
  static const String viewInvoices = 'canViewInvoices';
  static const String createInvoices = 'canCreateInvoices';
  static const String editInvoices = 'canEditInvoices';
  static const String deleteInvoices = 'canDeleteInvoices';
  static const String recordPayments = 'canRecordPayments';
  static const String useFastPos = 'canUseFastPos';
  static const String viewRecurringInvoices = 'canViewRecurringInvoices';
  static const String manageRecurringInvoices = 'canManageRecurringInvoices';
  static const String viewPriceLists = 'canViewPriceLists';
  static const String managePriceLists = 'canManagePriceLists';
  static const String viewRegisterSessions = 'canViewRegisterSessions';
  static const String manageRegisterSessions = 'canManageRegisterSessions';

  // Finance & Budgets
  static const String viewExpenses = 'canViewExpenses';
  static const String manageExpenses = 'canManageExpenses';
  static const String viewBudgets = 'canViewBudgets';
  static const String manageBudgets = 'canManageBudgets';
  static const String viewCommissions = 'canViewCommissions';
  static const String manageCommissions = 'canManageCommissions';

  // Service & Repairs
  static const String viewServiceJobs = 'canViewServiceJobs';
  static const String manageServiceJobs = 'canManageServiceJobs';
  static const String closeServiceJobs = 'canCloseServiceJobs';

  // Import / Export
  static const String importData = 'canImport';
  static const String exportData = 'canExport';

  // User Management
  static const String viewUsers = 'canViewUsers';
  static const String manageUsers = 'canManageUsers';
  static const String manageRoles = 'canManageRoles';

  // Settings & Company
  static const String manageCompanySettings = 'canManageCompanySettings';
  static const String manageWarehouseZones = 'canManageWarehouseZones';
  static const String manageNotificationSettings =
      'canManageNotificationSettings';

  // ---------------------------------------------------------------------------
  // Full permission definitions list
  // ---------------------------------------------------------------------------
  static const List<PermissionDef> all = [
    // Dashboard & Reports
    PermissionDef(
      key: viewDashboard,
      label: 'See My shelves',
      description: 'How much is there, what moves and what runs low',
      group: 'dashboard',
      icon: Icons.dashboard_rounded,
    ),
    PermissionDef(
      key: viewReports,
      label: 'See the reports',
      description: 'What was sold, the Day book and all other reports',
      group: 'dashboard',
      icon: Icons.bar_chart_rounded,
    ),
    PermissionDef(
      key: viewAuditLog,
      label: 'See who did what',
      description: 'Who changed what, and when',
      group: 'dashboard',
      icon: Icons.history_rounded,
    ),
    PermissionDef(
      key: viewActivityTimeline,
      label: 'See the latest changes',
      description: 'What came in, went out or was put right',
      group: 'dashboard',
      icon: Icons.timeline_rounded,
    ),
    PermissionDef(
      key: viewTaxReports,
      label: 'See the tax summary',
      description: 'Tax you collected and paid, by rate',
      group: 'dashboard',
      icon: Icons.receipt_long_rounded,
    ),
    PermissionDef(
      key: viewDeadStock,
      label: 'See stock not selling',
      description: 'What stands on the shelf for a long time',
      group: 'dashboard',
      icon: Icons.hourglass_disabled_rounded,
    ),
    PermissionDef(
      key: viewVendorScorecard,
      label: 'See the supplier report',
      description: 'Who brings on time, in full and at the price',
      group: 'dashboard',
      icon: Icons.grading_rounded,
    ),

    // Products & Categories
    PermissionDef(
      key: viewProducts,
      label: 'See products',
      description: 'The list of goods, and how many are there',
      group: 'products',
      icon: Icons.visibility_rounded,
    ),
    PermissionDef(
      key: viewCosts,
      label: 'See buying prices and profit',
      description: 'What goods cost, and what the shop earns on them',
      group: 'products',
      icon: Icons.savings_rounded,
    ),
    PermissionDef(
      key: addProducts,
      label: 'Add products',
      description: 'Put new goods on the list',
      group: 'products',
      icon: Icons.add_circle_rounded,
    ),
    PermissionDef(
      key: editProducts,
      label: 'Change products',
      description: 'Names, prices, photos and all the rest',
      group: 'products',
      icon: Icons.edit_rounded,
    ),
    PermissionDef(
      key: deleteProducts,
      label: 'Delete products',
      description: 'Take goods off the list',
      group: 'products',
      icon: Icons.delete_rounded,
    ),
    PermissionDef(
      key: manageCategories,
      label: 'Arrange the shelves',
      description: 'Add, rename and delete categories and companies',
      group: 'products',
      icon: Icons.category_rounded,
    ),
    PermissionDef(
      key: printLabels,
      label: 'Print labels',
      description: 'Barcodes and prices to stick on goods',
      group: 'products',
      icon: Icons.local_offer_rounded,
    ),

    // Stock Operations
    PermissionDef(
      key: stockIn,
      label: 'Goods came in',
      description: 'Put goods in stock, one thing or a whole van',
      group: 'stock',
      icon: Icons.add_circle_rounded,
    ),
    PermissionDef(
      key: stockOut,
      label: 'Goods went out',
      description: 'Used in the shop, given back, or sold without a bill',
      group: 'stock',
      icon: Icons.remove_circle_rounded,
    ),
    PermissionDef(
      key: damage,
      label: 'Write down damage',
      description: 'Broken, spoiled or lost goods',
      group: 'stock',
      icon: Icons.broken_image_rounded,
    ),
    PermissionDef(
      key: transfer,
      label: 'Send goods to another place',
      description: 'Pack a parcel, send it, and open one that came',
      group: 'stock',
      icon: Icons.outbox_rounded,
    ),
    PermissionDef(
      key: adjustStock,
      label: 'Correct stock',
      description: 'Put a wrong stock number right',
      group: 'stock',
      icon: Icons.tune_rounded,
    ),
    PermissionDef(
      key: bulkStockIn,
      label: 'Only whole deliveries',
      description: '"Goods came in", without the + on every product',
      group: 'stock',
      icon: Icons.playlist_add_rounded,
    ),
    PermissionDef(
      key: bulkEdit,
      label: 'Change together',
      description: 'New category, company or limit for many products at once',
      group: 'stock',
      icon: Icons.edit_note_rounded,
    ),
    PermissionDef(
      key: holdStock,
      label: 'Keep goods for someone',
      description: 'Tie them up with a name, and untie what they tied',
      group: 'stock',
      icon: Icons.loyalty_rounded,
    ),
    PermissionDef(
      key: releaseStock,
      label: 'Decide about all kept goods',
      description: 'Put back what others kept, or sell it to somebody else',
      group: 'stock',
      icon: Icons.undo_rounded,
    ),
    PermissionDef(
      key: viewStockHolds,
      label: 'See what is kept aside',
      description: 'For whom, till when, and what they gave',
      group: 'stock',
      icon: Icons.lock_clock_rounded,
    ),
    PermissionDef(
      key: viewTransferOrders,
      label: 'See what is on the way',
      description: 'The parcels between your places',
      group: 'stock',
      icon: Icons.local_shipping_rounded,
    ),
    PermissionDef(
      key: createTransferOrders,
      label: 'Pack parcels',
      description: 'Put goods together for another place',
      group: 'stock',
      icon: Icons.add_road_rounded,
    ),
    PermissionDef(
      key: dispatchTransferOrders,
      label: 'Send packed parcels',
      description: 'The goods leave the place they were packed in',
      group: 'stock',
      icon: Icons.outbound_rounded,
    ),
    PermissionDef(
      key: receiveTransferOrders,
      label: 'Open parcels that came',
      description: 'Count the goods and put them on the shelf',
      group: 'stock',
      icon: Icons.move_to_inbox_rounded,
    ),

    // Purchase Orders
    PermissionDef(
      key: viewPurchaseOrders,
      label: 'See the lists to buy',
      description: 'What is asked from suppliers, and what is on the way',
      group: 'purchaseOrders',
      icon: Icons.visibility_rounded,
    ),
    PermissionDef(
      key: createPurchaseOrders,
      label: 'Write lists to buy',
      description: 'Put goods on the list of a supplier',
      group: 'purchaseOrders',
      icon: Icons.add_circle_rounded,
    ),
    PermissionDef(
      key: editPurchaseOrders,
      label: 'Change lists to buy',
      description: 'Also after a list was sent',
      group: 'purchaseOrders',
      icon: Icons.edit_rounded,
    ),
    PermissionDef(
      key: deletePurchaseOrders,
      label: 'Delete lists to buy',
      description: 'Not needed now: a list is called off, never deleted',
      group: 'purchaseOrders',
      icon: Icons.delete_rounded,
    ),
    PermissionDef(
      key: approvePurchaseOrders,
      label: 'Send lists to suppliers',
      description: 'Say yes to a list, and send it',
      group: 'purchaseOrders',
      icon: Icons.check_circle_rounded,
    ),
    PermissionDef(
      key: receivePurchaseOrders,
      label: 'Take in what was ordered',
      description: 'Say what came, and put it in stock',
      group: 'purchaseOrders',
      icon: Icons.move_to_inbox_rounded,
    ),
    PermissionDef(
      key: cancelPurchaseOrders,
      label: 'Call off what was ordered',
      description: 'When it does not come any more',
      group: 'purchaseOrders',
      icon: Icons.cancel_rounded,
    ),
    PermissionDef(
      key: viewRequisitions,
      label: 'See stock requests',
      description: 'What helpers asked for',
      group: 'purchaseOrders',
      icon: Icons.assignment_rounded,
    ),
    PermissionDef(
      key: createRequisitions,
      label: 'Ask for stock',
      description: 'Tell the buyer what is needed',
      group: 'purchaseOrders',
      icon: Icons.post_add_rounded,
    ),
    PermissionDef(
      key: approveRequisitions,
      label: 'Say yes or no to requests',
      description: 'What gets a yes goes on a list to buy',
      group: 'purchaseOrders',
      icon: Icons.verified_rounded,
    ),
    PermissionDef(
      key: viewLandedCosts,
      label: 'See freight and duty',
      description: 'What it cost to bring the goods here',
      group: 'purchaseOrders',
      icon: Icons.local_shipping_outlined,
    ),
    PermissionDef(
      key: manageLandedCosts,
      label: 'Write freight and duty',
      description: 'Share it out, so the buying price is right',
      group: 'purchaseOrders',
      icon: Icons.calculate_rounded,
    ),

    // Sales Orders
    PermissionDef(
      key: viewQuotations,
      label: 'See quotations',
      description: 'Price offers for customers',
      group: 'salesOrders',
      icon: Icons.request_quote_rounded,
    ),
    PermissionDef(
      key: manageQuotations,
      label: 'Make quotations',
      description: 'Write, change and send price offers',
      group: 'salesOrders',
      icon: Icons.edit_note_rounded,
    ),
    PermissionDef(
      key: convertQuotations,
      label: 'Turn a quotation into an order',
      description: 'When the customer said yes',
      group: 'salesOrders',
      icon: Icons.move_down_rounded,
    ),
    PermissionDef(
      key: viewShipments,
      label: 'See what is packed',
      description: 'What to pick, what is packed, and what is sent',
      group: 'salesOrders',
      icon: Icons.inventory_rounded,
    ),
    PermissionDef(
      key: manageShipments,
      label: 'Pick and pack',
      description: 'Take the goods off the shelf and pack them',
      group: 'salesOrders',
      icon: Icons.playlist_add_check_rounded,
    ),
    PermissionDef(
      key: dispatchShipments,
      label: 'Send what is packed',
      description: 'The goods leave the stock',
      group: 'salesOrders',
      icon: Icons.local_shipping_rounded,
    ),
    PermissionDef(
      key: viewSalesOrders,
      label: 'See customer orders',
      description: 'What customers asked for',
      group: 'salesOrders',
      icon: Icons.visibility_rounded,
    ),
    PermissionDef(
      key: createSalesOrders,
      label: 'Write customer orders',
      description: 'What somebody wants to get later',
      group: 'salesOrders',
      icon: Icons.add_circle_rounded,
    ),
    PermissionDef(
      key: editSalesOrders,
      label: 'Change customer orders',
      description: 'Goods, numbers and prices',
      group: 'salesOrders',
      icon: Icons.edit_rounded,
    ),
    PermissionDef(
      key: deleteSalesOrders,
      label: 'Delete customer orders',
      description: 'A whole order, with everything on it',
      group: 'salesOrders',
      icon: Icons.delete_rounded,
    ),
    PermissionDef(
      key: confirmSalesOrders,
      label: 'Say yes to customer orders',
      description: 'The goods are kept for them from then on',
      group: 'salesOrders',
      icon: Icons.check_circle_rounded,
    ),
    PermissionDef(
      key: dispatchSalesOrders,
      label: 'Send customer orders',
      description: 'The goods leave the stock',
      group: 'salesOrders',
      icon: Icons.local_shipping_rounded,
    ),
    PermissionDef(
      key: deliverSalesOrders,
      label: 'Say that an order arrived',
      description: 'The customer has the goods',
      group: 'salesOrders',
      icon: Icons.done_all_rounded,
    ),
    PermissionDef(
      key: cancelSalesOrders,
      label: 'Call off customer orders',
      description: 'When they do not want it any more',
      group: 'salesOrders',
      icon: Icons.cancel_rounded,
    ),

    // Returns
    PermissionDef(
      key: viewReturns,
      label: 'See returns',
      description: 'What came back, and what went back to suppliers',
      group: 'returns',
      icon: Icons.visibility_rounded,
    ),
    PermissionDef(
      key: createReturns,
      label: 'Write down returns',
      description: 'What comes back, and why',
      group: 'returns',
      icon: Icons.add_circle_rounded,
    ),
    PermissionDef(
      key: approveReturns,
      label: 'Say yes to returns',
      description: 'The shop takes the goods back',
      group: 'returns',
      icon: Icons.check_circle_rounded,
    ),
    PermissionDef(
      key: rejectReturns,
      label: 'Say no to returns',
      description: 'The shop does not take them back',
      group: 'returns',
      icon: Icons.cancel_rounded,
    ),
    PermissionDef(
      key: processReturns,
      label: 'Finish returns',
      description: 'Goods back in stock, and the money right',
      group: 'returns',
      icon: Icons.published_with_changes_rounded,
    ),

    // Customers
    PermissionDef(
      key: viewCustomers,
      label: 'See customers',
      description: 'Their names, numbers and khata',
      group: 'customers',
      icon: Icons.visibility_rounded,
    ),
    PermissionDef(
      key: addCustomers,
      label: 'Add customers',
      description: 'New people who buy from you',
      group: 'customers',
      icon: Icons.person_add_rounded,
    ),
    PermissionDef(
      key: editCustomers,
      label: 'Change customers',
      description: 'Names, numbers and all the rest',
      group: 'customers',
      icon: Icons.edit_rounded,
    ),
    PermissionDef(
      key: deleteCustomers,
      label: 'Delete customers',
      description: 'Take somebody off the list',
      group: 'customers',
      icon: Icons.person_remove_rounded,
    ),
    PermissionDef(
      key: viewCreditControl,
      label: 'See who owes',
      description:
          'Who has to pay, for how long already, and how much they may owe',
      group: 'customers',
      icon: Icons.credit_score_rounded,
    ),
    PermissionDef(
      key: manageCreditLimits,
      label: 'Set udhaar limits',
      description:
          'Say how much each may owe and when they pay, or no more udhaar',
      group: 'customers',
      icon: Icons.gpp_maybe_rounded,
    ),

    // Vendors
    PermissionDef(
      key: viewVendors,
      label: 'See suppliers',
      description: 'Their names, numbers and khata',
      group: 'vendors',
      icon: Icons.visibility_rounded,
    ),
    PermissionDef(
      key: addVendors,
      label: 'Add suppliers',
      description: 'New people you buy from',
      group: 'vendors',
      icon: Icons.add_business_rounded,
    ),
    PermissionDef(
      key: editVendors,
      label: 'Change suppliers',
      description: 'Names, numbers and all the rest',
      group: 'vendors',
      icon: Icons.edit_rounded,
    ),
    PermissionDef(
      key: deleteVendors,
      label: 'Delete suppliers',
      description: 'Take somebody off the list',
      group: 'vendors',
      icon: Icons.delete_rounded,
    ),

    // Inventory & Batches
    PermissionDef(
      key: manageBatches,
      label: 'Write down batches',
      description: 'Batch numbers, and when they expire',
      group: 'inventory',
      icon: Icons.layers_rounded,
    ),
    PermissionDef(
      key: manageStockTakes,
      label: 'Count stock',
      description: 'Count the shelf and fix the numbers',
      group: 'inventory',
      icon: Icons.fact_check_rounded,
    ),
    PermissionDef(
      key: viewExpiryAlerts,
      label: 'See what expires soon',
      description: 'Batches that are nearly too old',
      group: 'inventory',
      icon: Icons.timer_rounded,
    ),
    PermissionDef(
      key: viewReorderSuggestions,
      label: 'See what to buy again',
      description: 'What is running low, and how many to buy',
      group: 'inventory',
      icon: Icons.shopping_cart_checkout_rounded,
    ),
    PermissionDef(
      key: viewStockForecast,
      label: 'See how long stock lasts',
      description: 'See when each thing will be finished',
      group: 'inventory',
      icon: Icons.trending_up_rounded,
    ),
    PermissionDef(
      key: viewSerials,
      label: 'See serial numbers',
      description: 'Find one single piece',
      group: 'inventory',
      icon: Icons.qr_code_2_rounded,
    ),
    PermissionDef(
      key: manageSerials,
      label: 'Write down serial numbers',
      description: 'Add single pieces, and say where each one is',
      group: 'inventory',
      icon: Icons.edit_note_rounded,
    ),

    // Manufacturing
    PermissionDef(
      key: viewBoms,
      label: 'See recipes',
      description: 'See which parts go into what you make',
      group: 'manufacturing',
      icon: Icons.account_tree_rounded,
    ),
    PermissionDef(
      key: manageBoms,
      label: 'Manage recipes',
      description: 'Add, change and delete recipes',
      group: 'manufacturing',
      icon: Icons.edit_rounded,
    ),
    PermissionDef(
      key: buildAssemblies,
      label: 'Make goods from a recipe',
      description: 'Use parts to make finished goods, or take them apart',
      group: 'manufacturing',
      icon: Icons.precision_manufacturing_rounded,
    ),
    PermissionDef(
      key: viewJobWork,
      label: 'See job work',
      description: 'Goods that are outside for work',
      group: 'manufacturing',
      icon: Icons.handyman_rounded,
    ),
    PermissionDef(
      key: manageJobWork,
      label: 'Write job work',
      description: 'What is made outside, and by whom',
      group: 'manufacturing',
      icon: Icons.edit_document,
    ),
    PermissionDef(
      key: issueJobWork,
      label: 'Send material outside',
      description: 'It leaves your stock until it is finished',
      group: 'manufacturing',
      icon: Icons.outbox_rounded,
    ),
    PermissionDef(
      key: receiveJobWork,
      label: 'Take finished goods back',
      description: 'From work outside',
      group: 'manufacturing',
      icon: Icons.move_to_inbox_rounded,
    ),

    // Billing & Invoices
    PermissionDef(
      key: viewInvoices,
      label: 'See bills',
      description: 'Every bill, old and new',
      group: 'billing',
      icon: Icons.visibility_rounded,
    ),
    PermissionDef(
      key: createInvoices,
      label: 'Make bills',
      description: 'For goods that are sold now or later',
      group: 'billing',
      icon: Icons.add_circle_rounded,
    ),
    PermissionDef(
      key: editInvoices,
      label: 'Change and cancel bills',
      description: 'Also bills that are finished',
      group: 'billing',
      icon: Icons.edit_rounded,
    ),
    PermissionDef(
      key: deleteInvoices,
      label: 'Delete bills',
      description: 'Take a bill away for good',
      group: 'billing',
      icon: Icons.delete_rounded,
    ),
    PermissionDef(
      key: recordPayments,
      label: 'Take money',
      description: 'Write down what customers pay',
      group: 'billing',
      icon: Icons.payments_rounded,
    ),
    PermissionDef(
      key: useFastPos,
      label: 'Sell at the counter',
      description: 'Fast POS: tap the goods, take the money',
      group: 'billing',
      icon: Icons.point_of_sale_rounded,
    ),
    PermissionDef(
      key: viewRecurringInvoices,
      label: 'See bills that repeat',
      description: 'The same bill again every week or month',
      group: 'billing',
      icon: Icons.event_repeat_rounded,
    ),
    PermissionDef(
      key: manageRecurringInvoices,
      label: 'Set up bills that repeat',
      description: 'Which bill, for whom, and how often',
      group: 'billing',
      icon: Icons.autorenew_rounded,
    ),
    PermissionDef(
      key: viewPriceLists,
      label: 'See price lists',
      description: 'Prices that only some customers get',
      group: 'billing',
      icon: Icons.sell_rounded,
    ),
    PermissionDef(
      key: managePriceLists,
      label: 'Make price lists',
      description: 'Say who gets which price',
      group: 'billing',
      icon: Icons.price_change_rounded,
    ),
    PermissionDef(
      key: viewRegisterSessions,
      label: 'See the shifts',
      description: 'Who had the drawer, and if money was missing',
      group: 'billing',
      icon: Icons.point_of_sale_rounded,
    ),
    PermissionDef(
      key: manageRegisterSessions,
      label: 'Open and close the drawer',
      description: 'Start a shift, write cash in and out, count at the end',
      group: 'billing',
      icon: Icons.savings_rounded,
    ),

    // Finance & Budgets
    PermissionDef(
      key: viewExpenses,
      label: 'See expenses',
      description: 'Rent, wages and everything that is not stock',
      group: 'finance',
      icon: Icons.receipt_rounded,
    ),
    PermissionDef(
      key: manageExpenses,
      label: 'Write expenses',
      description: 'Add, change and pay them',
      group: 'finance',
      icon: Icons.post_add_rounded,
    ),
    PermissionDef(
      key: viewBudgets,
      label: 'See budgets',
      description: 'What was planned, and what really happened',
      group: 'finance',
      icon: Icons.donut_small_rounded,
    ),
    PermissionDef(
      key: manageBudgets,
      label: 'Make budgets',
      description: 'How much to sell, to buy and to spend',
      group: 'finance',
      icon: Icons.tune_rounded,
    ),
    PermissionDef(
      key: viewCommissions,
      label: 'See commissions',
      description: 'What each seller earned',
      group: 'finance',
      icon: Icons.workspace_premium_rounded,
    ),
    PermissionDef(
      key: manageCommissions,
      label: 'Set commissions',
      description: 'What a seller gets of what they sell',
      group: 'finance',
      icon: Icons.percent_rounded,
    ),

    // Service & Repairs
    PermissionDef(
      key: viewServiceJobs,
      label: 'See repairs',
      description: 'What is here to repair, and how far it is',
      group: 'service',
      icon: Icons.build_circle_rounded,
    ),
    PermissionDef(
      key: manageServiceJobs,
      label: 'Do repairs',
      description: 'Take things in, fit parts, write what it costs',
      group: 'service',
      icon: Icons.handyman_outlined,
    ),
    PermissionDef(
      key: closeServiceJobs,
      label: 'Give repaired things back',
      description: 'Finish the repair',
      group: 'service',
      icon: Icons.task_alt_rounded,
    ),

    // Import / Export
    PermissionDef(
      key: importData,
      label: 'Bring lists in',
      description: 'From Excel, Tally, Vyapar or a notebook',
      group: 'importExport',
      icon: Icons.upload_file_rounded,
    ),
    PermissionDef(
      key: exportData,
      label: 'Take lists away',
      description: 'Products, customers and reports in a file',
      group: 'importExport',
      icon: Icons.download_rounded,
    ),

    // User Management
    PermissionDef(
      key: viewUsers,
      label: 'See who works here',
      description: 'The names, and what each may do',
      group: 'users',
      icon: Icons.people_rounded,
    ),
    PermissionDef(
      key: manageUsers,
      label: 'Let people in and out',
      description: 'Give a key, choose a job, take the key back',
      group: 'users',
      icon: Icons.manage_accounts_rounded,
    ),
    PermissionDef(
      key: manageRoles,
      label: 'Say what a job may do',
      description: 'Make jobs and change them',
      group: 'users',
      icon: Icons.admin_panel_settings_rounded,
    ),

    // Settings & Company
    PermissionDef(
      key: manageCompanySettings,
      label: 'Change the shop settings',
      description: 'Name, GST, bills and what the app shows',
      group: 'settings',
      icon: Icons.business_rounded,
    ),
    PermissionDef(
      key: manageWarehouseZones,
      label: 'Arrange zones and racks',
      description: 'The parts of the godown',
      group: 'settings',
      icon: Icons.warehouse_rounded,
    ),
    PermissionDef(
      key: manageNotificationSettings,
      label: 'Choose the alerts',
      description: 'What the app tells you, and what not',
      group: 'settings',
      icon: Icons.notifications_rounded,
    ),
  ];

  static List<String> get allKeys => all.map((p) => p.key).toList();

  /// Rights that open all the others: whoever may change roles or people can
  /// give themself everything, and the shop's settings hold the UPI ID and how
  /// much a helper may take off. They are for the owner and a second owner.
  static const Set<String> ownersOnly = {
    manageUsers,
    manageRoles,
    manageCompanySettings,
  };

  /// Rights no page and no rule asks for by themselves. They stay in what was
  /// saved, but a switch for them would promise something.
  ///
  /// Changing an order goes with making one: see `RightNeeds`. A list to buy is
  /// called off and stays readable, nobody deletes one.
  static const Set<String> asksNothing = {
    viewUsers,
    editPurchaseOrders,
    deletePurchaseOrders,
    manageNotificationSettings,
  };

  /// Whether the switch for [key] is worth showing. One that is only for owners
  /// shows while somebody still has it, so that it can be taken away.
  static bool isOffered(String key, {required bool on}) =>
      !asksNothing.contains(key) && (on || !ownersOnly.contains(key));

  static List<PermissionDef> byGroup(String groupId) =>
      all.where((p) => p.group == groupId).toList();

  static PermissionDef? byKey(String key) {
    final idx = all.indexWhere((p) => p.key == key);
    return idx == -1 ? null : all[idx];
  }

  static String labelFor(String key) => byKey(key)?.label ?? key;

  static Map<String, bool> allTrue() => {for (final p in all) p.key: true};

  static Map<String, bool> allFalse() => {for (final p in all) p.key: false};

  /// Whether a stored set of rights lets somebody see buying prices.
  ///
  /// Sets saved before this right existed do not name it. Then it is as it was:
  /// whoever may edit products or see the reports sees them.
  static bool costsIn(Map<dynamic, dynamic> stored) => stored[viewCosts] is bool
      ? stored[viewCosts] == true
      : stored[editProducts] == true || stored[viewReports] == true;

  /// The rights of a role with what was set for one person on top.
  static Map<String, bool> withSpecial(
    Map<String, bool> base,
    Map<String, bool>? special,
  ) {
    if (special == null || special.isEmpty) return base;
    final known = allKeys.toSet();
    final counted = <String, bool>{
      for (final e in special.entries)
        if (known.contains(e.key)) e.key: e.value,
    };
    if (counted.isEmpty) return base;
    return {
      ...base,
      if (base[viewCosts] != true) viewCosts: costsIn(counted),
      ...counted,
    };
  }

  /// Every `canView*` permission granted, everything else denied.
  ///
  /// Used by the platform console's read-only workspace inspector. Because the
  /// whole app already gates its mutating affordances on these keys through
  /// PermissionGate, handing a session this map hides every create/edit/delete
  /// control without touching a single screen. It is a UI convenience, not the
  /// safety control — the security rules grant a platform admin only read and
  /// delete under `companies/{id}`, which is what actually refuses a write.
  static Map<String, bool> viewOnly() => {
    for (final p in all) p.key: p.key.startsWith('canView'),
  };

  /// Backward-compatibility mapping from old permission keys to new ones.
  /// Used during migration of existing user documents.
  static const Map<String, List<String>> legacyKeyMapping = {
    'canManageProducts': [
      'canAddProducts',
      'canEditProducts',
      'canDeleteProducts',
    ],
    'canManagePurchaseOrders': [
      'canViewPurchaseOrders',
      'canCreatePurchaseOrders',
      'canEditPurchaseOrders',
      'canDeletePurchaseOrders',
      'canApprovePurchaseOrders',
      'canReceivePurchaseOrders',
      'canCancelPurchaseOrders',
    ],
    'canManageSalesOrders': [
      'canViewSalesOrders',
      'canCreateSalesOrders',
      'canEditSalesOrders',
      'canDeleteSalesOrders',
      'canConfirmSalesOrders',
      'canDispatchSalesOrders',
      'canDeliverSalesOrders',
      'canCancelSalesOrders',
    ],
    'canManageReturns': [
      'canViewReturns',
      'canCreateReturns',
      'canApproveReturns',
      'canRejectReturns',
      'canProcessReturns',
    ],
    'canManageCustomers': [
      'canViewCustomers',
      'canAddCustomers',
      'canEditCustomers',
      'canDeleteCustomers',
    ],
  };

  /// Expand a legacy permissions map to the new granular keys.
  static Map<String, bool> migrateLegacyPermissions(Map<String, bool> old) {
    final result = <String, bool>{};
    for (final entry in old.entries) {
      final expanded = legacyKeyMapping[entry.key];
      if (expanded != null) {
        for (final k in expanded) {
          result[k] = entry.value;
        }
      }
      if (allKeys.contains(entry.key)) {
        result[entry.key] = entry.value;
      }
    }
    return result;
  }
}
