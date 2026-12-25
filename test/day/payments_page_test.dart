import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/drawer_move_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/screens/billing/payments_ledger_screen.dart';
import 'package:stock_management/screens/day/day_book_home.dart';
import 'package:stock_management/services/day_book_service.dart';
import 'package:stock_management/utils/currency.dart';
import 'package:stock_management/utils/khata.dart';
import 'package:stock_management/widgets/khata/khata_slip.dart';
import 'package:stock_management/widgets/records.dart';

import '../helpers/firebase_test_setup.dart';
import 'day_test_app.dart';

/// The payments: the money of the Day book, one line for each time it came or
/// went.
void main() {
  setUpAll(setupFirebaseForTests);

  /// Sharma ji paid 2,250.50 in two ways, for the old book and three bills. The
  /// shop paid a supplier, the rent, and gave some back.
  DayShop shop() {
    final open = [
      for (final (id, total) in [
        ('B-1', 800.0),
        ('B-2', 650.0),
        ('B-3', 900.0),
      ])
        DayShop.bill(
          id,
          total,
          on: DayShop.at(11, 0, 9),
          ways: const {},
          customer: 'Sharma ji',
        ),
    ];
    ReceiptModel draft(String id, List<MoneyWay> ways, KhataSide side) =>
        ReceiptModel(
          id: id,
          partyId: side == KhataSide.customer ? 'Sharma ji' : 'Gupta Traders',
          partyName: side == KhataSide.customer ? 'Sharma ji' : 'Gupta Traders',
          side: side,
          date: DayShop.at(16),
          createdAt: DayShop.at(16),
          ways: ways,
          takenByName: 'Ravi',
        );
    final got = planTake(
      draft: draft('got', const [
        MoneyWay('cash', 1000),
        MoneyWay('upi', 1250.5),
      ], KhataSide.customer),
      bills: open,
      khata: const KhataModel(partyId: 'Sharma ji', old: 100, oldLeft: 100),
    );
    final bought = DayShop.bill(
      'P-1',
      5000,
      on: DayShop.at(10, 0, 3),
      ways: const {},
      customer: 'Gupta Traders',
      type: InvoiceType.purchase,
    );
    final paid = planTake(
      draft: draft('paid', const [MoneyWay('bank', 2000)], KhataSide.supplier),
      bills: [bought],
    );
    return DayShop()
      ..bills = [
        for (final (bill, _) in [...got.bills, ...paid.bills]) bill,
        DayShop.bill('S-1', 99.5, on: DayShop.at(12), customer: 'Sita'),
        DayShop.bill('S-0', 300, on: DayShop.at(12, 0, 1), customer: 'Imran'),
      ]
      ..slips = [got.receipt, paid.receipt]
      ..expenses = [
        ExpenseModel(
          id: 'rent',
          category: ExpenseCategory.rent,
          amount: 1200,
          status: ExpenseStatus.paid,
          paymentMethod: 'upi',
          expenseDate: DayShop.at(9),
          createdAt: DayShop.at(9),
          updatedAt: DayShop.at(9),
        ),
      ]
      ..cashNotes = [
        for (final (kind, amount) in [
          (DrawerMoveKind.supplier, -150.0),
          (DrawerMoveKind.home, -500.0),
        ])
          DrawerMove(
            id: kind.name,
            kind: kind,
            amount: amount,
            at: DayShop.at(18),
            supplierName: kind == DrawerMoveKind.supplier ? 'Amul' : '',
          ),
      ];
  }

  const tall = Size(390, 1600);

  testWidgets(
    'one slip is one line, and a day comes to what the Day book says',
    (tester) async {
      final day = shop();
      await day.show(tester, const PaymentsLedgerScreen(), size: tall);
      expect(find.text('Sharma ji'), findsOneWidget);
      expect(find.text('+ ₹2,250.50'), findsOneWidget);
      expect(
        find.text('Cash and UPI, Old balance and 3 bills'),
        findsOneWidget,
      );
      final book = DayBookService.build(
        date: DayShop.at(0),
        invoices: day.bills,
        expenses: day.expenses,
        notes: day.cashNotes,
        slips: day.slips,
      );
      expect(
        find.text(
          '${Money.short('₹', book.totalInflow)} in, '
          '${Money.short('₹', book.totalOutflow)} out',
        ),
        findsOneWidget,
      );
      expect(book.totalInflow, 2350);
      expect(book.totalOutflow, 3350);
      expect(find.text('₹300 in'), findsOneWidget, reason: 'yesterday');
      // Money carried home was paid to nobody.
      expect(find.textContaining('500'), findsNothing);

      // Only what lies in the drawer.
      await tester.ensureVisible(find.text('Cash'));
      await tester.tap(find.text('Cash'));
      await tester.pumpAndSettle();
      expect(find.text('+ ₹1,000'), findsOneWidget);
      expect(find.text('₹1,099.50 in, ₹150 out'), findsOneWidget);
    },
  );

  testWidgets('its line opens the slip, the bill or the expense', (
    tester,
  ) async {
    final day = shop();
    await day.show(tester, const PaymentsLedgerScreen(), size: tall);
    await tester.tap(find.text('Sharma ji'));
    await tester.pumpAndSettle();
    expect(find.byType(KhataSlip), findsOneWidget);
    expect(find.text('Bill B-2'), findsOneWidget);
    Navigator.pop(tester.element(find.byType(KhataSlip)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sita'));
    await tester.pumpAndSettle();
    expect(day.opened.last, (AppRoutes.invoiceDetail, 'S-1'));

    // The same from the page of the day.
    await day.show(tester, const DayBookHome(), size: const Size(390, 2600));
    await tester.tap(find.textContaining('Old credit paid').first);
    await tester.pumpAndSettle();
    expect(find.byType(KhataSlip), findsOneWidget);
  });

  testWidgets('a helper sees who paid, and no sums of the shop', (
    tester,
  ) async {
    final day = shop();
    await day.show(
      tester,
      const PaymentsLedgerScreen(),
      size: tall,
      as: 'staff',
    );
    expect(find.text('Sharma ji'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    for (final word in ['Gupta Traders', 'Amul', 'Rent', '₹2,350']) {
      expect(find.textContaining(word), findsNothing, reason: word);
    }
    expect(find.textContaining(' in'), findsNothing);
  });

  testWidgets(
    'whoever has the reports but not the costs has the same sums, and '
    'the bill of the supplier stays shut',
    (tester) async {
      final day = shop();
      await day.show(
        tester,
        const PaymentsLedgerScreen(),
        size: tall,
        as: 'manager',
        without: {AppPermissions.viewCosts},
      );
      expect(find.textContaining('₹2,350 in, '), findsOneWidget);
      // The rent is not theirs to see either, and the sum says what is missing.
      expect(
        find.textContaining('Shop expenses and cash put in'),
        findsOneWidget,
      );
      await tester.tap(find.text('Gupta Traders'));
      await tester.pumpAndSettle();
      expect(find.byType(KhataSlip), findsNothing);
      expect(day.opened, isEmpty);
    },
  );

  testWidgets('one tap hides every amount', (tester) async {
    for (final size in [tall, const Size(1440, 1200)]) {
      await shop().show(tester, const PaymentsLedgerScreen(), size: size);
      final amounts = find.textContaining(RegExp(r'₹\s?\d'));
      expect(amounts, findsWidgets);
      await tester.tap(find.byKey(const Key('hide-amounts')));
      await tester.pumpAndSettle();
      expect(amounts, findsNothing, reason: '$size');
    }
  });

  testWidgets('fits, small and big, by day and by night', (tester) async {
    for (final (size, text, dark) in [
      (const Size(360, 640), 1.0, false),
      (const Size(360, 640), 1.3, true),
      (const Size(360, 640), 2.0, false),
      (const Size(1028, 760), 1.0, false),
      (const Size(1216, 860), 1.0, true),
      (const Size(1696, 1000), 1.0, false),
    ]) {
      final day = shop();
      await day.show(
        tester,
        const DayBookHome(view: DayBookView.payments),
        size: size,
        text: text,
        dark: dark,
      );
      expect(tester.takeException(), isNull, reason: '$size $text');
      if (size.width > 1000) {
        expect(find.byType(NameCell), findsNWidgets(6), reason: '$size');
        expect(find.text('Old balance and 3 bills'), findsOneWidget);
      }
    }
  });
}
