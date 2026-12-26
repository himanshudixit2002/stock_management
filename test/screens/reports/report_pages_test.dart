import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/screens/reports/widgets/report_kit.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/billing/billing_reports_screen.dart';
import 'package:stock_management/screens/billing/billing_settings_screen.dart';
import 'package:stock_management/screens/inventory/stock_forecast_screen.dart';
import 'package:stock_management/screens/reports/abc_analysis_screen.dart';
import 'package:stock_management/screens/reports/damage_history_screen.dart';
import 'package:stock_management/screens/reports/day_book_screen.dart';
import 'package:stock_management/screens/reports/dead_stock_screen.dart';
import 'package:stock_management/screens/reports/profit_loss_screen.dart';
import 'package:stock_management/screens/reports/report_data.dart';
import 'package:stock_management/screens/reports/reports_screen.dart';
import 'package:stock_management/screens/reports/sales_by_screen.dart';
import 'package:stock_management/screens/reports/stock_ledger_screen.dart';
import 'package:stock_management/screens/reports/tax_summary_screen.dart';
import 'package:stock_management/screens/reports/valuation_trends_screen.dart';
import 'package:stock_management/screens/reports/vendor_scorecard_screen.dart';
import 'package:stock_management/services/stock_plan.dart';
import 'package:stock_management/utils/hidden_amounts.dart';
import 'package:stock_management/utils/report_range.dart';
import 'package:stock_management/utils/shop_clock.dart';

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
  'Damage': DamageHistoryScreen(),
  'Day book': DayBookScreen(),
  'Not selling': DeadStockScreen(),
  'Will last': StockForecastScreen(),
  'Stock value': ValuationTrendsScreen(),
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

  group('goods that went out without a bill', () {
    final before = find.textContaining('are not in this.');

    ReportShop cut({bool bills = true}) {
      final shop = ReportShop();
      final today = DateTime.now();
      shop.knownFrom = DateTime(today.year, today.month, today.day - 3);
      shop.stock = [
        for (final t in shop.stock)
          if (!t.date.isBefore(shop.knownFrom!)) t,
        StockTransactionModel(
          id: 'no-bill',
          productId: 'a',
          type: TransactionType.stockOut,
          quantity: 7,
          userId: 'u1',
          date: today,
        ),
      ];
      if (!bills) shop.bills = [];
      return shop;
    }

    testWidgets('are missing before the changes that are loaded, and the page '
        'says so', (tester) async {
      final shop = cut(bills: false);
      await shop.pump(
        tester,
        const ReportsScreen(isTab: false),
        size: const Size(390, 2400),
      );
      expect(before, findsOneWidget);
      await tester.tap(find.text('Count them too'));
      final today = DateTime.now();
      expect(
        shop.lookedBackTo,
        DateTime(today.year, today.month, today.day - 6),
      );
    });

    testWidgets('are all there for the last days', (tester) async {
      await cut().pump(
        tester,
        const ProfitLossScreen(),
        size: const Size(390, 2400),
        days: ReportPreset.yesterday,
      );
      expect(before, findsNothing);
    });

    testWidgets('are too many to load for a year', (tester) async {
      await cut().pump(
        tester,
        const ProfitLossScreen(),
        size: const Size(390, 2400),
        days: ReportPreset.all,
      );
      expect(before, findsOneWidget);
      expect(find.text('Count them too'), findsNothing);
    });
  });

  testWidgets('Stock not selling does not say never of what it cannot know', (
    tester,
  ) async {
    final shop = ReportShop();
    final today = DateTime.now();
    shop
      ..knownFrom = DateTime(today.year, today.month, today.day - 8)
      ..bills = [];
    await shop.pump(
      tester,
      const DeadStockScreen(),
      size: const Size(390, 2400),
    );
    expect(find.textContaining('Never sold'), findsNothing);
    expect(find.textContaining('was not sold since'), findsOneWidget);
    await tester.tap(find.text('Look further back'));
    expect(shop.lookedBackTo, isNotNull);
  });

  group('without the right to see what goods cost', () {
    const without = {AppPermissions.viewCosts};

    testWidgets('no page about sales says what was earned', (tester) async {
      for (final (page, title) in const [
        (ReportsScreen(isTab: false), 'Reports'),
        (SalesByScreen(), 'Sales by item'),
        (AbcAnalysisScreen(), 'Best sellers'),
        (BillingReportsScreen(), 'Bills and payments'),
      ]) {
        for (final size in const [Size(390, 4000), Size(1440, 2400)]) {
          await ReportShop().pump(tester, page, size: size, without: without);
          expect(find.text(title), findsOneWidget);
          for (final word in [
            RegExp('You earned|earned ₹'),
            RegExp(r'^(Earned|Profit|Kept|Most profit)$'),
            RegExp('lost ₹'),
            RegExp('less than it cost'),
          ]) {
            expect(
              find.textContaining(word),
              findsNothing,
              reason: '$title at $size',
            );
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('the supplier report says who comes on time, and not what was '
        'spent', (tester) async {
      for (final size in const [Size(390, 2400), Size(1440, 1000)]) {
        for (final sees in [true, false]) {
          await ReportShop().pump(
            tester,
            const VendorScorecardScreen(),
            size: size,
            without: sees ? const {} : without,
          );
          expect(find.text('Supplier report'), findsOneWidget);
          expect(
            find.textContaining('₹'),
            sees ? findsWidgets : findsNothing,
            reason: '$size, sees costs: $sees',
          );
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('damage is told in pieces', (tester) async {
      await ReportShop().pump(
        tester,
        const DamageHistoryScreen(),
        size: const Size(390, 2400),
        without: without,
      );
      expect(find.text('1 piece'), findsWidgets);
      expect(find.textContaining('₹'), findsNothing);
    });

    testWidgets('profit and the worth of the stock stay closed', (
      tester,
    ) async {
      for (final page in const [ProfitLossScreen(), ValuationTrendsScreen()]) {
        await ReportShop().pump(tester, page, without: without);
        expect(find.text('This room is closed'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('sharing does not offer the profit', (tester) async {
      await ReportShop().pump(
        tester,
        const BillingReportsScreen(),
        without: without,
      );
      await tester.tap(find.byTooltip('Share these numbers'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('share-text')), findsOneWidget);
      expect(find.text('Show the profit too'), findsNothing);
      expect(
        find.text('The PDF and Excel files have every item.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('the Day book says which part somebody may not see', (
    tester,
  ) async {
    await ReportShop().pump(tester, const DayBookScreen());
    expect(find.textContaining('are not in this'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await ReportShop().pump(
      tester,
      const DayBookScreen(),
      without: {
        AppPermissions.viewExpenses,
        AppPermissions.manageExpenses,
        AppPermissions.viewRegisterSessions,
      },
    );
    expect(
      find.textContaining(
        'Shop expenses and cash put in or taken out are not in this.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the Day book left open goes on to the new day', (tester) async {
    addTearDown(() => ShopClock.pretend(null));
    ShopClock.pretend(() => DateTime(2026, 12, 25, 23));
    await ReportShop().pump(tester, const DayBookScreen());
    expect(find.text('Today, Fri, 25 Dec 2026'), findsOneWidget);
    ShopClock.pretend(() => DateTime(2026, 12, 26, 9));
    ShopClock.instance.look();
    await tester.pump();
    expect(find.text('Today, Sat, 26 Dec 2026'), findsOneWidget);
    // A day that was chosen stays.
    await tester.tap(find.byTooltip('The day before'));
    await tester.pump();
    ShopClock.pretend(() => DateTime(2026, 12, 27, 9));
    ShopClock.instance.look();
    await tester.pump();
    expect(find.text('Fri, 25 Dec 2026'), findsOneWidget);
  });

  testWidgets('what was sold on credit is not called paid', (tester) async {
    await ReportShop().pump(
      tester,
      const ProfitLossScreen(),
      size: const Size(390, 2600),
    );
    expect(find.textContaining('Customers paid'), findsNothing);
    expect(find.textContaining('You sold'), findsOneWidget);
    expect(find.text('₹50 of it is still to be paid'), findsOneWidget);
  });

  testWidgets('Stock value says when it is at selling prices', (tester) async {
    final words = find.textContaining('What it will sell for.');
    final shop = ReportShop();
    await shop.pump(
      tester,
      const ReportsScreen(isTab: false),
      size: const Size(390, 4000),
    );
    expect(words, findsNothing);
    await tester.pumpWidget(const SizedBox());
    shop.products = [
      shop.products.first,
      shop.products.last.copyWith(costPrice: 0),
    ];
    await shop.pump(
      tester,
      const ReportsScreen(isTab: false),
      size: const Size(390, 4000),
    );
    expect(words, findsOneWidget);
  });

  testWidgets('one tap hides the amounts on the tax page as well', (
    tester,
  ) async {
    for (final size in const [Size(390, 2400), Size(1440, 1000)]) {
      await ReportShop().pump(tester, const TaxSummaryScreen(), size: size);
      final amounts = find.textContaining(RegExp(r'₹\s?\d'));
      expect(amounts, findsWidgets);
      await tester.tap(find.byKey(const Key('hide-amounts')));
      await tester.pump();
      expect(amounts, findsNothing);
      await tester.tap(find.byKey(const Key('hide-amounts')));
      await tester.pumpWidget(const SizedBox());
    }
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

  for (final (left, warned) in [(30, true), (900, false)]) {
    testWidgets('Best sellers names a star that will not last: $left left', (
      tester,
    ) async {
      final shop = ReportShop();
      // Seven a day. Thirty is far over the limit of ten, and soon gone.
      shop
        ..products = [shop.products.first.copyWith(quantity: left)]
        ..bills = [
          for (final b in shop.bills)
            if (b.items.every((i) => i.productId == 'a')) b,
        ];
      await shop.pump(tester, const AbcAnalysisScreen());
      expect(find.text('1 thing brings most of your money'), findsOneWidget);
      expect(
        find.textContaining('one of your stars, and it is running low.'),
        warned ? findsOneWidget : findsNothing,
      );
    });
  }

  test('a stock that lasts is told in words people use', () {
    final shop = ReportShop();
    final rows = StockPlan.of(shop.products, shop.stock).lines;
    final biscuit = rows.firstWhere((r) => r.product.id == 'a');
    expect(biscuit.speed, startsWith('About '));
    // 63 went in the nine days since the shop began, and 83 are left.
    expect(biscuit.daysLeft, inInclusiveRange(9, 14));
    // Finished comes first, what never sells last.
    expect(rows.first.product.id, 'c');
    expect(rows.last.product.id, 'd');
    expect(rows.last.daysLeft, isNull);
  });

  testWidgets('How long stock lasts says what to buy, and what can wait', (
    tester,
  ) async {
    final shop = ReportShop();
    final today = DateTime.now();
    DateTime day(int ago) =>
        DateTime(today.year, today.month, today.day - ago, 11);
    shop
      ..products = [
        for (final (name, left, age) in [
          ('Gone', 0, 200),
          ('Soon', 6, 200),
          ('Ordered', 5, 200),
          ('Plenty', 900, 200),
          ('Still', 30, 200),
          ('Added today', 30, 0),
        ])
          shop.products.first.copyWith(
            id: name,
            name: name,
            quantity: left,
            createdAt: day(age),
          ),
      ]
      ..stock = [
        for (var ago = 1; ago <= 60; ago++)
          for (final name in ['Gone', 'Soon', 'Ordered', 'Plenty'])
            StockTransactionModel(
              id: '$name$ago',
              productId: name,
              type: TransactionType.stockOut,
              quantity: 3,
              userId: 'u1',
              date: day(ago),
            ),
      ]
      ..orders = [
        PurchaseOrderModel(
          id: 'o',
          vendorId: 'v',
          status: POStatus.sent,
          items: [POItem(productId: 'Ordered', quantity: 200)],
          expectedDate: today,
          createdAt: day(1),
          updatedAt: day(1),
        ),
      ];
    await shop.pump(
      tester,
      const StockForecastScreen(),
      size: const Size(390, 2000),
    );
    expect(
      find.text('1 thing that sells is finished, and 2 will be this week'),
      findsOneWidget,
    );
    expect(find.text('Going by what you sold lately.'), findsOneWidget);
    final buy = StockPlan.of(shop.products, shop.stock)['Soon']!;
    expect(
      find.text('About 3 a day · 6 left · buy ${buy.demand.quantity}'),
      findsOneWidget,
    );
    expect(
      find.text('About 3 a day · 5 left · 200 on the way'),
      findsOneWidget,
    );
    expect(find.text('This week (2)'), findsOneWidget);
    expect(find.text('Buy these now.'), findsNothing, reason: 'not both');
    expect(find.text('About 3 a day · 900 left'), findsOneWidget);
    expect(find.text('Not selling now (1)'), findsOneWidget);
    expect(find.text('Not selling · 30 left'), findsOneWidget);
    // It had no time to sell. That is not the same as not selling.
    expect(find.text('Too early to say (1)'), findsOneWidget);
    expect(find.text('30 left'), findsOneWidget);
    await tester.tap(find.text('To buy'));
    await tester.pumpAndSettle();
    expect(shop.opened.single.$1, AppRoutes.reorderSuggestions);
  });

  testWidgets('and offers to buy only when there is something to buy', (
    tester,
  ) async {
    final shop = ReportShop();
    // What sells well is there, and the rest has settled.
    shop.products = [shop.products.first.copyWith(quantity: 900)];
    await shop.pump(tester, const StockForecastScreen());
    expect(find.text('Nothing will finish this week'), findsOneWidget);
    expect(find.text('To buy'), findsNothing);
  });

  testWidgets('the damage page tells a helper pieces, and never money', (
    tester,
  ) async {
    for (final size in const [Size(360, 740), Size(1280, 900)]) {
      await ReportShop().pump(
        tester,
        const DamageHistoryScreen(),
        size: size,
        places: const ['Shop', 'Godown'],
        without: {AppPermissions.viewCosts},
      );
      expect(find.text('1 piece'), findsWidgets, reason: '$size');
      expect(find.textContaining('₹'), findsNothing, reason: '$size');
      expect(find.textContaining('780'), findsNothing);
      expect(find.text('Lost'), findsNothing, reason: 'no column for it');
      // The rules let only an owner write in the history.
      expect(find.byTooltip('Change the place'), findsNothing);
      expect(find.byType(HideAmountsButton), findsNothing);

      // Another person signs in: the providers of the first one must go.
      await tester.pumpWidget(const SizedBox());
      await ReportShop().pump(
        tester,
        const DamageHistoryScreen(),
        size: size,
        places: const ['Shop', 'Godown'],
      );
      expect(find.textContaining('₹7,80,000'), findsWidgets, reason: '$size');
      expect(find.byTooltip('Change the place'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
