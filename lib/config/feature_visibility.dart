import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/company_plan_model.dart';
import '../models/goods_in.dart';
import '../models/stock_take_model.dart';
import '../models/transfer_order_model.dart';
import '../models/user_model.dart';
import '../providers/auth_provider.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/goods_in_provider.dart';
import '../providers/platform_news_provider.dart';
import '../providers/pos_sync_provider.dart';
import '../providers/settings_provider.dart';
import 'feature_access.dart';
import 'feature_map.dart';
import 'routes.dart';
import 'word_match.dart';

/// Everything that decides whether a catalogued feature is shown to the
/// signed-in user: their permissions, the workspace's switches and hidden
/// modules, and its plan.
///
/// Read from the providers in one place. Home, the tips, global search and the
/// alert scan each used to gather a different subset of these, so a module an
/// admin switched off, or one the plan does not include, kept turning up in
/// whichever surface had forgotten one of them.
class FeatureVisibility {
  const FeatureVisibility({
    required this.permissions,
    this.gates = const FeatureGateState(),
    this.plan,
    this.tailored = false,
  });

  final Map<String, bool> permissions;
  final FeatureGateState gates;
  final CompanyPlan? plan;

  /// The owner has said what this business does, so what is switched on is a
  /// choice rather than the default. Home then leads with it.
  final bool tailored;

  /// Rebuilds the caller only when permissions, gates, or plan actually change.
  factory FeatureVisibility.watch(BuildContext context) {
    final permKey = context.select<AuthProvider, _PermissionsKey>(
      (a) => _PermissionsKey(
        a.currentUser?.effectivePermissions ?? UserModel.defaultPermissions,
      ),
    );
    final settingsKey = context.select<SettingsProvider, _SettingsGateKey>(
      (s) => _SettingsGateKey(
        barcode: s.barcodeEnabled,
        vendors: s.vendorsEnabled,
        pricing: s.pricingEnabled,
        hiddenFeatures: s.hiddenFeatures,
        plan: s.plan,
        tailored: s.isSetUp,
      ),
    );
    final billing = context.select<BillingSettingsProvider, bool>(
      (b) => b.billingEnabled,
    );
    // The plan asks the platform by itself. It is only watched here, so that a feature
    // comes and goes in an open app the moment somebody switches it in super admin.
    context.select<PlatformNewsProvider?, Object?>(
      (n) => switch (n?.config) {
        final says? => (says.freeForAll, says.aiOn, says.offFeatures.join(' ')),
        null => null,
      },
    );
    return FeatureVisibility(
      permissions: permKey.permissions,
      gates: FeatureGateState(
        billing: billing,
        barcode: settingsKey.barcode,
        vendors: settingsKey.vendors,
        pricing: settingsKey.pricing,
        hiddenFeatures: settingsKey.hiddenFeatures,
      ),
      plan: settingsKey.plan,
      tailored: settingsKey.tailored,
    );
  }

  /// A one-off read, for callbacks and other non-build code.
  factory FeatureVisibility.read(BuildContext context) =>
      _fromProviders(context, listen: false);

  static FeatureVisibility _fromProviders(
    BuildContext context, {
    required bool listen,
  }) {
    final auth = Provider.of<AuthProvider>(context, listen: listen);
    final settings = Provider.of<SettingsProvider>(context, listen: listen);
    final billing = Provider.of<BillingSettingsProvider>(
      context,
      listen: listen,
    );
    return FeatureVisibility(
      permissions:
          auth.currentUser?.effectivePermissions ??
          UserModel.defaultPermissions,
      gates: FeatureGateState(
        billing: billing.billingEnabled,
        barcode: settings.barcodeEnabled,
        vendors: settings.vendorsEnabled,
        pricing: settings.pricingEnabled,
        hiddenFeatures: settings.hiddenFeatures,
      ),
      plan: settings.plan,
      tailored: settings.isSetUp,
    );
  }

  bool has(String permission) => permissions[permission] == true;

  bool allows(FeatureEntry entry) => FeatureMap.isVisible(
    entry,
    permissions,
    billingEnabled: gates.billing,
    barcodeEnabled: gates.barcode,
    vendorsEnabled: gates.vendors,
    pricingEnabled: gates.pricing,
    plan: plan,
    hiddenFeatures: gates.hiddenFeatures,
  );

  /// Whether the catalogued feature [featureId] is shown. Unknown ids are not.
  bool allowsId(String featureId) {
    final entry = FeatureMap.getById(featureId);
    return entry != null && allows(entry);
  }

  /// Whether this person has the right for [featureId], and the shop has not put it away.
  /// For something that was begun before it was switched off in super admin.
  bool mayUse(String featureId) {
    final entry = FeatureMap.getById(featureId);
    return entry != null &&
        entry.isAllowedBy(permissions) &&
        !FeatureMap.isHidden(featureId, gates.hiddenFeatures) &&
        gates.blockedGatesFor(entry).isEmpty;
  }

  /// Whether the shop has [featureId] at all, although it may have put it away itself.
  /// For a thing to do that has no page of the feature: see [pageIsOpen].
  bool isOpen(String featureId) => switch (plan) {
    final plan? => FeatureMap.isInPlan(featureId, plan),
    null => true,
  };

  /// Whether [entry] has a line of its own in a menu: see [FeatureEntry.partOf].
  bool lists(FeatureEntry entry) => FeatureMap.hasOwnLine(entry, allows);

  /// Names an entry used to have, and what people in a shop call it, by feature
  /// id: someone who learned "Ageing" should not have to learn it again.
  ///
  /// Whenever a page gets a new name, the old one goes in here. No word that is
  /// also something on a shelf: "banana" is Hindi for making, and a fruit, and
  /// who types "phone" may be selling them.
  static const Map<String, String> _alsoCalled = {
    'salesBy':
        'sales by product sale report kitna bika bikri aaj ki bikri बिक्री',
    'paymentsLedger': 'money received money paid upi cheque cash',
    'registerSessions': 'register shift cashier cash drawer open the counter',
    'priceLists': 'discount wholesale rate special price',
    'quotations': 'estimate quote proforma price offer',
    'lowStock': 'running out khatam hone wala kam stock कम स्टॉक',
    'fastPos':
        'counter cash counter counter billing quick bill sell sale bechna '
        'बेचना',
    'customers':
        'customer list party parties buyer client grahak khata ग्राहक खाता',
    'invoices':
        'invoice invoices bill bills bill book gst bill tax invoice old '
        'bill cash memo cancel a bill delete a bill unfinished bill draft '
        'credit note rasid parchi pakka bill बिल रसीद',
    'shopScan': 'list my shop film scan shelf bulk add saamaan jodo',
    'excelImport':
        'import from excel update from excel spreadsheet csv tally vyapar '
        'khatabook whatsapp paste a list rate list bulk upload suchi laao '
        'list daalo सूची लाओ एक्सेल opening stock',
    'excelExport':
        'export to excel download my data csv backup file for my ca '
        'accountant suchi nikalo list bahar सूची निकालो',
    'productTidy': 'missing price daam bharo complete incomplete',
    'categories':
        'categories category product groups brands brand companies company '
        'locations location places godown rack arrange tidy '
        'rename a place close a place '
        'dukaan sajao khaana jagah श्रेणी कंपनी जगह',
    'whereIsIt':
        'warehouse zones warehouse zone bin aisle rack number find product '
        'kahan hai kahaan rakha hai कहाँ है रैक',
    'stockIn':
        'stock in bulk stock in receive delivery van tempo supplier bill '
        'photo maal aaya maal utaro माल आया opening stock add stock '
        'purchase entry',
    'goodsCame':
        'goods that came deliveries received history write prices taken back '
        'maal aaya',
    'stockOut': 'stock out maal gaya nikla issue remove माल गया',
    'adjust':
        'adjust stock adjustment wrong number stock theek karo sahi karo '
        'स्टॉक ठीक करो',
    'transfer':
        'transfer stock move stock shift maal bhejo bhejna godown se dukaan '
        'bring from godown bring goods godown se lao माल भेजो गोदाम से लाओ',
    'transferOrders':
        'transfer orders transfers in transit parcel on the road receive '
        'raste mein रास्ते में',
    'hold':
        'hold stock hold keep stock aside reserve booking layaway name slip '
        'alag rakho अलग रखो',
    'release':
        'release hold release stock release held stock unhold free or send '
        'dispatch despatch chhod do छोड़ दो',
    'stockHolds':
        'stock holds hold dashboard held stock reserved stock booked slips '
        'alag rakha maal अलग रखा माल',
    'purchaseOrders':
        'purchase orders purchase order buy again reorder suggestions reorder '
        'list order again buying list supplier order '
        'paste their answer supplier reply finished khatam '
        'maal mangwana maal mangao kharidna माल मंगाओ खरीदना खत्म',
    'returns':
        'to give back give back broken goods old goods wrong goods wait '
        'for supplier van debit note goods came back refund maal wapas '
        'wapas karna toota maal माल वापस टूटा माल credit note sales return',
    'stockForecast':
        'future sales stock forecast demand prediction runway '
        'how long stock will last kitne din chalega kab khatam hoga '
        'कितने दिन चलेगा कब खत्म होगा',
    'stockTake':
        'stock takes stock taking stock counts physical count stock audit '
        'ginti ginna गिनती count',
    'batchTracking': 'batch tracking lot number',
    'boms':
        'bills of materials bill of materials bom formula ingredients '
        'raw material assembly kaccha maal कच्चा माल',
    'billingReports': 'billing reports',
    'abcAnalysis': 'abc analysis top products zyada bikne wala',
    'deadStock': 'dead stock slow stock nahi bikta',
    'changePrices':
        'bulk edit price raise increase decrease daam badhao badlo naya rate '
        'mrp percent दाम बदलो भाव बढ़ाओ',
    'priceHistory':
        'price changes price history purana daam undo put back wapas '
        'who changed deleted products पुराना दाम वापस',
    'dayBook':
        'day book & cash book daybook diary roz ka hisaab register shifts '
        'cashier shift payments payment list money received paid out',
    'transactionHistory':
        'full history transactions stock history activity timeline',
    'dashboard': 'my shelves dashboard overview my stock mera stock',
    'closeDay':
        'end of day day end closing shut shop count cash count drawer till '
        'galla ginti dukaan band karo din ka hisaab गल्ला दुकान बंद',
    'valuationTrends': 'inventory valuation worth maal ki keemat',
    'aging':
        'late payments credit control credit limit ageing aging report '
        'receivables payables overdue outstanding udhaar limit baaki khata '
        'kiska kitna baaki उधार बाकी khata pay a supplier supplier payment '
        'supplier khata खाता',
    'stockLedger': 'stock ledger movements',
    'dataHealth': 'data health check reconcile mismatch',
    'requisitions': 'requisitions indent',
    'vendorScorecard': 'vendor scorecard performance',
    'variantGenerator': 'product variants attributes size color',
    'landedCosts': 'landed costs landed cost transport bhada kiraya',
    'recurringInvoices':
        'billing schedules schedule repeat invoices recurring every month',
    'salesOrders': 'sales orders sales order booking advance order',
    'barcodeScanner': 'barcode scanner scan qr camera',
    'expiryAlerts': 'expiry alerts expiry date expired old goods',
    'auditLog': 'audit log history who changed',
    'labelPrint':
        'label printing barcode labels stickers barcode print print '
        'barcode price tag printer',
    'shipments':
        'pick pack & ship pick, pack & ship shipments dispatch delivery '
        'challan challan courier send to customer',
    'serviceJobs': 'service & repairs service jobs repair warranty marammat',
    'taxSummary': 'gst summary gst report gst return gstr hsn',
    'expenses':
        'kharcha rent wages salary salaries electricity bill petty cash '
        'shop expense tankha tankhwah pagaar bijli kiraya खर्चा तनख्वाह '
        'किराया',
    'userManagement':
        'user management users staff team helper employee invite special '
        'permissions permission access rights password digits key login '
        'naukar karigar kaam karne wale कर्मचारी चाबी',
    'roles': 'roles & permissions role jobs job access rights kaam काम',
    'profitLoss': 'profit & loss p&l munafa',
  };

  /// The other names of [featureId], for a page that searches a list of its own.
  static String otherNamesOf(String featureId) => _alsoCalled[featureId] ?? '';

  /// How well [entry] answers what somebody typed: see [wordScore].
  int scoreOf(FeatureEntry entry, String typed) => wordScore(
    typed,
    name: entry.label,
    alsoCalled: [otherNamesOf(entry.id)],
    about: entry.subtitle,
  );

  /// Features whose name, other names or description match [query], best first.
  ///
  /// Search-only tools such as Payments and Freight and duty are
  /// reached this way and nowhere else, which global search did not use to
  /// cover.
  List<FeatureEntry> searchFeatures(String query, {int limit = 5}) {
    final ranked = [
      for (final (i, e) in FeatureMap.all.indexed)
        // The assistant's entry has no screen of its own to open.
        if (e.id != 'aiAssistant')
          if (scoreOf(e, query) case final score when score > 0 && lists(e))
            (score, i, e),
    ]..sort((a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : a.$2 - b.$2);
    return [for (final (_, _, e) in ranked.take(limit)) e];
  }

  /// The shown entries of [category], optionally at one [placement].
  List<FeatureEntry> entriesIn(
    FeatureCategory category, {
    FeaturePlacement? placement,
  }) => FeatureMap.entriesByCategory(
    category,
    permissions,
    placement: placement,
    billingEnabled: gates.billing,
    barcodeEnabled: gates.barcode,
    vendorsEnabled: gates.vendors,
    pricingEnabled: gates.pricing,
    plan: plan,
    hiddenFeatures: gates.hiddenFeatures,
  );
}

/// Whether the page at [route] is there for this shop, or switched off in super admin.
///
/// For a button on another page, so that it does not lead to a closed door. What a shop
/// has only taken out of its own menus is still there, and such a button stays. With
/// [listen], for while it is drawn, the button comes and goes in an open app.
/// [arguments] are the ones it opens the page with: see [goesOn].
bool pageIsOpen(
  BuildContext context,
  String route, {
  bool listen = true,
  Object? arguments,
}) {
  final id = FeatureMap.ofRoute(route);
  if (id == null || goesOn(route, arguments)) return true;
  // The plan asks the platform by itself. It is only listened to here.
  if (listen) Provider.of<PlatformNewsProvider?>(context);
  final plan = Provider.of<SettingsProvider?>(context, listen: listen)?.plan;
  return plan == null ||
      FeatureMap.isInPlan(id, plan) ||
      somethingIsStuck(context, id, listen: listen);
}

/// Whether something is gone on with at [route] that was begun before: an unfinished bill,
/// a delivery without its prices, goods that wait for the van of a supplier. What was begun
/// can be finished, also while the feature is switched off.
bool goesOn(String? route, Object? arguments) => switch ((route, arguments)) {
  // The camera that another page opens, to read a code for itself, is a part of that page.
  (_, BarcodeScannerArgs(captureOnly: true)) => true,
  (_, GoodsInStart(:final deliveryId, :final draftId)) =>
    deliveryId.isNotEmpty || draftId.isNotEmpty,
  (AppRoutes.createInvoice, {'draftId': final String id}) => id.isNotEmpty,
  (AppRoutes.createTransferOrder, TransferOrderModel _) => true,
  (AppRoutes.stockTakeCount, StockTakeModel _) => true,
  // Always about one supplier, and one list that was sent.
  (AppRoutes.giveBack || AppRoutes.supplierAnswer, final String id) =>
    id.isNotEmpty,
  _ => false,
};

/// Whether something lies on this phone that the server did not take, and that can only be
/// settled on the page of [featureId]: bills from the counter, or a delivery. Then that
/// page opens in any case. Nobody else knows of these.
bool somethingIsStuck(
  BuildContext context,
  String featureId, {
  bool listen = true,
}) => switch (featureId) {
  'fastPos' =>
    (Provider.of<PosSyncProvider?>(context, listen: listen)?.attentionCount ??
            0) >
        0,
  'goodsCame' =>
    Provider.of<GoodsInProvider?>(
          context,
          listen: listen,
        )?.waiting.any((one) => one.needsAttention) ??
        false,
  _ => false,
};

class _PermissionsKey {
  const _PermissionsKey(this.permissions);
  final Map<String, bool> permissions;

  @override
  bool operator ==(Object other) =>
      other is _PermissionsKey && mapEquals(permissions, other.permissions);

  @override
  int get hashCode => Object.hashAllUnordered(
    permissions.entries.map((e) => Object.hash(e.key, e.value)),
  );
}

class _SettingsGateKey {
  const _SettingsGateKey({
    required this.barcode,
    required this.vendors,
    required this.pricing,
    required this.hiddenFeatures,
    required this.plan,
    required this.tailored,
  });
  final bool tailored;
  final bool barcode;
  final bool vendors;
  final bool pricing;
  final Set<String> hiddenFeatures;
  final CompanyPlan? plan;

  @override
  bool operator ==(Object other) =>
      other is _SettingsGateKey &&
      barcode == other.barcode &&
      vendors == other.vendors &&
      pricing == other.pricing &&
      plan == other.plan &&
      tailored == other.tailored &&
      setEquals(hiddenFeatures, other.hiddenFeatures);

  @override
  int get hashCode => Object.hash(
    barcode,
    vendors,
    pricing,
    plan,
    tailored,
    Object.hashAllUnordered(hiddenFeatures),
  );
}
