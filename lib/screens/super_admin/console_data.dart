import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/announcement_model.dart';
import '../../models/company_model.dart';
import '../../models/feedback_model.dart';
import '../../models/invitation_model.dart';
import '../../models/platform_config_model.dart';
import '../../models/platform_person_model.dart';
import '../../providers/super_admin_provider.dart';
import '../../services/platform_api.dart';
import '../../utils/error_helpers.dart';

/// Something the console reads live. It begins when a page first needs it, and
/// goes on until the console is closed.
class Live<T> extends ChangeNotifier {
  Live(this._open, {required this.fallback});

  final Stream<T> Function() _open;

  /// What is said when it does not load and nobody knows why.
  final String fallback;

  StreamSubscription<T>? _sub;
  T? _value;
  String? _error;

  T? get value => _value;

  /// Why there is nothing, or why it is not new any more.
  String? get error => _error;
  bool get loading => _value == null && _error == null;

  void start() {
    if (_sub != null) return;
    _error = null;
    _sub = _open().listen(
      (value) {
        _value = value;
        _error = null;
        notifyListeners();
      },
      onError: (Object e) {
        _error = friendlyError(e, fallback: fallback);
        // It brings nothing more, so "Try again" has to open it anew.
        _sub?.cancel();
        _sub = null;
        notifyListeners();
      },
    );
  }

  void again() {
    _sub?.cancel();
    _sub = null;
    start();
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

/// Something the server is asked for. It does not come by itself, so it gets old.
class Asked<T> extends ChangeNotifier {
  Asked(this._ask, {required this.fallback});

  /// So long an answer counts as new.
  static const Duration fresh = Duration(minutes: 5);

  final Future<T> Function() _ask;
  final String fallback;

  T? _value;
  String? _error;
  DateTime? _at;
  Future<void>? _asking;
  Future<void>? _onceMore;
  bool _gone = false;

  T? get value => _value;
  String? get error => _error;
  DateTime? get at => _at;
  bool get asking => _asking != null;

  /// Asks when there is no answer yet, or only an old one. That stays until the new
  /// one is there.
  Future<void> start() {
    final at = _at;
    final isNew = at != null && DateTime.now().difference(at) < fresh;
    return isNew ? Future.value() : _asking ?? again();
  }

  /// Asks, whatever is there already. What was there stays until then.
  ///
  /// An answer that is on its way does not know what was changed since it was
  /// asked for. So then it is asked once more after that one.
  Future<void> again() {
    if (_asking case final now?) {
      return _onceMore ??= now.then((_) {
        _onceMore = null;
        return _gone ? null : again();
      });
    }
    _error = null;
    final run = _asking = _run();
    if (hasListeners) notifyListeners();
    return run;
  }

  Future<void> _run() async {
    try {
      _value = await _ask();
      _at = DateTime.now();
    } catch (e) {
      _error = friendlyError(e, fallback: fallback);
    } finally {
      _asking = null;
      if (!_gone) notifyListeners();
    }
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// Everybody: the records in the database and the accounts of the sign-in
/// service, put together by their id.
///
/// The records come live, the accounts from the server when somebody asks. One
/// without the other is a fault worth seeing, and it is only said when it is
/// known: somebody who signs up this minute has a record here at once, and their
/// account only with the next answer.
class People extends ChangeNotifier {
  People(this.records, this.admins, this._ask) {
    _any.addListener(_changed);
  }

  final Live<List<Map<String, dynamic>>> records;
  final Live<List<Map<String, dynamic>>> admins;
  final Future<AllAccounts> Function() _ask;

  late final accounts = Asked<AllAccounts>(
    _readAccounts,
    fallback: 'Could not load the sign-in accounts.',
  );

  late final Listenable _any = Listenable.merge([records, accounts, admins]);

  bool _started = false;

  /// Who had a record when the accounts were asked for. Whoever of them is not in
  /// the answer has no account.
  Set<String> _lookedFor = const {};

  /// For whom it was asked once more already.
  final _new = <String>{};

  List<PlatformPerson>? _all;
  Map<String, PlatformPerson> _byUid = const {};
  Map<String, List<PlatformPerson>> _byOpen = const {};

  void start() {
    _started = true;
    records.start();
    admins.start();
    if (!records.loading) unawaited(accounts.start());
  }

  Future<void> again() async {
    records.start();
    admins.start();
    await accounts.again();
  }

  Future<AllAccounts> _readAccounts() async {
    final there = {for (final record in _records) '${record['id']}'};
    final found = await _ask();
    _lookedFor = there;
    return found;
  }

  List<Map<String, dynamic>> get _records => records.value ?? const [];

  bool get loading => records.loading;
  bool get accountsKnown => accounts.value != null;

  /// Whether both came, so that somebody who is not here is nowhere.
  bool get isKnown => records.value != null && accountsKnown;

  void _changed() {
    _all = null;
    _askForAccounts();
    notifyListeners();
  }

  /// The first time once the records are there, and again when somebody new is
  /// among them.
  void _askForAccounts() {
    if (!_started || records.loading || accounts.asking) return;
    final there = accounts.value;
    if (there == null) {
      if (accounts.error == null) unawaited(accounts.start());
      return;
    }
    final known = {..._lookedFor, ..._new, for (final a in there.all) a.uid};
    final fresh = {
      for (final record in _records) '${record['id']}',
    }.difference(known);
    if (fresh.isEmpty) return;
    _new.addAll(fresh);
    unawaited(accounts.again());
  }

  void _sortOut() {
    final accounts = {
      for (final a in this.accounts.value?.all ?? const <SignInAccount>[])
        a.uid: a,
    };
    final all = [
      for (final record in _records)
        PlatformPerson(
          uid: '${record['id']}',
          record: record,
          account: accounts.remove('${record['id']}'),
        ),
      // Who can sign in and has no record. Before the records are there that
      // would be everybody.
      if (records.value != null)
        for (final account in accounts.values)
          PlatformPerson(uid: account.uid, account: account),
    ];
    final zero = DateTime.fromMillisecondsSinceEpoch(0);
    all.sort((a, b) => (b.madeAt ?? zero).compareTo(a.madeAt ?? zero));
    final byOpen = <String, List<PlatformPerson>>{};
    for (final person in all) {
      if (person.companyId.isNotEmpty) {
        (byOpen[person.companyId] ??= []).add(person);
      }
    }
    _all = all;
    _byUid = {for (final person in all) person.uid: person};
    _byOpen = byOpen;
  }

  /// The newest first.
  List<PlatformPerson> get all {
    if (_all == null) _sortOut();
    return _all!;
  }

  /// How many people have which company open.
  Map<String, int> get inCompanies {
    if (_all == null) _sortOut();
    return {
      for (final MapEntry(:key, :value) in _byOpen.entries) key: value.length,
    };
  }

  PlatformPerson? operator [](String uid) {
    if (_all == null) _sortOut();
    return _byUid[uid];
  }

  /// Whether it is known if [person] has an account.
  bool knowsAccountOf(PlatformPerson person) =>
      person.account != null ||
      accountsKnown && _lookedFor.contains(person.uid);

  /// Nobody can sign in as [person]. Not said while it is not known.
  bool hasNoAccount(PlatformPerson person) =>
      person.account == null && knowsAccountOf(person);

  /// `full`, `look`, or null for somebody who does not run the platform.
  String? levelOf(String uid) {
    for (final admin in admins.value ?? const <Map<String, dynamic>>[]) {
      if (admin['id'] == uid) return admin['level'] == 'look' ? 'look' : 'full';
    }
    return null;
  }

  /// Whether the platform belongs to [uid]. The server lets nobody else touch
  /// them.
  bool ownsPlatform(String uid) =>
      accounts.value?.owners.contains(uid) ?? false;

  /// When somebody of [company] last had the app open. Null is never when that
  /// [isKnown] of everybody there, and else not known yet.
  ///
  /// By who has it open now, and by its owner. The list of companies on a record
  /// is only what they say themselves.
  ({bool isKnown, DateTime? at}) lastUsed(CompanyModel company) {
    if (_all == null) _sortOut();
    DateTime? last;
    var allKnown = isKnown;
    for (final person in {...?_byOpen[company.id], ?_byUid[company.adminUid]}) {
      final seen = person.seenAt;
      if (seen != null && (last == null || seen.isAfter(last))) last = seen;
      allKnown = allKnown && knowsAccountOf(person);
    }
    return (isKnown: allKnown, at: last);
  }

  @override
  void dispose() {
    _any.removeListener(_changed);
    accounts.dispose();
    super.dispose();
  }
}

/// All that the pages of the console show, read once for all of them.
class ConsoleData {
  ConsoleData(this.admin);

  final SuperAdminProvider admin;

  late final records = Live(
    admin.service.watchPeople,
    fallback: 'Could not load the people.',
  );
  late final admins = Live(
    admin.service.watchAdmins,
    fallback: 'Could not load who runs the platform.',
  );
  late final people = People(records, admins, () => admin.api.accounts())
    ..addListener(_somebodyMoved);
  Asked<AllAccounts> get accounts => people.accounts;

  late final Live<List<ShopFeedback>> feedback = Live(
    admin.service.watchFeedback,
    fallback: 'Could not load what the shops wrote.',
  );
  late final Live<List<Invitation>> invitations = Live(
    admin.service.watchInvitations,
    fallback: 'Could not load the invitations.',
  );
  late final Live<List<Announcement>> announcements = Live(
    admin.service.watchAnnouncements,
    fallback: 'Could not load the messages.',
  );
  late final Live<List<Map<String, dynamic>>> newestLog = Live(
    () => admin.service.watchPlatformAuditLogs(limit: 6),
    fallback: 'Could not load the log.',
  );
  late final Live<AiLimits> aiLimits = Live(
    admin.service.watchAiLimits,
    fallback: 'Could not load the AI limits.',
  );
  late final Asked<PlatformCheckup> checkup = Asked(
    () => admin.api.checkup(),
    fallback: 'Could not check. Try again.',
  );

  final _months = <String, Asked<AiMonth>>{};

  /// What the AI cost in [month] (`202612`), or in this one.
  Asked<AiMonth> aiMonth([String month = '']) => _months[month] ??= Asked(
    () => admin.api.aiMonth(month),
    fallback: 'Could not load what the AI cost.',
  );

  Map<String, int>? _inCompanies;

  /// Counts a company again when somebody comes into it or goes.
  void _somebodyMoved() {
    if (records.value == null) return;
    final now = people.inCompanies, was = _inCompanies;
    _inCompanies = now;
    if (was == null) return;
    admin.countSoon([
      for (final id in {...was.keys, ...now.keys})
        if (was[id] != now[id]) id,
    ]);
  }

  /// Asks the server again for what got old meanwhile. The rest comes by itself.
  void lookAgain() {
    people.start();
    for (final month in _months.values) {
      if (month.value != null) unawaited(month.start());
    }
  }

  /// How many letters of shops wait for an answer. Null is not known.
  int? get waiting => feedback.value?.where((f) => !f.done).length;

  String companyName(String id) => admin.companyById(id)?.displayName ?? '';

  /// What stands for a company that is not on the list: it is gone, or the list is
  /// not there yet.
  String get noCompany =>
      admin.companiesKnown ? 'A company that is gone' : 'Not known yet';

  /// Who owns [company], or null when nobody knows them. See [hasNoOwner].
  PlatformPerson? ownerOf(CompanyModel company) =>
      company.adminUid.isEmpty ? null : people[company.adminUid];

  /// Nobody owns [company]. Not said while the people are not known.
  bool hasNoOwner(CompanyModel company) =>
      company.adminUid.isEmpty || people.isKnown && ownerOf(company) == null;

  List<CompanyModel>? _companies;
  Map<String, List<CompanyModel>> _owned = const {};

  /// The companies that name [uid] as their owner.
  List<CompanyModel> ownedBy(String uid) {
    if (!identical(_companies, admin.companies)) {
      _companies = admin.companies;
      _owned = {};
      for (final company in admin.companies) {
        (_owned[company.adminUid] ??= []).add(company);
      }
    }
    return _owned[uid] ?? const [];
  }

  /// The companies that came with the invitation [code], the newest first.
  List<CompanyModel> cameWith(String code) => [
    for (final company in admin.companies)
      if (company.invitation == code) company,
  ];

  void dispose() {
    people.dispose();
    for (final one in <ChangeNotifier>[
      records,
      admins,
      feedback,
      invitations,
      announcements,
      newestLog,
      aiLimits,
      checkup,
      ..._months.values,
    ]) {
      one.dispose();
    }
  }
}
