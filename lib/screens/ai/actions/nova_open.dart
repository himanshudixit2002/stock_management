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
    NovaScreen('profile', 'Profile', AppRoutes.profile),
    NovaScreen('notifications', 'Notifications', AppRoutes.notifications),
    NovaScreen('search', 'Search', AppRoutes.globalSearch),
    NovaScreen('help', 'Help', AppRoutes.help),
    NovaScreen('companies', 'Switch Company', AppRoutes.companySwitcher),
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
      'New Product',
      AppRoutes.addProduct,
      permission: AppPermissions.addProducts,
    ),
    NovaScreen(
      'createInvoice',
      'New Bill',
      AppRoutes.createInvoice,
      permission: AppPermissions.createInvoices,
    ),
    NovaScreen(
      'createPurchaseOrder',
      'New Purchase Order',
      AppRoutes.createPurchaseOrder,
      permission: AppPermissions.createPurchaseOrders,
    ),
    NovaScreen(
      'createSalesOrder',
      'New Sales Order',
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

  /// What people call screens, beyond the name on them.
  static const Map<String, List<String>> _alsoCalled = {
    'invoices': ['invoices', 'invoice', 'bills', 'bill list'],
    'paymentsLedger': ['payments', 'payment list'],
    'taxSummary': ['gst', 'gst report', 'tax report'],
    'dayBook': ['day book', 'daybook', 'cash book'],
    'registerSessions': ['register', 'cash drawer', 'shift', 'shifts'],
    'transactionHistory': ['history', 'transactions', 'stock history'],
    'profitLoss': ['p and l', 'pnl', 'profit', 'profit and loss'],
    'valuationTrends': [
      'valuation',
      'inventory valuation',
      'stock value report',
    ],
    'stockForecast': ['stock forecast', 'forecast', 'forecasts'],
    'stockLedger': ['stock ledger', 'ledger'],
    'requisitions': ['requisitions', 'requisition'],
    'vendorScorecard': ['vendor scorecard', 'supplier scorecard'],
    'variantGenerator': ['variants', 'product variants'],
    'aging': ['aging', 'ageing', 'aging report'],
    'fastPos': ['pos', 'counter', 'fast billing'],
    'barcodeScanner': ['scanner', 'scan'],
    'reorder': ['reorder list', 'reorder suggestions'],
    'stockTake': ['stock count', 'stock taking', 'physical count'],
    'batchTracking': ['batches', 'batch'],
    'expiryAlerts': ['expiry', 'expiring items'],
    'stockHolds': ['holds', 'reserved stock'],
    'damageHistory': ['damage history'],
    'userManagement': ['users', 'team', 'staff'],
    'shopScan': [
      'shop scan',
      'scan my shop',
      'list my shop',
      'film my shop',
      'shelf scan',
      'dukaan scan',
    ],
    'excelImport': ['import', 'excel import'],
    'excelExport': ['export', 'excel export'],
    'labelPrint': ['labels', 'print labels', 'barcode labels'],
    'recurringInvoices': ['recurring invoices', 'recurring bills'],
    'boms': ['bom', 'recipes'],
    'serviceJobs': ['service jobs', 'repairs'],
    'shipments': ['shipments', 'deliveries'],
    'creditControl': ['credit', 'udhaar'],
    'transferOrders': ['transfers'],
    'vendors': ['vendors', 'supplier list'],
    'createInvoice': ['new invoice', 'create invoice', 'create bill'],
    'createPurchaseOrder': ['new po', 'create purchase order'],
    'addProduct': ['add product', 'add new product'],
    'companies': ['companies', 'change company'],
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

  static NovaScreen? byId(String id) =>
      screens.where((s) => s.id == id).firstOrNull;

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

  /// Why [screen] cannot be opened by this person, or null when it can.
  static String? blocked(NovaScreen screen, FeatureVisibility who) {
    final entry = screen.entry;
    if (entry == null) {
      final needed = screen.permission;
      return needed == null || who.has(needed)
          ? null
          : "You cannot open **${screen.label}**. An admin can give "
                'it to you.';
    }
    return switch (resolveFeatureAccess(
      entry,
      who.permissions,
      who.gates,
      plan: who.plan,
    )) {
      FeatureAccess.available => null,
      FeatureAccess.needsPermission =>
        "You cannot open **${screen.label}**. An admin can give it "
            'to you.',
      FeatureAccess.featureOff =>
        '**${screen.label}** is turned off for this business.',
      FeatureAccess.needsPlan =>
        "**${screen.label}** is not in this business's plan.",
    };
  }
}
