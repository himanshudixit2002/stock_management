import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/announcement_model.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/platform_news_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/screens/closed/closed_screen.dart';
import 'package:stock_management/screens/help/your_letters.dart';
import 'package:stock_management/screens/home/platform_notices.dart';
import 'package:stock_management/screens/super_admin/platform_claim_card.dart';
import 'package:stock_management/services/platform_api.dart';
import 'package:stock_management/services/platform_news_service.dart';
import 'package:stock_management/services/super_admin_service.dart';

import '../../helpers/plans_count.dart';

// What a shop sees of the people behind the app: closed pages, messages on Home,
// answers on Help, and the way in for the one the platform belongs to.

class _Auth extends ChangeNotifier implements AuthProvider {
  _Auth({this.role = 'admin'});

  final String role;
  bool proved = false;
  int mails = 0;

  @override
  UserModel? get currentUser => UserModel(
    uid: 'u1',
    name: 'Asha',
    email: 'asha@shop.test',
    role: role,
    companyId: 'c1',
    createdAt: DateTime(2026),
  );

  @override
  Future<void> sendProofMail() async => mails++;

  @override
  Future<bool> hasProvedMailbox() async => proved;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends ChangeNotifier implements SettingsProvider {
  _Settings(this.plan);

  @override
  final CompanyPlan plan;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api extends PlatformApi {
  _Api(this.claimable) : super(idToken: () async => 't');

  PlatformClaim claimable;
  int claims = 0;
  bool unreachable = false;

  @override
  Future<PlatformStanding> standing() async {
    if (unreachable) throw const PlatformException('No.', code: 'offline');
    return PlatformStanding(claim: claimable);
  }

  @override
  Future<PlatformStanding> claim() async {
    claims++;
    return const PlatformStanding(admin: true, level: 'full');
  }
}

void main() {
  late FakeFirebaseFirestore db;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
  });

  Future<PlatformNewsProvider> pump(
    WidgetTester tester,
    Widget page, {
    CompanyPlan plan = const CompanyPlan(),
    _Auth? auth,
    SuperAdminProvider? admin,
  }) async {
    final news = PlatformNewsProvider(
      service: PlatformNewsService(firestore: db),
      build: () async => 0,
    )..start();
    addTearDown(news.dispose);
    news.openShop('c1', uid: 'u1');
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth ?? _Auth()),
          ChangeNotifierProvider<SettingsProvider>.value(
            value: _Settings(plan),
          ),
          ChangeNotifierProvider<PlatformNewsProvider>.value(value: news),
          if (admin != null)
            ChangeNotifierProvider<SuperAdminProvider>.value(value: admin),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: SingleChildScrollView(child: page)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return news;
  }

  Future<void> support(Map<String, Object?> says) =>
      db.collection('publicConfig').doc('platform').set({'support': says});

  group('a closed company', () {
    Future<void> closed(
      WidgetTester tester, {
      String note = '',
      VoidCallback? others,
      CompanyStatus status = CompanyStatus.suspended,
    }) => pump(
      tester,
      SizedBox(
        height: 700,
        child: CompanyClosedScreen(
          status: status,
          note: note,
          onSignOut: () {},
          onOtherShops: others,
        ),
      ),
    );

    testWidgets('says why, and how to reach somebody', (tester) async {
      await support({'email': 'help@shop.test', 'phone': '+91 98765 43210'});
      await closed(tester, note: 'The plan is not paid.');
      expect(find.text('Business stopped'), findsOneWidget);
      expect(find.text('The plan is not paid.'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
      expect(find.text('Call'), findsOneWidget);
      expect(find.text('Write an email'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
    });

    testWidgets('without a number there is no WhatsApp', (tester) async {
      await closed(tester);
      expect(find.text('WhatsApp'), findsNothing);
      expect(find.text('Write an email'), findsOneWidget);
      expect(find.text('Open another shop'), findsNothing);
    });

    testWidgets('who has another shop gets there', (tester) async {
      var opened = false;
      await closed(tester, others: () => opened = true);
      await tester.tap(find.text('Open another shop'));
      expect(opened, isTrue);
    });
  });

  group('the whole app is closed', () {
    testWidgets('during a break, with the words of whoever made it', (
      tester,
    ) async {
      await support({'phone': '+919876543210'});
      var out = 0;
      Widget page(String note) => SizedBox(
        height: 700,
        child: PausedScreen(note: note, onSignOut: () => out++),
      );
      await pump(tester, page('Back at 6.'));
      expect(find.text('Back in a moment'), findsOneWidget);
      expect(find.text('Back at 6.'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      expect(out, 1);
      await pump(tester, page(''));
      expect(find.textContaining('Your data is safe'), findsOneWidget);
    });

    testWidgets('for an app that is too old', (tester) async {
      await pump(tester, const SizedBox(height: 700, child: TooOldScreen()));
      expect(find.text('Update the app'), findsOneWidget);
      expect(find.text('Open the Play Store'), findsOneWidget);
      expect(find.text('Write an email'), findsOneWidget);
    });

    testWidgets('and what was open further in is closed', (tester) async {
      final open = ValueNotifier(true);
      await pump(
        tester,
        SizedBox(
          height: 700,
          child: ValueListenableBuilder(
            valueListenable: open,
            builder: (context, isOpen, _) => isOpen
                ? TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: Text('A bill')),
                      ),
                    ),
                    child: const Text('Home'),
                  )
                : PausedScreen(note: '', onSignOut: () {}),
          ),
        ),
      );
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(find.text('A bill'), findsOneWidget);
      open.value = false;
      await tester.pumpAndSettle();
      expect(find.text('A bill'), findsNothing);
      expect(find.text('Back in a moment'), findsOneWidget);
    });

    for (final (width, text) in [(320.0, 1.0), (360.0, 2.0), (1920.0, 1.0)]) {
      testWidgets('it fits, $width wide with letters x$text', (tester) async {
        tester.view.physicalSize = Size(width, 640);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await support({'phone': '+919876543210'});
        for (final page in [
          PausedScreen(note: 'Long words. ' * 20, onSignOut: () {}),
          const TooOldScreen(),
          CompanyClosedScreen(
            status: CompanyStatus.suspended,
            note: 'Long words. ' * 20,
            onSignOut: () {},
            onOtherShops: () {},
          ),
        ]) {
          await pump(tester, SizedBox(height: 640, child: page));
          expect(tester.takeException(), isNull);
        }
      });
    }
  });

  group('notices on Home', () {
    testWidgets('mostly there is nothing, and that takes no room', (
      tester,
    ) async {
      await pump(tester, const PlatformNotices());
      expect(tester.getSize(find.byType(PlatformNotices)).height, 0);
    });

    testWidgets('a message can be put away', (tester) async {
      await db
          .collection('announcements')
          .add(
            Announcement(
              id: '',
              title: 'Closed on Sunday',
              text: 'We repair things.',
              createdAt: DateTime(2026),
            ).toMap(),
          );
      await pump(tester, const PlatformNotices());
      expect(find.text('Closed on Sunday'), findsOneWidget);
      await tester.tap(find.byTooltip('Close this message'));
      await tester.pump();
      expect(find.text('Closed on Sunday'), findsNothing);
    });

    testWidgets('an owner hears of the plan, a helper does not', (
      tester,
    ) async {
      const plan = CompanyPlan(status: PlanStatus.pastDue);
      // Not while everything is free: there is nothing to pay.
      await pump(tester, const PlatformNotices(), plan: plan);
      expect(find.text('Your plan is not paid'), findsNothing);

      await db.doc('publicConfig/platform').set({'freeForAll': false});
      addTearDown(() => PlanCatalog.freeForAll = true);
      await pump(tester, const PlatformNotices(), plan: plan);
      expect(find.text('Your plan is not paid'), findsOneWidget);
      await pump(
        tester,
        const PlatformNotices(),
        plan: plan,
        auth: _Auth(role: 'staff'),
      );
      expect(find.text('Your plan is not paid'), findsNothing);
    });
  });

  group('what is said about a plan', () {
    plansCount();
    final today = DateTime(2026, 12, 26, 10);
    String? title(CompanyPlan plan) =>
        PlatformNotices.aboutPlan(plan, now: today)?.title;
    CompanyPlan trial(DateTime ends) =>
        CompanyPlan(trialEndsAt: ends, afterPlanId: PlanCatalog.starterId);

    test('nothing while all is well', () {
      expect(title(const CompanyPlan()), isNull);
    });

    test('a week before the end of a trial, and on its last day', () {
      // These days are in the future of whoever runs the test, or the trial
      // would be over.
      final soon = DateTime.now().add(const Duration(days: 3));
      final later = DateTime.now().add(const Duration(days: 30));
      expect(
        PlatformNotices.aboutPlan(trial(soon))?.title,
        startsWith('Your trial ends on'),
      );
      expect(
        PlatformNotices.aboutPlan(trial(soon))?.text,
        contains('After that you have Starter.'),
      );
      expect(PlatformNotices.aboutPlan(trial(later)), isNull);
    });

    test('when it is over, for a week', () {
      final now = DateTime.now();
      expect(
        PlatformNotices.aboutPlan(
          trial(now.subtract(const Duration(days: 2))),
        )?.text,
        startsWith('You have Starter now.'),
      );
      expect(
        PlatformNotices.aboutPlan(
          trial(now.subtract(const Duration(days: 20))),
        ),
        isNull,
      );
    });

    test('a cancelled plan names the one that counts now', () {
      final said = PlatformNotices.aboutPlan(
        const CompanyPlan(
          status: PlanStatus.cancelled,
          afterPlanId: PlanCatalog.starterId,
        ),
      );
      expect(said?.title, 'Your plan was cancelled');
      expect(said?.text, contains('You have Starter now.'));
    });
  });

  testWidgets('an answer waits on Home, and is read on Help', (tester) async {
    await db
        .collection('companies')
        .doc('c1')
        .collection('feedback')
        .doc('f1')
        .set({
          'userId': 'u1',
          'message': 'The printer cuts a line.',
          'createdAt': Timestamp.fromDate(DateTime(2026, 12)),
          'state': 'done',
          'reply': 'Fixed in 1.0.48.',
          'repliedAt': Timestamp.fromDate(DateTime(2026, 12, 2)),
        });
    final news = await pump(tester, const PlatformNotices());
    expect(find.text('We answered you'), findsOneWidget);

    await tester.pumpWidget(
      ChangeNotifierProvider<PlatformNewsProvider>.value(
        value: news,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: SingleChildScrollView(child: YourLetters()),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('The printer cuts a line.'), findsOneWidget);
    expect(find.text('Fixed in 1.0.48.'), findsOneWidget);
    expect(find.text('Answered'), findsOneWidget);
    // Read now, so Home says nothing any more.
    expect(news.newAnswers, 0);
  });

  group('the way in for whom the platform belongs to', () {
    late _Api api;

    Future<_Auth> card(WidgetTester tester, PlatformClaim claim) async {
      api = _Api(claim);
      final admin = SuperAdminProvider(
        service: SuperAdminService(firestore: db),
        api: api,
      );
      await admin.resolveSuperAdmin('u1');
      final auth = _Auth();
      await pump(tester, const PlatformClaimCard(), auth: auth, admin: admin);
      await tester.pump(const Duration(milliseconds: 100));
      return auth;
    }

    testWidgets('everybody else sees nothing', (tester) async {
      await card(tester, PlatformClaim.no);
      expect(find.text('You run this platform'), findsNothing);
      expect(tester.getSize(find.byType(PlatformClaimCard)).height, 0);
    });

    testWidgets('one press, for a mailbox that is proved', (tester) async {
      await card(tester, PlatformClaim.ready);
      await db.collection('superAdmins').doc('u1').set({'level': 'full'});
      await tester.tap(find.text('Open super admin'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(api.claims, 1);
      final admin = Provider.of<SuperAdminProvider>(
        tester.element(find.byType(PlatformClaimCard)),
        listen: false,
      );
      expect(admin.isSuperAdmin, isTrue);
      expect(admin.mayChange, isTrue);
    });

    testWidgets('else a mail first, and nothing before its link was pressed', (
      tester,
    ) async {
      final auth = await card(tester, PlatformClaim.verify);
      expect(find.text('Open super admin'), findsNothing);
      await tester.tap(find.text('Send the mail'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(auth.mails, 1);

      await tester.tap(find.text('I pressed the link'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(api.claims, 0);
      expect(find.textContaining('Not yet.'), findsOneWidget);

      auth.proved = true;
      await tester.tap(find.text('I pressed the link'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(api.claims, 1);
      // Lets the message go.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('without the server nothing is said', (tester) async {
      api = _Api(PlatformClaim.ready)..unreachable = true;
      final admin = SuperAdminProvider(
        service: SuperAdminService(firestore: db),
        api: api,
      );
      await pump(tester, const PlatformClaimCard(), admin: admin);
      expect(find.text('You run this platform'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
