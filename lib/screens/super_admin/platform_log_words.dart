import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../config/feature_map.dart';
import '../../config/theme.dart';
import '../../models/company_plan_model.dart';
import '../../models/role_model.dart';
import '../../utils/date_formats.dart';
import '../../utils/parse_helpers.dart';

/// What kinds of things are in the log, for its filter.
enum LogKind {
  companies('Companies'),
  people('People'),
  plans('Plans'),
  inside('Inside a company'),
  messages('Messages'),
  platform('Platform');

  const LogKind(this.label);

  final String label;

  /// The ones there is something of now. No plan is changed while everything is free
  /// for everyone.
  static List<LogKind> get now => [
    for (final kind in values)
      if (kind != plans || !PlanCatalog.freeForAll) kind,
  ];
}

/// One thing that can be in the log: its picture, and what is said of it.
class _Said {
  const _Said(this.kind, this.icon, this.color, this.words);

  final LogKind kind;
  final IconData icon;
  final Color color;

  /// With `*` where the name goes. When there is no name, [_unnamed] stands
  /// there.
  final String words;
}

const _calm = AppTheme.primaryColor;
const _good = AppTheme.successColor;
const _careful = AppTheme.warningColor;
const _hard = AppTheme.dangerColor;
const _quiet = AppTheme.infoColor;

/// Every line the log can have. A test looks for each one in the code that
/// writes it, so a new change on the platform cannot be missing here.
const Map<String, _Said> _said = {
  // Companies
  'company.create': _Said(
    LogKind.companies,
    Icons.add_business_rounded,
    _good,
    'Opened *',
  ),
  'invitation.new': _Said(
    LogKind.companies,
    Icons.confirmation_number_rounded,
    _good,
    'Made an invitation for *',
  ),
  'invitation.change': _Said(
    LogKind.companies,
    Icons.confirmation_number_rounded,
    _calm,
    'Changed the invitation for *',
  ),
  'invitation.stop': _Said(
    LogKind.companies,
    Icons.confirmation_number_rounded,
    _careful,
    'Took back the invitation for *',
  ),
  'invitation.start': _Said(
    LogKind.companies,
    Icons.confirmation_number_rounded,
    _good,
    'Let the invitation for * count again',
  ),
  'company.rename': _Said(
    LogKind.companies,
    Icons.edit_rounded,
    _calm,
    'Renamed *',
  ),
  'company.owner': _Said(
    LogKind.companies,
    Icons.key_rounded,
    _careful,
    'Changed the owner of *',
  ),
  'company.code': _Said(
    LogKind.companies,
    Icons.password_rounded,
    _calm,
    'Changed the shop code of *',
  ),
  'company.download': _Said(
    LogKind.companies,
    Icons.download_rounded,
    _careful,
    'Downloaded everything of *',
  ),
  'company.repair': _Said(
    LogKind.companies,
    Icons.build_rounded,
    _good,
    'Repaired *',
  ),
  'company.settings': _Said(
    LogKind.companies,
    Icons.tune_rounded,
    _calm,
    'Changed the settings of *',
  ),
  'company.features': _Said(
    LogKind.companies,
    Icons.toggle_on_rounded,
    _calm,
    'Changed what * can use',
  ),
  'company.limits': _Said(
    LogKind.companies,
    Icons.speed_rounded,
    _calm,
    'Changed the limits of *',
  ),
  'company.note': _Said(
    LogKind.companies,
    Icons.sticky_note_2_rounded,
    _quiet,
    'Wrote a note about *',
  ),
  'company.purge': _Said(
    LogKind.companies,
    Icons.delete_forever_rounded,
    _hard,
    'Deleted * forever',
  ),
  'status.active': _Said(
    LogKind.companies,
    Icons.play_arrow_rounded,
    _good,
    'Started * again',
  ),
  'status.suspended': _Said(
    LogKind.companies,
    Icons.pause_rounded,
    _careful,
    'Stopped *',
  ),
  'status.deleted': _Said(
    LogKind.companies,
    Icons.delete_rounded,
    _hard,
    'Deleted *, the data is kept',
  ),

  // People
  'person.create': _Said(
    LogKind.people,
    Icons.person_add_rounded,
    _good,
    'Made an account for *',
  ),
  'person.edit': _Said(
    LogKind.people,
    Icons.edit_rounded,
    _calm,
    'Changed the details of *',
  ),
  'person.password': _Said(
    LogKind.people,
    Icons.lock_reset_rounded,
    _careful,
    'Made a new password for *',
  ),
  'person.signout': _Said(
    LogKind.people,
    Icons.logout_rounded,
    _careful,
    'Signed * out everywhere',
  ),
  'person.block': _Said(
    LogKind.people,
    Icons.block_rounded,
    _hard,
    'Blocked *',
  ),
  'person.unblock': _Said(
    LogKind.people,
    Icons.lock_open_rounded,
    _good,
    'Let * in again',
  ),
  'person.add': _Said(
    LogKind.people,
    Icons.group_add_rounded,
    _good,
    'Put * into a company',
  ),
  'person.role': _Said(
    LogKind.people,
    Icons.badge_rounded,
    _calm,
    'Gave * another job',
  ),
  'person.remove': _Said(
    LogKind.people,
    Icons.group_remove_rounded,
    _careful,
    'Took * out of a company',
  ),
  'person.note': _Said(
    LogKind.people,
    Icons.sticky_note_2_rounded,
    _quiet,
    'Wrote a note about *',
  ),
  'person.delete': _Said(
    LogKind.people,
    Icons.person_remove_rounded,
    _hard,
    'Deleted the account of *',
  ),

  // Plans
  'plan.set': _Said(
    LogKind.plans,
    Icons.sell_rounded,
    _calm,
    'Changed the plan of *',
  ),
  'catalog.new': _Said(
    LogKind.plans,
    Icons.sell_rounded,
    _good,
    'Made the plan *',
  ),
  'catalog.save': _Said(
    LogKind.plans,
    Icons.sell_rounded,
    _careful,
    'Changed the plan *, for everybody on it',
  ),
  'catalog.delete': _Said(
    LogKind.plans,
    Icons.sell_rounded,
    _hard,
    'Deleted the plan *',
  ),
  'catalog.publish': _Said(
    LogKind.plans,
    Icons.cloud_upload_rounded,
    _good,
    'Published the plans that come with the app',
  ),
  // Inside a company
  'inspect.enter': _Said(
    LogKind.inside,
    Icons.visibility_rounded,
    _quiet,
    'Began to look inside *',
  ),
  'inspect.exit': _Said(
    LogKind.inside,
    Icons.visibility_off_rounded,
    _quiet,
    'Stopped looking inside *',
  ),
  'work.enter': _Said(
    LogKind.inside,
    Icons.handyman_rounded,
    _careful,
    'Began to work inside *',
  ),
  'work.exit': _Said(
    LogKind.inside,
    Icons.handyman_rounded,
    _quiet,
    'Stopped working inside *',
  ),

  // Messages
  'feedback.reply': _Said(
    LogKind.messages,
    Icons.reply_rounded,
    _good,
    'Answered *',
  ),
  'feedback.done': _Said(
    LogKind.messages,
    Icons.done_all_rounded,
    _good,
    'Marked the message of * as done',
  ),
  'feedback.open': _Said(
    LogKind.messages,
    Icons.mark_email_unread_rounded,
    _calm,
    'Opened the message of * again',
  ),
  'announce.new': _Said(
    LogKind.messages,
    Icons.campaign_rounded,
    _calm,
    'Told the shops: *',
  ),
  'announce.edit': _Said(
    LogKind.messages,
    Icons.campaign_rounded,
    _calm,
    'Changed the message: *',
  ),
  'announce.end': _Said(
    LogKind.messages,
    Icons.campaign_rounded,
    _careful,
    'Took the message back: *',
  ),
  'announce.delete': _Said(
    LogKind.messages,
    Icons.campaign_rounded,
    _hard,
    'Deleted the message: *',
  ),

  // The platform itself
  'platform.settings': _Said(
    LogKind.platform,
    Icons.tune_rounded,
    _careful,
    'Changed the settings of the platform',
  ),
  'features.off': _Said(
    LogKind.platform,
    Icons.toggle_off_rounded,
    _careful,
    'Switched off * for all shops',
  ),
  'features.on': _Said(
    LogKind.platform,
    Icons.toggle_on_rounded,
    _good,
    'Switched on * for all shops',
  ),
  'platform.ai': _Said(
    LogKind.platform,
    Icons.savings_rounded,
    _careful,
    'Changed the AI limits',
  ),
  'admin.claim': _Said(
    LogKind.platform,
    Icons.shield_rounded,
    _good,
    '* took over the platform as its owner',
  ),
  'admin.add': _Said(
    LogKind.platform,
    Icons.shield_rounded,
    _careful,
    'Made * a super admin',
  ),
  'admin.level': _Said(
    LogKind.platform,
    Icons.shield_rounded,
    _careful,
    'Changed what * may do here',
  ),
  'admin.remove': _Said(
    LogKind.platform,
    Icons.shield_rounded,
    _hard,
    'Took super admin away from *',
  ),
};

/// What the repairs of the health page are called in the log.
const Map<String, String> _repairs = {
  'account_without_record': 'Wrote records for people who had none',
  'account_without_record.delete': 'Deleted accounts nobody can use',
  'record_without_account': 'Deleted records nobody can sign in to',
  'company_gone': 'Freed people from companies that are gone',
  'same_code': 'Gave new shop codes where two had the same',
  'code_not_in_index': 'Made shop codes work again',
  'code_to_nowhere': 'Deleted shop codes that led nowhere',
  'key_to_nowhere': 'Deleted keys that opened nothing',
  'leftovers': 'Deleted what was left of deleted companies',
  'half_erased': 'Finished deleting companies',
};

/// One line of the platform's log in words.
class PlatformLogLine {
  PlatformLogLine(this.data);

  /// As it is stored in `platformAuditLogs`.
  final Map<String, dynamic> data;

  String get id => safeString(data['id']);
  String get action => safeString(data['action']);
  String get name => safeString(data['targetName']).trim();
  String get companyId => safeString(data['companyId']);
  String get actorUid => safeString(data['actorUid']);

  /// As it stood in the pass of whoever did it. Empty when it was left out.
  String get actorEmail => safeString(data['actorEmail']).trim();

  DateTime? get at => switch (data['timestamp']) {
    final Timestamp t => t.toDate(),
    final DateTime t => t,
    _ => null,
  };

  /// Begun and never finished, or it did not work. Null when all is well.
  String? get trouble => switch (safeString(data['state'])) {
    'failed' => 'Did not work',
    'begun' => 'Not finished',
    _ => null,
  };

  _Said? get _line => _said[action];
  String? get _repair =>
      action.startsWith('fix.') ? _repairs[action.substring(4)] : null;

  static bool knows(String action) =>
      _said.containsKey(action) ||
      (action.startsWith('fix.') && _repairs.containsKey(action.substring(4)));

  LogKind get kind => _line?.kind ?? LogKind.platform;
  IconData get icon =>
      _line?.icon ??
      (_repair == null ? Icons.history_rounded : Icons.build_rounded);
  Color get color => _line?.color ?? _quiet;

  /// What it was of the settings of the platform, when it was one thing.
  String? get _setting {
    if (action != 'platform.settings') return null;
    final after = _flat(safeMap(data['after']));
    final parts = {for (final path in after.keys) path.split('.').first};
    return parts.length != 1
        ? null
        : switch (parts.single) {
            'signups' => 'Changed who can open a shop',
            'freeForAll' =>
              after['freeForAll'] == false
                  ? 'Let the plans count'
                  : 'Made everything free for everyone',
            'newCompany' => 'Changed what a new shop gets',
            'pause' => switch (after['pause.on']) {
              true => 'Closed the app for everybody',
              false => 'Opened the app again',
              _ => 'Changed what shops read in the break',
            },
            'app' => 'Changed the oldest Android app that works',
            'support' => 'Changed how shops reach you',
            _ => null,
          };
  }

  /// "Changed the plan of Asha Stores".
  String get words {
    if ((_repair ?? _setting) case final words?) return words;
    final said = _line;
    // A line from a newer version of the console.
    if (said == null) return action;
    if (!said.words.contains('*')) return said.words;
    final who = name.isNotEmpty
        ? name
        : switch (said.kind) {
            LogKind.companies || LogKind.inside || LogKind.plans => 'a company',
            LogKind.platform when action.startsWith('features.') => 'features',
            _ => 'somebody',
          };
    return said.words.replaceFirst('*', who);
  }

  /// What was and what is, a line for each thing that changed.
  List<LogChange> get changes {
    final before = _flat(safeMap(data['before']));
    final after = _flat(safeMap(data['after']));
    final both = data['before'] != null && data['after'] != null;
    return [
      for (final key in {...before.keys, ...after.keys})
        // A whole plan is stored on both sides. What stayed the same, or is not
        // there on either, is no news. Nor is the plan a new company gets by itself
        // while none counts.
        if (!_noNews.contains(key) &&
            !(PlanCatalog.freeForAll &&
                key == 'plan' &&
                action == 'company.create') &&
            '${before[key]}' != '${after[key]}')
          LogChange(
            name: _nameOf(key),
            was: before[key] == null ? null : _valueOf(key, before[key]),
            now: after[key] != null || both ? _valueOf(key, after[key]) : null,
          ),
    ];
  }

  static const _noNews = {
    'plan.startedAt',
    'startedAt',
    'updatedAt',
    'ownerUid',
  };

  /// Maps inside of maps, by their path. What is empty is null.
  static Map<String, Object?> _flat(
    Map<String, dynamic> map, [
    String head = '',
  ]) => {
    for (final MapEntry(:key, :value) in map.entries)
      if (value is Map)
        ..._flat(safeMap(value), '$head$key.')
      else
        '$head$key': value == '' ? null : value,
  };

  static String _nameOf(String path) {
    final key = path.startsWith('plan.') ? path.substring(5) : path;
    if (_names[key] case final name?) return name;
    for (final head in const ['limitOverrides.', 'limits.']) {
      if (key.startsWith(head)) {
        return 'Limit: ${PlanLimitKeys.labelOf(key.substring(head.length))}';
      }
    }
    final last = key.split('.').last;
    if (key.startsWith('featureOverrides.')) {
      return FeatureMap.getById(last)?.label ?? last;
    }
    return FeatureMap.getById(key)?.label ?? _names[last] ?? _spaced(last);
  }

  static const _names = {
    'planId': 'Plan',
    'status': 'State',
    'statusNote': 'Why',
    'trialEndsAt': 'Trial until',
    'afterPlanId': 'Plan after that',
    'aiRupees': 'AI, rupees a month',
    'note': 'Note',
    'name': 'Name',
    'email': 'Email',
    'phone': 'Phone',
    'owner': 'Owner',
    'plan': 'Plan',
    'role': 'Job',
    'company': 'Company',
    'level': 'May',
    'how': 'How',
    'code': 'Shop code',
    'repaired': 'What',
    'reply': 'Answer',
    'asked': 'Found',
    'done': 'Repaired',
    'names': 'Who',
    'records': 'Records deleted',
    'people': 'Its people',
    'deleted': 'Accounts deleted',
    'companies': 'Companies',
    'label': 'Name',
    'description': 'What it is for',
    'nominalPrice': 'Price a month',
    'promotionalPrice': 'Price now',
    'lockedFeatures': 'Locked',
    'sortOrder': 'Place in the list',
    'archived': 'Archived',
    'places': 'Shops that can come',
    'until': 'Counts until',
    'stopped': 'Taken back',
    'signups.open': 'Anybody may open a shop',
    'signups.byInvitation': 'Shops with an invitation may',
    'freeForAll': 'Free for everyone',
    'signups.note': 'What they read when not',
    'newCompany.planId': 'A new shop gets',
    'newCompany.trialDays': 'Trial, days',
    'newCompany.afterPlanId': 'After the trial',
    'pause.on': 'Break for everybody',
    'pause.note': 'What they read in the break',
    'app.oldestBuild': 'Oldest Android app',
    'support.email': 'Support email',
    'support.phone': 'Support phone',
    'on': 'AI is on',
    'deviceRupees': 'For one device, rupees',
    'personRupees': 'For one person, rupees',
    'companyRupees': 'For one company, rupees',
  };

  static String _spaced(String key) {
    final words = key
        .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
        .replaceAll('_', ' ')
        .toLowerCase();
    return words.isEmpty
        ? key
        : '${words[0].toUpperCase()}${words.substring(1)}';
  }

  static String _valueOf(String path, Object? value) {
    final key = path.split('.').last;
    final said = switch (value) {
      null => 'none',
      true => path.contains('featureOverrides') ? 'open' : 'yes',
      false => path.contains('featureOverrides') ? 'locked' : 'no',
      final Timestamp t => AppDates.day.format(t.toDate()),
      final num n when n < 0 => 'no limit',
      final List<dynamic> all when all.isEmpty => 'nothing',
      final List<dynamic> all =>
        all
            .map((one) => FeatureMap.getById('$one')?.label ?? '$one')
            .join(', '),
      _ => '$value',
    };
    return switch (key) {
      // One that nobody knows any more keeps its id: byId would call it MAX.
      'planId' || 'afterPlanId' || 'plan' when value is String =>
        PlanCatalog.byId(value).id == value
            ? PlanCatalog.byId(value).label
            : value,
      'status' => switch (value) {
        'pastDue' => 'past due',
        'suspended' => 'stopped',
        _ => said,
      },
      'level' => value == 'look' ? 'only look' : 'do everything',
      'role' => jobName(said),
      'how' => switch (value) {
        'digits' => 'new digits for the key',
        'temporary' => 'a password to read out',
        'link' => 'a link to choose one',
        _ => said,
      },
      _ => said,
    };
  }
}

class LogChange {
  const LogChange({required this.name, this.was, this.now});

  final String name;
  final String? was;
  final String? now;
}

/// The id of somebody's job, from a company's own list of its people. In older
/// ones it stands in the other field.
String jobIdIn(Map<String, dynamic> member) {
  final id = safeString(member['roleId']);
  return id.isEmpty ? safeString(member['role']) : id;
}

/// The name of a job from its id: `staff` is "Staff". A role a shop made for
/// itself has a name of its own, which only [own] knows.
String jobName(String roleId, [Map<String, String> own = const {}]) {
  final ready = RoleModel.readyName(roleId);
  if (ready.isNotEmpty) return ready;
  return own[roleId] ?? (roleId.isEmpty ? 'No job' : 'Own job');
}
