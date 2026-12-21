import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/promo_provider.dart';
import 'package:stock_management/screens/auth/register_screen.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/models/promo_config_model.dart';
import 'package:stock_management/services/promo_service.dart';
import 'package:stock_management/utils/signup_defaults.dart';

import '../helpers/firebase_test_setup.dart';

class _SilentPromoService extends PromoService {
  @override
  Future<PromoConfig?> fetch() async => null;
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

  Future<void> pumpRegister(
    WidgetTester tester,
    _RecordingAuthProvider auth,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<PromoProvider>(
            create: (_) => PromoProvider(service: _SilentPromoService()),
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
    expect(find.text('Business name (optional)'), findsOneWidget);
    expect(find.text('Confirm password'), findsNothing);
    expect(find.text('Phone number'), findsNothing);
    expect(find.text('Full name'), findsNothing);
    expect(find.text('All fields are required.'), findsNothing);

    await tester.tap(find.widgetWithText(ShimmerButton, 'Create Account'));
    await tester.pump();

    expect(find.text('Please enter your email'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
    expect(find.text('Company name is required'), findsNothing);
    expect(auth.email, isNull);
  });

  testWidgets('email and password alone can create an account', (tester) async {
    final auth = _RecordingAuthProvider();
    await pumpRegister(tester, auth);

    await tester.enterText(find.byType(TextField).at(0), 'priya@shop.com');
    await tester.enterText(find.byType(TextField).at(1), 'secret1');
    await tester.tap(find.widgetWithText(ShimmerButton, 'Create Account'));
    await tester.pump();

    expect(auth.email, 'priya@shop.com');
    expect(auth.password, 'secret1');
    expect(auth.companyName, kDefaultSignupCompanyName);
    expect(auth.name, 'priya');
    expect(auth.phone, '');
  });
}
