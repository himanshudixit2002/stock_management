/// What a business does, in its owner's words, and the features each answer
/// brings with it.
///
/// The app has about fifty features and a shop uses perhaps ten. Choosing
/// between them used to mean reading fifty switches named after screens, which
/// only helps someone who already knows the screens. A need is the question an
/// owner can answer without knowing the app: "Do customers buy on credit?".
///
/// Everything that decides what a workspace shows goes through this list: AI
/// setup proposes needs, the review lets the owner change them, and Settings
/// has one switch per need. They all write the same `settings.hiddenFeatures`
/// the rest of the app already reads, so there is no second visibility system.
///
/// The ids are shared with the assistant backend, which picks from them; see
/// `rag_backend/setup_vocab.json` and `business_needs_test.dart`.
library;

import 'package:flutter/material.dart';

import '../models/company_plan_model.dart';
import 'feature_access.dart';
import 'feature_map.dart';
import 'home_actions.dart' show HomeActionFeatureGate;

/// The headings needs are listed under.
enum NeedGroup {
  selling('Selling'),
  stock('Stock and buying'),
  work('Making and repairing'),
  money('Money and reports');

  const NeedGroup(this.title);
  final String title;
}

class BusinessNeed {
  const BusinessNeed({
    required this.id,
    required this.group,
    required this.title,
    required this.question,
    required this.icon,
    required this.features,
    this.requires = const [],
    this.gate,
  });

  final String id;
  final NeedGroup group;

  /// The switch label: "Sell on credit". Short enough for one line beside a
  /// switch on a small phone.
  final String title;

  /// The same thing asked during setup: "Do customers buy on credit?".
  final String question;
  final IconData icon;

  /// The [FeatureMap] features this need turns on. Each switchable feature
  /// belongs to exactly one need, or to [BusinessNeeds.alwaysOn].
  final List<String> features;

  /// Needs this one cannot work without.
  final List<String> requires;

  /// The workspace switch that has to be on for this need, if any.
  final HomeActionFeatureGate? gate;

  /// The features of it that a shop with [plan] can have. "Order from suppliers" stands
  /// for the suppliers themselves as well.
  List<String> opensIn(CompanyPlan? plan) => [
    for (final id in [
      ...features,
      if (gate == HomeActionFeatureGate.vendors) 'suppliers',
    ])
      if (plan == null || FeatureMap.isInPlan(id, plan)) id,
  ];

  /// Whether a shop with [plan] can have any of it. What is switched off in super admin
  /// nobody can turn on in the settings of a shop.
  bool isOpenIn(CompanyPlan? plan) => opensIn(plan).isNotEmpty;
}

class BusinessNeeds {
  BusinessNeeds._();

  /// Features every business gets. Moving stock in and out and seeing what is
  /// low is what the app is for, so there is no switch for it here.
  static const Set<String> alwaysOn = {
    'stockIn',
    'stockOut',
    'adjust',
    'lowStock',
    'categories',
    'whereIsIt',
    'transactionHistory',
    'dashboard',
    'salesBy',
    'shopScan',
    'productTidy',
    'changePrices',
  };

  static const List<BusinessNeed> all = [
    // ---------------------------------------------------------------- selling
    BusinessNeed(
      id: 'billing',
      group: NeedGroup.selling,
      title: 'Make bills for customers',
      question: 'Do you make bills for customers?',
      icon: Icons.receipt_long_rounded,
      features: [
        'invoices',
        'customers',
        'returns',
        'billingReports',
        'closeDay',
        'dayBook',
      ],
      gate: HomeActionFeatureGate.billing,
    ),
    BusinessNeed(
      id: 'counter',
      group: NeedGroup.selling,
      title: 'Sell at a counter',
      question: 'Do people buy from you at a counter?',
      icon: Icons.point_of_sale_rounded,
      features: ['fastPos'],
      requires: ['billing'],
    ),
    BusinessNeed(
      id: 'credit',
      group: NeedGroup.selling,
      title: 'Sell on credit (udhaar)',
      question: 'Do customers buy on credit and pay later?',
      icon: Icons.account_balance_wallet_rounded,
      features: ['aging', 'creditControl'],
      requires: ['billing'],
    ),
    BusinessNeed(
      id: 'gst',
      group: NeedGroup.selling,
      title: 'Charge GST',
      question: 'Do you charge GST?',
      icon: Icons.percent_rounded,
      features: ['taxSummary'],
      requires: ['billing'],
    ),
    BusinessNeed(
      id: 'quotes',
      group: NeedGroup.selling,
      title: 'Give quotations',
      question: 'Do you give quotations before selling?',
      icon: Icons.request_quote_rounded,
      features: ['quotations'],
    ),
    BusinessNeed(
      id: 'orders',
      group: NeedGroup.selling,
      title: 'Deliver orders later',
      question: 'Do you take orders and deliver them later?',
      icon: Icons.local_shipping_rounded,
      features: ['salesOrders', 'shipments'],
    ),
    BusinessNeed(
      id: 'price_lists',
      group: NeedGroup.selling,
      title: 'Special customer prices',
      question: 'Do some customers get special prices?',
      icon: Icons.sell_rounded,
      features: ['priceLists'],
    ),
    BusinessNeed(
      id: 'recurring',
      group: NeedGroup.selling,
      title: 'Repeat monthly bills',
      question: 'Do you send some customers the same bill every month?',
      icon: Icons.event_repeat_rounded,
      features: ['recurringInvoices'],
      requires: ['billing'],
    ),
    BusinessNeed(
      id: 'till_shifts',
      group: NeedGroup.selling,
      title: 'Cashier shifts',
      question: 'Do your cashiers work in shifts with a cash drawer?',
      icon: Icons.savings_rounded,
      features: ['registerSessions'],
      requires: ['billing', 'counter'],
    ),
    // ------------------------------------------------------------------ stock
    BusinessNeed(
      id: 'suppliers',
      group: NeedGroup.stock,
      title: 'Order from suppliers',
      question: 'Do you order stock from suppliers?',
      icon: Icons.shopping_cart_rounded,
      features: ['purchaseOrders'],
      gate: HomeActionFeatureGate.vendors,
    ),
    BusinessNeed(
      id: 'barcode',
      group: NeedGroup.stock,
      title: 'Use barcodes',
      question: 'Do your products have barcodes you want to scan?',
      icon: Icons.qr_code_scanner_rounded,
      features: ['barcodeScanner', 'labelPrint'],
      gate: HomeActionFeatureGate.barcode,
    ),
    BusinessNeed(
      id: 'expiry',
      group: NeedGroup.stock,
      title: 'Track expiry dates',
      question: 'Do your products have expiry dates?',
      icon: Icons.event_busy_rounded,
      features: ['batchTracking', 'expiryAlerts'],
    ),
    BusinessNeed(
      id: 'variants',
      group: NeedGroup.stock,
      title: 'Sizes and colours',
      question: 'Do you sell the same item in many sizes or colours?',
      icon: Icons.style_rounded,
      features: ['variantGenerator'],
    ),
    BusinessNeed(
      id: 'serials',
      group: NeedGroup.stock,
      title: 'Serial numbers, IMEI',
      question: 'Do you track serial numbers, IMEI or warranty?',
      icon: Icons.pin_rounded,
      features: ['serials'],
    ),
    BusinessNeed(
      id: 'locations',
      group: NeedGroup.stock,
      title: 'More than one place',
      question: 'Do you keep stock in more than one place?',
      icon: Icons.store_mall_directory_rounded,
      features: ['transfer', 'transferOrders'],
    ),
    BusinessNeed(
      id: 'wastage',
      group: NeedGroup.stock,
      title: 'Damaged or wasted stock',
      question: 'Does some of your stock get damaged or spoiled?',
      icon: Icons.broken_image_rounded,
      features: ['damage', 'damageHistory'],
    ),
    BusinessNeed(
      id: 'counting',
      group: NeedGroup.stock,
      title: 'Count stock regularly',
      question: 'Do you count your stock regularly?',
      icon: Icons.fact_check_rounded,
      features: ['stockTake'],
    ),
    BusinessNeed(
      id: 'reserve',
      group: NeedGroup.stock,
      title: 'Keep things for someone',
      question: 'Do people ask you to keep something for them till they come?',
      icon: Icons.loyalty_rounded,
      features: ['hold', 'stockHolds'],
    ),
    BusinessNeed(
      id: 'approvals',
      group: NeedGroup.stock,
      title: 'Approve staff requests',
      question: 'Do your staff ask you before things are bought?',
      icon: Icons.approval_rounded,
      features: ['requisitions'],
    ),
    // ------------------------------------------------------------------- work
    BusinessNeed(
      id: 'repairs',
      group: NeedGroup.work,
      title: 'Repair for customers',
      question: 'Do you repair or service things for customers?',
      icon: Icons.build_rounded,
      features: ['serviceJobs'],
    ),
    BusinessNeed(
      id: 'manufacturing',
      group: NeedGroup.work,
      title: 'Make your own products',
      question: 'Do you make products from raw material?',
      icon: Icons.precision_manufacturing_rounded,
      features: ['boms'],
    ),
    BusinessNeed(
      id: 'job_work',
      group: NeedGroup.work,
      title: 'Send out job work',
      question: 'Do you send material to outside workers?',
      icon: Icons.handshake_rounded,
      features: ['jobWork'],
    ),
    // ------------------------------------------------------------------ money
    BusinessNeed(
      id: 'profit',
      group: NeedGroup.money,
      title: 'Profit and slow stock',
      question: 'Do you want to see your profit?',
      icon: Icons.trending_up_rounded,
      features: ['profitLoss', 'deadStock'],
    ),
    BusinessNeed(
      id: 'expenses',
      group: NeedGroup.money,
      title: 'Expenses',
      question: 'Do you want to record expenses like rent and salaries?',
      icon: Icons.payments_rounded,
      features: ['expenses'],
    ),
    BusinessNeed(
      id: 'planning',
      group: NeedGroup.money,
      title: 'Planning and budgets',
      question: 'Do you want to see how long stock lasts, and set budgets?',
      icon: Icons.query_stats_rounded,
      features: [
        'stockForecast',
        'abcAnalysis',
        'valuationTrends',
        'budgets',
        'vendorScorecard',
      ],
    ),
    BusinessNeed(
      id: 'commission',
      group: NeedGroup.money,
      title: 'Sales commission',
      question: 'Do you pay salespeople a commission?',
      icon: Icons.emoji_events_rounded,
      features: ['commissions'],
    ),
  ];

  static final Map<String, BusinessNeed> _byId = {for (final n in all) n.id: n};

  static BusinessNeed? byId(String id) => _byId[id];

  /// The need [featureId] belongs to, or null for an always-on feature.
  static BusinessNeed? ofFeature(String featureId) {
    for (final need in all) {
      if (need.features.contains(featureId)) return need;
    }
    return null;
  }

  /// [ids] plus everything they rely on. Unknown ids are dropped, so a need
  /// added on the backend first cannot break an older app.
  static Set<String> withRequirements(Iterable<String> ids) {
    final result = <String>{};
    void add(String id) {
      final need = byId(id);
      if (need == null || !result.add(id)) return;
      need.requires.forEach(add);
    }

    ids.forEach(add);
    return result;
  }

  /// [on] with [id] switched off, and everything that relied on it.
  static Set<String> without(Set<String> on, String id) {
    final next = {...on}..remove(id);
    for (final need in all) {
      if (next.contains(need.id) && need.requires.contains(id)) {
        return without(without(on, need.id), id);
      }
    }
    return next;
  }

  /// The features to hide for a business with [needs].
  ///
  /// With [current], a need that was on and stays on keeps exactly the
  /// features it shows now, so a screen someone hid by hand is not brought
  /// back by an unrelated change. So does a need that is off only because the
  /// switch it relies on is: that switch already hides it, and remembering
  /// what it showed lets switching back on restore everything.
  static Set<String> hiddenFeaturesFor(
    Set<String> needs, {
    FeatureGateState? current,
  }) => {
    for (final need in all)
      if (!needs.contains(need.id) &&
          !(current != null && _switchedOffAbove(need, needs)))
        ...need.features
      else if (current != null &&
          (!needs.contains(need.id) || isOn(need, current)))
        ...need.features.where(current.hiddenFeatures.contains),
    // The basics have no need of their own; one hidden by hand stays hidden.
    // So does a part of a feature: "To buy" stays while only one of its two
    // parts is switched off, also in a shop without suppliers.
    ...?current?.hiddenFeatures.where(
      (id) => alwaysOn.contains(id) || FeatureMap.joined.containsKey(id),
    ),
  };

  /// Whether something [need] relies on has a workspace switch of its own and
  /// is not among [needs].
  static bool _switchedOffAbove(BusinessNeed need, Set<String> needs) =>
      need.requires.any((id) {
        final above = byId(id)!;
        return (above.gate != null && !needs.contains(id)) ||
            _switchedOffAbove(above, needs);
      });

  /// Whether [need] is on in a workspace: its switch is on and at least one of
  /// its features is shown. One is enough, because someone who hid a single
  /// screen by hand still does the thing the need describes.
  static bool isOn(BusinessNeed need, FeatureGateState gates) {
    final gate = need.gate;
    if (gate != null && !gates.isOn(gate)) return false;
    if (need.requires.any((id) => !isOn(byId(id)!, gates))) return false;
    return need.features.any((id) => !gates.hiddenFeatures.contains(id));
  }

  static Set<String> activeIn(FeatureGateState gates) => {
    for (final need in all)
      if (isOn(need, gates)) need.id,
  };

  /// Home shortcuts for a business with [needs], best first, without counting
  /// how many Home has room for.
  ///
  /// Selling comes before receiving because that is what happens all day. A
  /// need that defines a business (repairs, making things) leads.
  static List<String> homeActionsFor(Set<String> needs) => [
    if (needs.contains('counter')) 'fastPos',
    if (needs.contains('billing')) 'invoices',
    if (needs.contains('orders')) 'salesOrders',
    'stockIn',
    if (!needs.contains('counter')) 'stockOut',
    if (needs.contains('expiry')) 'batchTracking',
    if (needs.contains('locations')) 'transfer',
    if (needs.contains('suppliers')) 'purchaseOrders',
    'lowStock',
    if (needs.contains('billing')) 'customers',
    if (needs.contains('counter')) 'stockOut',
  ];
}
