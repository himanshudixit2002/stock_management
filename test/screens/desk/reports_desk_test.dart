import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/activity/activity_timeline_screen.dart';
import 'package:stock_management/screens/audit/audit_log_screen.dart';
import 'package:stock_management/screens/billing/billing_reports_screen.dart';
import 'package:stock_management/screens/dashboard/dashboard_screen.dart';
import 'package:stock_management/screens/reports/abc_analysis_screen.dart';
import 'package:stock_management/screens/reports/aging_screen.dart';
import 'package:stock_management/screens/reports/damage_history_screen.dart';
import 'package:stock_management/screens/reports/day_book_screen.dart';
import 'package:stock_management/screens/reports/dead_stock_screen.dart';
import 'package:stock_management/screens/reports/price_history_screen.dart';
import 'package:stock_management/screens/reports/profit_loss_screen.dart';
import 'package:stock_management/screens/reports/reports_screen.dart';
import 'package:stock_management/screens/reports/sales_by_screen.dart';
import 'package:stock_management/screens/reports/stock_ledger_screen.dart';
import 'package:stock_management/screens/reports/tax_summary_screen.dart';
import 'package:stock_management/screens/reports/valuation_trends_screen.dart';
import 'package:stock_management/screens/reports/vendor_scorecard_screen.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/records.dart';

import '../../helpers/firebase_test_setup.dart';
import '../inside/moves_test_app.dart';
import '../inside/people_test_app.dart' show PeopleShop;
import '../products/product_test_app.dart' show ProductTestApp;
import '../reports/report_test_app.dart';

/// Each report, with the headings of its table on a computer.
const Map<String, (Widget, List<String>)> _pages = {
  'Reports': (ReportsScreen(isTab: false), []),
  'Dashboard': (DashboardScreen(), []),
  'Profit and loss': (ProfitLossScreen(), []),
  'Bills and payments': (BillingReportsScreen(), []),
  'Tax': (TaxSummaryScreen(), []),
  'Sales by item': (
    SalesByScreen(),
    ['Item', 'Pieces', 'Left', 'Sold', 'Earned', 'Of all sales'],
  ),
  'Sales by customer': (
    SalesByScreen(by: 'customers'),
    ['Customer', 'Bills', 'Pieces', 'Sold', 'Earned', 'Of all sales'],
  ),
  'Sales by bill': (
    SalesByScreen(by: 'bills'),
    ['Customer', 'Date', 'Who sold', 'Pieces', 'Sold', 'Earned'],
  ),
  'Sales by hour': (SalesByScreen(by: 'hours'), []),
  'Best sellers': (
    AbcAnalysisScreen(),
    ['Item', 'Pieces', 'Left', 'Sold', 'Earned', 'Of all sales'],
  ),
  'Late payments': (
    AgingScreen(),
    ['Customer', 'Bills', 'Oldest bill', 'Not due yet', 'Late', 'In all'],
  ),
  'Damage': (
    DamageHistoryScreen(),
    ['Item', 'When', 'Why', 'Who', 'Pieces', 'Lost'],
  ),
  'Day book': (DayBookScreen(), ['What', 'Time', 'How', 'In', 'Out']),
  'Not selling': (
    DeadStockScreen(),
    ['Item', 'Last sold', 'Left', 'You sell at', 'Money stuck'],
  ),
  'Stock value': (
    ValuationTrendsScreen(),
    ['Item', 'Left', 'You buy at', 'You paid', 'Will sell for', 'Of all'],
  ),
  'Price changes': (
    PriceHistoryScreen(),
    ['Item', 'Which price', 'Before', 'Now', 'Change', 'By', 'When'],
  ),
  'Suppliers': (
    VendorScorecardScreen(),
    ['Supplier', 'Grade', 'On time', 'Bills', 'Left to pay', 'You bought'],
  ),
};

/// Beside the menu, as every page is there.
Widget _desk(Widget page) => DeskScope(menu: true, child: page);

/// In the narrow half beside a list.
Widget _pane(Widget page) => DeskScope(
  menu: true,
  child: PaneScope(close: () {}, child: page),
);

Finder _heading(String title) => find.bySemanticsLabel('Sort by $title');

/// The names in the first column, from the top.
List<String> _names(WidgetTester tester) {
  final cells = [
    for (final e in find.byType(NameCell).evaluate())
      (
        tester.getTopLeft(find.byWidget(e.widget)).dy,
        (e.widget as NameCell).name,
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, name) in cells) name];
}

Future<void> _show(
  WidgetTester tester,
  ReportShop shop,
  Widget page, {
  double width = 1216,
}) => shop.pump(tester, _desk(page), size: Size(width, 900));

void main() {
  setUpAll(setupFirebaseForTests);

  group('every page fits', () {
    for (final MapEntry(key: name, value: (page, heads)) in _pages.entries) {
      testWidgets(name, (tester) async {
        for (final (width, text, dark) in const [
          (1028.0, 1.0, false),
          (1028.0, 1.3, true),
          (1216.0, 1.0, false),
          (1696.0, 1.0, true),
          (2336.0, 1.0, false),
          // A record is open beside it.
          (706.0, 1.0, false),
          (590.0, 1.0, false),
        ]) {
          await ReportShop().pump(
            tester,
            _desk(page),
            size: Size(width, 900),
            text: text,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: '$width, text $text');
          if (width == 1696) {
            for (final title in heads) {
              expect(
                find.descendant(
                  of: find.byWidgetPredicate((w) => w is Records),
                  matching: find.text(title),
                ),
                findsWidgets,
                reason: '$title at $width',
              );
            }
          }
          await tester.pumpWidget(const SizedBox());
        }
        await ReportShop().pump(
          tester,
          _pane(page),
          size: const Size(480, 900),
        );
        expect(tester.takeException(), isNull, reason: 'in a pane');
      });

      testWidgets('$name, with nothing in the shop yet', (tester) async {
        final shop = ReportShop()
          ..empty()
          ..products = [];
        await _show(tester, shop, page);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('sales by', () {
    testWidgets('a click on a heading puts the list in order', (tester) async {
      await _show(tester, ReportShop(), const SalesByScreen());
      // From A to Z, and with a second click the other way round.
      await tester.tap(_heading('Item'));
      await tester.pump();
      final byName = _names(tester);
      expect(byName, hasLength(3));
      expect(byName, [...byName]..sort());
      await tester.tap(_heading('Item'));
      await tester.pump();
      expect(_names(tester), byName.reversed);
      // Once the most, once more the least.
      await tester.tap(_heading('Earned'));
      await tester.pump();
      await tester.tap(_heading('Earned'));
      await tester.pump();
      expect(_names(tester).first, 'Tata Salt 1kg');
    });

    testWidgets('shows the sale beside the list, and opens a bill', (
      tester,
    ) async {
      final shop = ReportShop();
      await _show(tester, shop, const SalesByScreen(by: 'bills'));
      expect(find.byKey(const Key('report-total')), findsOneWidget);
      expect(find.text('You earned'), findsOneWidget);
      for (final side in [
        'Item',
        'Category',
        'Brand',
        'Customer',
        'Who sold',
        'Bill',
        'Hour',
        'Day',
      ]) {
        expect(find.text(side), findsWidgets, reason: side);
      }
      expect(find.byTooltip('Share these numbers'), findsOneWidget);
      expect(find.byTooltip('Hide amounts'), findsOneWidget);
      // By who bought, which is what the list shows.
      await tester.enterText(find.byKey(const Key('sales-search')), 'ganesh');
      await tester.pump();
      expect(_names(tester), hasLength(1));
      await tester.tap(find.byType(NameCell));
      await tester.pumpAndSettle();
      expect(shop.opened.last, (AppRoutes.invoiceDetail, '201'));
    });

    testWidgets('one click on the eye hides the amounts in the table', (
      tester,
    ) async {
      await _show(tester, ReportShop(), const SalesByScreen());
      await tester.tap(find.byKey(const Key('hide-amounts')));
      await tester.pump();
      final shown = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((t) => RegExp(r'₹\s?\d').hasMatch(t));
      expect(shown, isEmpty);
      await tester.tap(find.byKey(const Key('hide-amounts')));
      await tester.pump();
    });
  });

  testWidgets('late payments brings the bills of a customer to the side', (
    tester,
  ) async {
    final shop = ReportShop();
    await _show(tester, shop, const AgingScreen());
    expect(find.byTooltip('Remind on WhatsApp'), findsOneWidget);
    expect(find.byTooltip('Remind about this bill'), findsNothing);
    await tester.tap(find.textContaining('Shree Ganesh Tea Stall'));
    await tester.pump();
    expect(find.byTooltip('Remind about this bill'), findsOneWidget);
    expect(find.text('Open this customer'), findsOneWidget);
    await tester.tap(find.textContaining('INV-201'));
    await tester.pumpAndSettle();
    expect(shop.opened.last, (AppRoutes.invoiceDetail, '201'));

    // What the shop owes is a list of its own, never one sum with the other.
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('To pay ₹'));
    await tester.pump();
    expect(find.text('To pay to 1 supplier'), findsOneWidget);
    expect(_heading('Supplier'), findsOneWidget);
    expect(find.byTooltip('Remind on WhatsApp'), findsNothing);
  });

  testWidgets('the day book goes to another day with one click', (
    tester,
  ) async {
    final shop = ReportShop();
    await _show(tester, shop, const DayBookScreen(), width: 1696);
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    expect(find.byTooltip('Save as a file'), findsOneWidget);
    expect(find.byTooltip('Send on WhatsApp'), findsOneWidget);
    expect(find.textContaining('Today, '), findsOneWidget);
    // A payment opens the bill it was for.
    await tester.tap(find.textContaining('Bill INV-').first);
    await tester.pumpAndSettle();
    expect(shop.opened.last.$1, AppRoutes.invoiceDetail);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('The day before'));
    await tester.pump();
    expect(find.textContaining('Today, '), findsNothing);
  });

  testWidgets('stock value can be narrowed to one category', (tester) async {
    await _show(tester, ReportShop(), const ValuationTrendsScreen());
    expect(_names(tester), hasLength(3));
    await tester.tap(find.text('Snacks').last);
    await tester.pump();
    expect(_names(tester), hasLength(2));
    await tester.tap(find.byTooltip('Show all categories'));
    await tester.pump();
    expect(_names(tester), hasLength(3));
  });

  testWidgets('what does not sell can get another price in its row', (
    tester,
  ) async {
    await _show(tester, ReportShop(), const DeadStockScreen());
    expect(find.text('Change price'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await ReportShop().pump(
      tester,
      _desk(const DeadStockScreen()),
      size: const Size(1216, 900),
      without: {AppPermissions.editProducts},
    );
    await tester.pump();
    expect(find.text('Change price'), findsNothing);
    for (final choice in ['1 month', '2 months', '3 months', '6 months']) {
      expect(find.text(choice), findsWidgets, reason: choice);
    }
  });

  testWidgets('price changes can be narrowed to one item and back', (
    tester,
  ) async {
    await _show(tester, ReportShop(), const PriceHistoryScreen());
    await tester.tap(find.byTooltip('Only this item'));
    await tester.pump();
    expect(find.byTooltip('Only this item'), findsNothing);
    await tester.tap(find.byTooltip('Show all items'));
    await tester.pump();
    expect(find.byTooltip('Only this item'), findsOneWidget);
    await tester.tap(find.text('You buy at'));
    await tester.pump();
    expect(find.textContaining('No price change found'), findsOneWidget);
  });

  testWidgets('the tax page keeps its months when there is no tax in one', (
    tester,
  ) async {
    await _show(tester, ReportShop(), const TaxSummaryScreen());
    expect(find.textContaining('To pay the government'), findsNothing);
    expect(find.text('Comes back to you'), findsOneWidget);
    expect(find.text('Files for your accountant'), findsOneWidget);
    for (var i = 0; i < 30; i++) {
      await tester.tap(find.byTooltip('Previous period'));
      await tester.pump();
    }
    expect(find.textContaining('Nothing to report for'), findsOneWidget);
    await tester.tap(find.byTooltip('Next period'));
    await tester.pump();
    expect(find.text('Quarter'), findsOneWidget);
  });

  testWidgets('on a big screen every report stands beside the numbers', (
    tester,
  ) async {
    await _show(
      tester,
      ReportShop(),
      const ReportsScreen(isTab: false),
      width: 1696,
    );
    expect(find.text('All reports'), findsNothing);
    final total = tester.getTopLeft(find.byKey(const Key('report-total')));
    final list = tester.getTopLeft(find.text('Late payments'));
    expect(list.dx, greaterThan(total.dx + 800));
    expect(list.dy, lessThan(900));
    expect(find.byKey(const Key('share-report')), findsOneWidget);
  });

  testWidgets('the dashboard shows what runs low without a click', (
    tester,
  ) async {
    final shop = ReportShop();
    await _show(tester, shop, const DashboardScreen());
    expect(find.text('Low stock'), findsOneWidget);
    await tester.tap(find.text('Tata Salt 1kg'));
    await tester.pumpAndSettle();
    expect(shop.opened.last.$1, AppRoutes.productDetail);
  });

  group('the audit log', () {
    testWidgets('fits, and tells the details without a click', (tester) async {
      for (final width in [1028.0, 1216.0, 1696.0, 706.0]) {
        final shop = PeopleShop();
        await shop.show(
          tester,
          _desk(const AuditLogScreen()),
          width: width,
          height: 900,
        );
        expect(tester.takeException(), isNull, reason: '$width');
        for (final title in ['What', 'Change', 'When']) {
          expect(_heading(title), findsOneWidget, reason: '$title at $width');
        }
        if (width > 1000) {
          expect(find.text('Details'), findsOneWidget);
          expect(find.textContaining('Quantity change 24'), findsOneWidget);
        }
      }
      await PeopleShop().show(
        tester,
        _pane(const AuditLogScreen()),
        width: 480,
        height: 900,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('is put in order by a click, and still has its kinds', (
      tester,
    ) async {
      final shop = PeopleShop();
      await shop.show(
        tester,
        _desk(const AuditLogScreen()),
        width: 1216,
        height: 900,
      );
      expect(find.byType(ChoiceChip), findsNWidgets(5));
      expect(find.text('Today'), findsOneWidget);
      await tester.tap(_heading('What'));
      await tester.pumpAndSettle();
      // By name the days no longer stand together.
      expect(find.text('Today'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Invoice'));
      await tester.pumpAndSettle();
      expect(_names(tester), ['INV-0051']);
    });
  });

  testWidgets('the activity timeline has every fact in a column', (
    tester,
  ) async {
    final tea = movesProduct('tea', 'Masala Chai 250g');
    final gift = movesProduct('gift', longName, at: const {longPlace: 5});
    MovesApp shop() => MovesApp(
      [tea, gift],
      rows: [
        movesChange(
          '1',
          tea,
          TransactionType.stockOut,
          3,
          reason: 'Counted by hand',
        ),
        movesChange('2', gift, TransactionType.stockIn, 4, place: longPlace),
        movesChange(
          '3',
          tea,
          TransactionType.damage,
          1,
          date: DateTime.now().subtract(const Duration(days: 3)),
        ),
      ],
    );
    for (final width in [1028.0, 1216.0, 1696.0, 706.0]) {
      final app = shop();
      await app.pump(
        tester,
        _desk(const ActivityTimelineScreen()),
        size: Size(width, 900),
        still: true,
      );
      expect(tester.takeException(), isNull, reason: '$width');
      expect(_heading('Product'), findsOneWidget);
      expect(find.text('Went out'), findsOneWidget);
      if (width == 1216) {
        expect(find.text('Counted by hand'), findsOneWidget);
        await tester.tap(_heading('How many'));
        await tester.pumpAndSettle();
        expect(_names(tester).first, longName);
        await tester.tap(find.text(longName));
        await tester.pumpAndSettle();
        expect(app.opened.last.$1, AppRoutes.productDetail);
      }
      await tester.pumpWidget(const SizedBox());
    }
    await shop().pump(
      tester,
      _pane(const ActivityTimelineScreen()),
      size: const Size(480, 900),
      still: true,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an item and its stock history stand side by side', (
    tester,
  ) async {
    ProductTestApp shop() {
      StockTransactionModel change(
        String id,
        TransactionType type,
        int count,
        int daysAgo,
      ) => StockTransactionModel(
        id: id,
        productId: 'chai',
        productName: 'Masala Chai 250g',
        type: type,
        quantity: count,
        location: 'Main',
        userId: 'u1',
        userName: 'Asha',
        date: DateTime.now().subtract(Duration(days: daysAgo)),
      );
      return ProductTestApp(
        history: [
          change('b', TransactionType.stockOut, 10, 1),
          change('a', TransactionType.stockIn, 50, 5),
        ],
      );
    }

    for (final width in [1028.0, 1216.0, 1696.0]) {
      final app = shop();
      await app.pump(
        tester,
        _desk(
          StockLedgerScreen(initialProduct: app.products.productById('chai')),
        ),
        size: Size(width, 900),
      );
      expect(tester.takeException(), isNull, reason: '$width');
      for (final title in ['What', 'When', 'In or out', 'Left after']) {
        expect(_heading(title), findsOneWidget, reason: '$title at $width');
      }
      expect(find.text('Closing balance'), findsOneWidget);
      // Typing in the search does not ask for the changes again.
      final asked = app.stock.streams;
      await tester.enterText(find.byType(TextField), 'coffee');
      await tester.pumpAndSettle();
      expect(app.stock.streams, asked);
      expect(find.text('Filter Coffee 500g'), findsOneWidget);
      await tester.tap(find.text('Filter Coffee 500g'));
      await tester.pumpAndSettle();
      expect(find.text('No stock changes yet'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
    final app = shop();
    await app.pump(
      tester,
      _pane(
        StockLedgerScreen(initialProduct: app.products.productById('chai')),
      ),
      size: const Size(480, 900),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Closing balance'), findsOneWidget);
  });
}
