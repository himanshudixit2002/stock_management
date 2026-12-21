import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/favorites_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/register_session_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/screens/pos/fast_pos_screen.dart';

import '../helpers/firebase_test_setup.dart';

class _FakeAuthProvider extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _FakeProductProvider extends ProductProvider {
  _FakeProductProvider(this.items);
  final List<ProductModel> items;

  @override
  List<ProductModel> get analyticsProducts => items;

  @override
  bool get isLoadingAnalytics => false;

  @override
  Future<void> loadAnalytics({bool force = false}) async {}
}

void main() {
  setUpAll(setupFirebaseForTests);

  final tea = ProductModel(
    id: 'p1',
    name: 'Assam Tea',
    categoryId: 'cat-1',
    quantity: 20,
    locationQuantities: const {'Main': 20},
    sellingPrice: 40,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  testWidgets('Fast POS checkout lets the cashier pick a thermal roll', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(520, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: _FakeAuthProvider(),
          ),
          ChangeNotifierProvider<ProductProvider>.value(
            value: _FakeProductProvider([tea]),
          ),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => RegisterSessionProvider()),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider(create: (_) => BillingProvider()),
          ChangeNotifierProvider(create: (_) => CustomerProvider()),
          ChangeNotifierProvider(create: (_) => FavoritesProvider()),
          ChangeNotifierProvider(create: (_) => PriceListProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const FastPosScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('Search products'));
    await tester.pumpAndSettle();
    expect(find.text('Add products'), findsOneWidget);

    await tester.tap(find.text('Assam Tea'));
    await tester.pumpAndSettle();
    expect(find.text('1 added'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Add products'), findsNothing);

    expect(find.text('Checkout'), findsWidgets);
    await tester.tap(find.text('Checkout'));
    await tester.pumpAndSettle();

    expect(find.text('Print receipt'), findsOneWidget);
    await tester.tap(find.text('Print receipt'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fast-pos-print-formats')), findsOneWidget);
    expect(find.text('A4 Invoice'), findsOneWidget);
    expect(find.text('58mm Thermal'), findsOneWidget);
    expect(find.text('80mm Thermal'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fast-pos-print-thermal58')));
    await tester.pump();
    final chip = tester.widget<ChoiceChip>(
      find.byKey(const Key('fast-pos-print-thermal58')),
    );
    expect(chip.selected, isTrue);
  });
}
