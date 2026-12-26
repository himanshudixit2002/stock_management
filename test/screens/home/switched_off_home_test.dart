import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/screens/home/first_product_card.dart';
import 'package:stock_management/screens/home/home_sections.dart';
import 'package:stock_management/screens/home/home_tab.dart';
import 'package:stock_management/services/first_day.dart';

import '../../day/day_test_app.dart';
import '../../helpers/firebase_test_setup.dart';

/// What is switched off in super admin is gone from Home as well, and nothing on it leads
/// to a page that is closed.
void main() {
  setUpAll(setupFirebaseForTests);
  tearDown(() => PlanCatalog.offFeatures = const {});

  Future<DayShop> home(
    WidgetTester tester,
    Set<String> off, {
    DayShop? shop,
    Size size = const Size(390, 844),
  }) async {
    PlanCatalog.offFeatures = off;
    await tester.pumpWidget(const SizedBox());
    final here =
        shop ??
        (DayShop()
          ..bills = [
            DayShop.bill('INV-1', 300, on: DayShop.at(12, 0, 40)),
            // Still to pay, and asked about today.
            DayShop.bill(
              'INV-2',
              500,
              customer: 'Ramesh',
              ways: const {},
              on: DayShop.at(12, 0, 20),
              payBy: DayShop.at(12, 0, 10),
            ),
          ]);
    await here.show(tester, const Scaffold(body: HomeTab()), size: size);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return here;
  }

  testWidgets('the bell, the list of the day and a number go', (tester) async {
    for (final size in const [Size(390, 2400), Size(1366, 2400)]) {
      await home(tester, const {}, size: size);
      expect(find.text('For today'), findsOneWidget);
      expect(find.byTooltip('Alerts'), findsOneWidget);
      expect(find.byType(QuickStats), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(QuickStats),
          matching: find.text('Low stock'),
        ),
        findsOneWidget,
      );
      await home(tester, {'alerts', 'dayList', 'lowStock'}, size: size);
      expect(find.byTooltip('Alerts'), findsNothing);
      expect(find.text('For today'), findsNothing);
      expect(find.text('Low stock'), findsNothing);
      expect(find.byType(QuickStats), findsOneWidget);
    }
  });

  testWidgets('the card of the day opens the bills when there are no reports', (
    tester,
  ) async {
    Future<String?> opens(Set<String> off) async {
      final shop = await home(tester, off);
      await tester.tap(find.text('Sold today'));
      await tester.pumpAndSettle();
      return shop.opened.last.$1;
    }

    expect(await opens(const {}), AppRoutes.reports);
    expect(await opens({'reports'}), AppRoutes.invoices);
  });

  testWidgets('a first day without an evening to close has two crates', (
    tester,
  ) async {
    DayShop empty() => DayShop()
      ..products = []
      ..bills = [];
    await home(tester, const {}, shop: empty());
    expect(find.text('Evening'), findsOneWidget);
    await home(tester, {'closeDay'}, shop: empty());
    expect(find.byType(FirstDayScene), findsOneWidget);
    expect(find.text('Evening'), findsNothing);
    expect(find.text('Bill'), findsOneWidget);
  });

  test('and it is over on the second day', () {
    FirstDay? of(int daysAgo, {required bool closesDays}) => FirstDay.of(
      hasProducts: true,
      bills: [DayShop.bill('INV-1', 100, on: DayShop.at(11, 0, daysAgo))],
      everClosed: false,
      now: DayShop.at(12),
      closesDays: closesDays,
    );
    expect(of(0, closesDays: true)!.next, FirstThing.evening);
    expect(of(0, closesDays: false)!.next, isNull);
    expect(of(1, closesDays: true)!.next, FirstThing.evening);
    expect(of(1, closesDays: false), isNull);
  });
}
