import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/screens/billing/billing_reports_screen.dart';
import 'package:stock_management/screens/billing/billing_settings_screen.dart';
import 'package:stock_management/screens/inventory/stock_forecast_screen.dart';
import 'package:stock_management/screens/reports/abc_analysis_screen.dart';
import 'package:stock_management/screens/reports/aging_screen.dart';
import 'package:stock_management/screens/reports/damage_history_screen.dart';
import 'package:stock_management/screens/reports/day_book_screen.dart';
import 'package:stock_management/screens/reports/dead_stock_screen.dart';
import 'package:stock_management/screens/reports/price_history_screen.dart';
import 'package:stock_management/screens/reports/profit_loss_screen.dart';
import 'package:stock_management/screens/reports/report_data.dart';
import 'package:stock_management/screens/reports/reports_screen.dart';
import 'package:stock_management/screens/reports/sales_by_screen.dart';
import 'package:stock_management/screens/reports/stock_ledger_screen.dart';
import 'package:stock_management/screens/reports/valuation_trends_screen.dart';
import 'package:stock_management/screens/reports/vendor_scorecard_screen.dart';
import 'package:stock_management/utils/hidden_amounts.dart';
import 'package:stock_management/utils/report_range.dart';

import '../../helpers/firebase_test_setup.dart';
import 'report_test_app.dart';

const Map<String, Widget> _pages = {
  'Reports': ReportsScreen(isTab: false),
  'Profit and loss': ProfitLossScreen(),
  'Bills and payments': BillingReportsScreen(),
  'Sales by item': SalesByScreen(),
  'Sales by bill': SalesByScreen(by: 'bills'),
  'Sales by hour': SalesByScreen(by: 'hours'),
  'Sales by day': SalesByScreen(by: 'weekdays'),
  'Best sellers': AbcAnalysisScreen(),
  'Late payments': AgingScreen(),
  'Damage': DamageHistoryScreen(),
  'Day book': DayBookScreen(),
  'Not selling': DeadStockScreen(),
  'Will last': StockForecastScreen(),
  'Stock value': ValuationTrendsScreen(),
  'Price changes': PriceHistoryScreen(),
  'Stock history': StockLedgerScreen(),
  'Suppliers': VendorScorecardScreen(),
  'Bills settings': BillingSettingsScreen(),
};

void main() {
  setUpAll(setupFirebaseForTests);

  group('every page fits', () {
    for (final page in _pages.entries) {
      testWidgets(page.key, (tester) async {
        for (final (size, text, dark) in const [
          (Size(320, 640), 1.4, false),
          (Size(360, 740), 1.0, true),
          (Size(430, 900), 1.15, false),
          (Size(820, 1180), 1.0, true),
          (Size(1280, 720), 1.0, false),
          (Size(1920, 1080), 1.4, false),
        ]) {
          await ReportShop().pump(
            tester,
            page.value,
            size: size,
            text: text,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: '$size, text $text');
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('${page.key}, with nothing in the shop yet', (tester) async {
        final shop = ReportShop()
          ..empty()
          ..products = [];
        await shop.pump(tester, page.value, size: const Size(320, 640));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Reports', () {
    testWidgets('leads with the sale and moves with the days', (tester) async {
      final shop = ReportShop();
      await shop.pump(tester, const ReportsScreen(isTab: false));
      final week = tester.widget<Text>(find.byKey(const Key('report-total')));
      await tester.tap(find.text('Yesterday'));
      await tester.pump(const Duration(milliseconds: 400));
      final day = tester.widget<Text>(find.byKey(const Key('report-total')));
      expect(day.data, isNot(week.data));
      expect(ReportDays.instance.preset, ReportPreset.yesterday);
    });

    testWidgets('one tap on the eye hides every amount', (tester) async {
      final shop = ReportShop();
      await shop.pump(tester, const ReportsScreen(isTab: false));
      await tester.tap(find.byKey(const Key('hide-amounts')));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('report-total'))).data,
        contains(HiddenAmounts.dots),
      );
      final shown = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((t) => RegExp(r'₹\s?\d').hasMatch(t));
      expect(shown, isEmpty);
      await tester.tap(find.byKey(const Key('hide-amounts')));
      await tester.pump();
    });

    testWidgets('says how to begin when no bill was ever made', (tester) async {
      final shop = ReportShop()..empty();
      await shop.pump(tester, const ReportsScreen(isTab: false));
      expect(
        find.textContaining('Your reports start with your first bill'),
        findsOneWidget,
      );
      await tester.tap(find.text('Make a bill'));
      await tester.pumpAndSettle();
      expect(shop.opened.single.$1, AppRoutes.fastPos);
    });

    testWidgets('is not shown to someone who may not see reports', (
      tester,
    ) async {
      await ReportShop().pump(
        tester,
        const ReportsScreen(isTab: false),
        without: {AppPermissions.viewReports},
      );
      expect(find.byKey(const Key('report-total')), findsNothing);
    });
  });

  group('Is GST in the buying prices?', () {
    const unsaid = BillingSettings(taxInclusive: true, defaultTaxRate: 18);

    testWidgets('is asked with a real item, once', (tester) async {
      final shop = ReportShop();
      await shop.pump(
        tester,
        const ProfitLossScreen(),
        size: const Size(390, 2400),
        billing: unsaid,
      );
      expect(find.textContaining('Is GST inside that price?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('gst-inside')));
      await tester.pumpAndSettle();
      expect(shop.settings.now.costIncludesTax, isTrue);
      expect(find.textContaining('Is GST inside that price?'), findsNothing);
    });

    testWidgets('is not asked of a helper, who cannot answer it', (
      tester,
    ) async {
      await ReportShop().pump(
        tester,
        const ProfitLossScreen(),
        billing: unsaid,
        without: {AppPermissions.manageCompanySettings},
      );
      expect(find.byKey(const Key('gst-inside')), findsNothing);
    });
  });

  testWidgets('profit without the right to see expenses says so', (
    tester,
  ) async {
    await ReportShop().pump(
      tester,
      const ProfitLossScreen(),
      size: const Size(390, 2600),
      without: {AppPermissions.viewExpenses, AppPermissions.manageExpenses},
    );
    expect(find.textContaining('you earned on goods'), findsOneWidget);
    expect(find.textContaining('What you kept'), findsNothing);
    expect(
      find.textContaining('Shop expenses are not in this'),
      findsOneWidget,
    );
  });

  testWidgets('bills and payments keeps buying apart from selling', (
    tester,
  ) async {
    await ReportShop().pump(
      tester,
      const BillingReportsScreen(),
      size: const Size(390, 2600),
    );
    // The two crates bought for 15,60,000 are in one place, by themselves.
    expect(find.textContaining('₹15,60,000'), findsNWidgets(3));
    expect(find.text('What you bought'), findsOneWidget);
    expect(find.text('GST at 18%'), findsOneWidget);
  });

  testWidgets('sales by customer can be searched and sorted', (tester) async {
    final shop = ReportShop();
    await shop.pump(tester, const SalesByScreen(by: 'loss'));
    expect(find.textContaining('lost ₹'), findsNothing);
    // Worst first: the salt sold for less than it cost.
    final names = tester
        .widgetList<RankRow>(find.byType(RankRow))
        .map((r) => r.name)
        .toList();
    expect(names.first, 'Tata Salt 1kg');
    await tester.ensureVisible(find.text('Bill'));
    await tester.tap(find.text('Bill'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('sales-search')), '201');
    await tester.pump();
    expect(find.byType(RankRow), findsOneWidget);
    await tester.tap(find.byType(RankRow));
    await tester.pumpAndSettle();
    expect(shop.opened.last, (AppRoutes.invoiceDetail, '201'));
  });

  test('a stock that lasts is told in words people use', () {
    final shop = ReportShop();
    final rows = StockLasts.of(shop.products, shop.stock, now: DateTime.now());
    final biscuit = rows.firstWhere((r) => r.product.id == 'a');
    expect(biscuit.speed, startsWith('About '));
    // 63 went in the nine days since the shop began, and 83 are left.
    expect(biscuit.days, inInclusiveRange(9, 14));
    // Finished comes first, what never sells last.
    expect(rows.first.product.id, 'c');
    expect(rows.last.product.id, 'd');
    expect(rows.last.days, isNull);
  });
}
