import '../../../config/feature_access.dart';
import '../../../config/feature_map.dart';
import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/routes.dart';

/// A screen Nova can open.
class NovaScreen {
  const NovaScreen(
    this.id,
    this.label,
    this.route, {
    this.entry,
    this.permission,
  });

  final String id;
  final String label;
  final String route;

  /// The catalogue entry, whose permission, switch and plan rules apply.
  final FeatureEntry? entry;

  /// For the few screens the catalogue does not list.
  final String? permission;
}

/// "Open day book", "GST report kholo": any screen, by name.
///
/// Read in the app rather than by the assistant, because the app already knows
/// every screen and who may see it. It answers at once and works offline.
class NovaOpen {
  const NovaOpen._();

  /// Screens [FeatureMap] does not list, mostly settings and new-item forms.
  static const List<NovaScreen> _extra = [
    NovaScreen('settings', 'Settings', AppRoutes.settings),
    NovaScreen(
      'setup',
      'Set up your shop',
      AppRoutes.setupGuide,
      permission: AppPermissions.manageCompanySettings,
    ),
    NovaScreen(
      'everything',
      'Everything the app can do',
      AppRoutes.setupEverything,
      permission: AppPermissions.manageCompanySettings,
    ),
    NovaScreen('profile', 'Profile', AppRoutes.profile),
    NovaScreen('notifications', 'Alerts', AppRoutes.notifications),
    NovaScreen('search', 'Search', AppRoutes.globalSearch),
    NovaScreen('help', 'Help', AppRoutes.help),
    NovaScreen('companies', 'Switch company', AppRoutes.companySwitcher),
    NovaScreen(
      'vendors',
      'Suppliers',
      AppRoutes.vendors,
      permission: AppPermissions.viewVendors,
    ),
    NovaScreen(
      'products',
      'Products',
      AppRoutes.productList,
      permission: AppPermissions.viewProducts,
    ),
    NovaScreen(
      'addProduct',
      'New product',
      AppRoutes.addProduct,
      permission: AppPermissions.addProducts,
    ),
    NovaScreen(
      'createInvoice',
      'New bill',
      AppRoutes.createInvoice,
      permission: AppPermissions.createInvoices,
    ),
    NovaScreen(
      'createPurchaseOrder',
      'Something to buy',
      AppRoutes.createPurchaseOrder,
      permission: AppPermissions.createPurchaseOrders,
    ),
    NovaScreen(
      'createSalesOrder',
      'New customer order',
      AppRoutes.createSalesOrder,
      permission: AppPermissions.createSalesOrders,
    ),
    NovaScreen(
      'billingSettings',
      'Billing Settings',
      AppRoutes.billingSettings,
      permission: AppPermissions.manageCompanySettings,
    ),
  ];

  /// What people call screens, beyond the name on them, and names they used to
  /// have. Written as [_plain] leaves them, without the words of [_filler].
  static const Map<String, List<String>> _alsoCalled = {
    'stockOut': ['stock out', 'issue stock', 'maal gaya'],
    'invoices': ['invoices', 'invoice', 'bills', 'bill list'],
    'whereIsIt': [
      'warehouse zones',
      'warehouse zone',
      'zones',
      'racks',
      'rack list',
    ],
    'categories': [
      'categories',
      'category',
      'category list',
      'companies',
      'company list',
      'brands',
      'brand list',
      'places',
      'locations',
      'godowns',
    ],
    'paymentsLedger': ['payments', 'payment list'],
    'taxSummary': ['gst', 'gst report', 'tax report'],
    'dayBook': ['day book', 'daybook', 'cash book', 'day book and cash'],
    'registerSessions': ['register', 'register shifts', 'cash drawer', 'shift'],
    'closeDay': ['close day', 'day end', 'end of day', 'close shop'],
    'transactionHistory': [
      'history',
      'full history',
      'transactions',
      'stock history',
    ],
    'activityTimeline': ['activity timeline', 'activity', 'timeline'],
    // Not "my shelves", as it was called: that opens "Your shelves".
    'dashboard': ['dashboard'],
    'goodsCame': ['goods that came', 'deliveries', 'earlier deliveries'],
    'profitLoss': ['p and l', 'pnl', 'profit', 'profit and loss'],
    'valuationTrends': [
      'valuation',
      'inventory valuation',
      'stock value report',
    ],
    'stockForecast': [
      'future sales',
      'stock forecast',
      'forecast',
      'forecasts',
      'how long stock will last',
      'kitne din chalega',
    ],
    'stockLedger': ['stock ledger', 'ledger'],
    'requisitions': ['requisitions', 'requisition'],
    'vendorScorecard': ['vendor scorecard', 'supplier scorecard'],
    'variantGenerator': ['variants', 'product variants'],
    'changePrices': ['raise prices', 'bulk price', 'price increase'],
    'aging': [
      'aging',
      'ageing',
      'aging report',
      'credit',
      'udhaar',
      'late payments',
      'credit control',
    ],
    'fastPos': ['pos', 'counter', 'fast billing'],
    'barcodeScanner': ['scanner', 'scan'],
    'adjust': [
      'adjust',
      'adjust stock',
      'adjustment',
      'stock adjustment',
      'stock correction',
      'stock sudhar',
    ],
    'purchaseOrders': [
      'purchase orders',
      'purchase order',
      'buy again',
      'reorder',
      'reorder list',
      'reorder suggestions',
      'buying list',
      'maal mangwana',
    ],
    'stockTake': [
      'stock take',
      'stock count',
      'stock taking',
      'counting',
      'physical count',
      'ginti',
      'stock ginti',
    ],
    'batchTracking': ['batches', 'batch', 'batch tracking'],
    'expiryAlerts': ['expiry', 'expiring items'],
    'hold': [
      'keep stock aside',
      'keep aside',
      'hold stock',
      'stock hold',
      'reserve stock',
      'booking',
      'maal alag rakho',
    ],
    'release': [
      'free or send',
      'release',
      'release hold',
      'release stock',
      'release held stock',
      'unhold',
      'maal chhodo',
    ],
    'stockHolds': [
      'stock holds',
      'hold dashboard',
      'holds',
      'held stock',
      'reserved stock',
      'alag rakha maal',
    ],
    // Not "billing reports": "open reports" would then open only this one.
    'billingReports': ['billing report'],
    'abcAnalysis': ['abc analysis', 'abc'],
    'deadStock': ['dead stock', 'slow stock'],
    'priceHistory': ['price history', 'price changes', 'old prices'],
    'damageHistory': ['damage history'],
    'userManagement': [
      'user management',
      'users',
      'team',
      'staff',
      'helpers',
      'special permissions',
    ],
    'roles': ['roles', 'roles and permissions', 'jobs'],
    'shopScan': [
      'shop scan',
      'scan my shop',
      'list my shop',
      'film my shop',
      'shelf scan',
      'dukaan scan',
    ],
    'excelImport': [
      'import',
      'excel import',
      'import from excel',
      'update from excel',
      'excel update',
      'bring my list',
    ],
    'excelExport': [
      'export',
      'excel export',
      'export to excel',
      'take my list out',
      'file for my ca',
    ],
    'labelPrint': ['labels', 'print labels', 'barcode labels'],
    'recurringInvoices': ['recurring invoices', 'recurring bills'],
    'boms': [
      'bom',
      'bill of materials',
      'bills of materials',
      'formula',
      'raw material',
      'kaccha maal',
    ],
    'serviceJobs': ['service jobs', 'repairs'],
    'shipments': ['shipments', 'deliveries'],
    'transfer': ['transfer', 'transfer stock', 'move stock'],
    'transferOrders': ['transfers', 'transfer orders', 'parcels'],
    'vendors': ['vendors', 'supplier list'],
    'createInvoice': ['new invoice', 'create invoice', 'create bill'],
    'createPurchaseOrder': ['new po', 'create purchase order'],
    'addProduct': ['add product', 'add new product'],
    'companies': ['change company'],
    'setup': ['setup', 'set up', 'setup guide', 'shop setup'],
    'everything': ['everything', 'app tour', 'features', 'feature list'],
  };

  static final RegExp _asks = RegExp(
    r'^(?:(?:please|hey nova|nova|can you|could you)\s+)*'
    r'(?:open|go to|goto|take me to|jump to|launch|kholo|khol do)\s+(.+)$',
  );
  static final RegExp _asksLast = RegExp(
    r'^(.+?)\s+(?:khol(?:o| do| dijiye)?|open kar(?:o| do)|pe (?:jao|le chalo))$',
  );
  static final RegExp _filler = RegExp(
    r'\b(?:the|my|a|screen|page|section|tab|please|wala|ka)\b',
  );

  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r"[^\w\s]"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static final List<NovaScreen> screens = [
    for (final e in FeatureMap.all)
      if (e.id != 'aiAssistant') NovaScreen(e.id, e.label, e.route, entry: e),
    ..._extra,
  ];

  /// The server says a page by the id it always had, also when that page is a part
  /// of another one by now.
  static NovaScreen? byId(String id) {
    final now = FeatureMap.nowCalled(id);
    return screens.where((s) => s.id == now).firstOrNull;
  }

  /// The screens [text] could mean, best first. Null when it is not asking to
  /// open anything; empty when it is, but nothing is called that.
  static List<NovaScreen>? match(String text) {
    final said = _plain(text);
    final hit = _asks.firstMatch(said) ?? _asksLast.firstMatch(said);
    if (hit == null) return null;
    final wanted = _plain(hit.group(1)!.replaceAll(_filler, ' '));
    if (wanted.isEmpty) return const [];

    int score(NovaScreen s) {
      final names = [_plain(s.label), ...?_alsoCalled[s.id]];
      if (names.contains(wanted)) return 0;
      // "purchase order" for Purchase Orders, "expense" for Expenses.
      if (names.any((n) => n == '${wanted}s' || '${n}s' == wanted)) return 1;
      if (names.any((n) => n.startsWith('$wanted '))) return 2;
      final words = wanted.split(' ');
      if (names.any((n) => words.every(n.split(' ').contains))) return 3;
      return -1;
    }

    final ranked = [
      for (final s in screens)
        if (score(s) case final n when n >= 0) (n, s),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (ranked.isEmpty) return const [];
    final best = ranked.first.$1;
    return [
      for (final (n, s) in ranked)
        if (n == best) s,
    ];
  }

  static String _closed(NovaScreen screen) =>
      'You may not open **${screen.label}**. Ask the owner if you need it.';

  static String _switchedOff(NovaScreen screen) =>
      '**${screen.label}** is switched off for now. Ask support if you need it.';

  /// Why [screen] cannot be opened by this person, or null when it can.
  static String? blocked(NovaScreen screen, FeatureVisibility who) {
    final entry = screen.entry;
    if (entry == null) {
      if (FeatureMap.ofRoute(screen.route) case final id?
          when !who.isOpen(id)) {
        return _switchedOff(screen);
      }
      final needed = screen.permission;
      return needed == null || who.has(needed) ? null : _closed(screen);
    }
    return switch (resolveFeatureAccess(
      entry,
      who.permissions,
      who.gates,
      plan: who.plan,
    )) {
      FeatureAccess.available => null,
      FeatureAccess.needsPermission => _closed(screen),
      FeatureAccess.featureOff =>
        '**${screen.label}** is turned off for this business.',
      FeatureAccess.switchedOff => _switchedOff(screen),
      FeatureAccess.needsPlan =>
        '**${screen.label}** is not open for this business. Ask support if you '
            'need it.',
    };
  }
}
