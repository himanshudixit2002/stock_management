import '../utils/parse_helpers.dart';
import 'company_plan_model.dart';

/// Who can open a new shop.
enum NewShops { byInvitation, anybody, nobody }

/// What the platform says to every app, signed in or not: whether new people
/// may sign up, what they get, a break for repairs, how to reach support.
///
/// It lies in `publicConfig/platform`, which anybody may read and only whoever
/// runs the platform may write. Every field can be missing. Then new shops come
/// in by invitation, everything is free for everyone, and the rest is as it was
/// before this existed. The rules (`platformSays`), the server
/// (`plan_limits.free_for_all`) and the website (`seo/plans.mjs`) read a missing
/// field the same way, and a test holds them together.
class PlatformConfig {
  const PlatformConfig({
    this.openSaid,
    this.byInvitationSaid,
    this.signupsNote = '',
    this.freeForAll = true,
    this.newPlanId = PlanCatalog.maxId,
    this.trialDays = 0,
    this.afterPlanId = '',
    this.paused = false,
    this.pauseNote = '',
    this.oldestBuild = 0,
    this.supportEmail = usualEmail,
    this.supportPhone = '',
    this.offFeatures = const {},
    this.aiOn = true,
  });

  /// What is stored about who can open a new shop: `signups.open` is that anybody
  /// can, and `signups.byInvitation` that somebody with an invitation can. Null
  /// was never said. Ask [newShops], which puts the two together.
  ///
  /// By invitation is stored as "not open, but with an invitation". The app of
  /// 1.0.48 knows only the first of the two. So it says that new people should
  /// write to us, and shows no form that could not work.
  final bool? openSaid;
  final bool? byInvitationSaid;

  /// Who can open a new shop. The database holds to it as well. Until somebody
  /// has said it is by invitation.
  NewShops get newShops => switch ((openSaid, byInvitationSaid)) {
    (_, true) => NewShops.byInvitation,
    (false, _) => NewShops.nobody,
    (_, false) => NewShops.anybody,
    (_, null) => NewShops.byInvitation,
  };

  /// Whether shops have everything the app can do. Only then "every feature" is said.
  bool get hasEverything => offFeatures.isEmpty && aiOn;

  /// Whether somebody new can come at all, with an invitation or without.
  bool get signupsOpen => newShops != NewShops.nobody;

  /// Everything is free for everyone: no price is shown, and no plan locks or
  /// limits anything. What was set for one company alone still counts. Once this
  /// is off, every company has the plan that stands on its record.
  final bool freeForAll;

  /// What they read when they cannot.
  final String signupsNote;

  /// What a new company starts with: a plan, for how long on trial (0 is no
  /// trial), and the plan after that (empty keeps the first).
  final String newPlanId;
  final int trialDays;
  final String afterPlanId;

  /// The app is closed for everybody but the people who run the platform.
  final bool paused;
  final String pauseNote;

  /// Android apps with a smaller build number are asked to update. 0 asks
  /// nobody.
  final int oldestBuild;

  final String supportEmail;

  /// With the country code, for a call and for WhatsApp. Empty is none.
  final String supportPhone;

  /// Features that are switched off for all shops, by `FeatureMap` id. What was said
  /// for one shop alone (`CompanyPlan.featureOverrides`) goes before it.
  ///
  /// Stored as a map, `features: {quotations: false}`, so that two people can switch
  /// two of them at the same moment.
  final Set<String> offFeatures;

  /// Whether the AI works at all. It is what `platformConfig/ai` says to the server
  /// (`AiLimits.on`), told to the apps as well: they hide what would not answer.
  final bool aiOn;

  static const String docId = 'platform';
  static const String usualEmail = 'support@smartshelfkart.com';

  /// The plan a company gets that signs up now.
  CompanyPlan startingPlan({String note = '', DateTime? now}) {
    final today = now ?? DateTime.now();
    return CompanyPlan(
      planId: newPlanId,
      startedAt: today,
      trialEndsAt: trialDays > 0 ? today.add(Duration(days: trialDays)) : null,
      afterPlanId: afterPlanId,
      note: note,
    );
  }

  factory PlatformConfig.fromMap(Map<String, dynamic>? map) {
    final signups = safeMap(map?['signups']);
    final start = safeMap(map?['newCompany']);
    final pause = safeMap(map?['pause']);
    final app = safeMap(map?['app']);
    final support = safeMap(map?['support']);
    final email = safeString(support['email']).trim();
    return PlatformConfig(
      openSaid: _said(signups['open']),
      byInvitationSaid: _said(signups['byInvitation']),
      freeForAll: map?['freeForAll'] != false,
      signupsNote: safeString(signups['note']),
      newPlanId: safeString(start['planId'], PlanCatalog.maxId),
      trialDays: safeInt(start['trialDays']).clamp(0, 3650),
      afterPlanId: safeString(start['afterPlanId']),
      paused: pause['on'] == true,
      pauseNote: safeString(pause['note']),
      oldestBuild: safeInt(app['oldestBuild']),
      supportEmail: email.isEmpty ? usualEmail : email,
      supportPhone: safeString(support['phone']).trim(),
      offFeatures: {
        for (final MapEntry(:key, :value) in safeMap(map?['features']).entries)
          if (value == false) key,
      },
      aiOn: safeMap(map?['ai'])['on'] != false,
    );
  }

  static bool? _said(Object? value) => value is bool ? value : null;

  Map<String, dynamic> toMap() => {
    'signups': {
      // What was never said stays unsaid: only what is another is written, and
      // half of it would mean something else.
      'open': ?openSaid,
      'byInvitation': ?byInvitationSaid,
      'note': signupsNote,
    },
    'freeForAll': freeForAll,
    'newCompany': {
      'planId': newPlanId,
      'trialDays': trialDays,
      'afterPlanId': afterPlanId,
    },
    'pause': {'on': paused, 'note': pauseNote},
    'app': {'oldestBuild': oldestBuild},
    'support': {'email': supportEmail, 'phone': supportPhone},
    'features': {for (final id in offFeatures) id: false},
    'ai': {'on': aiOn},
  };

  PlatformConfig copyWith({
    NewShops? newShops,
    bool? freeForAll,
    String? signupsNote,
    String? newPlanId,
    int? trialDays,
    String? afterPlanId,
    bool? paused,
    String? pauseNote,
    int? oldestBuild,
    String? supportEmail,
    String? supportPhone,
    Set<String>? offFeatures,
  }) => PlatformConfig(
    openSaid: newShops == null ? openSaid : newShops == NewShops.anybody,
    byInvitationSaid: newShops == null
        ? byInvitationSaid
        : newShops == NewShops.byInvitation,
    freeForAll: freeForAll ?? this.freeForAll,
    signupsNote: signupsNote ?? this.signupsNote,
    newPlanId: newPlanId ?? this.newPlanId,
    trialDays: trialDays ?? this.trialDays,
    afterPlanId: afterPlanId ?? this.afterPlanId,
    paused: paused ?? this.paused,
    pauseNote: pauseNote ?? this.pauseNote,
    oldestBuild: oldestBuild ?? this.oldestBuild,
    supportEmail: supportEmail ?? this.supportEmail,
    supportPhone: supportPhone ?? this.supportPhone,
    offFeatures: offFeatures ?? this.offFeatures,
    aiOn: aiOn,
  );
}

/// What the AI may cost, for the server (`platformConfig/ai`). Null is what the
/// server does by itself, below 0 is no limit, and 0 is none at all.
class AiLimits {
  const AiLimits({
    this.on = true,
    this.deviceRupees,
    this.personRupees,
    this.companyRupees,
  });

  final bool on;

  /// In a calendar month, each.
  final num? deviceRupees;
  final num? personRupees;
  final num? companyRupees;

  static const String docId = 'ai';

  factory AiLimits.fromMap(Map<String, dynamic>? map) => AiLimits(
    on: map?['on'] != false,
    deviceRupees: _num(map?['deviceRupees']),
    personRupees: _num(map?['personRupees']),
    companyRupees: _num(map?['companyRupees']),
  );

  static num? _num(Object? value) => value is num ? value : null;

  Map<String, dynamic> toMap() => {
    'on': on,
    'deviceRupees': deviceRupees,
    'personRupees': personRupees,
    'companyRupees': companyRupees,
  };
}
