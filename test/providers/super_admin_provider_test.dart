import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/models/platform_config_model.dart';
import 'package:stock_management/models/platform_person_model.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/services/platform_api.dart';
import 'package:stock_management/services/super_admin_service.dart';

import '../screens/super_admin/console_app.dart' show PretendStore;

/// Answers from a fixed allowlist, and records every uid it was asked about.
class _FakeService extends SuperAdminService {
  _FakeService(this.superAdmins);

  final Set<String> superAdmins;
  final List<String> asked = [];

  /// Per-company counts this fake will report.
  Map<String, CompanyStats> stats = const {};
  final List<String> statsAsked = [];

  @override
  Future<String?> levelOf(String uid) async {
    asked.add(uid);
    return superAdmins.contains(uid) ? 'full' : null;
  }

  @override
  Future<CompanyStats> companyStats(String companyId) async {
    statsAsked.add(companyId);
    return stats[companyId] ?? CompanyStats.empty;
  }
}

/// The list of companies fails once, as without internet, and then loads.
class _LateCompaniesService extends SuperAdminService {
  int asked = 0;

  @override
  Future<String?> levelOf(String uid) async => 'full';

  @override
  Stream<String?> watchLevel(String uid) => const Stream.empty();

  @override
  Stream<List<CompanyModel>> watchCompanies() =>
      ++asked == 1 ? Stream.error(Exception('unavailable')) : Stream.value([]);
}

/// Always throws, to check an unresolvable check still settles.
class _BrokenService extends SuperAdminService {
  @override
  Future<String?> levelOf(String uid) async => throw Exception('offline');
}

void main() {
  test('a list of companies that failed can be asked for again', () async {
    final service = _LateCompaniesService();
    final provider = SuperAdminProvider(service: service);
    await provider.resolveSuperAdmin('root');
    expect(provider.isLoading, isTrue);
    provider.startWatching();
    await pumpEventQueue();
    expect(provider.companiesError, isNotNull);
    // Not here is not the same as none.
    expect(provider.companiesKnown, isFalse);
    expect(provider.isLoading, isFalse);

    // What goes wrong or right beside it says nothing about the list.
    await provider.ask((_) async {});
    expect(provider.companiesError, isNotNull);
    await provider.ask((_) async => throw Exception('No such email.'));
    expect(provider.errorMessage, 'No such email.');

    provider.startWatching();
    await pumpEventQueue();
    expect(service.asked, 2);
    expect(provider.companiesError, isNull);
    expect(provider.companiesKnown, isTrue);
    expect(provider.errorMessage, 'No such email.');
    expect(provider.isLoading, isFalse);
  });

  group('SuperAdminProvider.resolveSuperAdmin', () {
    test('resolves true for a super admin', () async {
      final provider = SuperAdminProvider(service: _FakeService({'root'}));
      await provider.resolveSuperAdmin('root');
      expect(provider.isResolvedFor('root'), isTrue);
      expect(provider.isSuperAdmin, isTrue);
    });

    test('resolves false for a normal user', () async {
      final provider = SuperAdminProvider(service: _FakeService({'root'}));
      await provider.resolveSuperAdmin('normal');
      expect(provider.isResolvedFor('normal'), isTrue);
      expect(provider.isSuperAdmin, isFalse);
    });

    test('a second user does NOT inherit the first ones answer', () async {
      // The reported bug: signing in as another user opened the super admin
      // dashboard instead of their inventory, because the answer was cached
      // without reference to who it was for.
      final provider = SuperAdminProvider(service: _FakeService({'root'}));
      await provider.resolveSuperAdmin('root');
      expect(provider.isSuperAdmin, isTrue);

      await provider.resolveSuperAdmin('normal');
      expect(
        provider.isSuperAdmin,
        isFalse,
        reason: 'a normal user must never be routed to the dashboard',
      );
      expect(provider.isResolvedFor('normal'), isTrue);
    });

    test('a previous users answer is not reported as resolved', () async {
      final provider = SuperAdminProvider(service: _FakeService({'root'}));
      await provider.resolveSuperAdmin('root');
      // Routing asks about the user who is signed in NOW.
      expect(provider.isResolvedFor('normal'), isFalse);
    });

    test('going back to a super admin resolves true again', () async {
      final provider = SuperAdminProvider(service: _FakeService({'root'}));
      await provider.resolveSuperAdmin('root');
      await provider.resolveSuperAdmin('normal');
      await provider.resolveSuperAdmin('root');
      expect(provider.isSuperAdmin, isTrue);
    });

    test('does not re-ask for a uid it already answered', () async {
      final service = _FakeService({'root'});
      final provider = SuperAdminProvider(service: service);
      await provider.resolveSuperAdmin('root');
      await provider.resolveSuperAdmin('root');
      await provider.resolveSuperAdmin('root');
      expect(service.asked, ['root']);
    });

    test('ignores an empty uid', () async {
      final service = _FakeService({'root'});
      final provider = SuperAdminProvider(service: service);
      await provider.resolveSuperAdmin('');
      expect(service.asked, isEmpty);
      expect(provider.isResolvedFor(''), isFalse);
    });

    test('a failing check settles as not-a-super-admin', () async {
      // Must never leave routing stuck on the spinner.
      final provider = SuperAdminProvider(service: _BrokenService());
      await provider.resolveSuperAdmin('someone');
      expect(provider.isResolvedFor('someone'), isTrue);
      expect(provider.isSuperAdmin, isFalse);
    });

    test('reset clears the answer so the next session re-checks', () async {
      final provider = SuperAdminProvider(service: _FakeService({'root'}));
      await provider.resolveSuperAdmin('root');
      provider.reset();
      expect(provider.isSuperAdmin, isFalse);
      expect(provider.isResolvedFor('root'), isFalse);
    });

    test(
      'switching users clears companies loaded for the previous one',
      () async {
        final provider = SuperAdminProvider(service: _FakeService({'root'}));
        await provider.resolveSuperAdmin('root');
        await provider.resolveSuperAdmin('normal');
        expect(provider.companies, isEmpty);
        expect(provider.statsFor('anything'), isNull);
      },
    );
  });

  group('totalsAcrossCompanies', () {
    test('is zero before any counts have loaded', () {
      final provider = SuperAdminProvider(service: _FakeService({}));
      expect(provider.totalsAcrossCompanies.products, 0);
      expect(provider.statsLoadedCount, 0);
    });

    test('sums every loaded company', () async {
      final service = _FakeService({})
        ..stats = {
          'a': const CompanyStats(
            users: 2,
            products: 10,
            invoices: 3,
            salesOrders: 1,
            purchaseOrders: 4,
          ),
          'b': const CompanyStats(
            users: 5,
            products: 7,
            invoices: 2,
            salesOrders: 6,
            purchaseOrders: 0,
          ),
        };
      final provider = SuperAdminProvider(service: service);
      await provider.loadStats('a');
      await provider.loadStats('b');

      final totals = provider.totalsAcrossCompanies;
      expect(totals.users, 7);
      expect(totals.products, 17);
      expect(totals.invoices, 5);
      expect(totals.salesOrders, 7);
      expect(totals.purchaseOrders, 4);
      expect(provider.statsLoadedCount, 2);
    });

    test('counts each company once however often it is requested', () async {
      final service = _FakeService({})
        ..stats = {'a': const CompanyStats(products: 10)};
      final provider = SuperAdminProvider(service: service);
      await provider.loadStats('a');
      await provider.loadStats('a');
      await provider.loadStats('a');

      // statsLoadedCount feeds the "n of m loaded" caveat on the totals card,
      // so double counting would misreport how complete the figure is.
      expect(service.statsAsked, ['a']);
      expect(provider.statsLoadedCount, 1);
      expect(provider.totalsAcrossCompanies.products, 10);
    });

    test('a failed count still marks the company as covered', () async {
      // Otherwise the card would claim to be waiting on it forever.
      final provider = SuperAdminProvider(service: _ThrowingStatsService());
      await provider.loadStats('a');
      expect(provider.statsLoadedCount, 1);
      expect(provider.totalsAcrossCompanies.products, 0);
    });
  });

  group('SuperAdminProvider inside a company', () {
    final company = CompanyModel.fromMap({'companyName': 'Acme'}, 'c1');

    Future<(SuperAdminProvider, FakeFirebaseFirestore)> admin(
      String level,
    ) async {
      final db = FakeFirebaseFirestore();
      await db.collection('superAdmins').doc('root').set({'level': level});
      final provider = SuperAdminProvider(
        service: SuperAdminService(firestore: db),
      );
      await provider.resolveSuperAdmin('root');
      return (provider, db);
    }

    test('going in and out again', () async {
      final (provider, _) = await admin('full');
      expect(provider.isInspecting, isFalse);
      expect(await provider.enterCompany(company), isTrue);
      expect(provider.isInspecting, isTrue);
      expect(provider.isWorkingInside, isFalse);
      expect(provider.inspectCompanyId, 'c1');
      expect(provider.inspectCompanyName, 'Acme');

      provider.leaveCompany();
      expect(provider.isInspecting, isFalse);
      expect(provider.inspectCompanyId, isNull);
      // The console opens on the page of that company, and only once.
      expect(provider.takeCameFrom(), 'c1');
      expect(provider.takeCameFrom(), isNull);
    });

    test('a normal user cannot go in', () async {
      // app.dart routes on this flag, so a non-admin must never be able to set
      // it and boot the shell into somebody else's shop.
      final provider = SuperAdminProvider(service: _FakeService(const {}));
      await provider.resolveSuperAdmin('normal');
      expect(await provider.enterCompany(company), isFalse);
      expect(provider.isInspecting, isFalse);
    });

    test('whoever may only look does not work inside', () async {
      final (provider, db) = await admin('look');
      expect(provider.isSuperAdmin, isTrue);
      expect(provider.mayChange, isFalse);
      expect(await provider.enterCompany(company, work: true), isFalse);
      expect(provider.isInspecting, isFalse);
      expect((await db.collection('platformDoors').get()).docs, isEmpty);
      expect(await provider.enterCompany(company), isTrue);
    });

    test('a door that did not open lets nobody in', () async {
      // Nothing answers this service, so the batch throws.
      final provider = SuperAdminProvider(service: _FakeService({'root'}));
      await provider.resolveSuperAdmin('root');
      expect(await provider.enterCompany(company, work: true), isFalse);
      expect(provider.isInspecting, isFalse);
      expect(provider.errorMessage, isNotNull);
    });

    test('signing out leaves the company', () async {
      final (provider, _) = await admin('full');
      await provider.enterCompany(company, work: true);
      provider.reset();
      expect(provider.isInspecting, isFalse);
      expect(provider.isWorkingInside, isFalse);
      expect(provider.isSuperAdmin, isFalse);
      expect(provider.mayChange, isFalse);
      expect(provider.takeCameFrom(), isNull);
    });
  });

  group('the door into a company', () {
    late PretendStore db;
    late SuperAdminProvider provider;
    final company = CompanyModel.fromMap({'companyName': 'Acme'}, 'c1');

    DocumentReference<Map<String, dynamic>> door() =>
        db.collection('platformDoors').doc('root');

    setUp(() async {
      db = PretendStore();
      await db.collection('superAdmins').doc('root').set({'level': 'full'});
      provider = SuperAdminProvider(service: SuperAdminService(firestore: db));
      await provider.resolveSuperAdmin('root');
      expect(await provider.enterCompany(company, work: true), isTrue);
      await pumpEventQueue();
    });

    Future<void> openFor(String id, Duration time) async {
      await door().set({
        'companyId': id,
        'until': Timestamp.fromDate(DateTime.now().add(time)),
      });
      await pumpEventQueue();
    }

    test('is open until it says, and closes behind one', () async {
      expect(provider.doorOpenUntil, isNotNull);
      provider.leaveCompany();
      await pumpEventQueue();
      expect((await door().get()).exists, isFalse);
    });

    test('that leads into another company by now stays open', () async {
      // Somebody went into it from another tab.
      await openFor('c2', const Duration(hours: 1));
      expect(provider.isWorkingInside, isTrue);
      expect(provider.doorOpenUntil, isNull);
      expect(provider.door?.companyId, 'c2');
      provider.leaveCompany();
      await pumpEventQueue();
      expect((await door().get()).data()?['companyId'], 'c2');
    });

    test('whose time is over can be opened again', () async {
      await openFor('c1', const Duration(minutes: -1));
      expect(provider.doorOpenUntil, isNull);
      expect(await provider.openDoorAgain(), isTrue);
      expect(provider.doorOpenUntil?.isAfter(DateTime.now()), isTrue);
      expect(provider.inspectCompanyName, 'Acme');
      expect((await door().get()).data()?['companyId'], 'c1');
    });
  });

  group('what somebody may do', () {
    test('changes while the console is open', () async {
      final db = PretendStore();
      final mine = db.collection('superAdmins').doc('root');
      await mine.set({'level': 'full'});
      await db.collection('companies').doc('c1').set({'companyName': 'Acme'});
      final provider = SuperAdminProvider(
        service: SuperAdminService(firestore: db),
      );
      await provider.resolveSuperAdmin('root');
      provider.startWatching();
      await pumpEventQueue();
      expect(provider.mayChange, isTrue);

      await mine.update({'level': 'look'});
      await pumpEventQueue();
      expect(provider.isSuperAdmin, isTrue);
      expect(provider.mayChange, isFalse);
      expect(await provider.enterCompany(provider.companies.single), isTrue);

      await mine.delete();
      await pumpEventQueue();
      expect(provider.isSuperAdmin, isFalse);
      expect(provider.isInspecting, isFalse);
      expect(provider.companies, isEmpty);
      expect(provider.wasSuperAdmin('root'), isFalse);
      // Nobody asks again who this is: that is known.
      expect(provider.isResolvedFor('root'), isTrue);
    });
  });

  group('what is written', () {
    late PretendStore db;
    late SuperAdminProvider provider;
    String mail = '';

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = PretendStore();
      mail = 'root@pass.test';
      await db.collection('superAdmins').doc('root').set({'level': 'full'});
      provider = SuperAdminProvider(
        service: SuperAdminService(firestore: db),
        passEmail: () async => mail,
      );
      await provider.resolveSuperAdmin('root');
    });

    Future<Map<String, dynamic>> doc(String path) async =>
        (await db.doc(path).get()).data() ?? const {};

    Future<Map<String, dynamic>> lastLine() async =>
        (await db.collection('platformAuditLogs').get()).docs.last.data();

    test('is signed as the pass says, or only with the id', () async {
      final company = CompanyModel.fromMap({'companyName': 'Acme'}, 'c1');
      await provider.enterCompany(company);
      var line = await lastLine();
      expect(line['actorUid'], 'root');
      expect(line['actorEmail'], 'root@pass.test');

      mail = '';
      provider.leaveCompany();
      await pumpEventQueue();
      line = await lastLine();
      expect(line['action'], 'inspect.exit');
      expect(line, isNot(contains('actorEmail')));
    });

    test('of a plan is only what was changed', () async {
      await db.doc('companies/c1').set({
        'companyName': 'Acme',
        'plan': {
          'planId': 'pro',
          'status': 'active',
          'note': 'Old friend',
          'limitOverrides': {'products': 10, 'users': 3},
        },
      });
      final company = CompanyModel.fromMap(await doc('companies/c1'), 'c1');
      // Meanwhile somebody opens a feature, and gives them more bills.
      await db.doc('companies/c1').update({
        'plan.featureOverrides.aiAssistant': true,
        'plan.limitOverrides.invoices': 900,
      });

      await provider.setPlan(
        company,
        company.plan.copyWith(
          note: 'Pays in cash',
          limitOverrides: const {'users': 5},
        ),
      );
      final plan = (await doc('companies/c1'))['plan'] as Map;
      expect(plan['planId'], 'pro');
      expect(plan['note'], 'Pays in cash');
      expect(plan['limitOverrides'], {'users': 5, 'invoices': 900});
      expect(plan['featureOverrides'], {'aiAssistant': true});
      final line = await lastLine();
      expect(line['before'], {
        'plan.note': 'Old friend',
        'plan.limitOverrides.products': 10,
        'plan.limitOverrides.users': 3,
      });
      expect(line['after'], {
        'plan.note': 'Pays in cash',
        'plan.limitOverrides.products': null,
        'plan.limitOverrides.users': 5,
      });
    });

    test(
      'of the settings and the AI limits too, and nothing for nothing',
      () async {
        const before = PlatformConfig(), limits = AiLimits(personRupees: 300);
        // In another tab the app is closed for everybody, and the AI switched off.
        await db.doc('publicConfig/platform').set({
          'pause': {'on': true, 'note': 'Back at 6'},
        });
        await db.doc('platformConfig/ai').set({
          'on': false,
          'personRupees': 300,
        });

        await provider.change(
          (actor) => provider.service.saveConfig(
            actor: actor,
            before: before,
            after: before.copyWith(supportPhone: '+91 90000 00000'),
          ),
          '',
        );
        final config = await doc('publicConfig/platform');
        expect(config['pause'], {'on': true, 'note': 'Back at 6'});
        expect(config['support'], {'phone': '+91 90000 00000'});
        expect((await lastLine())['after'], {
          'support.phone': '+91 90000 00000',
        });

        await provider.change(
          (actor) => provider.service.saveAiLimits(
            actor: actor,
            before: limits,
            after: const AiLimits(deviceRupees: 50),
          ),
          '',
        );
        final ai = await doc('platformConfig/ai');
        expect(ai['on'], isFalse);
        expect(ai['deviceRupees'], 50);
        // Empty is as usual, and stands there as nothing.
        expect(ai['personRupees'], isNull);

        final lines = (await db.collection('platformAuditLogs').get()).docs;
        await provider.change(
          (actor) => provider.service.saveConfig(
            actor: actor,
            before: before,
            after: before.copyWith(),
          ),
          '',
        );
        expect(
          (await db.collection('platformAuditLogs').get()).docs,
          hasLength(lines.length),
        );
      },
    );

    test('a phone goes away when it is emptied, and else stays', () async {
      await db.doc('companies/c1').set({'companyName': 'Acme', 'phone': '1'});
      final company = CompanyModel.fromMap(await doc('companies/c1'), 'c1');
      await provider.saveSettings(company, {'billing.taxId': 'X'});
      expect((await doc('companies/c1'))['phone'], '1');
      await provider.saveSettings(company, const {}, phone: '');
      expect((await doc('companies/c1'))['phone'], '');
    });

    testWidgets('and without an answer nobody waits for ever', (tester) async {
      db.silent = true;
      final company = CompanyModel.fromMap({'companyName': 'Acme'}, 'c1');
      bool? done;
      provider.setStatus(company, CompanyStatus.suspended).then((ok) {
        done = ok;
      });
      await tester.pump(const Duration(seconds: 15));
      expect(done, isNull);
      await tester.pump(const Duration(seconds: 10));
      expect(done, isFalse);
      expect(provider.errorMessage, contains('Check the internet'));
      expect(provider.nobodyAnswered, isTrue);

      // A no is something else.
      await provider.ask((_) async => throw const PlatformException('No.'));
      expect(provider.nobodyAnswered, isFalse);
    });
  });

  test('a record is known by where it lies, whatever stands in it', () async {
    final db = PretendStore();
    await db.doc('users/u1').set({'id': 'root', 'uid': 'root', 'name': 'Asha'});
    final people = await SuperAdminService(firestore: db).watchPeople().first;
    expect(people.single['id'], 'u1');
    expect(PlatformPerson(uid: 'u1', record: people.single).uid, 'u1');
  });

  group('SuperAdminProvider refreshing counts', () {
    test('loadStats does not re-fetch a company it already has', () async {
      final service = _CountingStatsService();
      final provider = SuperAdminProvider(service: service);
      await provider.loadStats('a');
      await provider.loadStats('a');
      expect(service.calls['a'], 1);
    });

    test('reloadAllStats actually re-fetches', () async {
      // The console's refresh buttons sit on top of this. Built on loadAllStats
      // they were silent no-ops after the first load, because loadStats returns
      // early for anything already cached.
      final service = _CountingStatsService();
      final provider = SuperAdminProvider(service: service);
      await provider.resolveSuperAdmin('root');
      await provider.loadStats('a');
      expect(service.calls['a'], 1);

      await provider.reloadAllStats();
      await provider.loadStats('a');
      expect(service.calls['a'], 2);
    });

    test('a company that made something is counted again, once', () {
      fakeAsync((time) {
        final service = _CountingStatsService();
        final provider = SuperAdminProvider(service: service)
          ..showsConsole(true);
        CompanyModel shop(String id, int bills) => CompanyModel.fromMap({
          'counts': {'invoices': bills},
        }, id);
        provider.resolveSuperAdmin('root');
        time.flushMicrotasks();
        provider.startWatching();
        service.companies.add([shop('a', 1), shop('b', 1)]);
        time.flushMicrotasks();
        provider
          ..loadStats('a')
          ..loadStats('b');
        time.flushMicrotasks();
        expect(service.calls, {'a': 1, 'b': 1});

        // Three bills in a row at one counter.
        for (var bills = 2; bills < 5; bills++) {
          service.companies.add([shop('a', bills), shop('b', 1)]);
          time.elapse(const Duration(seconds: 2));
        }
        expect(service.calls, {'a': 1, 'b': 1}, reason: 'not at each of them');
        time.elapse(SuperAdminProvider.countPause);
        expect(service.calls, {'a': 2, 'b': 1});
        time.elapse(const Duration(hours: 1));
        expect(service.calls, {'a': 2, 'b': 1});

        // Behind the shop somebody looks into, nobody reads these numbers.
        provider.showsConsole(false);
        service.companies.add([shop('a', 9), shop('b', 1)]);
        time.elapse(const Duration(hours: 1));
        expect(service.calls, {'a': 2, 'b': 1});
        provider.showsConsole(true);
        time.elapse(SuperAdminProvider.countPause);
        expect(service.calls, {'a': 3, 'b': 1});
        provider.dispose();
      });
    });

    test('a failed count is reported as unknown, not as zero', () async {
      // Storing CompanyStats.empty made an unreadable workspace look like an
      // empty one — the same class of bug as the denied user count reading 0.
      final provider = SuperAdminProvider(service: _ThrowingStatsService());
      await provider.loadStats('a');
      expect(provider.statsFailedFor('a'), isTrue);
      expect(provider.statsFailedFor('b'), isFalse);
    });

    test('a successful count carries no failure marker', () async {
      final provider = SuperAdminProvider(service: _CountingStatsService());
      await provider.loadStats('a');
      expect(provider.statsFailedFor('a'), isFalse);
    });
  });
}

/// Counts how many times each company's stats were fetched.
class _CountingStatsService extends SuperAdminService {
  final Map<String, int> calls = {};
  final companies = StreamController<List<CompanyModel>>();

  @override
  Stream<String?> watchLevel(String uid) => const Stream.empty();

  @override
  Stream<List<CompanyModel>> watchCompanies() => companies.stream;

  @override
  Future<String?> levelOf(String uid) async => 'full';

  @override
  Future<CompanyStats> companyStats(String companyId) async {
    calls[companyId] = (calls[companyId] ?? 0) + 1;
    return const CompanyStats(products: 3);
  }
}

/// Fails every count lookup.
class _ThrowingStatsService extends SuperAdminService {
  @override
  Future<String?> levelOf(String uid) async => 'full';

  @override
  Future<CompanyStats> companyStats(String companyId) async =>
      throw Exception('denied');
}
