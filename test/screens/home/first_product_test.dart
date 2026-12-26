import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/screens/home/first_product_card.dart';
import 'package:stock_management/screens/home/home_sections.dart';
import 'package:stock_management/screens/home/home_tab.dart';
import 'package:stock_management/services/first_day.dart';

import '../../day/day_test_app.dart';
import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';

const _title = 'Put your first product on the shelf';

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  FirstDay day(WidgetTester tester) =>
      tester.widget<FirstDayScene>(find.byType(FirstDayScene)).day;

  // Home of a new shop was five zeros. What to do first was in "Your tools", under
  // the edge of a phone, and nowhere at all on a computer.
  for (final (name, size, letters, night) in [
    ('a small phone', const Size(360, 640), 1.0, false),
    ('a phone at night', const Size(390, 844), 1.0, true),
    ('a phone with big letters', const Size(390, 844), 1.4, false),
    ('a tablet', const Size(820, 1180), 1.0, false),
    ('a laptop', const Size(1366, 768), 1.0, false),
  ]) {
    testWidgets('an empty shop says what to do first, on $name', (
      tester,
    ) async {
      final shop = DayShop()
        ..products = []
        ..bills = [];
      await shop.show(
        tester,
        const Scaffold(body: HomeTab()),
        size: size,
        text: letters,
        dark: night,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(_title), findsOneWidget);
      expect(find.byType(QuickStats), findsNothing, reason: 'no zeros');
      expect(find.text('₹0'), findsNothing);
      expect(day(tester).done, isEmpty);
      // The first way is in view without scrolling.
      expect(
        find.text('Add products by video').hitTestable(),
        findsOneWidget,
        reason: name,
      );
      await shoot(tester, 'first_product_${size.width.toInt()}_$letters$night');
      await tester.ensureVisible(find.text('Type it in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Type it in'));
      await tester.pumpAndSettle();
      expect(shop.opened.last.$1, AppRoutes.addProduct);
    });
  }

  testWidgets('with a product the card of the day is there, with its button', (
    tester,
  ) async {
    final shop = DayShop()
      ..products = [DayShop.item('Soap')]
      ..bills = [];
    await shop.show(tester, const Scaffold(body: HomeTab()));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('Make your first bill'), findsOneWidget);
    expect(find.byType(QuickStats), findsOneWidget);
    expect(day(tester).done, {FirstThing.product});
  });

  testWidgets('a running shop sees its week, not three crates', (tester) async {
    final shop = DayShop()
      ..bills = [
        DayShop.bill('INV-1', 300, on: DayShop.at(12, 0, 40)),
        DayShop.bill('INV-90', 120),
      ];
    await shop.show(tester, const Scaffold(body: HomeTab()));
    await tester.pumpAndSettle();
    expect(find.byType(FirstDayScene), findsNothing);
    expect(find.byType(FirstProductCard), findsNothing);
  });

  testWidgets('a helper who may add nothing is not asked to', (tester) async {
    final shop = DayShop()
      ..products = []
      ..bills = [];
    await shop.show(
      tester,
      const Scaffold(body: HomeTab()),
      as: 'staff',
      without: {AppPermissions.addProducts},
    );
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
