import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/promo_provider.dart';
import 'package:stock_management/screens/auth/register_screen.dart';
import 'package:stock_management/screens/auth/widgets/shop_front.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/models/promo_config_model.dart';
import 'package:stock_management/services/promo_service.dart';
import 'package:stock_management/utils/signup_defaults.dart';

import '../helpers/firebase_test_setup.dart';

class _SilentPromoService extends PromoService {
  @override
  Future<PromoConfig?> fetch() async => null;
}

class _OfferPromoService extends PromoService {
  @override
  Future<PromoConfig?> fetch() async => const PromoConfig(
    enabled: true,
    headline: 'Founding member offer',
    subtext: 'The first 1000 shops get everything, free.',
    capCount: 1000,
    claimedCount: 250,
  );
}

class _RecordingAuthProvider extends AuthProvider {
  String? name;
  String? email;
  String? password;
  String? companyName;
  String? phone;

  @override
  Future<bool> register({
    required String name,
    required String email,
    required String password,
    required String companyName,
    required String phone,
  }) async {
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
    PromoService? promo,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<PromoProvider>(
            create: (_) =>
                PromoProvider(service: promo ?? _SilentPromoService()),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RegisterScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('signup only requires email and password', (tester) async {
    final auth = _RecordingAuthProvider();
    await pumpRegister(tester, auth);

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
    await pumpRegister(tester, auth);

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
    await pumpRegister(tester, _RecordingAuthProvider());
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
    await pumpRegister(tester, auth);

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
      promo: _OfferPromoService(),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Founding member offer'), findsOneWidget);
    final button = tester.getRect(
      find.widgetWithText(ShimmerButton, 'Open my shop'),
    );
    expect(button.bottom, lessThanOrEqualTo(640));
    expect(tester.takeException(), isNull);
  });
}
