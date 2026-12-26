import 'package:flutter/foundation.dart' show Key, kIsWeb;

import '../config/business_needs.dart';
import '../config/desk_menu.dart';
import '../config/feature_access.dart';
import '../config/feature_map.dart';
import '../config/feature_visibility.dart';
import '../config/need_guides.dart';
import '../config/permissions.dart';
import '../config/routes.dart';
import '../config/settings_catalog.dart';
import '../widgets/floating_bottom_nav.dart' show FloatingNavTabKind;
import 'guide.dart';
import 'guide_words.dart';
import 'guides.dart';
import 'target.dart';

/// Something Chiku can help with: a page, a setting, or a question that words
/// answer.
class Topic {
  const Topic({
    required this.id,
    required this.name,
    required this.what,
    this.route,
    this.arguments,
    this.tab,
    this.feature,
    this.setting,
    this.permission,
    this.partOf,
    this.on,
    this.needId,
    this.shows,
    this.answer = const [],
    this.ownGuide,
  });

  final String id;

  /// The words on its button, and at the top of its page.
  final String name;

  /// What it is for.
  final Say what;

  final String? route;
  final Object? arguments;

  /// One of the four places at the bottom, in place of [route].
  final FloatingNavTabKind? tab;

  /// Where it comes from, which also says who may open it.
  final FeatureEntry? feature;
  final SettingsLeaf? setting;
  final String? permission;

  /// The topic it needs as well: a new bill needs bills.
  final String? partOf;

  /// The topic whose page this job is done on, when the page has several: "Take
  /// money" on "Who owes".
  final Topic? on;

  /// The words on the button that opens its page.
  String get pageName => on?.name ?? name;

  /// What he calls it. A page by the words on its button, in both languages.
  String called(GuideTongue tongue) =>
      tongue == GuideTongue.hindi ? hindiNames[id] ?? name : name;

  /// The [BusinessNeed] whose moving picture and three steps are its own.
  final String? needId;

  /// What he shows on its page, when that is not the page as a whole.
  final Target? shows;

  /// What he answers, when there is nothing to go to.
  final List<Say> answer;

  /// In place of the one in [guides]. For tests.
  final Guide? ownGuide;

  bool get isPage => route != null || tab != null;

  /// How it is done, in three short lines. Empty when it has no picture.
  List<Say> get steps {
    final id = needId;
    if (id == null) return const [];
    final hindi = needSteps[id]!;
    return [
      for (final (i, step) in NeedGuide.of(id).steps.indexed)
        Say(step, hindi[i]),
    ];
  }

  /// Every step of it on the real page. Null while nobody has written them.
  Guide? get guide => ownGuide ?? guides[id];

  /// He shows how it works before he leads.
  bool get hasPicture => needId != null || drawn.contains(id);

  /// The jobs with a moving picture of their own, in `job_plays.dart`.
  static const Set<String> drawn = {
    'stockIn',
    'stockOut',
    'adjust',
    'returns',
    'addProduct',
    'firstProducts',
    'userManagement',
    'billing.businessProfile',
    'billing.taxId',
    'billing.upi',
    'takeMoney',
    'askMoney',
    'paySupplier',
    'giveBack',
    'takeKeyBack',
    'billAddress',
    'billPhone',
  };

  /// The names on the way there, for somebody who goes alone.
  List<String> wayByHand({
    required bool onDesk,
    Set<String> onHome = const {},
  }) {
    if (on case final page?) {
      final way = page.wayByHand(onDesk: onDesk, onHome: onHome);
      // A setting is a line on its page, and this one is another line.
      if (page.setting == null) return way;
      return [...way.take(way.length - 1), onTheLine[id] ?? name];
    }
    if (id == 'firstProducts') return ['Products', 'the plus'];
    if (id.startsWith('switch.')) {
      return ['Settings', 'Everything the app can do', name];
    }
    if (tab != null) return [name];
    if (feature case final feature?) {
      if (onDesk && !DeskMenu.elsewhere.contains(feature.id)) return [name];
      return WhereItIs.of(feature.id, onHome: onHome).path;
    }
    if (setting case final setting?) {
      final page = SettingsCatalog.categoryTitle(setting.category);
      final line = onTheLine[id] ?? name;
      return ['Settings', if (page != line) page, line];
    }
    return switch (id) {
      'addProduct' => ['Products', 'the plus'],
      'createInvoice' => ['Billing', name],
      'createSalesOrder' => ['Customer orders', name],
      'allFeatures' => ['Home', name],
      'billingSettings' || 'everything' => ['Settings', name],
      // It has another name in the menu, and none on a phone.
      'notifications' => onDesk ? ['Alerts'] : ['Home', 'the bell'],
      _ => [name],
    };
  }

  /// "Next time: Home, then Goods came in."
  String nextTime(
    GuideTongue tongue, {
    required bool onDesk,
    Set<String> onHome = const {},
  }) {
    final way = wayByHand(onDesk: onDesk, onHome: onHome);
    final hindi = tongue == GuideTongue.hindi;
    if (onDesk && way.length == 1) {
      return hindi
          ? 'Agli baar: ${way.single}, baayein menu mein.'
          : 'Next time: ${way.single}, in the menu on the left.';
    }
    return hindi
        ? 'Agli baar: ${way.join(', phir ')}.'
        : 'Next time: ${way.join(', then ')}.';
  }
}

/// Why a page stays shut, and what he can show in its place.
typedef WhyNot = ({Say say, Topic? instead});

/// Everything he can help with.
///
/// Made from what the app already says about its pages and settings, so a new
/// page is known to him as soon as it stands in `FeatureMap`, and a test asks for
/// its Hinglish sentence.
abstract final class GuideBook {
  static final List<Topic> all = [
    ..._pagesOfApp,
    for (final (id, name, on, permission) in _jobs)
      _ofJob(id, name, _pagesOfApp.firstWhere((t) => t.id == on), permission),
  ];

  static final List<Topic> _pagesOfApp = [
    for (final entry in [...FeatureMap.all, ...FeatureMap.parts])
      // Nova has no page of her own.
      if (entry.id != 'aiAssistant') _ofFeature(entry),
    ..._pages,
    for (final leaf in SettingsCatalog.leaves)
      if (!_same.containsKey(leaf.id) && leaf.destination is! FeatureTarget)
        _ofSetting(leaf),
    for (final MapEntry(key: id, value: (asked, english, hindi))
        in answers.entries)
      Topic(
        id: id,
        name: asked,
        what: Say(asked, asked),
        answer: [for (final (i, line) in english.indexed) Say(line, hindi[i])],
      ),
  ];

  static final Map<String, Topic> _byId = {for (final t in all) t.id: t};

  /// "Take money" and the others that share a page with something else.
  static final List<Topic> jobs = [
    for (final topic in all)
      if (topic.on != null) topic,
  ];

  static Topic? byId(String id) => _byId[FeatureMap.nowCalled(id)];

  /// Rows in Settings that open a page which is a feature too.
  static const Map<String, String> _same = {
    'team.customers': 'customers',
    'data.bulkStockIn': 'stockIn',
  };

  static Topic? ofSetting(String leafId) {
    if (_same[leafId] case final id?) return byId(id);
    return switch (SettingsCatalog.leafById(leafId)?.destination) {
      FeatureTarget(:final featureId) => byId(featureId),
      _ => byId(leafId),
    };
  }

  static Say _about(String id, String line) {
    final (english, hindi) = aboutPages[id]!;
    return Say(english ?? _whole(line), hindi);
  }

  /// The lines in the lists end without a stop.
  static String _whole(String line) =>
      RegExp(r'[.?!]$').hasMatch(line) ? line : '$line.';

  static Topic _ofFeature(FeatureEntry entry) => Topic(
    id: entry.id,
    name: entry.label,
    what: _about(entry.id, entry.subtitle),
    route: entry.route,
    feature: entry,
    needId: BusinessNeeds.all
        .where((need) => NeedGuide.of(need.id).opens == entry.id)
        .firstOrNull
        ?.id,
  );

  static Topic _ofSetting(SettingsLeaf leaf) => Topic(
    id: leaf.id,
    name: leaf.title,
    what: _about(leaf.id, leaf.subtitle ?? leaf.title),
    route: routeOf(leaf.destination),
    arguments: anchorOf(leaf.destination),
    setting: leaf,
    shows: Target.any([
      // The one button that begins it.
      if (leaf.id == 'features.setup') const Target.key(Key('setup-go-on')),
      if (onTheLine[leaf.id] case final line?) Target.words(line),
      // "VAT number" in another country.
      if (leaf.id == 'billing.taxId') const Target.like(r'^\w+ number$'),
      if (leaf.id == 'billing.taxRate') const Target.start('Usual '),
      Target.words(leaf.title),
      if (leaf.group case final group?) Target.words(group),
    ]),
  );

  /// Pages that stand in neither of the two lists.
  static final List<Topic> _pages = [
    for (final (id, name, tab, permission) in const [
      ('home', 'Home', FloatingNavTabKind.home, null),
      (
        'products',
        'Products',
        FloatingNavTabKind.products,
        AppPermissions.viewProducts,
      ),
      (
        'reports',
        'Reports',
        FloatingNavTabKind.reports,
        AppPermissions.viewReports,
      ),
      ('settings', 'Settings', FloatingNavTabKind.settings, null),
      // Not one form, but the four ways to begin.
      (
        'firstProducts',
        'Add products',
        FloatingNavTabKind.products,
        AppPermissions.addProducts,
      ),
    ])
      Topic(
        id: id,
        name: name,
        what: _about(id, name),
        tab: tab,
        permission: permission,
      ),
    for (final (id, name, route, permission, partOf) in const [
      (
        'addProduct',
        'New product',
        AppRoutes.addProduct,
        AppPermissions.addProducts,
        null,
      ),
      (
        'createInvoice',
        'New bill',
        AppRoutes.createInvoice,
        AppPermissions.createInvoices,
        'invoices',
      ),
      (
        'createSalesOrder',
        'New customer order',
        AppRoutes.createSalesOrder,
        AppPermissions.createSalesOrders,
        'salesOrders',
      ),
      (
        'billingSettings',
        'Bills and GST',
        AppRoutes.billingSettings,
        AppPermissions.manageCompanySettings,
        null,
      ),
      ('notifications', 'Alerts', AppRoutes.notifications, null, null),
      ('search', 'Search', AppRoutes.globalSearch, null, null),
      ('allFeatures', 'All features', AppRoutes.allFeatures, null, null),
      (
        'everything',
        'Everything the app can do',
        AppRoutes.setupEverything,
        AppPermissions.manageCompanySettings,
        null,
      ),
    ])
      Topic(
        id: id,
        name: name,
        what: _about(id, name),
        route: route,
        permission: permission,
        partOf: partOf,
        // Items, money, paper: that is a new bill, step by step.
        needId: id == 'createInvoice' ? 'billing' : null,
      ),
  ];

  /// Jobs that share their page with another one: their name, the topic of that page,
  /// and what somebody must be allowed besides opening it.
  ///
  /// "Who brought it back?" does not help somebody whose oil goes back to the
  /// supplier. So each of them is a wish of its own.
  static const List<(String, String, String, String?)> _jobs = [
    ('takeMoney', 'Take money', 'aging', AppPermissions.recordPayments),
    ('askMoney', 'Ask for the money', 'aging', null),
    ('paySupplier', 'Pay a supplier', 'aging', AppPermissions.recordPayments),
    ('sellOnCredit', 'Sell now, money later', 'createInvoice', null),
    ('giveBack', 'Give back to a supplier', 'returns', null),
    ('takeKeyBack', 'Take a key back', 'userManagement', null),
    ('billAddress', 'Address on the bill', 'billing.businessProfile', null),
    ('billPhone', 'Phone on the bill', 'billing.businessProfile', null),
  ];

  static Topic _ofJob(String id, String name, Topic page, String? permission) =>
      Topic(
        id: id,
        name: name,
        what: _about(id, name),
        route: page.route,
        arguments: page.arguments,
        tab: page.tab,
        permission: permission,
        partOf: page.id,
        on: page,
        // Sell, see who owes, remind them.
        needId: id == 'sellOnCredit' ? 'credit' : null,
        shows: switch (onTheLine[id]) {
          final line? => Target.words(line),
          null => null,
        },
      );

  static const _askOwner = Say(
    'Only the owner can open this for you.',
    'Yeh sirf maalik aapke liye khol sakte hain.',
  );
  static const _notInPlan = Say(
    'This is not open for your shop. Ask support.',
    'Yeh aapki dukaan ke liye khula nahi hai. Support se poochhiye.',
  );
  static const _switchedOff = Say(
    'This is switched off for now. Ask support if you need it.',
    'Yeh abhi band hai. Zaroorat ho to support se poochhiye.',
  );
  static const _ownerTurnedOff = Say(
    'The owner has switched this off.',
    'Maalik ne ise band kiya hai.',
  );
  static const _isOff = Say(
    'This is off in your shop. I show you the switch.',
    'Yeh aapki dukaan mein band hai. Switch dikhata hoon.',
  );
  static const _onlyInBrowser = Say(
    'This is only in the browser.',
    'Yeh sirf browser mein hai.',
  );
  static const _onlyOnPhone = Say(
    'This is only in the app on the phone.',
    'Yeh sirf phone ke app mein hai.',
  );

  /// Null when this person may open [topic].
  static WhyNot? whyNot(
    Topic topic,
    FeatureVisibility vis, {
    bool isWeb = kIsWeb,
  }) {
    if (topic.partOf case final id?) {
      if (whyNot(byId(id)!, vis, isWeb: isWeb) case final why?) return why;
    }
    if (topic.permission case final key? when !vis.has(key)) {
      return (say: _askOwner, instead: null);
    }
    // A page that stands in neither of the two lists, like the alerts.
    if (FeatureMap.ofRoute(_addressOf(topic)) case final id?
        when topic.feature == null && !vis.isOpen(id)) {
      return (say: _switchedOff, instead: null);
    }
    if (topic.feature case final feature?) {
      final access = resolveFeatureAccess(
        feature,
        vis.permissions,
        vis.gates,
        plan: vis.plan,
      );
      switch (access) {
        case FeatureAccess.needsPlan:
          return (say: _notInPlan, instead: null);
        case FeatureAccess.switchedOff:
          return (say: _switchedOff, instead: null);
        case FeatureAccess.featureOff:
          return vis.has(AppPermissions.manageCompanySettings)
              ? (say: _isOff, instead: _switchOf(topic))
              : (say: _ownerTurnedOff, instead: null);
        case FeatureAccess.needsPermission:
          return (say: _askOwner, instead: null);
        case FeatureAccess.available:
      }
      if (!vis.allows(feature)) return (say: _askOwner, instead: null);
    }
    if (topic.setting case final leaf?) {
      final platform = leaf.visibility.platform;
      if (platform == SettingsPlatform.webOnly && !isWeb) {
        return (say: _onlyInBrowser, instead: null);
      }
      if (platform == SettingsPlatform.nativeOnly && isWeb) {
        return (say: _onlyOnPhone, instead: null);
      }
      final seen = isSettingVisible(
        leaf,
        SettingsVisibilityContext(
          permissions: vis.permissions,
          gates: vis.gates,
          isWeb: isWeb,
          plan: vis.plan,
        ),
      );
      if (!seen) {
        final gate = leaf.visibility.gates
            .where((gate) => !vis.gates.isOn(gate))
            .firstOrNull;
        if (gate == null) return (say: _askOwner, instead: null);
        return vis.has(AppPermissions.manageCompanySettings)
            ? (say: _isOff, instead: _switchFor((need) => need.gate == gate))
            : (say: _ownerTurnedOff, instead: null);
      }
    }
    return null;
  }

  static String? _addressOf(Topic topic) =>
      topic.tab == FloatingNavTabKind.reports ? AppRoutes.reports : topic.route;

  /// Where the owner turns [topic] on.
  static Topic _switchOf(Topic topic) =>
      _switchFor((need) => need.features.contains(topic.id));

  static Topic _switchFor(bool Function(BusinessNeed need) isIt) {
    final need = BusinessNeeds.all.where(isIt).firstOrNull;
    if (need == null) return byId('features.modules')!;
    return Topic(
      id: 'switch.${need.id}',
      name: need.title,
      what: const Say('Turn it on here.', 'Yahan chalu kijiye.'),
      route: AppRoutes.setupEverything,
      permission: AppPermissions.manageCompanySettings,
      shows: Target.words(need.title),
    );
  }
}
