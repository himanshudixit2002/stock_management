import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/screens/onboarding/onboarding_screen.dart';

import '../helpers/firebase_test_setup.dart';

class _FakeAuthProvider extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _FakeSettingsProvider extends SettingsProvider {
  final addedLocations = <String>[];
  final addedUnits = <String>[];
  final addedSizes = <String>[];
  String? savedShopType;

  @override
  Future<bool> setShopType(String id) async {
    savedShopType = id;
    return true;
  }

  @override
  Future<bool> addLocation(String name) async {
    addedLocations.add(name);
    return true;
  }

  @override
  Future<bool> addUnit(String name) async {
    addedUnits.add(name);
    return true;
  }

  @override
  Future<bool> addSize(String name) async {
    addedSizes.add(name);
    return true;
  }
}

class _FakeCategoryProvider extends CategoryProvider {
  final names = <String>[];

  @override
  Future<CategoryModel?> addCategory(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) async {
    names.add(name);
    final now = DateTime(2026, 1, 1);
    return CategoryModel(
      id: 'cat-${names.length}',
      name: name,
      createdAt: now,
    );
  }
}

void main() {
  setUpAll(setupFirebaseForTests);

  Future<void> pumpOnboarding(
    WidgetTester tester, {
    required _FakeSettingsProvider settings,
    required _FakeCategoryProvider categories,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuthProvider()),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<CategoryProvider>.value(value: categories),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const OnboardingScreen(),
          routes: {
            AppRoutes.home: (_) => const Scaffold(body: Text('Home')),
            AppRoutes.addProduct: (_) => const Scaffold(body: Text('Add product')),
            AppRoutes.excelImport: (_) =>
                const Scaffold(body: Text('Import Excel')),
            AppRoutes.barcodeScanner: (_) =>
                const Scaffold(body: Text('Scanner')),
          },
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('shows a one-screen shop type picker with Skip for now', (
    tester,
  ) async {
    await pumpOnboarding(
      tester,
      settings: _FakeSettingsProvider(),
      categories: _FakeCategoryProvider(),
    );

    expect(find.text('Pick your shop type'), findsOneWidget);
    expect(find.text('Kirana / Grocery'), findsOneWidget);
    expect(find.text('Pharmacy / Medical'), findsOneWidget);
    expect(find.text('Hardware / Spare Parts'), findsOneWidget);
    expect(find.text('General Retail'), findsOneWidget);
    expect(find.text('Skip for now'), findsOneWidget);
    expect(find.text('Add Your First Location'), findsNothing);
    expect(find.text('1 / 6'), findsNothing);
  });

  testWidgets('choosing Kirana seeds defaults and opens Add your first item', (
    tester,
  ) async {
    final settings = _FakeSettingsProvider();
    final categories = _FakeCategoryProvider();
    await pumpOnboarding(tester, settings: settings, categories: categories);

    await tester.tap(find.text('Kirana / Grocery'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(settings.savedShopType, 'kirana');
    expect(settings.addedLocations, ['Shop Floor']);
    expect(categories.names, containsAll(['Staples', 'Snacks', 'Dairy']));
    expect(settings.addedUnits, containsAll(['kg', 'ltr', 'pack']));
    expect(find.text('Add your first item'), findsOneWidget);
    expect(find.text('Scan Barcode'), findsOneWidget);
    expect(find.text('Import Excel'), findsOneWidget);
    expect(find.text('Manual'), findsOneWidget);
  });

  testWidgets('Skip for now marks onboarding complete and leaves setup', (
    tester,
  ) async {
    await pumpOnboarding(
      tester,
      settings: _FakeSettingsProvider(),
      categories: _FakeCategoryProvider(),
    );

    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('onboarding_completed_c1'), isTrue);
  });
}
