import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/parse_helpers.dart';

/// Lifecycle of a company's plan subscription.
enum PlanStatus { active, pastDue, cancelled }

/// Named caps a plan can carry. Kept as constants rather than bare strings so a
/// typo in a limit key cannot silently mean "unlimited".
class PlanLimitKeys {
  PlanLimitKeys._();

  static const String users = 'users';
  static const String products = 'products';
  static const String invoices = 'invoices';
  static const String salesOrders = 'salesOrders';
  static const String purchaseOrders = 'purchaseOrders';

  /// In the order the console and the tenant's plan screen show them.
  static const List<String> all = [
    users,
    products,
    invoices,
    salesOrders,
    purchaseOrders,
  ];

  static String labelOf(String key) => switch (key) {
    users => 'People',
    products => 'Products',
    invoices => 'Bills',
    salesOrders => 'Customer orders',
    purchaseOrders => 'Lists to suppliers',
    _ => key,
  };

  /// `250 products`, `1 bill`, `no people`.
  static String inWords(String key, int count) {
    final many = labelOf(key).toLowerCase();
    return switch (count) {
      0 => 'no $many',
      1 =>
        '1 ${switch (key) {
          users => 'person',
          purchaseOrders => 'list to a supplier',
          _ => many.substring(0, many.length - 1),
        }}',
      _ => '$count $many',
    };
  }

  /// `3 products, 2 people and 100 bills`.
  static String together(Map<String, int> limits) {
    final words = [
      for (final MapEntry(:key, :value) in limits.entries) inWords(key, value),
    ];
    return words.length < 2
        ? words.join()
        : '${words.take(words.length - 1).join(', ')} and ${words.last}';
  }
}

/// A plan the platform offers.
class PlanDefinition {
  final String id;
  final String label;
  final String description;
  final int? nominalPrice;
  final int? promotionalPrice;

  /// Named caps, e.g. `{'products': 500}`. An absent key means "no limit", and
  /// 0 that none can be made.
  final Map<String, int> limits;

  /// [FeatureMap] entry ids this tier does not include. An empty set means the
  /// tier carries the whole catalog.
  final Set<String> lockedFeatures;

  /// Display order in the console and on the customer-facing plan screen.
  final int sortOrder;

  /// Retired tiers stay readable — companies may still be on them — but are not
  /// offered for new assignments.
  final bool archived;

  const PlanDefinition({
    required this.id,
    required this.label,
    required this.description,
    this.nominalPrice,
    this.promotionalPrice,
    this.limits = const {},
    this.lockedFeatures = const {},
    this.sortOrder = 0,
    this.archived = false,
  });

  /// The cap for [key], or null when this tier does not cap it.
  int? limitFor(String key) => limits[key];

  /// Reads a tier from its `plans/{id}` document.
  ///
  /// Every field is coerced rather than cast: these documents are edited by
  /// hand from the console, and one malformed value must not take the whole
  /// catalog down with it.
  factory PlanDefinition.fromMap(Map<String, dynamic> map, String id) {
    return PlanDefinition(
      id: id,
      label: safeString(map['label'], id),
      description: safeString(map['description']),
      nominalPrice: _asInt(map['nominalPrice']),
      promotionalPrice: _asInt(map['promotionalPrice']),
      limits: _limitsFrom(map['limits']),
      lockedFeatures: _stringSetFrom(map['lockedFeatures']),
      sortOrder: _asInt(map['sortOrder']) ?? 0,
      archived: map['archived'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
    'label': label,
    'description': description,
    'nominalPrice': ?nominalPrice,
    'promotionalPrice': ?promotionalPrice,
    'limits': limits,
    'lockedFeatures': lockedFeatures.toList(),
    'sortOrder': sortOrder,
    'archived': archived,
  };

  PlanDefinition copyWith({
    String? id,
    String? label,
    String? description,
    int? nominalPrice,
    int? promotionalPrice,
    Map<String, int>? limits,
    Set<String>? lockedFeatures,
    int? sortOrder,
    bool? archived,
  }) {
    return PlanDefinition(
      id: id ?? this.id,
      label: label ?? this.label,
      description: description ?? this.description,
      nominalPrice: nominalPrice ?? this.nominalPrice,
      promotionalPrice: promotionalPrice ?? this.promotionalPrice,
      limits: limits ?? this.limits,
      lockedFeatures: lockedFeatures ?? this.lockedFeatures,
      sortOrder: sortOrder ?? this.sortOrder,
      archived: archived ?? this.archived,
    );
  }

  static int? _asInt(dynamic value) => value is num ? value.toInt() : null;

  static Map<String, int> _limitsFrom(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, int>{};
    raw.forEach((key, value) {
      if (key is String && value is num) out[key] = value.toInt();
    });
    return out;
  }

  static Set<String> _stringSetFrom(dynamic raw) {
    if (raw is! List) return const {};
    return raw.whereType<String>().toSet();
  }
}

/// Every plan the platform offers, in display order.
class PlanCatalog {
  PlanCatalog._();

  static const String starterId = 'starter';
  static const String growthId = 'growth';
  static const String proId = 'pro';
  static const String maxId = 'max';

  static const PlanDefinition starter = PlanDefinition(
    id: starterId,
    label: 'Starter',
    description: 'For a single location finding its feet. Core stock control.',
    nominalPrice: 99,
    promotionalPrice: 0,
    limits: {
      PlanLimitKeys.users: 3,
      PlanLimitKeys.products: 250,
      PlanLimitKeys.invoices: 100,
      PlanLimitKeys.salesOrders: 100,
      PlanLimitKeys.purchaseOrders: 100,
    },
    // Every tool is in every plan. Only what costs money each time it is used
    // stays with the bigger ones. The website and the server say the same.
    lockedFeatures: {'aiAssistant', 'billPhotos'},
  );

  static const PlanDefinition growth = PlanDefinition(
    id: growthId,
    label: 'Growth',
    description:
        'A growing team with real order volume and multiple locations.',
    nominalPrice: 299,
    promotionalPrice: 0,
    limits: {
      PlanLimitKeys.users: 10,
      PlanLimitKeys.products: 2000,
      PlanLimitKeys.invoices: 1000,
      PlanLimitKeys.salesOrders: 1000,
      PlanLimitKeys.purchaseOrders: 1000,
    },
    // Every tool is in every plan. Only what costs money each time it is used
    // stays with the bigger ones. The website and the server say the same.
    lockedFeatures: {'aiAssistant', 'billPhotos'},
  );

  static const PlanDefinition pro = PlanDefinition(
    id: proId,
    label: 'Pro',
    description: 'All tools, with high limits.',
    nominalPrice: 599,
    promotionalPrice: 0,
    limits: {PlanLimitKeys.users: 50, PlanLimitKeys.products: 20000},
  );

  static const PlanDefinition maxTier = PlanDefinition(
    id: maxId,
    label: 'MAX plan',
    description:
        'The biggest plan. You get every feature, with the AI Assistant.',
    nominalPrice: 999,
    promotionalPrice: 0,
  );

  /// The tiers this build ships with.
  ///
  /// These are the seed for `plans/{id}` and the fallback whenever Firestore
  /// has not answered — so the app always has a usable catalog, offline or on
  /// a first run against an empty database. They are the plans that were
  /// published last, the ones the website tells of (`seo/assets/plans.json`):
  /// after the database is emptied, nobody may read another price here than
  /// there.
  static const List<PlanDefinition> seedDefaults = [
    starter,
    growth,
    pro,
    maxTier,
  ];

  /// Everything is free for everyone, so no plan locks or limits anything. What was
  /// said for one company alone still counts.
  ///
  /// `PlatformNewsProvider` sets it, [offFeatures] and [aiOn] to what the platform
  /// says (`PlatformConfig`). The rules and the server go by the same switch.
  static bool freeForAll = true;

  /// Features that are switched off for all shops. One shop can still have them, when
  /// that was said for it alone. The server goes by the same list.
  static Set<String> offFeatures = const {};

  /// Whether the AI works. When it does not, nobody has what needs it, whatever was
  /// said for one shop: the server asks nobody.
  static bool aiOn = true;
  static const Set<String> needsAi = {
    'aiAssistant',
    'novaVoice',
    'billPhotos',
    'shopScan',
  };

  static List<PlanDefinition> _all = List.unmodifiable(seedDefaults);

  /// Every tier, in display order.
  static List<PlanDefinition> get all => _all;

  /// Tiers that may be assigned to a workspace today.
  static List<PlanDefinition> get assignable =>
      _all.where((p) => !p.archived).toList();

  /// Replaces the catalog with what the platform console has published.
  ///
  /// Deliberately synchronous and global: `CompanyPlan.definition`,
  /// `PlanLimits` and every console widget read the catalog inline, and making
  /// those async to accommodate a live catalog would have rippled through the
  /// whole app for no benefit. An empty list is ignored rather than applied —
  /// a database that has not been seeded yet must not blank the catalog.
  static void hydrate(List<PlanDefinition> plans) {
    if (plans.isEmpty) return;
    final sorted = [...plans]
      ..sort((a, b) {
        final byOrder = a.sortOrder.compareTo(b.sortOrder);
        return byOrder != 0 ? byOrder : a.label.compareTo(b.label);
      });
    _all = List.unmodifiable(sorted);
  }

  /// Restores the tiers compiled into this build. Used by tests and on sign-out.
  static void resetToSeed() {
    _all = List.unmodifiable(seedDefaults);
  }

  /// The tier a company doc with no `plan` field is treated as being on.
  ///
  /// This is MAX on purpose and must stay that way. Every company created
  /// before plans existed — and every company created today, since
  /// AuthService still writes no `plan` field — has nothing to read here. A
  /// lower default would silently downgrade the entire existing tenant base
  /// and start blocking their writes at the first limit. Tiers are assigned
  /// deliberately from the platform console, never inherited by accident.
  static const String defaultId = maxId;

  /// The definition for [planId].
  ///
  /// A plan that comes with the app stays what it is, also when it was deleted
  /// from the catalog: the rules and the server go on with the built-in one too.
  /// Only an id nobody knows is [maxTier], so that a company can never end up
  /// with no plan at all.
  static PlanDefinition byId(String planId) =>
      [..._all, ...seedDefaults].where((p) => p.id == planId).firstOrNull ??
      maxTier;

  /// Whether the app brings this plan along.
  static bool isBuiltIn(String planId) =>
      seedDefaults.any((p) => p.id == planId);

  /// The plans one can choose from. The one that counts [now] is among them, also
  /// when it was archived or deleted.
  static List<PlanDefinition> choicesWith(String now) {
    final chosen = byId(now);
    return [
      for (final plan in _all)
        if (!plan.archived || plan.id == chosen.id) plan,
      if (_all.every((p) => p.id != chosen.id)) chosen,
    ];
  }
}

/// The plan a single company is on.
class CompanyPlan {
  /// The plan it was given. Which one counts today is [currentId].
  final String planId;
  final PlanStatus status;
  final DateTime? startedAt;

  /// When a trial ends. Null for a plan that is not on trial.
  final DateTime? trialEndsAt;

  /// The plan that counts once this one [isOver]. Empty keeps [planId]: then
  /// the end of a trial is only something to talk about.
  final String afterPlanId;

  /// Per-company caps that win over the tier's own, so one workspace can be
  /// given headroom without inventing a bespoke tier for it. A value of -1
  /// means "explicitly unlimited", which a plain absence cannot express, and 0
  /// that none can be made.
  final Map<String, int> limitOverrides;

  /// Features that are open (true) or locked (false) for this company alone,
  /// whatever its plan says. By [FeatureMap] id.
  final Map<String, bool> featureOverrides;

  /// What this company may spend on AI in a month, in rupees. Null is as for
  /// everybody, below 0 is no limit.
  final num? aiRupees;

  /// Free-text note from whoever last changed the plan.
  final String note;

  const CompanyPlan({
    this.planId = PlanCatalog.defaultId,
    this.status = PlanStatus.active,
    this.startedAt,
    this.trialEndsAt,
    this.afterPlanId = '',
    this.limitOverrides = const {},
    this.featureOverrides = const {},
    this.aiRupees,
    this.note = '',
  });

  /// The trial has ended, or the plan was cancelled.
  bool get isOver => status == PlanStatus.cancelled || trialExpired;

  /// The plan that counts now. The rules and the server work it out the same
  /// way (`planIdOf`, `_plan_id`).
  String get currentId =>
      isOver && afterPlanId.isNotEmpty ? afterPlanId : planId;

  /// The catalog entry of the plan that counts now.
  PlanDefinition get definition => PlanCatalog.byId(currentId);

  /// Its trial has ended, and nobody has said what comes after it.
  bool get isUndecided => trialExpired && afterPlanId.isEmpty;

  /// The plan that counts now, as a plan of its own: without the trial that
  /// ended or the plan that was cancelled. While those stand there, whatever is
  /// chosen in their place would be over as well.
  CompanyPlan get settled => !isOver
      ? this
      : copyWith(
          planId: currentId,
          status: PlanStatus.active,
          trialEndsAt: () => null,
          afterPlanId: '',
        );

  String get label => definition.label;

  bool get isActive => status == PlanStatus.active;

  bool get isOnTrial =>
      trialEndsAt != null && trialEndsAt!.isAfter(DateTime.now());

  bool get trialExpired =>
      trialEndsAt != null && !trialEndsAt!.isAfter(DateTime.now());

  /// The caps that actually apply: the tier's, with any per-company override
  /// on top. An override of -1 removes the cap entirely. While everything is free
  /// for everyone, only the overrides are left.
  Map<String, int> get effectiveLimits {
    final merged = <String, int>{
      if (!PlanCatalog.freeForAll) ...definition.limits,
    };
    limitOverrides.forEach((key, value) {
      if (value < 0) {
        merged.remove(key);
      } else {
        merged[key] = value;
      }
    });
    return merged..removeWhere((_, value) => value < 0);
  }

  /// The cap for [key], or null when nothing caps it.
  int? limitFor(String key) => effectiveLimits[key];

  /// Whether whoever runs the platform has switched [featureId] off, so that no plan
  /// would open it. What was said for this company alone goes before what was said
  /// for all shops. Only the AI is on or off for everybody.
  bool isSwitchedOff(String featureId) =>
      (!PlanCatalog.aiOn && PlanCatalog.needsAi.contains(featureId)) ||
      !(featureOverrides[featureId] ??
          !PlanCatalog.offFeatures.contains(featureId));

  /// Whether this company has [featureId]. A plan is asked last: it says nothing about
  /// what was opened for this company alone, or while everything is free for everyone.
  bool allowsFeature(String featureId) =>
      !isSwitchedOff(featureId) &&
      (PlanCatalog.freeForAll ||
          featureOverrides.containsKey(featureId) ||
          !definition.lockedFeatures.contains(featureId));

  static PlanStatus _statusFromString(String s) => switch (s) {
    'pastDue' => PlanStatus.pastDue,
    'cancelled' => PlanStatus.cancelled,
    _ => PlanStatus.active,
  };

  static String statusToString(PlanStatus s) => switch (s) {
    PlanStatus.active => 'active',
    PlanStatus.pastDue => 'pastDue',
    PlanStatus.cancelled => 'cancelled',
  };

  static String statusLabel(PlanStatus s) => switch (s) {
    PlanStatus.active => 'Active',
    PlanStatus.pastDue => 'Past due',
    PlanStatus.cancelled => 'Cancelled',
  };

  /// Reads a plan from a company doc's `plan` map.
  ///
  /// A null map must yield the default tier rather than null — see
  /// [PlanCatalog.defaultId] for why that default is MAX.
  factory CompanyPlan.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const CompanyPlan();
    return CompanyPlan(
      planId: safeString(map['planId'], PlanCatalog.defaultId),
      status: _statusFromString(safeString(map['status'], 'active')),
      startedAt: map['startedAt'] == null
          ? null
          : safeTimestamp(map['startedAt']),
      trialEndsAt: map['trialEndsAt'] == null
          ? null
          : safeTimestamp(map['trialEndsAt']),
      afterPlanId: safeString(map['afterPlanId']),
      limitOverrides: _limitsFromMap(map['limitOverrides']),
      featureOverrides: {
        if (map['featureOverrides'] case final Map<dynamic, dynamic> said)
          for (final MapEntry(:key, :value) in said.entries)
            if (key is String && value is bool) key: value,
      },
      aiRupees: map['aiRupees'] is num ? map['aiRupees'] as num : null,
      note: safeString(map['note']),
    );
  }

  /// Overrides arrive from Firestore as num, so coerce rather than cast — a
  /// value written as 500.0 would otherwise throw and lose the whole plan.
  static Map<String, int> _limitsFromMap(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, int>{};
    raw.forEach((key, value) {
      if (key is String && value is num) out[key] = value.toInt();
    });
    return out;
  }

  Map<String, dynamic> toMap() => {
    'planId': planId,
    'status': statusToString(status),
    if (startedAt != null) 'startedAt': Timestamp.fromDate(startedAt!),
    if (trialEndsAt != null) 'trialEndsAt': Timestamp.fromDate(trialEndsAt!),
    if (afterPlanId.isNotEmpty) 'afterPlanId': afterPlanId,
    if (limitOverrides.isNotEmpty) 'limitOverrides': limitOverrides,
    if (featureOverrides.isNotEmpty) 'featureOverrides': featureOverrides,
    'aiRupees': ?aiRupees,
    'note': note,
  };

  CompanyPlan copyWith({
    String? planId,
    PlanStatus? status,
    DateTime? startedAt,
    DateTime? Function()? trialEndsAt,
    String? afterPlanId,
    Map<String, int>? limitOverrides,
    Map<String, bool>? featureOverrides,
    num? Function()? aiRupees,
    String? note,
  }) {
    return CompanyPlan(
      planId: planId ?? this.planId,
      status: status ?? this.status,
      startedAt: startedAt ?? this.startedAt,
      trialEndsAt: trialEndsAt == null ? this.trialEndsAt : trialEndsAt(),
      afterPlanId: afterPlanId ?? this.afterPlanId,
      limitOverrides: limitOverrides ?? this.limitOverrides,
      featureOverrides: featureOverrides ?? this.featureOverrides,
      aiRupees: aiRupees == null ? this.aiRupees : aiRupees(),
      note: note ?? this.note,
    );
  }
}
