import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/platform_config_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/platform_news_provider.dart';
import 'package:stock_management/screens/auth/opened_link.dart';
import 'package:stock_management/screens/auth/register_screen.dart';
import 'package:stock_management/screens/auth/widgets/shop_front.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/services/invitation_service.dart';
import 'package:stock_management/services/platform_news_service.dart';
import 'package:stock_management/utils/signup_defaults.dart';

import '../helpers/firebase_test_setup.dart';

class _RecordingAuthProvider extends AuthProvider {
  String? name;
  String? email;
  String? password;
  String? companyName;
  String? phone;
  String? invitation;

  @override
  Future<bool> register({
    required String name,
    required String email,
    required String password,
    required String companyName,
    required String phone,
    String invitation = '',
  }) async {
    this.invitation = invitation;
    this.name = name;
    this.email = email;
    this.password = password;
    this.companyName = companyName;
    this.phone = phone;
    return false;
  }
}

void main() {
  setUpAll(setupFirebaseForTests);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpRegister(
    WidgetTester tester,
    _RecordingAuthProvider auth, {
    Size size = const Size(390, 844),
    PlatformNewsProvider? platform,
    FakeFirebaseFirestore? invitations,
    double letters = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          if (platform != null)
            ChangeNotifierProvider<PlatformNewsProvider>.value(value: platform),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(letters)),
            child: child!,
          ),
          home: RegisterScreen(
            key: UniqueKey(),
            invitations: InvitationService(
              firestore: invitations ?? FakeFirebaseFirestore(),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// A platform on which anybody may sign up.
  Future<PlatformNewsProvider> open({bool free = true}) async {
    final db = FakeFirebaseFirestore();
    await db.doc('publicConfig/platform').set({
      'signups': {'byInvitation': false},
      'freeForAll': free,
    });
    final platform = PlatformNewsProvider(
      service: PlatformNewsService(firestore: db),
      build: () async => 0,
    )..start();
    addTearDown(platform.dispose);
    addTearDown(() => PlanCatalog.freeForAll = true);
    return platform;
  }

  testWidgets('nobody new while the platform takes no shops', (tester) async {
    final db = FakeFirebaseFirestore();
    final says = db.collection('publicConfig').doc('platform');
    await says.set({
      'signups': {'open': false, 'note': 'Back in May.'},
    });
    final platform = PlatformNewsProvider(
      service: PlatformNewsService(firestore: db),
      build: () async => 0,
    )..start();
    addTearDown(platform.dispose);
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(1440, 900),
    ]) {
      await pumpRegister(
        tester,
        _RecordingAuthProvider(),
        size: size,
        platform: platform,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('No new shops now'), findsOneWidget);
      expect(find.text('Back in May.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      // Whoever has an account, or a key, still gets in.
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Use your key'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    // It opens again while they look at it.
    await says.set({
      'signups': {'open': true, 'byInvitation': false},
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('No new shops now'), findsNothing);
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('signup only requires email and password', (tester) async {
    final auth = _RecordingAuthProvider();
    await pumpRegister(tester, auth, platform: await open());

    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Shop name (optional)'), findsOneWidget);
    expect(find.text('Confirm password'), findsNothing);
    expect(find.text('Phone number'), findsNothing);
    expect(find.text('Full name'), findsNothing);
    expect(find.text('All fields are required.'), findsNothing);

    await tester.tap(find.widgetWithText(ShimmerButton, 'Open my shop'));
    await tester.pump();

    expect(find.text('Write your email'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
    expect(find.text('Company name is required'), findsNothing);
    expect(auth.email, isNull);
  });

  testWidgets('email and password alone can create an account', (tester) async {
    final auth = _RecordingAuthProvider();
    await pumpRegister(tester, auth, platform: await open());

    await tester.enterText(find.byType(TextField).at(1), 'priya@shop.com');
    await tester.enterText(find.byType(TextField).at(2), 'secret1');
    await tester.tap(find.widgetWithText(ShimmerButton, 'Open my shop'));
    await tester.pump();

    expect(auth.email, 'priya@shop.com');
    expect(auth.password, 'secret1');
    expect(auth.companyName, kDefaultSignupCompanyName);
    expect(auth.name, 'priya');
    expect(auth.phone, '');
  });

  testWidgets('the name is painted on the board while it is typed', (
    tester,
  ) async {
    await pumpRegister(
      tester,
      _RecordingAuthProvider(),
      platform: await open(),
    );
    Finder onBoard(String name) =>
        find.descendant(of: find.byType(ShopBoard), matching: find.text(name));
    expect(onBoard('SmartShelfKart'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'Gupta Store');
    await tester.pump();
    expect(onBoard('Gupta Store'), findsOneWidget);
  });

  testWidgets('a name typed on the website is not asked for again', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      kPendingShopNameKey: 'Sharma Kirana',
    });
    final auth = _RecordingAuthProvider();
    await pumpRegister(tester, auth, platform: await open());

    await tester.enterText(find.byType(TextField).at(1), 'priya@shop.com');
    await tester.enterText(find.byType(TextField).at(2), 'secret1');
    await tester.tap(find.widgetWithText(ShimmerButton, 'Open my shop'));
    await tester.pump();
    expect(auth.companyName, 'Sharma Kirana');
  });

  testWidgets('a short phone shows the button without scrolling', (
    tester,
  ) async {
    await pumpRegister(
      tester,
      _RecordingAuthProvider(),
      size: const Size(360, 640),
      platform: await open(),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Free, with every feature'), findsOneWidget);
    final button = tester.getRect(
      find.widgetWithText(ShimmerButton, 'Open my shop'),
    );
    expect(button.bottom, lessThanOrEqualTo(640));
    expect(tester.takeException(), isNull);
  });

  group('by invitation', () {
    late FakeFirebaseFirestore db;

    setUp(() async {
      db = FakeFirebaseFirestore();
      await db.doc('invitations/KX7M2QPA').set({
        'name': 'Sharma Kirana',
        'places': 1,
        'used': 0,
        'until': null,
        'stopped': false,
      });
    });
    tearDown(() => OpenedLink.begin(Uri()));

    /// The only field of the first step.
    final code = find.byType(TextField);

    testWidgets('comes first, before anybody has said anything', (
      tester,
    ) async {
      await pumpRegister(tester, _RecordingAuthProvider(), invitations: db);
      expect(find.textContaining('come in by invitation now'), findsOneWidget);
      expect(find.textContaining('free for everyone'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      // Whoever has none can ask, and who belongs elsewhere finds the way.
      expect(find.text('Write an email'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Use your key'), findsOneWidget);
    });

    testWidgets('a whole code is looked at by itself, and goes along', (
      tester,
    ) async {
      final auth = _RecordingAuthProvider();
      await pumpRegister(tester, auth, invitations: db);
      await tester.enterText(code, 'kx7m 2qpa');
      await tester.pumpAndSettle();
      expect(find.text('Invitation for Sharma Kirana'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(1), 'priya@shop.com');
      await tester.enterText(find.byType(TextField).at(2), 'secret1');
      await tester.tap(find.widgetWithText(ShimmerButton, 'Open my shop'));
      await tester.pumpAndSettle();
      expect(auth.invitation, 'KX7M2QPA');
      expect(auth.email, 'priya@shop.com');
      // The name on it hangs over the door, and nobody types it again.
      expect(auth.companyName, 'Sharma Kirana');
    });

    testWidgets('the name of a group is not the name of a shop', (
      tester,
    ) async {
      await db.doc('invitations/GRPS5555').set({
        'name': 'Sadar Bazar',
        'places': 40,
        'used': 3,
        'stopped': false,
      });
      await pumpRegister(tester, _RecordingAuthProvider(), invitations: db);
      await tester.enterText(code, 'GRPS5555');
      await tester.pumpAndSettle();
      expect(find.text('Invitation for Sadar Bazar'), findsOneWidget);
      final name = tester.widget<TextField>(find.byType(TextField).first);
      expect(name.controller!.text, isEmpty);
    });

    testWidgets('and what somebody typed before is theirs', (tester) async {
      SharedPreferences.setMockInitialValues({
        kPendingShopNameKey: 'Priya Fancy Store',
      });
      await pumpRegister(tester, _RecordingAuthProvider(), invitations: db);
      await tester.pumpAndSettle();
      await tester.enterText(code, 'KX7M2QPA');
      await tester.pumpAndSettle();
      final name = tester.widget<TextField>(find.byType(TextField).first);
      expect(name.controller!.text, 'Priya Fancy Store');
    });

    testWidgets('one from the link needs no typing', (tester) async {
      OpenedLink.begin(
        Uri.parse('https://smartshelfkart.com/app?invite=KX7M2QPA'),
      );
      await pumpRegister(tester, _RecordingAuthProvider(), invitations: db);
      await tester.pumpAndSettle();
      expect(find.text('Invitation for Sharma Kirana'), findsOneWidget);
      expect(find.text('Email address'), findsOneWidget);
    });

    testWidgets('what does not count says why, and they can try again', (
      tester,
    ) async {
      await db.doc('invitations/AAAA2222').set({
        'name': '',
        'places': 1,
        'used': 1,
        'stopped': false,
      });
      await pumpRegister(tester, _RecordingAuthProvider(), invitations: db);
      final go = find.widgetWithText(ShimmerButton, 'Go on');
      for (final (typed, words) in [
        ('', 'Type the code of your invitation.'),
        ('hello', 'An invitation has 8 letters and digits.'),
        ('CHAI42', 'This is the code of a shop, not an invitation.'),
        ('BBBB3333', 'We do not know this invitation.'),
        ('AAAA2222', 'used already. If that was you, sign in below.'),
      ]) {
        await tester.enterText(code, typed);
        await tester.pumpAndSettle();
        await tester.tap(go);
        await tester.pumpAndSettle();
        expect(find.textContaining(words), findsOneWidget, reason: typed);
        expect(find.text('Email address'), findsNothing);
      }
      await tester.enterText(code, 'KX7M2QPA');
      await tester.pumpAndSettle();
      expect(find.text('Email address'), findsOneWidget);
    });

    testWidgets('somebody else took the last place in the meantime', (
      tester,
    ) async {
      final auth = _RecordingAuthProvider();
      await pumpRegister(tester, auth, invitations: db);
      await tester.enterText(code, 'KX7M2QPA');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'priya@shop.com');
      await tester.enterText(find.byType(TextField).at(2), 'secret1');
      await db.doc('invitations/KX7M2QPA').update({'used': 1});
      await tester.tap(find.widgetWithText(ShimmerButton, 'Open my shop'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This invitation was used already.'),
        findsOneWidget,
      );
      // It is not looked at over and over, and another one goes on.
      await db.doc('invitations/CCCC4444').set({
        'name': '',
        'places': 1,
        'used': 0,
        'stopped': false,
      });
      await tester.enterText(code, 'CCCC4444');
      await tester.pumpAndSettle();
      expect(find.text('Your invitation counts'), findsOneWidget);
      // What was typed before is still there.
      expect(find.text('priya@shop.com'), findsOneWidget);
    });

    testWidgets('fits every screen, with big letters too', (tester) async {
      for (final (size, letters) in const [
        (Size(320, 568), 1.0),
        (Size(320, 568), 1.4),
        (Size(360, 640), 1.0),
        (Size(390, 844), 1.4),
        (Size(1024, 700), 1.0),
        (Size(1440, 900), 1.0),
      ]) {
        await pumpRegister(
          tester,
          _RecordingAuthProvider(),
          invitations: db,
          size: size,
          letters: letters,
        );
        expect(tester.takeException(), isNull, reason: '$size x$letters');
        await tester.enterText(code, 'KX7M2QPA');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size form x$letters');
      }
    });
  });

  testWidgets('no word of free once the plans count', (tester) async {
    await pumpRegister(
      tester,
      _RecordingAuthProvider(),
      platform: await open(free: false),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Free'), findsNothing);
  });

  group('before the platform has answered', () {
    testWidgets('nothing is said that may be wrong a moment later', (
      tester,
    ) async {
      final service = _SlowNews();
      final platform = PlatformNewsProvider(
        service: service,
        build: () async => 0,
      )..start();
      addTearDown(platform.dispose);
      await pumpRegister(tester, _RecordingAuthProvider(), platform: platform);
      expect(find.text('Open your shop'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('invitation'), findsNothing);

      service.answers.add(
        const PlatformConfig().copyWith(newShops: NewShops.anybody),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Email address'), findsOneWidget);
    });

    testWidgets('nobody waits for ever', (tester) async {
      final platform = PlatformNewsProvider(
        service: _SlowNews(),
        build: () async => 0,
      )..start();
      addTearDown(platform.dispose);
      await pumpRegister(tester, _RecordingAuthProvider(), platform: platform);
      expect(find.byType(TextField), findsNothing);
      await tester.pump(PlatformNewsProvider.patience);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Your invitation'), findsOneWidget);
    });
  });
}

/// A platform that takes its time.
class _SlowNews extends PlatformNewsService {
  final answers = StreamController<PlatformConfig>.broadcast();

  @override
  Stream<PlatformConfig> watchConfig() => answers.stream;
}
