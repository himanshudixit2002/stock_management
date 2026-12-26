import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/company_model.dart';
import '../models/company_plan_model.dart';
import '../services/platform_api.dart';
import '../services/super_admin_service.dart';
import '../utils/error_helpers.dart';

/// Cross-tenant oversight. Inert unless the signed-in user holds a
/// `superAdmins/{uid}` doc — [isSuperAdmin] gates the UI, and the security
/// rules gate the data.
class SuperAdminProvider extends ChangeNotifier {
  SuperAdminProvider({
    SuperAdminService? service,
    PlatformApi? api,
    Future<String> Function()? passEmail,
  }) : _service = service ?? SuperAdminService(),
       _givenApi = api,
       _passEmail = passEmail ?? _emailInPass;

  final SuperAdminService _service;
  final PlatformApi? _givenApi;
  final Future<String> Function() _passEmail;

  /// The email in the pass somebody is signed in with. The one on their record
  /// can be another, and the log takes only this one, or none.
  static Future<String> _emailInPass() async {
    try {
      final pass = await FirebaseAuth.instance.currentUser
          ?.getIdTokenResult()
          .timeout(const Duration(seconds: 5));
      return pass?.claims?['email'] as String? ?? '';
    } catch (_) {
      // Without it the line names them by their id.
      return '';
    }
  }

  /// For the other parts of the console, which work with the same two.
  SuperAdminService get service => _service;

  /// What the server does for the platform. Made when it is first asked for:
  /// everybody has this provider, and nearly nobody runs the platform.
  late final PlatformApi api = _givenApi ?? PlatformApi();

  bool _isSuperAdmin = false;
  String _level = '';

  /// The uid the current answer belongs to, or null if nothing is resolved.
  ///
  /// Keyed by uid rather than a bare bool: signing out and back in as someone
  /// else reuses this provider instance, and an answer that ignored the uid
  /// meant the second user inherited the first one's — a normal user landing
  /// on the super admin dashboard with no way back.
  String? _resolvedForUid;
  String? _resolvingUid;

  /// Last *known* answer for this uid, restored from local storage.
  ///
  /// The `superAdmins/{uid}` read is a network round-trip, and gating the whole
  /// shell on it charged every ordinary user a serial wait to spare the handful
  /// of platform admins one frame of the normal app. This remembers the previous
  /// answer so the wait is imposed only on someone already known to be an admin.
  bool _cachedIsSuperAdmin = false;
  String? _cachedForUid;
  String? _errorMessage;
  String? _companiesError;
  bool _companiesKnown = false;
  List<CompanyModel> _companies = [];
  StreamSubscription? _companiesSubscription;
  StreamSubscription? _levelSubscription;

  /// Per-company counts, filled in on demand so opening the dashboard does not
  /// fire an aggregation query for every tenant at once.
  final Map<String, CompanyStats> _stats = {};
  final Set<String> _statsInFlight = {};

  /// Companies whose counts could not be read. Their entry in [_stats] is a
  /// placeholder, not a measurement, and the UI renders it as "—".
  final Set<String> _statsFailed = {};

  /// Companies that made something since they were counted.
  final Set<String> _busy = {};
  Timer? _countBusy;

  /// A shop that makes one bill makes the next one soon. So its numbers wait for a
  /// moment, and are then counted once.
  static const Duration countPause = Duration(seconds: 10);

  /// Who is acting, for the audit trail. Null until [resolveSuperAdmin] runs.
  PlatformActor? _actor;

  /// Whose console this is.
  String get uid => _actor?.uid ?? '';

  /// The company that is open from the inside, if any, and whether things may
  /// be changed there.
  String? _inspectCompanyId;
  String? _inspectCompanyName;
  bool _working = false;
  PlatformDoor? _door;
  StreamSubscription? _doorSubscription;

  bool get isSuperAdmin => _isSuperAdmin;

  /// Whether this person may change things, and not only look at them.
  bool get mayChange => _isSuperAdmin && _level != 'look';

  /// True once the check has completed *for this user*. Routing depends on it,
  /// so it must never report a previous user's answer.
  bool isResolvedFor(String uid) => _resolvedForUid == uid;

  /// Whether this uid was a super admin the last time we asked, per the local
  /// cache. Used to decide whether routing may render optimistically while
  /// [resolveSuperAdmin] is still in flight — never as the answer itself.
  bool wasSuperAdmin(String uid) => _cachedForUid == uid && _cachedIsSuperAdmin;

  static String _cacheKey(String uid) => 'super_admin_$uid';

  /// Restores the cached answer for [uid]. Cheap and local; call it before the
  /// first routing decision so the shell knows whether it may render early.
  Future<void> primeFromCache(String uid) async {
    if (uid.isEmpty || _cachedForUid == uid) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _cachedIsSuperAdmin = prefs.getBool(_cacheKey(uid)) ?? false;
    } catch (_) {
      // No local storage (private mode, quota) — fall back to "not an admin",
      // which just means an admin sees one frame of the normal app.
      _cachedIsSuperAdmin = false;
    }
    _cachedForUid = uid;
  }

  /// The list of companies is on its way.
  bool get isLoading => !_companiesKnown && _companiesError == null;

  /// Why the last thing that was done did not work.
  String? get errorMessage => _errorMessage;
  List<CompanyModel> get companies => _companies;

  /// Why the list of companies did not load. Not [errorMessage]: an email that
  /// was refused is no reason to say that there are no companies.
  String? get companiesError => _companiesError;

  /// Whether the list came at all. Before that nobody can say that a plan has no
  /// company, or that a company is gone.
  bool get companiesKnown => _companiesKnown;

  String? get inspectCompanyId => _inspectCompanyId;
  String? get inspectCompanyName => _inspectCompanyName;
  bool get isInspecting => _inspectCompanyId != null;

  /// Inside a company with every right, and not only to look.
  bool get isWorkingInside => isInspecting && _working;

  /// The door that is open now, from whichever tab. Null is none.
  PlatformDoor? get door => _door;

  /// Until when the door is open that leads into this company, or null when it is
  /// not open any more: its time is over, or it leads into another company by
  /// now, from another tab. Then nothing is saved.
  DateTime? get doorOpenUntil => switch ((_door, _inspectCompanyId)) {
    (final door?, final id?) when _working && door.leadsTo(id) => door.until,
    _ => null,
  };

  CompanyStats? statsFor(String companyId) => _stats[companyId];

  /// Counts summed across every company whose stats have loaded.
  ///
  /// Stats arrive per company as tiles scroll into view, so this grows as they
  /// land — [statsLoadedCount] says how much of the estate it covers, because
  /// a total that silently represents half the tenants would be misleading.
  CompanyStats get totalsAcrossCompanies {
    var users = 0, products = 0, invoices = 0, so = 0, po = 0;
    for (final s in _stats.values) {
      users += s.users;
      products += s.products;
      invoices += s.invoices;
      so += s.salesOrders;
      po += s.purchaseOrders;
    }
    return CompanyStats(
      users: users,
      products: products,
      invoices: invoices,
      salesOrders: so,
      purchaseOrders: po,
    );
  }

  /// How many companies have their counts loaded.
  int get statsLoadedCount => _stats.length;

  /// Loads counts for every company, so the totals cover the whole estate
  /// rather than only the tiles that happened to be scrolled past.
  /// Loaded in chunks rather than one company at a time: each call is five
  /// aggregation queries, and serialising them across the whole estate made the
  /// hero totals arrive minutes after the list did.
  static const int _statsChunkSize = 8;

  Future<void> loadAllStats() async {
    final ids = _companies.map((c) => c.id).toList();
    for (var i = 0; i < ids.length; i += _statsChunkSize) {
      final end = (i + _statsChunkSize).clamp(0, ids.length);
      await Future.wait(ids.sublist(i, end).map(loadStats));
    }
  }

  CompanyModel? companyById(String id) {
    for (final c in _companies) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Resolves whether this user is a super admin. Called once after sign-in.
  ///
  /// Routing depends on the answer, so this must run before the app decides
  /// what to render — and it must settle even on failure, or a transient error
  /// would leave the user staring at a spinner forever.
  Future<void> resolveSuperAdmin(String uid, {String actorName = ''}) async {
    if (uid.isEmpty) return;
    // A different user: drop the previous answer and anything streamed under
    // it before asking again.
    if (_resolvedForUid != null && _resolvedForUid != uid) {
      _clearForUserChange();
    }
    _actor = PlatformActor(uid: uid, name: actorName);
    if (_resolvedForUid == uid || _resolvingUid == uid) return;

    _resolvingUid = uid;
    String? level;
    try {
      level = await _service.levelOf(uid);
    } catch (_) {
      // Treat an unresolvable check as "not a super admin": the normal app is
      // the safe fallback, and the rules deny the dashboard regardless.
      level = null;
    } finally {
      // Ignore a late reply for a user who is no longer signed in, or the
      // answer for the previous account could still land on the new one.
      if (_resolvingUid == uid) {
        final result = level != null;
        _resolvingUid = null;
        _isSuperAdmin = result;
        _level = level ?? '';
        _resolvedForUid = uid;
        _cachedIsSuperAdmin = result;
        _cachedForUid = uid;
        unawaited(_persistCache(uid, result));
        notifyListeners();
      }
    }
  }

  /// Asks again who this is: they have just become one.
  Future<void> resolveAgain() async {
    final now = _actor;
    if (now == null) return;
    _resolvedForUid = null;
    await resolveSuperAdmin(now.uid, actorName: now.name);
  }

  Future<void> _persistCache(String uid, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_cacheKey(uid), value);
    } catch (_) {
      // Best-effort: losing the cache only costs a frame on the next launch.
    }
  }

  /// Drops everything tied to the previously resolved user.
  void _clearForUserChange() {
    _clearConsole();
    _actor = null;
    _isSuperAdmin = false;
    _level = '';
    _resolvedForUid = null;
    _errorMessage = null;
  }

  /// Lets go of all that only whoever runs the platform may see.
  void _clearConsole() {
    _companiesSubscription?.cancel();
    _companiesSubscription = null;
    _levelSubscription?.cancel();
    _levelSubscription = null;
    _forgetInside();
    _cameFrom = null;
    _companies = [];
    _companiesKnown = false;
    _companiesError = null;
    _stats.clear();
    _statsFailed.clear();
    _statsInFlight.clear();
    _busy.clear();
    _countBusy?.cancel();
    _countBusy = null;
  }

  void _forgetInside() {
    _doorSubscription?.cancel();
    _doorSubscription = null;
    _door = null;
    _inspectCompanyId = null;
    _inspectCompanyName = null;
    _working = false;
  }

  /// Starts streaming the company list. No-op unless this user is a super
  /// admin, so a normal session never attempts a query the rules would deny.
  void startWatching() {
    if (!_isSuperAdmin) return;
    _watchLevel();
    if (_companiesSubscription != null) return;
    _companiesError = null;
    notifyListeners();

    _companiesSubscription = _service.watchCompanies().listen(
      (companies) {
        _noteBusy(companies);
        _companies = companies;
        _companiesKnown = true;
        _companiesError = null;
        notifyListeners();
      },
      onError: (error) {
        _companiesError = friendlyError(
          error,
          fallback: 'Could not load companies.',
        );
        // It brings nothing more. While it stood here, "Try again" returned at
        // once, because the list looked as if it was being watched.
        _companiesSubscription?.cancel();
        _companiesSubscription = null;
        notifyListeners();
      },
    );
  }

  /// Hears when somebody else changes what this person may do here, or takes it
  /// away. The console they have open follows at once.
  void _watchLevel() {
    final uid = _resolvedForUid;
    if (uid == null || _levelSubscription != null) return;
    _levelSubscription = _service.watchLevel(uid).listen(
      (level) {
        if (_resolvedForUid != uid || level == _level) return;
        _level = level ?? '';
        if (level == null) {
          _isSuperAdmin = false;
          _cachedIsSuperAdmin = false;
          unawaited(_persistCache(uid, false));
          _clearConsole();
        }
        notifyListeners();
      },
      // It brings nothing more, so the next console begins anew.
      onError: (Object _) => _levelSubscription = null,
    );
  }

  /// Looks which companies made something since the last time. So the numbers here go
  /// along with the shops by themselves.
  void _noteBusy(List<CompanyModel> now) {
    final before = {for (final company in _companies) company.id: company};
    countSoon([
      for (final company in now)
        if (before[company.id] case final was?
            when !mapEquals(was.counts, company.counts))
          company.id,
    ]);
  }

  /// Counts these companies again in a moment, when they were counted before.
  void countSoon(Iterable<String> companyIds) {
    _busy.addAll(companyIds.where(_stats.containsKey));
    if (_isShown && _busy.isNotEmpty) {
      _countBusy ??= Timer(countPause, _countTheBusy);
    }
  }

  bool _isShown = false;

  /// The console is on the screen, or not any more. Nobody needs new numbers while
  /// it is not. What was made meanwhile is counted when it is there again.
  void showsConsole(bool shows) {
    _isShown = shows;
    if (shows) {
      countSoon(const []);
    } else {
      _countBusy?.cancel();
      _countBusy = null;
    }
  }

  Future<void> _countTheBusy() async {
    // What is made from here on is counted the next time.
    _countBusy = null;
    final ids = _busy.toList();
    _busy.clear();
    for (var i = 0; i < ids.length; i += _statsChunkSize) {
      await Future.wait(ids.skip(i).take(_statsChunkSize).map(_countOnceMore));
    }
  }

  /// Counts one company again. What was there stays until then, and also when it does
  /// not work.
  Future<void> _countOnceMore(String companyId) async {
    try {
      final stats = await _service.companyStats(companyId);
      if (companyById(companyId) == null) return;
      _stats[companyId] = stats;
      _statsFailed.remove(companyId);
      notifyListeners();
    } catch (_) {}
  }

  /// Loads counts for one company, once. Safe to call from a build method.
  Future<void> loadStats(String companyId) async {
    if (_stats.containsKey(companyId) || _statsInFlight.contains(companyId)) {
      return;
    }
    _statsInFlight.add(companyId);
    try {
      final stats = await _service.companyStats(companyId);
      _stats[companyId] = stats;
      _statsFailed.remove(companyId);
      notifyListeners();
    } catch (_) {
      // Counts are informational; a failure must not blank the dashboard. It
      // must not be reported as zeros either — storing CompanyStats.empty here
      // turned an unreadable workspace into a confidently empty one, which is
      // exactly the failure mode `usersUnknown` exists to prevent.
      _stats[companyId] = CompanyStats.empty;
      _statsFailed.add(companyId);
      notifyListeners();
    } finally {
      _statsInFlight.remove(companyId);
    }
  }

  /// Whether the counts held for [companyId] came from a failed read.
  bool statsFailedFor(String companyId) => _statsFailed.contains(companyId);

  /// Re-reads counts for one company after a change.
  Future<void> refreshStats(String companyId) async {
    _stats.remove(companyId);
    _statsFailed.remove(companyId);
    await loadStats(companyId);
  }

  /// Re-reads counts for the whole estate.
  ///
  /// [loadAllStats] delegates to [loadStats], which returns early for anything
  /// already cached — so the console's refresh buttons, built on it, did
  /// nothing at all after the first load. This drops the cache first.
  Future<void> reloadAllStats() async {
    _stats.clear();
    _statsFailed.clear();
    notifyListeners();
    await loadAllStats();
  }

  /// Saves what is another in [plan] than in the plan of [company].
  Future<bool> setPlan(CompanyModel company, CompanyPlan plan) => change(
    (actor) => _service.setPlan(actor: actor, company: company, plan: plan),
    'Could not change the plan.',
  );

  /// Switches features of one company on (true) or off (false), or lets them go along
  /// with all shops (null).
  Future<bool> setFeatures(CompanyModel company, Map<String, bool?> changes) =>
      change(
        (actor) => _service.setFeatures(
          actor: actor,
          company: company,
          changes: changes,
        ),
        'Could not change the features.',
      );

  /// Switches features on or off for all shops. In the log they are called [name].
  Future<bool> setFeaturesForAll(
    Map<String, bool> changes, {
    required String name,
  }) => change(
    (actor) =>
        _service.setFeaturesForAll(actor: actor, changes: changes, name: name),
    'Could not change the features.',
  );

  Future<bool> setStatus(
    CompanyModel company,
    CompanyStatus status, {
    String note = '',
  }) => change(
    (actor) => _service.setStatus(
      actor: actor,
      company: company,
      status: status,
      note: note,
    ),
    'Could not change the company status.',
  );

  /// Changes settings of a company, by their path under `settings`.
  Future<bool> saveSettings(
    CompanyModel company,
    Map<String, Object?> fields, {
    Map<String, Object?> before = const {},
    String? phone,
  }) => change(
    (actor) => _service.saveSettings(
      actor: actor,
      company: company,
      fields: fields,
      before: before,
      phone: phone,
    ),
    'Could not save the settings.',
  );

  /// Something [service] writes for the platform: a message, a note, a switch.
  /// [errorMessage] says why it did not work.
  Future<bool> change(
    Future<void> Function(PlatformActor actor) work,
    String fallback,
  ) => _run(() async => work(await _signed()), fallback);

  /// Whoever acts, as the log names them.
  Future<PlatformActor> _signed() async => PlatformActor(
    uid: _actor!.uid,
    name: _actor!.name,
    email: await _passEmail(),
  );

  /// Something the server does. [errorMessage] says why it did not.
  Future<bool> ask(
    Future<void> Function(PlatformApi api) work, {
    String fallback = 'That did not work. Try again.',
  }) => _run(() => work(api), fallback);

  /// Permanently deletes a company and everything under it. Irreversible.
  Future<bool> eraseCompany(
    CompanyModel company, {
    bool withAccounts = false,
    void Function(Map<String, int> gone)? onProgress,
  }) async {
    final ok = await _run(
      () => api.eraseCompany(
        company.id,
        withAccounts: withAccounts,
        onProgress: onProgress,
      ),
      'Could not delete the company forever.',
    );
    if (ok) _stats.remove(company.id);
    return ok;
  }

  Future<bool> _run(Future<void> Function() action, String fallback) async {
    _errorMessage = null;
    _nobodyAnswered = false;
    try {
      await action();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: fallback);
      _nobodyAnswered =
          e is NoAnswer || e is PlatformException && e.code == 'offline';
      notifyListeners();
      return false;
    }
  }

  /// The last thing was not refused, it only got no answer. Then it is worth
  /// trying again as it is.
  bool get nobodyAnswered => _nobodyAnswered;
  bool _nobodyAnswered = false;

  /// Clears everything on sign-out. The [isSuperAdmin] flag especially must not
  /// survive into the next session.
  void reset() {
    _clearForUserChange();
    _resolvingUid = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Inside a company
  // ---------------------------------------------------------------------------

  /// Goes into [company]: only to look, or with [work] to change things.
  ///
  /// The app shell reads [inspectCompanyId] and boots the ordinary tenant UI
  /// bound to it, which is why the console does not reimplement a single tenant
  /// screen. While only looking, the security rules refuse every write: they ask
  /// for the door that [SuperAdminService.enterCompany] opens for work. So the
  /// door has to be open before the app is, and false says that it is not.
  Future<bool> enterCompany(CompanyModel company, {bool work = false}) async {
    if (!_isSuperAdmin || (work && !mayChange)) return false;
    PlatformDoor? door;
    final ok = await change(
      (actor) async => door = await _service.enterCompany(
        actor: actor,
        company: company,
        work: work,
      ),
      'Could not open the company.',
    );
    if (!ok || !_isSuperAdmin) return false;
    _inspectCompanyId = company.id;
    _inspectCompanyName = company.displayName;
    _working = work;
    _door = door;
    if (work) _watchDoor();
    notifyListeners();
    return true;
  }

  /// Opens the door into the company somebody is in once more.
  Future<bool> openDoorAgain() async {
    final id = _inspectCompanyId;
    if (id == null) return false;
    return enterCompany(
      companyById(id) ??
          CompanyModel(id: id, companyName: _inspectCompanyName ?? ''),
      work: true,
    );
  }

  void _watchDoor() {
    final uid = _actor?.uid;
    if (uid == null || _doorSubscription != null) return;
    _doorSubscription = _service.watchDoor(uid).listen((door) {
      _door = door;
      notifyListeners();
    }, onError: (Object _) => _doorSubscription = null);
  }

  /// The company somebody was in just now. The console opens again on its page,
  /// and not at the beginning.
  String? _cameFrom;

  String? takeCameFrom() {
    final from = _cameFrom;
    _cameFrom = null;
    return from;
  }

  void leaveCompany() {
    final id = _inspectCompanyId;
    if (id == null) return;
    final name = _inspectCompanyName ?? id;
    final worked = _working;
    // Another tab can have gone into another company with it.
    final isOwnDoor = _door?.companyId == id;
    _forgetInside();
    _cameFrom = id;
    unawaited(
      _signed()
          .then(
            (actor) => _service.leaveCompany(
              actor: actor,
              companyId: id,
              companyName: name,
              worked: worked,
              closeDoor: worked && isOwnDoor,
            ),
          )
          // Without internet the door closes by itself.
          .catchError((Object _) {}),
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _countBusy?.cancel();
    _companiesSubscription?.cancel();
    _levelSubscription?.cancel();
    _doorSubscription?.cancel();
    super.dispose();
  }
}
