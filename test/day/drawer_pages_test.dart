import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/screens/expenses/expense_editor_screen.dart';
import 'package:stock_management/screens/register/register_session_detail_screen.dart';
import 'package:stock_management/screens/register/register_session_list_screen.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/screen_shots.dart';
import '../screens/inside/money_test_app.dart';

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pump();
  await tester.tap(what);
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });
  const tall = Size(390, 1400);

  group('an amount written as on paper', () {
    testWidgets('opens the drawer with that much', (tester) async {
      final shop = MoneyShop();
      await shop.show(tester, const RegisterSessionListScreen());
      await _tap(tester, find.text('Open shift'));
      await tester.enterText(find.byKey(const Key('shift-float')), '2,000');
      await _tap(tester, find.text('Open shift').last);
      expect((shop.saved.single as RegisterSessionModel).openingFloat, 2000);
    });

    testWidgets('is taken out for tea, with three taps and the amount', (
      tester,
    ) async {
      final shop = MoneyShop();
      await shop.show(
        tester,
        const RegisterSessionDetailScreen(sessionId: 'open'),
        size: tall,
      );
      await _tap(tester, find.byKey(const Key('cash-out')));
      await _tap(tester, find.text('Shop expense'));
      final save = find.byKey(const Key('cash-save'));
      await _tap(tester, save);
      expect(shop.saved, isEmpty, reason: 'no amount yet');
      await tester.enterText(find.byKey(const Key('cash-amount')), '1,050');
      await tester.pump();
      await _tap(tester, find.text('Tea'));
      expect(find.text('Take out ₹1,050 for tea'), findsOneWidget);
      await _tap(tester, save);
      final tea = shop.saved.single as ExpenseModel;
      expect((tea.amount, tea.categoryLabel), (1050, 'Tea'));
      expect((tea.isPaid, tea.paymentMethod), (true, 'cash'));
      expect(tea.fromDrawer, isTrue);
      expect(find.text('₹1,050 for tea is written.'), findsOneWidget);
    });

    testWidgets('goes to the bank, and can be taken back', (tester) async {
      final shop = MoneyShop()..bills = [];
      await shop.show(
        tester,
        const RegisterSessionDetailScreen(sessionId: 'open'),
        size: tall,
      );
      await _tap(tester, find.byKey(const Key('cash-out')));
      await _tap(tester, find.text('Bank'));
      await tester.enterText(find.byKey(const Key('cash-amount')), '1500');
      await tester.pump();
      await _tap(tester, find.text('₹1,500 to the bank'));
      final note = shop.saved.single as DrawerMove;
      expect((note.kind, note.amount), (DrawerMoveKind.bank, -1500));
      expect(note.counter, 'open');
      expect(find.text('To the bank'), findsOneWidget);
      await _tap(tester, find.text('Undo'));
      expect(shop.dayEnd.notes, isEmpty);
    });

    testWidgets('is counted', (tester) async {
      final shop = MoneyShop()..bills = [];
      await shop.show(
        tester,
        const RegisterSessionDetailScreen(sessionId: 'open'),
        size: tall,
      );
      await _tap(tester, find.text('Check'));
      expect(find.text('You counted'), findsNothing);
      expect(
        find.text('Not counted yet. Write how much there is.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.enterText(find.byKey(const Key('drawer-count')), '1,850');
      await _tap(tester, find.text('Check'));
      expect(find.text('Right'), findsOneWidget);
    });

    testWidgets('is counted note by note', (tester) async {
      final shop = MoneyShop()..bills = [];
      await shop.show(
        tester,
        const RegisterSessionDetailScreen(sessionId: 'open'),
        size: const Size(390, 1800),
      );
      await _tap(tester, find.byKey(const Key('by-notes')));
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byTooltip('₹500, one more'));
        await tester.pump();
      }
      await tester.enterText(find.byKey(const Key('pad-100')), '3');
      await tester.enterText(find.byKey(const Key('pad-1')), '50');
      await tester.pump();
      await _tap(tester, find.text('Check'));
      expect(find.text('Right'), findsOneWidget);
    });
  });

  testWidgets('before the count nothing on the page adds up to the answer', (
    tester,
  ) async {
    final shop = MoneyShop()
      ..bills = [
        MoneyShop.bill(
          'INV-9',
          ago: 0,
          total: 500,
          paid: 500,
          till: 'open',
          payments: [
            PaymentRecord(id: 'p', amount: 500, date: MoneyShop.day(0)),
          ],
        ),
      ];
    await shop.show(
      tester,
      const RegisterSessionDetailScreen(sessionId: 'open'),
      size: tall,
    );
    const parts = ['At the start', 'Paid in cash', 'There should be'];
    for (final part in parts) {
      expect(find.text(part), findsNothing, reason: part);
    }
    await tester.enterText(find.byKey(const Key('drawer-count')), '2350');
    await _tap(tester, find.text('Check'));
    for (final part in parts) {
      expect(find.text(part), findsOneWidget, reason: part);
    }
    // Each line shows what it is made of.
    await _tap(tester, find.text('Paid in cash'));
    expect(find.text('Bill INV-9'), findsOneWidget);
  });

  testWidgets('a closed shift adds up after one of its bills was cancelled', (
    tester,
  ) async {
    final shop = MoneyShop()
      ..bills = [
        MoneyShop.bill(
          'INV-9',
          total: 500,
          paid: 500,
          till: 'done',
          payments: [
            PaymentRecord(id: 'p', amount: 500, date: MoneyShop.day(1)),
          ],
        ).copyWith(status: InvoiceStatus.cancelled),
      ]
      ..shifts = [
        RegisterSessionModel(
          id: 'done',
          registerName: 'Main',
          status: RegisterSessionStatus.closed,
          openingFloat: 2000,
          expectedCash: 2450,
          countedCash: 2450,
          takingsByMethod: const {'cash': 500, 'upi': 300},
          invoiceCount: 2,
          salesTotal: 800,
          movements: [CashMovement(id: 'm', amount: -50, at: MoneyShop.day(1))],
          openedAt: MoneyShop.day(1),
          closedAt: MoneyShop.day(1),
        ),
      ];
    await shop.show(
      tester,
      const RegisterSessionDetailScreen(sessionId: 'done'),
      size: tall,
    );
    for (final (name, amount) in const [
      ('At the start', '₹2,000'),
      ('Paid in cash', '+ ₹500'),
      ('Put in or taken out', '− ₹50'),
      ('Paid in other ways', '₹300'),
      ('There should be', '₹2,450'),
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
      expect(find.text(amount), findsWidgets, reason: name);
    }
  });

  group('an expense', () {
    testWidgets('written later stands on the day it was paid', (tester) async {
      final shop = MoneyShop();
      final monday = DateTime(2026, 12, 21, 18, 30);
      await shop.show(
        tester,
        ExpenseEditorScreen(
          expense: ExpenseModel(
            id: 'e',
            category: ExpenseCategory.rent,
            amount: 8000,
            status: ExpenseStatus.unpaid,
            expenseDate: monday,
            createdAt: monday,
            updatedAt: monday,
          ),
        ),
        size: const Size(390, 2000),
      );
      expect(find.text('How was it paid?'), findsNothing);
      await _tap(tester, find.text('Paid'));
      await _tap(tester, find.text('UPI'));
      await _tap(tester, find.text('Save changes'));
      final saved = shop.saved.single as ExpenseModel;
      expect(DateUtils.isSameDay(saved.paidAt, monday), isTrue);
      expect(saved.paymentMethod, 'upi');
    });

    testWidgets('of today is paid now, and with a tax of 1,000', (
      tester,
    ) async {
      final shop = MoneyShop();
      await shop.show(
        tester,
        const ExpenseEditorScreen(),
        size: const Size(390, 2000),
      );
      final fields = find.byType(TextFormField);
      await tester.enterText(
        find.ancestor(of: find.text('Amount'), matching: fields),
        '10,000',
      );
      await tester.enterText(
        find.ancestor(of: find.text('Tax (optional)'), matching: fields),
        '1,800',
      );
      await _tap(tester, find.text('Save expense'));
      final saved = shop.saved.single as ExpenseModel;
      expect((saved.amount, saved.taxAmount), (10000, 1800));
      expect(saved.paymentMethod, 'cash');
      expect(
        DateTime.now().difference(saved.paidAt!).inMinutes.abs(),
        lessThan(2),
      );
    });

    testWidgets('in cash says whether it came out of the drawer', (
      tester,
    ) async {
      Future<bool?> save({bool switchOff = false, String way = 'Cash'}) async {
        final shop = MoneyShop();
        await shop.show(
          tester,
          const ExpenseEditorScreen(),
          size: const Size(390, 2000),
        );
        await tester.enterText(
          find.ancestor(
            of: find.text('Amount'),
            matching: find.byType(TextFormField),
          ),
          '120',
        );
        await _tap(tester, find.text(way));
        final asks = find.text('Taken out of the drawer');
        expect(asks, way == 'Cash' ? findsOneWidget : findsNothing);
        if (switchOff) await _tap(tester, asks);
        await _tap(tester, find.text('Save expense'));
        return (shop.saved.single as ExpenseModel).fromDrawer;
      }

      expect(await save(), isTrue);
      expect(await save(switchOff: true), isFalse);
      expect(await save(way: 'UPI'), isFalse);
    });

    testWidgets('keeps the words it was written with', (tester) async {
      final shop = MoneyShop();
      final day = DateTime(2026, 12, 21, 18, 30);
      await shop.show(
        tester,
        ExpenseEditorScreen(
          expense: ExpenseModel(
            id: 'e',
            amount: 90,
            status: ExpenseStatus.paid,
            paymentMethod: 'PhonePe',
            paidAt: day.add(const Duration(days: 2)),
            expenseDate: day,
            createdAt: day,
            updatedAt: day,
          ),
        ),
        size: const Size(390, 2000),
      );
      await _tap(tester, find.text('Save changes'));
      final saved = shop.saved.single as ExpenseModel;
      expect(saved.paymentMethod, 'PhonePe');
      expect(saved.paidAt, day.add(const Duration(days: 2)));
    });
  });
}
