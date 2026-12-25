/// Optional arguments for [AppRoutes.barcodeScanner].
class BarcodeScannerArgs {
  const BarcodeScannerArgs({this.captureOnly = false});

  /// When true, first successful scan (or manual entry on web) pops the route
  /// with the code as the result instead of searching the catalog.
  final bool captureOnly;
}

class AppRoutes {
  static const String landing = '/landing';
  static const String login = '/login';
  static const String register = '/register';

  /// Where the six digits of a helper's key are typed. Takes its number.
  static const String openWithKey = '/key';
  static const String home = '/home';
  static const String productList = '/products';
  static const String addProduct = '/products/add';
  static const String editProduct = '/products/edit';
  static const String productDetail = '/products/detail';

  /// Missing prices and categories, one product at a time.
  static const String productTidy = '/products/fix';

  /// New prices for the products whose ids are handed over, a `Set<String>`.
  static const String changePrices = '/products/prices';
  static const String shopScan = '/products/shop-scan';
  static const String categories = '/categories';

  /// The place and the rack of one product.
  static const String whereIsIt = '/where-is-it';
  static const String stockIn = '/stock/in';

  /// A delivery, with an order behind it or without. Takes a `GoodsInStart`.
  static const String goodsIn = '/goods-in';

  /// The deliveries that came earlier. With the id of one it opens that one.
  static const String goodsCame = '/goods-in/came';
  static const String billReview = '/stock/bill-review';
  static const String stockOut = '/stock/out';
  static const String stockTransfer = '/stock/transfer';
  static const String damageReport = '/stock/damage';
  static const String lowStock = '/stock/low';
  static const String stockAdjustment = '/stock/adjustment';
  static const String stockHold = '/stock/hold';
  static const String stockRelease = '/stock/release';
  static const String stockHolds = '/stock/holds';

  /// One slip, by its id.
  static const String nameSlip = '/stock/holds/slip';
  static const String transactionHistory = '/transactions';
  static const String excelImport = '/excel/import';
  static const String excelExport = '/excel/export';
  static const String userManagement = '/users';
  static const String giveKey = '/users/key';
  static const String staffPermissions = '/settings/permissions';
  static const String reports = '/reports';
  static const String vendors = '/vendors';
  static const String addVendor = '/vendors/add';
  static const String editVendor = '/vendors/edit';
  static const String vendorDetail = '/vendors/detail';

  /// The khata of a supplier. Takes their id.
  static const String vendorKhata = '/vendors/khata';

  /// What waits for the next van of a supplier. Takes their id.
  static const String giveBack = '/vendors/give-back';
  static const String settings = '/settings';
  static const String dashboard = '/dashboard';
  static const String damageHistory = '/reports/damage';
  static const String excelUpdate = '/excel/update';
  static const String privacyPolicy = '/legal/privacy';
  static const String terms = '/legal/terms';
  static const String support = '/legal/support';
  static const String dataDeletion = '/legal/data-deletion';

  /// To buy: a slip for each supplier, and what is on the way.
  static const String purchaseOrders = '/orders/purchase';

  /// The slip of one supplier, by the supplier's id.
  static const String buySlip = '/orders/purchase/slip';

  /// Every list that was sent, to search in.
  static const String sentLists = '/orders/purchase/all';
  static const String createPurchaseOrder = '/orders/purchase/create';
  static const String purchaseOrderDetail = '/orders/purchase/detail';

  /// What a supplier wrote back to a list, by the id of the list.
  static const String supplierAnswer = '/orders/purchase/answer';
  static const String salesOrders = '/orders/sales';
  static const String createSalesOrder = '/orders/sales/create';
  static const String salesOrderDetail = '/orders/sales/detail';
  static const String returns = '/returns';
  static const String createReturn = '/returns/create';
  static const String returnDetail = '/returns/detail';
  static const String customers = '/customers';
  static const String addCustomer = '/customers/add';
  static const String editCustomer = '/customers/edit';
  static const String customerDetail = '/customers/detail';
  static const String barcodeScanner = '/scanner';
  static const String batches = '/batches';
  static const String addBatch = '/batches/add';
  static const String expiryAlerts = '/batches/expiry';
  static const String reorderSuggestions = '/reorder-suggestions';
  static const String stockForecast = '/forecast';
  static const String stockTakes = '/stock-take';
  static const String createStockTake = '/stock-take/create';
  static const String stockTakeCount = '/stock-take/count';
  static const String profitLoss = '/reports/pnl';
  static const String salesBy = '/reports/sales-by';
  static const String abcAnalysis = '/reports/abc';
  static const String valuationTrends = '/reports/valuation';
  static const String stockLedger = '/reports/stock-ledger';
  static const String auditLog = '/audit-log';
  static const String globalSearch = '/search';
  static const String bulkStockIn = '/bulk/stock-in';
  static const String bulkEdit = '/bulk/edit';
  static const String notifications = '/notifications';
  static const String onboarding = '/onboarding';

  /// Setup part by part, the talk itself, and everything the app can do.
  static const String setupGuide = '/setup';
  static const String setupTalk = '/setup/talk';
  static const String setupEverything = '/setup/everything';
  static const String allFeatures = '/features';
  static const String companySwitcher = '/company-switcher';
  static const String favorites = '/favorites';
  static const String priceHistory = '/price-history';
  static const String warehouseZones = '/warehouse-zones';
  static const String profile = '/profile';
  static const String about = '/about';
  static const String activityTimeline = '/activity-timeline';
  static const String help = '/help';
  static const String homeCustomization = '/settings/home-customization';
  static const String dataHealth = '/settings/data-health';
  static const String planFeatures = '/settings/plan';

  // Settings sub-pages. The Settings tab is a hub of category rows; each of
  // these is one focused page behind it. Every one accepts an optional String
  // anchor as its route argument so a settings search hit can scroll to and
  // flash the group it named.
  static const String notificationSettings = '/settings/notifications';
  static const String settingsAppearance = '/settings/appearance';
  static const String settingsFeatures = '/settings/features';
  static const String settingsCatalog = '/settings/catalog';
  static const String unitConversions = '/settings/unit-conversions';
  static const String settingsTeam = '/settings/team';
  static const String settingsData = '/settings/data';
  static const String settingsHelp = '/settings/help';
  static const String superAdmin = '/super-admin';
  static const String superAdminCompany = '/super-admin/company';
  static const String roles = '/roles';
  static const String roleEditor = '/roles/editor';
  static const String invoices = '/billing/invoices';
  static const String createInvoice = '/billing/invoices/create';
  static const String invoiceDetail = '/billing/invoices/detail';
  static const String billingSettings = '/billing/settings';
  static const String billingReports = '/billing/reports';
  static const String paymentsLedger = '/billing/payments';
  static const String aging = '/reports/aging';
  static const String customerStatement = '/billing/customer-statement';
  static const String vendorStatement = '/billing/vendor-statement';
  static const String fastPos = '/pos/fast';

  // Manufacturing & assembly
  static const String boms = '/manufacturing/boms';
  static const String bomEditor = '/manufacturing/boms/edit';

  // Serialised units
  static const String serials = '/serials';

  // Transfer orders (multi-step, with in-transit stock)
  static const String transferOrders = '/transfers';
  static const String createTransferOrder = '/transfers/create';
  static const String bringGoods = '/transfers/bring';
  static const String transferOrderDetail = '/transfers/detail';

  // Purchase requisitions
  static const String requisitions = '/requisitions';
  static const String createRequisition = '/requisitions/create';
  static const String requisitionDetail = '/requisitions/detail';

  // Reports added alongside the existing set
  static const String taxSummary = '/reports/tax';
  static const String deadStock = '/reports/dead-stock';
  static const String dayBook = '/reports/day-book';
  static const String variantGenerator = '/products/variants';

  // Billing schedules
  static const String recurringInvoices = '/billing/recurring';
  static const String recurringInvoiceEditor = '/billing/recurring/edit';

  // Customer pricing
  static const String priceLists = '/pricing/lists';
  static const String priceListEditor = '/pricing/lists/edit';

  // Label printing
  static const String labelPrint = '/labels';

  // Landed costs
  static const String landedCosts = '/landed-costs';
  static const String landedCostEditor = '/landed-costs/edit';

  // Quotations (the offer before the order)
  static const String quotations = '/quotations';
  static const String quotationEditor = '/quotations/edit';
  static const String quotationDetail = '/quotations/detail';

  // Pick, pack and ship
  static const String shipments = '/shipments';
  static const String createShipment = '/shipments/create';
  static const String shipmentDetail = '/shipments/detail';

  // Operating expenses
  static const String expenses = '/expenses';
  static const String expenseEditor = '/expenses/edit';

  // Till shifts. The list of them is a part of the Day book.
  static const String registerSessions = '/pos/registers';
  static const String registerSessionDetail = '/pos/registers/detail';

  // The end of the day
  static const String closeDay = '/close-day';

  // Customer credit
  static const String creditControl = '/credit-control';

  // Supplier performance
  static const String vendorScorecard = '/reports/vendor-scorecard';

  // Sales commissions
  static const String commissionPlans = '/commissions/plans';
  static const String commissionPlanEditor = '/commissions/plans/edit';
  static const String commissionStatement = '/commissions/statement';

  // Budgets and variance
  static const String budgets = '/budgets';
  static const String budgetEditor = '/budgets/edit';
  static const String budgetDetail = '/budgets/detail';

  // Warranty and repairs
  static const String serviceJobs = '/service-jobs';
  static const String createServiceJob = '/service-jobs/create';
  static const String serviceJobDetail = '/service-jobs/detail';

  // Subcontracting
  static const String jobWork = '/job-work';
  static const String createJobWork = '/job-work/create';
  static const String jobWorkDetail = '/job-work/detail';
}

/// Where the setup talk starts: a part of it, one setting, or a line that was
/// typed before it opened. All by name, so that opening it does not bring the
/// list of settings into every session.
class SetupTalkArgs {
  const SetupTalkArgs({this.part, this.optionId, this.say});

  /// The name of a `SetupPart`.
  final String? part;

  /// The id of a `ShopOption`.
  final String? optionId;
  final String? say;
}
