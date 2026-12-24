import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/screens/billing/billing_settings_screen.dart';
import 'package:stock_management/screens/settings/widgets/shop_card.dart';

import '../../helpers/firebase_test_setup.dart';
import '../reports/report_test_app.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  const tall = Size(420, 4200);

  Future<void> open(WidgetTester tester, String row) async {
    await tester.tap(find.text(row).first);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text, {int box = 0}) =>
      tester.enterText(find.byKey(Key('setting-field-$box')), text);

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('setting-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('one line is changed, saved and seen on the bill', (
    tester,
  ) async {
    final shop = ReportShop();
    await shop.pump(tester, const BillingSettingsScreen(), size: tall);
    await open(tester, 'Shop name');
    await type(tester, 'Gupta Kirana');
    await save(tester);
    expect(shop.settings.now.businessName, 'Gupta Kirana');
    // The row and the bill.
    expect(find.text('Gupta Kirana'), findsNWidgets(2));
  });

  testWidgets('a wrong UPI ID says so and lets the typing go on', (
    tester,
  ) async {
    final shop = ReportShop();
    await shop.pump(tester, const BillingSettingsScreen(), size: tall);
    await open(tester, 'UPI ID');
    await type(tester, 'verma');
    await save(tester);
    expect(find.text('A UPI ID looks like shop@okaxis.'), findsOneWidget);
    expect(shop.settings.saves, 0);
    final box = tester.widget<TextField>(
      find.byKey(const Key('setting-field-0')),
    );
    expect(box.focusNode!.hasFocus, isTrue);
    expect(box.controller!.selection.isCollapsed, isTrue);
    await type(tester, 'verma@okaxis');
    await save(tester);
    expect(shop.settings.now.upiId, 'verma@okaxis');
    expect(find.textContaining('Scan to pay'), findsOneWidget);
  });

  testWidgets('a GST number with a slip is not saved', (tester) async {
    final shop = ReportShop();
    await shop.pump(tester, const BillingSettingsScreen(), size: tall);
    await open(tester, 'GST number');
    await type(tester, '27AAPFU0939F1ZW');
    await save(tester);
    expect(find.textContaining('is not right'), findsOneWidget);
    await type(tester, '27aapfu0939f1zv');
    await save(tester);
    expect(shop.settings.now.taxId, '27AAPFU0939F1ZV');
    // The state is read off the number.
    expect(find.text('Maharashtra'), findsOneWidget);
  });

  testWidgets('what could not be saved is kept on screen', (tester) async {
    final shop = ReportShop();
    await shop.pump(tester, const BillingSettingsScreen(), size: tall);
    shop.settings.fails = true;
    await open(tester, 'Address');
    await type(tester, 'Shop 4, Market Road');
    await save(tester);
    expect(find.textContaining('Not saved.'), findsOneWidget);
    expect(find.text('Shop 4, Market Road'), findsOneWidget);
    shop.settings.fails = false;
    await save(tester);
    expect(shop.settings.now.businessAddress, 'Shop 4, Market Road');
  });

  testWidgets('a switch shows at once what it does to the bill', (
    tester,
  ) async {
    final shop = ReportShop();
    await shop.pump(tester, const BillingSettingsScreen(), size: tall);
    expect(find.text('GST inside'), findsWidgets);
    await tester.tap(find.text('My selling prices have GST inside'));
    await tester.pumpAndSettle();
    expect(shop.settings.now.taxInclusive, isFalse);
    expect(find.text('GST added'), findsOneWidget);
    expect(find.text('A 100 rupee item is billed at 118'), findsOneWidget);
  });

  testWidgets('a bill number that was used cannot come again', (tester) async {
    final shop = ReportShop();
    await shop.pump(
      tester,
      const BillingSettingsScreen(),
      size: tall,
      billing: const BillingSettings(nextInvoiceNumber: 685),
    );
    await open(tester, 'Bills');
    await type(tester, '600', box: 1);
    await save(tester);
    expect(find.text('Numbers up to 684 are used already.'), findsOneWidget);
    expect(shop.settings.now.nextInvoiceNumber, 685);
    // With other letters in front it is another series, and may start over.
    await type(tester, 'NEW');
    await type(tester, '1', box: 1);
    await save(tester);
    expect(shop.settings.now.nextInvoiceNumber, 1);
    expect(shop.settings.now.invoicePrefix, 'NEW');
  });

  testWidgets('the letters of a bill number are those GST allows', (
    tester,
  ) async {
    final shop = ReportShop();
    await shop.pump(
      tester,
      const BillingSettingsScreen(),
      size: tall,
      billing: const BillingSettings(nextInvoiceNumber: 685),
    );
    await open(tester, 'Bills');
    await type(tester, 'SK 26');
    await save(tester);
    expect(find.textContaining('No spaces.'), findsOneWidget);
    expect(shop.settings.now.invoicePrefix, isNot('SK 26'));
    await type(tester, 'SK/26-27/');
    await save(tester);
    expect(shop.settings.now.invoicePrefix, 'SK/26-27/');
  });

  testWidgets('only changing the letters keeps up with the counter', (
    tester,
  ) async {
    final shop = ReportShop();
    await shop.pump(
      tester,
      const BillingSettingsScreen(),
      size: tall,
      billing: const BillingSettings(nextInvoiceNumber: 685),
    );
    await open(tester, 'Bills');
    // Five bills are made while this is open.
    await shop.settings.change((n) => n.copyWith(nextInvoiceNumber: 690));
    await type(tester, 'VKS');
    await save(tester);
    expect(shop.settings.now.invoicePrefix, 'VKS');
    expect(shop.settings.now.nextInvoiceNumber, 690);
  });

  testWidgets('a helper can look and not touch', (tester) async {
    final shop = ReportShop();
    await shop.pump(
      tester,
      const BillingSettingsScreen(),
      size: tall,
      without: {AppPermissions.manageCompanySettings},
    );
    expect(find.textContaining('Only the owner'), findsOneWidget);
    await tester.tap(find.text('Shop name'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('setting-save')), findsNothing);
    expect(
      tester
          .widgetList<Switch>(find.byType(Switch))
          .every((s) => s.onChanged == null),
      isTrue,
    );
  });

  group('the shop card', () {
    testWidgets('asks for the next thing, and leaves when all is there', (
      tester,
    ) async {
      final shop = ReportShop();
      await shop.pump(
        tester,
        const Scaffold(body: ShopCard()),
        billing: const BillingSettings(businessName: 'Verma', enableTax: false),
      );
      expect(find.text('Add your phone number'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      await shop.settings.change(
        (n) => n.copyWith(
          businessPhone: '9800012345',
          upiId: 'verma@okaxis',
          businessAddress: 'Pune',
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('shop-card')), findsNothing);
      // Charging GST brings up the number for it.
      await shop.settings.change((n) => n.copyWith(enableTax: true));
      await tester.pump();
      expect(find.text('Add your GST number'), findsOneWidget);
    });
  });
}
