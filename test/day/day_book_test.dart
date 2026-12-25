import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/day_closing_model.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/screens/billing/payments_ledger_screen.dart';
import 'package:stock_management/screens/day/day_book_home.dart';
import 'package:stock_management/screens/register/register_session_list_screen.dart';
import 'package:stock_management/screens/reports/day_book_screen.dart';
import 'package:stock_management/services/cash_drawer.dart';
import 'package:stock_management/services/day_book_service.dart';
import 'package:stock_management/services/shop_money.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/screen_shots.dart';
import 'day_test_app.dart';

DrawerMove _note(DrawerMoveKind kind, double amount, {DateTime? at}) =>
    DrawerMove(
      id: '${DrawerMove.idPrefix}${kind.name}',
      kind: kind,
      amount: amount,
      at: at ?? DayShop.at(18),
      byName: 'Ravi',
      supplierName: kind == DrawerMoveKind.supplier ? 'Sharma Oil' : '',
    );

final _closed = DayClosing(
  day: DateTime(2026, 12, 25),
  closedAt: DayShop.at(21, 5),
  closedByName: 'Sunil',
  counted: 6000,
  shouldBe: 6000,
  stays: 2000,
  sold: 4000,
  bills: 1,
  start: 2000,
  lines: const [DrawerLine(MoneyFor.bill, 4000, 1)],
  note: 'Rain',
  earlier: [
    DrawerCount(counted: 900, stays: 400, at: DayShop.at(14), by: 'Ravi'),
  ],
);

DayShop _shop() => DayShop()
  ..bills = [
    DayShop.bill('INV-3', 4000, on: DayShop.at(11), customer: 'Sita'),
    DayShop.bill('INV-2', 300, on: DayShop.at(12, 0, 1), customer: 'Imran'),
    // The same day, a year ago.
    DayShop.bill('INV-1', 12400, on: DateTime(2025, 12, 25, 12)),
  ];

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  group('the sums', () {
    DayBookReport report({List<DayClosing> closings = const []}) =>
        DayBookService.build(
          date: DateTime(2026, 12, 25),
          invoices: _shop().bills,
          expenses: [
            ExpenseModel(
              id: 'tea',
              customCategory: 'Tea',
              amount: 50,
              status: ExpenseStatus.paid,
              paymentMethod: 'cash',
              fromDrawer: true,
              expenseDate: DayShop.at(16),
              paidAt: DayShop.at(16),
              createdAt: DayShop.at(16),
              updatedAt: DayShop.at(16),
            ),
          ],
          notes: [
            _note(DrawerMoveKind.bank, -1000),
            _note(DrawerMoveKind.change, 200),
            _note(DrawerMoveKind.supplier, -700),
          ],
          closings: closings,
        );

    test('tea is spent once, and the bank is no expense', () {
      final day = report();
      expect((day.totalInflow, day.totalOutflow), (4000, 750));
      expect(day.netFlow, 3250);
      expect(day.moved, {MoneyFor.bank: 1000, MoneyFor.putIn: 200});
      expect(day.entries, hasLength(5));
      final cash = day.accounts.firstWhere((a) => a.account == 'cash');
      expect((cash.inflow, cash.outflow), (4000, 750));
    });

    test('what went home after counting is in the book, each time', () {
      final day = report(closings: [_closed]);
      expect(day.moved[MoneyFor.home], 4500);
      expect(day.netFlow, 3250);
      // For the drawer it is gone already: it begins with what stayed.
      final money = shopMoney(bills: const [], closings: [_closed]);
      final drawer = CashDrawer.of(
        DrawerSpan(since: _closed.closedAt!),
        money: money,
        start: _closed.stays,
      );
      expect(drawer.shouldBe, 2000);
    });

    test('and the message says it below the sum', () {
      final text = DayBookService.message(
        report(closings: [_closed]),
        shop: 'Gupta',
        symbol: '₹',
      );
      expect(text, contains('*Left of the day: ₹3,250*'));
      expect(text, contains('Taken home: ₹4,500'));
      expect(text, contains('To the bank: ₹1,000'));
    });
  });

  group('a day of the diary', () {
    testWidgets('that was closed: the card, who closed it, and the line', (
      tester,
    ) async {
      final shop = _shop()..closings = [_closed];
      await shop.show(
        tester,
        const DayBookScreen(),
        size: const Size(390, 2400),
      );
      expect(find.text('Sold ₹4,000 (1 bill)'), findsOneWidget);
      expect(find.text('Cash counted: right'), findsOneWidget);
      expect(find.text('Right'), findsOneWidget);
      expect(find.text('Rain'), findsOneWidget);
      expect(find.textContaining('Closed at 9:05 PM by Sunil'), findsOneWidget);
      expect(find.textContaining('Counted at 2:00 PM by Ravi too'), findsOne);
      expect(find.text('Last year on this day ₹12,400'), findsOneWidget);
      expect(find.text('Taken home'), findsWidgets);
      await tester.tap(find.byKey(const Key('diary-count')));
      await tester.pumpAndSettle();
      expect(find.text('There should be'), findsOneWidget);
      expect(find.text('+ ₹4,000'), findsWidgets);
    });

    testWidgets('that nobody closed looks like any other day', (tester) async {
      final shop = _shop();
      await shop.show(
        tester,
        const DayBookScreen(),
        size: const Size(390, 2400),
      );
      expect(find.byKey(const Key('diary-close')), findsOneWidget);
      await tester.tap(find.byTooltip('The day before'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Sold ₹300 (1 bill)'), findsOneWidget);
      expect(find.text('Cash not counted'), findsOneWidget);
      expect(find.byKey(const Key('diary-close')), findsNothing);
    });

    testWidgets('a payment opens its bill', (tester) async {
      final shop = _shop();
      await shop.show(
        tester,
        const DayBookScreen(),
        size: const Size(390, 2400),
      );
      await tester.tap(find.text('Bill INV-3'));
      await tester.pumpAndSettle();
      expect(shop.opened.single, (AppRoutes.invoiceDetail, 'INV-3'));
    });

    testWidgets('is turned like a page', (tester) async {
      await _shop().show(tester, const DayBookScreen());
      expect(find.text('Today, Fri, 25 Dec 2026'), findsOneWidget);
      final page = find.byType(DayBookScreen);
      await tester.fling(page, const Offset(300, 0), 1200);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Thu, 24 Dec 2026'), findsOneWidget);
      await tester.fling(page, const Offset(-300, 0), 1200);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Today, Fri, 25 Dec 2026'), findsOneWidget);
      // Tomorrow is not written yet.
      await tester.fling(page, const Offset(-300, 0), 1200);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Today, Fri, 25 Dec 2026'), findsOneWidget);
    });

    testWidgets('takes one line', (tester) async {
      final shop = _shop();
      await shop.show(
        tester,
        const DayBookScreen(),
        size: const Size(390, 1800),
      );
      await tester.tap(find.byKey(const Key('diary-write')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('day-note')), ' Fair ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(shop.saved, ['2026-12-25: Fair']);
    });

    testWidgets('a shop with cashiers sees the shifts that ended on it', (
      tester,
    ) async {
      RegisterSessionModel shift(String id, int daysAgo, double counted) =>
          RegisterSessionModel(
            id: id,
            registerName: 'Counter $id',
            status: RegisterSessionStatus.closed,
            openedAt: DayShop.at(9, 0, daysAgo),
            closedAt: DayShop.at(20, 0, daysAgo),
            expectedCash: 1000,
            countedCash: counted,
          );
      final shop = _shop()
        ..shifts = [shift('1', 0, 1000), shift('2', 0, 980), shift('3', 1, 5)];
      await shop.show(
        tester,
        const DayBookScreen(),
        size: const Size(390, 2400),
      );
      expect(find.text('Counter 1'), findsOneWidget);
      expect(find.text('₹20 short'), findsOneWidget);
      expect(find.text('Counter 3'), findsNothing);
      await tester.tap(find.text('Counter 2'));
      await tester.pumpAndSettle();
      expect(shop.opened.single, (AppRoutes.registerSessionDetail, '2'));
    });

    testWidgets('a manager reads it and cannot write into it', (tester) async {
      final shop = _shop()..closings = [_closed];
      await shop.show(
        tester,
        const DayBookScreen(),
        size: const Size(390, 2400),
        as: 'manager',
      );
      expect(find.text('Sold ₹4,000 (1 bill)'), findsOneWidget);
      expect(find.byKey(const Key('diary-write')), findsNothing);
      expect(find.byKey(const Key('diary-close')), findsNothing);
    });

    testWidgets('hides every amount with one tap', (tester) async {
      final shop = _shop()
        ..closings = [_closed]
        ..cashNotes = [_note(DrawerMoveKind.bank, -1000)];
      for (final size in const [Size(390, 2400), Size(1440, 1200)]) {
        await shop.show(tester, const DayBookScreen(), size: size);
        final amounts = find.textContaining(RegExp(r'₹\s?\d'));
        expect(amounts, findsWidgets);
        await tester.tap(find.byKey(const Key('hide-amounts')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(amounts, findsNothing, reason: '$size');
      }
    });
  });

  group('one Day book', () {
    testWidgets('has the days, the payments and the shifts', (tester) async {
      final shop = _shop();
      await shop.show(tester, const DayBookHome());
      expect(find.byType(DayBookScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('day-book-payments')));
      await tester.pumpAndSettle();
      expect(find.byType(PaymentsLedgerScreen), findsOneWidget);
      expect(find.text('Day book'), findsOneWidget);
      await tester.tap(find.byKey(const Key('day-book-shifts')));
      await tester.pumpAndSettle();
      expect(find.byType(RegisterSessionListScreen), findsOneWidget);
      expect(find.text('Day book'), findsOneWidget);
    });

    testWidgets('an old address opens it on its own view', (tester) async {
      await _shop().show(tester, const DayBookHome(view: DayBookView.payments));
      expect(find.byType(PaymentsLedgerScreen), findsOneWidget);
      expect(find.byKey(const Key('day-book-day')), findsOneWidget);
    });

    testWidgets('a helper who may only see payments sees only those', (
      tester,
    ) async {
      await _shop().show(
        tester,
        const DayBookHome(view: DayBookView.payments),
        as: 'staff',
      );
      expect(find.text('Payments'), findsOneWidget);
      expect(find.byKey(const Key('day-book-day')), findsNothing);
      expect(find.byKey(const Key('day-book-shifts')), findsNothing);
    });
  });

  testWidgets('fits every size, by day and by night, with big letters', (
    tester,
  ) async {
    for (final (size, text, dark) in const [
      (Size(360, 640), 1.0, false),
      (Size(360, 640), 1.3, true),
      (Size(360, 640), 2.0, false),
      (Size(1028, 800), 1.0, true),
      (Size(1216, 800), 1.0, false),
      (Size(1696, 950), 1.0, false),
    ]) {
      for (final view in DayBookView.values) {
        final shop = _shop()
          ..closings = [_closed]
          ..shifts = [
            RegisterSessionModel(
              id: '1',
              registerName: 'The long counter behind the old market',
              openedAt: DayShop.at(9),
            ),
          ]
          ..cashNotes = [_note(DrawerMoveKind.bank, -1000)];
        await shop.show(
          tester,
          DayBookHome(view: view),
          size: size,
          text: text,
          dark: dark,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '${view.name} at $size, $text',
        );
      }
    }
  });
}
