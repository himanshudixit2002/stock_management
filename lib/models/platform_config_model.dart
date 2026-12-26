import '../utils/parse_helpers.dart';
import 'company_plan_model.dart';

/// What the platform says to every app, signed in or not: whether new people
/// may sign up, what they get, a break for repairs, how to reach support.
///
/// It lies in `publicConfig/platform`, which anybody may read and only whoever
/// runs the platform may write. Every field can be missing, and then the app is
/// as it was before this existed.
class PlatformConfig {
  const PlatformConfig({
    this.signupsOpen = true,
    this.signupsNote = '',
    this.newPlanId = PlanCatalog.maxId,
    this.trialDays = 0,
    this.afterPlanId = '',
    this.paused = false,
    this.pauseNote = '',
    this.oldestBuild = 0,
    this.supportEmail = usualEmail,
    this.supportPhone = '',
  });

  /// Whether somebody new can open a company. The database holds to it as well.
  final bool signupsOpen;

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
      signupsOpen: signups['open'] != false,
      signupsNote: safeString(signups['note']),
      newPlanId: safeString(start['planId'], PlanCatalog.maxId),
      trialDays: safeInt(start['trialDays']).clamp(0, 3650),
      afterPlanId: safeString(start['afterPlanId']),
      paused: pause['on'] == true,
      pauseNote: safeString(pause['note']),
      oldestBuild: safeInt(app['oldestBuild']),
      supportEmail: email.isEmpty ? usualEmail : email,
      supportPhone: safeString(support['phone']).trim(),
    );
  }

  Map<String, dynamic> toMap() => {
    'signups': {'open': signupsOpen, 'note': signupsNote},
    'newCompany': {
      'planId': newPlanId,
      'trialDays': trialDays,
      'afterPlanId': afterPlanId,
    },
    'pause': {'on': paused, 'note': pauseNote},
    'app': {'oldestBuild': oldestBuild},
    'support': {'email': supportEmail, 'phone': supportPhone},
  };

  PlatformConfig copyWith({
    bool? signupsOpen,
    String? signupsNote,
    String? newPlanId,
    int? trialDays,
    String? afterPlanId,
    bool? paused,
    String? pauseNote,
    int? oldestBuild,
    String? supportEmail,
    String? supportPhone,
  }) => PlatformConfig(
    signupsOpen: signupsOpen ?? this.signupsOpen,
    signupsNote: signupsNote ?? this.signupsNote,
    newPlanId: newPlanId ?? this.newPlanId,
    trialDays: trialDays ?? this.trialDays,
    afterPlanId: afterPlanId ?? this.afterPlanId,
    paused: paused ?? this.paused,
    pauseNote: pauseNote ?? this.pauseNote,
    oldestBuild: oldestBuild ?? this.oldestBuild,
    supportEmail: supportEmail ?? this.supportEmail,
    supportPhone: supportPhone ?? this.supportPhone,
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
