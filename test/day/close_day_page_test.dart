import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/day_closing_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/screens/day/close_day_screen.dart';
import 'package:stock_management/screens/home/today_card.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/screen_shots.dart';
import 'day_test_app.dart';

const _tall = Size(390, 2400);

Future<void> _tap(WidgetTester tester, Finder what) async {
  // On a small phone what is further down is not there yet.
  for (var i = 0; i < 30 && what.evaluate().isEmpty; i++) {
    // On a computer the two halves scroll by themselves.
    for (final half in {
      find.byType(ListView).first,
      find.byType(ListView).last,
    }) {
      await tester.drag(half, const Offset(0, -250));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  await tester.ensureVisible(what);
  // Until the page has come to rest it takes no touch.
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.ensureVisible(what);
  await tester.pump();
  await tester.tap(what);
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _count(WidgetTester tester, String amount) async {
  await tester.enterText(find.byKey(const Key('drawer-count')), amount);
  await _tap(tester, find.byKey(const Key('drawer-check')));
}

/// Yesterday 2,000 stayed. Today 4,000 in cash, 340 by UPI and 450 on credit.
DayShop _shop() => DayShop()
  ..bills = [
    DayShop.bill('INV-1', 4000, on: DayShop.at(11), customer: 'Sita'),
    DayShop.bill('INV-2', 340, on: DayShop.at(12), ways: {'upi': 340}),
    DayShop.bill(
      'INV-3',
      450,
      on: DayShop.at(13),
      ways: const {},
      customer: 'Ramesh',
    ),
  ]
  ..closings = [
    DayClosing(
      day: DateTime(2026, 12, 24),
      closedAt: DayShop.at(21, 5, 1),
      counted: 7000,
      shouldBe: 7000,
      stays: 2000,
    ),
  ];

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  testWidgets('when all fits: type, check, pull, and the card is there', (
    tester,
  ) async {
    final shop = _shop();
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    expect(find.text('₹4,790'), findsOneWidget);
    // Nothing gives the answer away.
    expect(find.textContaining('6,000'), findsNothing);
    await _count(tester, '6,000');
    expect(find.text('Stayed on Thursday'), findsOneWidget);
    expect(find.text('Right'), findsOneWidget);
    expect(find.text('What could it be?'), findsNothing);
    // As much as last time stays, without being asked.
    expect(find.text('₹4,000 goes home.'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('pull-shutter')));

    final closing = shop.saved.single as DayClosing;
    expect(closing.day, DateTime(2026, 12, 25));
    expect((closing.counted, closing.shouldBe), (6000, 6000));
    expect((closing.start, closing.stays), (2000, 2000));
    expect((closing.sold, closing.bills), (4790, 3));
    expect((closing.onCredit, closing.creditPeople), (450, 1));
    expect(closing.ways, {'cash': 4000, 'upi': 340});
    expect(find.text('Sold ₹4,790 (3 bills)'), findsOneWidget);
    expect(find.text('Cash counted: right'), findsOneWidget);
    expect(find.byKey(const Key('day-send')), findsOneWidget);
    expect(find.byKey(const Key('pull-shutter')), findsNothing);
  });

  testWidgets('everything can be left out', (tester) async {
    final shop = _shop();
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    await _tap(tester, find.byKey(const Key('pull-shutter')));
    final closing = shop.saved.single as DayClosing;
    expect((closing.isClosed, closing.isCounted), (true, false));
    expect(find.textContaining('Cash counted'), findsNothing);
  });

  testWidgets('the shutter can be pulled with a finger', (tester) async {
    final shop = _shop();
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    final front = find.bySemanticsLabel(RegExp('Pull the shutter down'));
    await tester.drag(front, const Offset(0, 14));
    await tester.pump(const Duration(seconds: 1));
    expect(shop.saved, isEmpty, reason: 'only a little');
    await tester.drag(front, const Offset(0, 90));
    await tester.pump(const Duration(seconds: 1));
    expect(shop.saved, hasLength(1));
  });

  testWidgets('340 too much: one tap puts it right', (tester) async {
    final shop = _shop();
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    await _count(tester, '6340');
    expect(find.text('₹340 too much'), findsOneWidget);
    expect(
      find.text('Bill INV-2, ₹340, is written as UPI. Was it cash?'),
      findsOneWidget,
    );
    await _tap(tester, find.text('It was cash'));
    expect(shop.saved, ['INV-2/INV-2-0 is cash']);
    expect(find.text('Right'), findsOneWidget);
    expect(find.text('What could it be?'), findsNothing);
  });

  testWidgets('50 short: the tea of every day, written with one tap', (
    tester,
  ) async {
    final shop = _shop()
      ..expenses = [
        for (final ago in [1, 2])
          ExpenseModel(
            id: 'tea$ago',
            customCategory: 'Tea',
            amount: 50,
            status: ExpenseStatus.paid,
            paymentMethod: 'cash',
            expenseDate: DayShop.at(16, 0, ago),
            paidAt: DayShop.at(16, 0, ago),
            createdAt: DayShop.at(16, 0, ago),
            updatedAt: DayShop.at(16, 0, ago),
          ),
      ];
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    await _count(tester, '5950');
    await _tap(tester, find.text('Yes, Tea'));
    final tea = shop.saved.single as ExpenseModel;
    expect((tea.categoryLabel, tea.total), ('Tea', 50));
    expect(tea.fromDrawer, isTrue);
    expect(find.text('Right'), findsOneWidget);
  });

  testWidgets('nobody knows is a good answer', (tester) async {
    final shop = _shop();
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    await _count(tester, '5923');
    await _tap(tester, find.text('I don\'t know'));
    expect(
      find.text('That happens. It is written down: ₹77 short.'),
      findsOneWidget,
    );
    await _tap(tester, find.byKey(const Key('pull-shutter')));
    final closing = shop.saved.single as DayClosing;
    expect((closing.gap, closing.why), (-77, 'Nobody knows'));
    expect(find.text('Cash counted: ₹77 short'), findsOneWidget);
  });

  testWidgets('the very first count says that there is nothing to hold it '
      'against, or takes what was in it', (tester) async {
    final shop = _shop()..closings = [];
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    await _count(tester, '4500');
    expect(find.text('There should be'), findsNothing);
    expect(find.textContaining('This is the first count'), findsOneWidget);
    await _tap(tester, find.text('Count again'));
    await tester.enterText(find.byKey(const Key('drawer-start')), '500');
    await _count(tester, '4500');
    expect(find.text('Right'), findsOneWidget);
  });

  testWidgets('counted note by note, few small notes are remembered', (
    tester,
  ) async {
    final shop = _shop();
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    await _tap(tester, find.byKey(const Key('by-notes')));
    await tester.enterText(find.byKey(const Key('pad-500')), '11');
    await tester.enterText(find.byKey(const Key('pad-20')), '25');
    await tester.pump();
    await _tap(tester, find.byKey(const Key('drawer-check')));
    expect(find.text('Right'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('pull-shutter')));
    final closing = shop.saved.single as DayClosing;
    expect(closing.pad, {500: 11, 20: 25});
    expect(closing.bring, [10, 50]);
    expect(find.text('Tomorrow: bring ₹10 and ₹50 notes'), findsOneWidget);
  });

  testWidgets('goods that come back after closing change the card too', (
    tester,
  ) async {
    final shop = _shop();
    shop.bills = [
      DayShop.bill('INV-1', 500, on: DayShop.at(12)),
      DayShop.bill(
        'CN-1',
        200,
        on: DayShop.at(20, 50),
        type: InvoiceType.creditNote,
      ),
    ];
    shop.closings = [
      DayClosing(
        day: DateTime(2026, 12, 25),
        closedAt: DayShop.at(20, 30),
        closedByName: 'Sunil',
        sold: 500,
        bills: 1,
        ways: const {'cash': 500},
      ),
      ...shop.closings,
    ];
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    // The same above and on the card, which goes to the family.
    expect(find.text('₹300'), findsOneWidget);
    expect(find.text('Sold ₹300 (1 bill)'), findsOneWidget);
    expect(find.textContaining('500'), findsNothing);
    expect(
      find.text(
        '₹200 of goods came back after closing. It is in the next count.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('closed twice, both counts stay', (tester) async {
    final shop = _shop();
    shop.closings = [
      DayClosing(
        day: DateTime(2026, 12, 25),
        closedAt: DayShop.at(20, 30),
        closedByName: 'Sunil',
        counted: 5990,
        shouldBe: 6000,
        stays: 1000,
        note: 'Rain',
      ),
      ...shop.closings,
    ];
    shop.bills = [
      DayShop.bill('INV-9', 60, on: DayShop.at(20, 50)),
      ...shop.bills,
    ];
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    expect(find.text('Closed at 8:30 PM by Sunil'), findsOneWidget);
    expect(
      find.text('1 bill after closing, ₹60. It is in the next count.'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Count again'));
    // From the last count on: 1,000 stayed, and 60 came.
    await _count(tester, '1060');
    expect(find.text('Right'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('pull-shutter')));
    final closing = shop.saved.single as DayClosing;
    expect(closing.counted, 1060);
    expect(closing.earlier.single.counted, 5990);
    expect(closing.earlier.single.by, 'Sunil');
    expect(closing.note, 'Rain');
  });

  testWidgets('after midnight it is the evening before that is closed', (
    tester,
  ) async {
    final shop = _shop();
    await shop.show(
      tester,
      const CloseDayScreen(),
      size: _tall,
      now: DateTime(2026, 12, 26, 0, 40),
    );
    expect(find.text('Sold on Friday, 25 Dec'), findsOneWidget);
    await _count(tester, '6000');
    await _tap(tester, find.byKey(const Key('pull-shutter')));
    expect((shop.saved.single as DayClosing).day, DateTime(2026, 12, 25));
  });

  testWidgets('one open shift is counted and closed with the day', (
    tester,
  ) async {
    final shop = _shop()
      ..shifts = [
        RegisterSessionModel(
          id: 's',
          registerName: 'Main',
          openingFloat: 500,
          openedBy: 'owner',
          openedAt: DayShop.at(9),
        ),
      ];
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    await _count(tester, '4500');
    expect(find.text('Right'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('pull-shutter')));
    expect(shop.saved.first, 'shift s closed with 4500.0 of 4500.0');
    expect((shop.saved.last as DayClosing).counted, 4500);
  });

  testWidgets('two counters: a line for each, and none is waited for', (
    tester,
  ) async {
    RegisterSessionModel shift(String id, {double? counted}) =>
        RegisterSessionModel(
          id: id,
          registerName: 'Counter $id',
          openedBy: id,
          openedAt: DayShop.at(9),
          closedAt: counted == null ? null : DayShop.at(20),
          status: counted == null
              ? RegisterSessionStatus.open
              : RegisterSessionStatus.closed,
          countedCash: counted ?? 0,
          expectedCash: 1000,
        );
    final shop = _shop()..shifts = [shift('1', counted: 990), shift('2')];
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    expect(find.text('₹10 short'), findsOneWidget);
    expect(find.text('Not counted yet'), findsOneWidget);
    expect(find.byKey(const Key('drawer-count')), findsNothing);
    await _tap(tester, find.text('Count'));
    expect(shop.opened.single, (AppRoutes.registerSessionDetail, '2'));
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester, find.byKey(const Key('pull-shutter')));
    expect((shop.saved.single as DayClosing).isClosed, isTrue);
  });

  testWidgets('cash that went out is written from here too', (tester) async {
    final shop = _shop();
    await shop.show(tester, const CloseDayScreen(), size: _tall);
    await _tap(tester, find.byKey(const Key('cash-out')));
    await _tap(tester, find.text('Home'));
    await tester.enterText(find.byKey(const Key('cash-amount')), '1000');
    await tester.pump();
    await _tap(tester, find.byKey(const Key('cash-save')));
    expect((shop.saved.single as DrawerMove).amount, -1000);
    await _count(tester, '5000');
    expect(find.text('Right'), findsOneWidget);
    expect(find.text('Taken home'), findsOneWidget);
  });

  testWidgets('somebody without the right to count does not get in', (
    tester,
  ) async {
    await _shop().show(tester, const CloseDayScreen(), as: 'staff');
    expect(find.text('This room is closed'), findsOneWidget);
  });

  testWidgets(
    'who counts and may not see the expenses is not short by the tea',
    (tester) async {
      ExpenseModel paid(String what, double amount, {bool? fromDrawer}) =>
          ExpenseModel(
            id: what,
            customCategory: what,
            amount: amount,
            status: ExpenseStatus.paid,
            paymentMethod: 'cash',
            expenseDate: DayShop.at(16),
            paidAt: DayShop.at(16),
            fromDrawer: fromDrawer,
            createdBy: 'owner',
            createdAt: DayShop.at(16),
            updatedAt: DayShop.at(16),
          );
      const drawer = {
        AppPermissions.viewRegisterSessions,
        AppPermissions.manageRegisterSessions,
      };
      final shop = _shop()
        ..expenses = [paid('Tea', 50, fromDrawer: true), paid('Rent', 900)];
      Future<void> show() => shop.show(
        tester,
        const CloseDayScreen(),
        size: _tall,
        as: 'staff',
        plus: drawer,
      );
      await show();
      expect(find.textContaining('not in this'), findsNothing);
      await _count(tester, '5950');
      expect(find.text('Right'), findsOneWidget);

      // Nobody said that the rent came out of the drawer, so it is a question.
      await show();
      await _count(tester, '5050');
      expect(find.textContaining('You do not see every shop'), findsOneWidget);

      shop.tellsWhatWasPaidOut = false;
      await show();
      expect(
        find.textContaining('Shop expenses are not in this'),
        findsOneWidget,
      );
    },
  );

  group('Home in the evening', () {
    testWidgets('offers to close the day, and then says that it is', (
      tester,
    ) async {
      final shop = _shop();
      const card = Scaffold(body: SingleChildScrollView(child: TodayCard()));
      await shop.show(tester, card, now: DateTime(2026, 12, 25, 15));
      expect(find.text('Close the day'), findsNothing);
      await shop.show(tester, card);
      await _tap(tester, find.byKey(const Key('today-close')));
      expect(shop.opened.last.$1, AppRoutes.closeDay);
      shop.closings = [
        DayClosing(day: DateTime(2026, 12, 25), closedAt: DayShop.at(21)),
      ];
      await shop.show(tester, card);
      expect(find.text('The day is closed'), findsOneWidget);
    });

    testWidgets('gives a manager who may not count the message as before', (
      tester,
    ) async {
      await _shop().show(
        tester,
        const Scaffold(body: SingleChildScrollView(child: TodayCard())),
        as: 'manager',
      );
      expect(find.text('Send today\'s total'), findsOneWidget);
      expect(find.text('Close the day'), findsNothing);
    });
  });

  testWidgets('fits every size, by day and by night, with big letters', (
    tester,
  ) async {
    for (final (size, text, dark) in const [
      (Size(360, 640), 1.0, false),
      (Size(360, 640), 1.3, true),
      (Size(360, 640), 2.0, false),
      (Size(1028, 800), 1.0, false),
      (Size(1216, 800), 1.0, true),
      (Size(1696, 950), 1.0, false),
    ]) {
      final shop = _shop();
      await shop.show(
        tester,
        const CloseDayScreen(),
        size: size,
        text: text,
        dark: dark,
      );
      final why = '$size at $text';
      expect(tester.takeException(), isNull, reason: why);
      await _tap(tester, find.byKey(const Key('by-notes')));
      expect(tester.takeException(), isNull, reason: why);
      await _count(tester, '6340');
      expect(tester.takeException(), isNull, reason: why);
      await _tap(tester, find.byKey(const Key('pull-shutter')));
      expect(tester.takeException(), isNull, reason: why);
      expect(find.byKey(const Key('day-send')), findsOneWidget, reason: why);
    }
  });
}
