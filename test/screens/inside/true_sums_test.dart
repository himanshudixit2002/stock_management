import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/screens/billing/customer_statement_screen.dart';
import 'package:stock_management/screens/credit/who_owes_screen.dart';
import 'package:stock_management/screens/billing/invoice_list_screen.dart';
import 'package:stock_management/widgets/record_card.dart';

import '../../helpers/firebase_test_setup.dart';
import 'money_test_app.dart';

/// Asha has one bill of 1,000 on credit, and 400 of goods came back. The app
/// said 1,000 on the statement, 1,400 on top of Billing, and that the shop owes
/// Asha 400. Every page has to say 600.
void main() {
  setUpAll(setupFirebaseForTests);

  MoneyShop shop() => MoneyShop()
    ..customers = [
      CustomerModel(
        id: 'Asha',
        name: 'Asha Tea Stall',
        phone: '9811100001',
        createdAt: MoneyShop.day(300),
        updatedAt: MoneyShop.day(300),
      ),
    ]
    ..bills = [
      MoneyShop.bill('INV-1', total: 1000, credited: 400, ago: 5),
      MoneyShop.bill(
        'CN-1',
        type: InvoiceType.creditNote,
        total: 400,
        due: 0,
        order: 'INV-1',
        ago: 3,
      ),
      MoneyShop.bill('D-1', total: 7000, status: InvoiceStatus.draft, ago: 2),
      MoneyShop.bill('PRO-1', type: InvoiceType.proforma, total: 5000, due: 0),
      MoneyShop.bill('DC-1', type: InvoiceType.deliveryChallan, total: 300),
      MoneyShop.bill(
        'PUR-1',
        type: InvoiceType.purchase,
        total: 2500,
        paid: 500,
        name: 'Metro',
        customer: 'v1',
      ),
    ];

  testWidgets('the head of Billing: customers by themselves', (tester) async {
    await shop().show(tester, const InvoiceListScreen());
    expect(find.text('To collect'), findsOneWidget);
    expect(find.text('₹600.00'), findsWidgets);
    expect(find.text('₹0.00 paid of ₹600.00'), findsOneWidget);
    expect(find.text('₹1,400.00'), findsNothing);
  });

  testWidgets('and suppliers by themselves', (tester) async {
    await shop().show(tester, const InvoiceListScreen());
    Future<void> kind(String name) async {
      await tester.tap(find.byKey(const Key('bills-kind')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text(name).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await kind("Suppliers' bills");
    expect(find.text('To pay'), findsOneWidget);
    expect(find.text('₹2,000.00'), findsWidgets);
    expect(find.text('₹500.00 paid of ₹2,500.00'), findsOneWidget);

    // Nobody pays a proforma, so there is nothing to add up.
    await kind('Bills before the sale');
    expect(find.text('To collect'), findsNothing);
    expect(find.text('To pay'), findsNothing);
  });

  testWidgets('a draft does not say that it is not paid', (tester) async {
    await shop().show(
      tester,
      const InvoiceListScreen(),
      size: const Size(390, 2400),
    );
    // What stands on the row of one bill.
    List<String> row(String number) => [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.ancestor(
            of: find.textContaining(number),
            matching: find.byType(RecordCard),
          ),
          matching: find.byType(Text),
        ),
      ))
        text.data ?? text.textSpan?.toPlainText() ?? '',
    ];
    final draft = row('D-1');
    expect(draft, containsAll(['₹7,000.00', 'Not finished']));
    expect(draft, isNot(contains('Not paid')));
    expect(
      draft.where((words) => words.contains(RegExp('left|to pay'))),
      isEmpty,
    );
    // The two that wait for money say how much is left, and of what.
    expect(row('INV-1'), containsAll(['₹600.00', 'left of ₹1,000.00']));
    expect(row('PUR-1'), containsAll(['₹2,000.00', 'left of ₹2,500.00']));
  });

  testWidgets('the statement takes the credit note off once', (tester) async {
    await shop().show(
      tester,
      const CustomerStatementScreen(),
      size: const Size(390, 1600),
    );
    Future<void> tap(Finder what) async {
      await tester.tap(what);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tap(find.text('Choose customer'));
    await tap(find.text('Asha Tea Stall').last);
    // 1,000 billed, 400 came back.
    expect(find.text('₹600'), findsOneWidget);
    expect(find.textContaining('D-1'), findsNothing);
    expect(find.text('Goods came back'), findsOneWidget);
  });

  testWidgets('nobody is owed a credit note', (tester) async {
    await shop().show(tester, const WhoOwesScreen());
    expect(find.text('₹600'), findsWidgets);
    await tester.tap(find.text('You owe'));
    await tester.pumpAndSettle();
    expect(find.text('Metro'), findsOneWidget);
    expect(find.text('Asha Tea Stall'), findsNothing);
    expect(find.text('₹2,000'), findsWidgets);
  });
}
