import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/widgets/khata/udhaar_sheet.dart';

import '../../helpers/firebase_test_setup.dart';
import 'khata_shop.dart';

class _Customers extends CustomerProvider {
  final saved = <(String, double, int, int, bool)>[];

  @override
  Future<bool> saveUdhaar(
    String id, {
    required double limit,
    required int termDays,
    required int payDay,
    required bool stopped,
  }) async {
    saved.add((id, limit, termDays, payDay, stopped));
    return true;
  }
}

class _Settings extends BillingSettingsProvider {
  _Settings(this.days);
  final int days;
  @override
  BillingSettings get settings => BillingSettings(defaultPaymentTermDays: days);
}

void main() {
  setUpAll(setupFirebaseForTests);

  Future<_Customers> open(
    WidgetTester tester, {
    int shopDays = 0,
    int payDay = 0,
    double limit = 5000.5,
    double width = 390,
    double text = 1,
  }) async {
    tester.view.physicalSize = Size(width, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final customers = _Customers();
    // No phone: it can be saved all the same.
    final customer = person(
      'asha',
      'Asha',
      phone: '',
      creditLimit: limit,
    ).copyWith(payDay: payDay);
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<CustomerProvider>.value(value: customers),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _Settings(shopDays),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showUdhaarSheet(context, customer),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return customers;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('on the 10th, when the salary comes', (tester) async {
    final customers = await open(tester);
    expect(find.text('No day agreed'), findsOneWidget);
    await tester.tap(find.text('On the 5th'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10'));
    await tester.pumpAndSettle();
    expect(find.text('On the 10th'), findsOneWidget);
    await save(tester);
    // The limit nobody touched is saved as it was, with its paise.
    expect(customers.saved.single, ('asha', 5000.5, 0, 10, false));
  });

  testWidgets('days instead of a day, no limit, and no more udhaar', (
    tester,
  ) async {
    final customers = await open(tester, shopDays: 15, payDay: 5);
    expect(find.text('As everybody, after 15 days'), findsOneWidget);
    await tester.tap(find.text('After 7 days'));
    await tester.enterText(find.byKey(const Key('udhaar-limit')), '');
    await tester.ensureVisible(find.text('No more udhaar'));
    await tester.tap(find.text('No more udhaar'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(customers.saved.single, ('asha', 0, 7, 0, true));
  });

  testWidgets('fits a small phone with big letters', (tester) async {
    for (final text in [1.0, 1.3, 2.0]) {
      await open(tester, width: 360, text: text, payDay: 28);
      expect(tester.takeException(), isNull, reason: '$text');
      await save(tester);
    }
  });
}
