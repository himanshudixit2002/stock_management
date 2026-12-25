import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/promo_config_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/connectivity_provider.dart';
import 'package:stock_management/providers/promo_provider.dart';
import 'package:stock_management/screens/auth/login_screen.dart';
import 'package:stock_management/screens/auth/opened_link.dart';
import 'package:stock_management/screens/auth/register_screen.dart';
import 'package:stock_management/screens/landing_screen.dart';
import 'package:stock_management/services/key_service.dart';
import 'package:stock_management/services/keys_on_device.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/services/promo_service.dart';
import 'package:stock_management/utils/json_timestamps.dart';
import 'package:stock_management/widgets/animations.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';

const _long = 'Shree Ganesh Wholesale Traders & Distributors Private Limited';
const _sunita = KeyTag(
  number: 'KX7M2QPA',
  shop: 'Sharma Kirana',
  name: 'Sunita',
);

const _sizes = [
  (320.0, 640.0, 1.0, false),
  (360.0, 640.0, 1.3, true),
  (390.0, 844.0, 2.0, false),
  (390.0, 844.0, 1.0, false),
  (1100.0, 760.0, 1.0, false),
  (1440.0, 900.0, 1.0, true),
  (1920.0, 1080.0, 1.0, false),
];

/// Somebody who is signed in, in a pretend way.
class _SignedIn extends AuthProvider {
  _SignedIn(this.user);

  final UserModel user;
  final calls = <String>[];
  bool joins = true;

  @override
  UserModel? get currentUser => user;
  @override
  String? get errorMessage => joins ? null : 'This invite is too old.';
  @override
  void clearError() {}
  @override
  Future<void> logout() async => calls.add('out');
  @override
  Future<String> shopOfCode(String code) async =>
      code == 'CHAI42' ? 'Sharma Kirana' : '';
  @override
  Future<bool> joinCompany(String inviteCode) async {
    calls.add('join $inviteCode');
    return joins;
  }
}

class _NoPromo extends PromoService {
  @override
  Future<PromoConfig?> fetch() async => null;
}

class _Online extends ConnectivityProvider {
  @override
  bool get isOnline => true;
}

String _waitingBill() => jsonEncode([
  QueuedMutation(
    id: 'a1',
    companyId: 'c1',
    operation: 'counterSale',
    payload: {
      'invoice': documentToJson(
        InvoiceModel(
          id: 'a1',
          invoiceNumber: 'OFF-A1',
          customerId: '',
          customerName: '',
          items: [
            InvoiceItem(
              productId: 'x',
              productName: 'Masala Chai 250g',
              quantity: 2,
              unitPrice: 120,
            ),
          ],
          grandTotal: 240,
          invoiceDate: DateTime(2026, 12, 25, 9, 5),
          dueDate: DateTime(2026, 12, 25),
          createdAt: DateTime(2026, 12, 25),
          updatedAt: DateTime(2026, 12, 25),
        ).toMap(),
      ),
    },
    createdAt: DateTime(2026, 12, 25),
  ).toMap(),
]);

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });
  tearDown(() => OpenedLink.begin(Uri()));

  final opened = <(String, Object?)>[];

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    List<KeyTag> keys = const [],
    Map<String, Object> stored = const {},
    AuthProvider? auth,
    double width = 390,
    double height = 844,
    double text = 1,
    bool dark = false,
  }) async {
    opened.clear();
    SharedPreferences.setMockInitialValues(stored);
    for (final key in keys.reversed) {
      await KeysOnDevice.remember(key);
    }
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: auth ?? AuthProvider(),
          ),
          ChangeNotifierProvider<ConnectivityProvider>(
            create: (_) => _Online(),
          ),
          ChangeNotifierProvider(
            create: (_) => PromoProvider(service: _NoPromo()),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text),
              disableAnimations: true,
            ),
            child: child!,
          ),
          onGenerateRoute: (route) {
            if (route.name == '/') {
              return MaterialPageRoute<void>(builder: (_) => page);
            }
            opened.add((route.name!, route.arguments));
            return MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('another page')),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('the first page', () {
    testWidgets('has a quiet third line for a key', (tester) async {
      await show(tester, const LandingScreen());
      expect(
        find.widgetWithText(ShimmerButton, 'Open my shop'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, 'I have a key'));
      await tester.pumpAndSettle();
      expect(opened, [(AppRoutes.openWithKey, null)]);
    });

    testWidgets('knows whoever used a key here before', (tester) async {
      await show(tester, const LandingScreen(), keys: [_sunita]);
      await tester.tap(find.widgetWithText(ShimmerButton, 'Open as Sunita'));
      await tester.pumpAndSettle();
      expect(opened, [(AppRoutes.openWithKey, 'KX7M2QPA')]);

      // The counter, with several of them: one says who one is.
      await show(
        tester,
        const LandingScreen(),
        keys: [
          _sunita,
          const KeyTag(number: 'KX7M2QPB', shop: 'Sharma Kirana', name: 'Ravi'),
        ],
      );
      await tester.tap(find.text('Open with my key'));
      await tester.pumpAndSettle();
      expect(opened, [(AppRoutes.openWithKey, null)]);

      await show(tester, const LandingScreen(), keys: [_sunita]);
      await tester.tap(find.text('Open a new shop'));
      await tester.pumpAndSettle();
      expect(opened.single.$1, AppRoutes.register);
    });

    testWidgets('a link goes straight to its door, once', (tester) async {
      OpenedLink.begin(Uri.parse('https://x.test/app/?key=kx7m2qpa'));
      await show(tester, const LandingScreen());
      expect(opened, [(AppRoutes.openWithKey, 'KX7M2QPA')]);
      await show(tester, const LandingScreen());
      expect(opened, isEmpty);

      OpenedLink.begin(Uri.parse('https://x.test/app/?key=rubbish'));
      await show(tester, const LandingScreen());
      expect(opened, isEmpty);
    });

    testWidgets('says when bills of this phone were not sent', (tester) async {
      final stored = {OfflineQueueService.storageKey: _waitingBill()};
      await show(tester, const LandingScreen(), stored: stored);
      await tester.ensureVisible(find.text('1 bill made here was not sent'));
      await tester.tap(find.text('1 bill made here was not sent'));
      await tester.pumpAndSettle();
      expect(find.text('₹240.00'), findsWidgets);
      expect(find.textContaining('sign in again'), findsOneWidget);
    });

    testWidgets('fits every screen with all of that', (tester) async {
      for (final (width, height, text, dark) in _sizes) {
        for (final (name, keys, stored) in [
          ('first', <KeyTag>[], <String, Object>{}),
          (
            'known',
            [const KeyTag(number: 'KX7M2QPA', shop: _long, name: _long)],
            <String, Object>{OfflineQueueService.storageKey: _waitingBill()},
          ),
        ]) {
          await show(
            tester,
            const LandingScreen(),
            keys: keys,
            stored: stored,
            width: width,
            height: height,
            text: text,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: '$name $width x$text');
          await shoot(tester, 'landing_${name}_${width.toInt()}_$text');
          final last = find.text('Delete my data');
          await tester.ensureVisible(last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$name end $width');
        }
      }
    });
  });

  group('whoever took the wrong door', () {
    testWidgets('finds the key from signing in and from opening a shop', (
      tester,
    ) async {
      for (final (page, words) in const [
        (LoginScreen(), 'I have a key'),
        (RegisterScreen(), 'Use your key'),
      ]) {
        for (final (width, height, text, dark) in _sizes) {
          await show(
            tester,
            page,
            width: width,
            height: height,
            text: text,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: '$words $width');
          await tester.ensureVisible(find.text(words));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$words end $width');
        }
        await tester.tap(find.text(words));
        await tester.pumpAndSettle();
        expect(opened, [(AppRoutes.openWithKey, null)]);
      }
    });

    testWidgets('types the number of the key where the email goes', (
      tester,
    ) async {
      await show(tester, const LoginScreen());
      await tester.enterText(find.byType(TextField).first, 'kx7m 2qpa');
      final button = find.widgetWithText(ShimmerButton, 'Sign in');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(opened, [(AppRoutes.openWithKey, 'KX7M2QPA')]);
    });
  });

  group('a link while somebody is signed in', () {
    UserModel me(String name, String email) => UserModel(
      uid: 'me',
      name: name,
      email: email,
      role: 'staff',
      roleId: 'staff',
      companyId: 'c1',
      createdAt: DateTime(2026),
      permissions: const {},
    );

    Future<_SignedIn> follow(
      WidgetTester tester,
      String link, {
      String email = 'asha@shop.test',
      bool joins = true,
    }) async {
      final auth = _SignedIn(me('Asha', email))..joins = joins;
      await show(tester, const Scaffold(body: Text('Home')), auth: auth);
      OpenedLink.begin(Uri.parse('https://x.test/app/?$link'));
      OpenedLink.follow(
        tester.element(find.text('Home')),
        tagOf: (number) async => number == _sunita.number ? _sunita : null,
      );
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('the key of somebody else asks before it logs out', (
      tester,
    ) async {
      var auth = await follow(tester, 'key=KX7M2QPA');
      expect(find.text('The key of Sunita'), findsOneWidget);
      await tester.tap(find.text('Stay Asha'));
      await tester.pumpAndSettle();
      expect(auth.calls, isEmpty);

      auth = await follow(tester, 'key=KX7M2QPA');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Log out'));
      await tester.pumpAndSettle();
      expect(auth.calls, ['out']);
      // The first page offers it then.
      expect((await KeysOnDevice.load()).single.name, 'Sunita');
    });

    testWidgets('the own key, and one that is gone, say nothing', (
      tester,
    ) async {
      for (final (link, email) in [
        ('key=KX7M2QPA', 'kx7m2qpa@key.smartshelfkart.com'),
        ('key=KX7M2QPB', 'asha@shop.test'),
        ('', 'asha@shop.test'),
      ]) {
        final auth = await follow(tester, link, email: email);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(Dialog), findsNothing);
        expect(auth.calls, isEmpty);
      }
    });

    testWidgets('an invite asks, and names the shop', (tester) async {
      var auth = await follow(tester, 'join=chai42');
      expect(find.text('Come into Sharma Kirana?'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(auth.calls, isEmpty);

      auth = await follow(tester, 'join=chai42');
      await tester.tap(find.text('Come in'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(auth.calls, ['join CHAI42']);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('You are in Sharma Kirana'), findsOneWidget);

      auth = await follow(tester, 'join=TOOOLD', joins: false);
      await tester.tap(find.text('Come in'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('This invite is too old.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });
  });
}
