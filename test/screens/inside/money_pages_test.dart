import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/budget_model.dart';
import 'package:stock_management/models/commission_plan_model.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/price_list_model.dart';
import 'package:stock_management/models/recurring_invoice_model.dart';
import 'package:stock_management/screens/billing/create_invoice_screen.dart';
import 'package:stock_management/screens/billing/customer_statement_screen.dart';
import 'package:stock_management/screens/billing/invoice_detail_screen.dart';
import 'package:stock_management/screens/billing/invoice_list_screen.dart';
import 'package:stock_management/screens/billing/payments_ledger_screen.dart';
import 'package:stock_management/screens/billing/recurring_invoice_editor_screen.dart';
import 'package:stock_management/screens/billing/recurring_invoice_list_screen.dart';
import 'package:stock_management/screens/budgets/budget_detail_screen.dart';
import 'package:stock_management/screens/budgets/budget_editor_screen.dart';
import 'package:stock_management/screens/budgets/budget_list_screen.dart';
import 'package:stock_management/screens/commissions/commission_plan_editor_screen.dart';
import 'package:stock_management/screens/commissions/commission_plan_list_screen.dart';
import 'package:stock_management/screens/commissions/commission_statement_screen.dart';
import 'package:stock_management/screens/credit/who_owes_screen.dart';
import 'package:stock_management/screens/expenses/expense_editor_screen.dart';
import 'package:stock_management/screens/expenses/expense_list_screen.dart';
import 'package:stock_management/screens/pricing/price_list_editor_screen.dart';
import 'package:stock_management/screens/pricing/price_list_screen.dart';
import 'package:stock_management/screens/register/register_session_detail_screen.dart';
import 'package:stock_management/screens/register/register_session_list_screen.dart';
import 'package:stock_management/utils/date_formats.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'money_test_app.dart';

/// Words that must be on the page when it opens, and the page.
typedef _Page = (List<String>, Widget Function(MoneyShop));

final _toRead = <_Page>[
  (['Billing', 'To collect', 'New bill'], (_) => const InvoiceListScreen()),
  (
    ['Left to pay', '₹12,34,56,789.50', longName],
    (_) => const InvoiceDetailScreen(invoiceId: 'INV-2026-27/000007'),
  ),
  (['Walk-in customer'], (_) => const InvoiceDetailScreen(invoiceId: 'INV-8')),
  (
    ['Goods came back', 'CAME BACK'],
    (_) => const InvoiceDetailScreen(invoiceId: 'CN-1'),
  ),
  (['Received', 'Paid out'], (_) => const PaymentsLedgerScreen()),
  (
    ['1 bill to make now', 'Due now'],
    (_) => const RecurringInvoiceListScreen(),
  ),
  (
    ['For which customer?', 'Choose customer'],
    (_) => const CustomerStatementScreen(),
  ),
  (
    ['You gave', longName, 'Make PDF'],
    (_) => const CustomerStatementScreen(customerId: 'long'),
  ),
  (['To collect', 'To ask', 'You owe'], (_) => const WhoOwesScreen()),
  (['Price lists', '12.5%', 'New list'], (_) => const PriceListScreen()),
  (['Spent', 'Not paid', 'Add expense'], (_) => const ExpenseListScreen()),
  ([longName, 'Running now', 'New budget'], (_) => const BudgetListScreen()),
  (
    ['Planned result', 'Result so far'],
    (_) => const BudgetDetailScreen(budgetId: 'b1'),
  ),
  (
    ['Open now', 'Counter 1', 'Open shift'],
    (_) => const RegisterSessionListScreen(),
  ),
  (
    ['Sales so far, 0 bills', 'Count the drawer'],
    (_) => const RegisterSessionDetailScreen(sessionId: 'open'),
  ),
  (
    ['Sales, 1 bill', 'Closed'],
    (_) => const RegisterSessionDetailScreen(sessionId: 'right'),
  ),
  (['2.5%', 'of sales', 'New plan'], (_) => const CommissionPlanListScreen()),
  (['Commission', 'Asha Kulkarni'], (_) => const CommissionStatementScreen()),
];

final _toFillIn = <_Page>[
  (['Who buys?', longName], (_) => const CreateInvoiceScreen()),
  (
    ["A supplier's bill", 'Save the bill', 'Finish it later'],
    (_) => const CreateInvoiceScreen(
      start: NewBillStart(kind: InvoiceType.purchase),
    ),
  ),
  (
    ['Edit repeating bill', 'Who to bill'],
    (s) => RecurringInvoiceEditorScreen(schedule: s.schedules.first),
  ),
  (
    ['Change a price list', 'The list'],
    (s) => PriceListEditorScreen(list: s.priceLists.first),
  ),
  (
    ['Kind of expense', 'Accountant and other fees'],
    (s) => ExpenseEditorScreen(
      expense: s.expenses.firstWhere((e) => e.amount == hugeAmount),
    ),
  ),
  (
    ['Edit budget', '3 months'],
    (s) => BudgetEditorScreen(budget: s.budgets.first),
  ),
  (
    ['Edit plan', 'On sales'],
    (s) => CommissionPlanEditorScreen(plan: s.plans.first),
  ),
];

/// Width, height, letters and night. Every two of them meet once.
const _looks = [
  (320.0, 640.0, 1.4, false),
  (320.0, 640.0, 1.0, true),
  (390.0, 844.0, 1.0, false),
  (390.0, 844.0, 1.4, true),
];

/// Words in a column so narrow that they stand there almost letter by letter.
/// Nothing overflows then, and still nobody can read them.
List<String> _squeezed(WidgetTester tester) => [
  for (final p in tester.allRenderObjects.whereType<RenderParagraph>())
    if (p.text.toPlainText().trim() case final words when words.length > 4)
      if (p.getMaxIntrinsicWidth(double.infinity) > p.size.width + 1 &&
          p.size.width < 3.5 * p.textScaler.scale(p.text.style?.fontSize ?? 14))
        words,
];

Finder _field(String text) => find.widgetWithText(TextField, text);

/// Lets sheets, dialogs and pages come and go.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pump();
  await tester.tap(what);
  await _settle(tester);
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  for (final (kind, pages) in [
    ('pages to read', _toRead),
    ('pages to fill in', _toFillIn),
  ]) {
    testWidgets('$kind fit on small and big phones, by day and by night', (
      tester,
    ) async {
      for (final (width, height, text, dark) in _looks) {
        for (final (words, page) in pages) {
          final shop = MoneyShop();
          await shop.show(
            tester,
            page(shop),
            size: Size(width, height),
            text: text,
            dark: dark,
          );
          final where = '$words, $width wide, letters x$text';
          for (final word in words) {
            expect(find.text(word), findsWidgets, reason: 'no $word in $where');
          }
          void check() {
            expect(tester.takeException(), isNull, reason: where);
            expect(_squeezed(tester), isEmpty, reason: where);
          }

          check();
          // And everything that has to be scrolled to, all at once.
          tester.view.physicalSize = Size(width, 4000);
          await tester.pump(const Duration(milliseconds: 300));
          check();
        }
      }
    });
  }

  testWidgets('a credit note opens the bill it is for', (tester) async {
    final shop = MoneyShop();
    const tall = Size(390, 1500);
    await shop.show(
      tester,
      const InvoiceDetailScreen(invoiceId: 'CN-1'),
      size: tall,
    );
    expect(find.text('Customer order'), findsNothing);
    // The money goes the other way: nothing of it is due from the customer.
    expect(find.text('Left to pay'), findsNothing);
    await _tap(tester, find.text('Bill INV-1'));
    expect(shop.opened, [(AppRoutes.invoiceDetail, 'INV-1')]);

    // A sale made from an order still opens the order. And what a credit note
    // took off it stands there, or total, paid and due would not add up.
    shop
      ..opened.clear()
      ..bills = [
        MoneyShop.bill('INV-9', order: 'SO-4', total: 1000, credited: 400),
      ];
    await shop.show(
      tester,
      const InvoiceDetailScreen(invoiceId: 'INV-9'),
      size: tall,
    );
    expect(find.text('−₹400.00'), findsOneWidget);
    expect(find.text('₹600.00'), findsOneWidget);
    expect(find.text('₹600 LEFT'), findsOneWidget);
    await _tap(tester, find.text('Customer order'));
    expect(shop.opened, [(AppRoutes.salesOrderDetail, 'SO-4')]);
  });

  testWidgets('nobody reads how much cash there should be before the count', (
    tester,
  ) async {
    // 2,000 at the start, 500 sold in cash, 150 taken out.
    final shop = MoneyShop()
      ..bills = [
        MoneyShop.bill(
          'INV-9',
          total: 500,
          paid: 500,
          till: 'open',
          payments: [
            PaymentRecord(id: 'p', amount: 500, date: MoneyShop.day(0)),
          ],
        ),
      ];
    await shop.show(tester, const RegisterSessionListScreen());
    expect(find.text('₹2,000.00'), findsOneWidget);
    expect(find.text('at the start'), findsOneWidget);
    expect(find.textContaining('2,350'), findsNothing);

    await shop.show(
      tester,
      const RegisterSessionDetailScreen(sessionId: 'open'),
      size: const Size(390, 1200),
    );
    expect(find.textContaining('2,350'), findsNothing);
    expect(find.text('Close the shift'), findsNothing);
    await tester.enterText(find.byKey(const Key('drawer-count')), '2300');
    await _tap(tester, find.text('Check'));
    expect(find.text('₹2,350'), findsOneWidget);
    expect(find.text('₹50 short'), findsOneWidget);
    await _tap(tester, find.text('Close the shift'));
    expect(shop.saved, ['counted 2300.0, expected 2350.0']);
  });

  testWidgets('a schedule keeps the numbers of a row when one above goes', (
    tester,
  ) async {
    InvoiceItem item(String id, String name, int many, double price) =>
        InvoiceItem(
          productId: id,
          productName: name,
          quantity: many,
          unitPrice: price,
        );
    final shop = MoneyShop();
    await shop.show(
      tester,
      RecurringInvoiceEditorScreen(
        schedule: RecurringInvoiceModel(
          id: 's',
          title: 'Tea every month',
          customerId: 'Asha',
          customerName: 'Asha Tea Stall',
          items: [
            item('tea', 'Assam Tea 250g', 2, 118),
            // The same product twice, as somebody may well want it.
            item('salt', 'Tata Salt 1kg', 7, 28),
            item('salt', 'Tata Salt 1kg', 40, 26),
          ],
          startDate: MoneyShop.day(800),
          nextRunAt: MoneyShop.day(-3),
          createdAt: MoneyShop.day(800),
          updatedAt: MoneyShop.day(9),
        ),
      ),
      size: const Size(390, 2000),
    );
    await _tap(tester, find.byTooltip('Remove').first);
    expect(find.text('Assam Tea 250g'), findsNothing);
    for (final gone in ['2', '118.00']) {
      expect(_field(gone), findsNothing, reason: gone);
    }
    for (final kept in ['7', '28.00', '40', '26.00']) {
      expect(_field(kept), findsOneWidget, reason: kept);
    }
    await _tap(tester, find.byTooltip('Remove').first);
    expect(_field('40'), findsOneWidget);
    expect(_field('7'), findsNothing);

    // It began long ago, and its first day can still be looked at.
    await _tap(tester, find.text('First bill'));
    expect(tester.takeException(), isNull);
    await _tap(tester, find.text('Cancel'));

    await _tap(tester, find.text('Save'));
    final saved = shop.saved.single as RecurringInvoiceModel;
    expect(
      (saved.items.single.quantity, saved.items.single.unitPrice),
      (40, 26),
    );
  });

  testWidgets('a price list keeps the numbers of a row when one above goes', (
    tester,
  ) async {
    final shop = MoneyShop();
    await shop.show(
      tester,
      PriceListEditorScreen(
        list: PriceListModel(
          id: 'l',
          name: 'Shopkeeper rate',
          // Over since a month: the day can still be changed.
          validUntil: MoneyShop.day(30),
          entries: const [
            PriceListEntry(productId: 'tea', productName: 'Tea', value: 5),
            PriceListEntry(
              productId: 'salt',
              productName: 'Salt',
              value: 7,
              minQuantity: 10,
            ),
          ],
          createdAt: MoneyShop.day(90),
          updatedAt: MoneyShop.day(90),
        ),
      ),
      size: const Size(390, 2000),
    );
    await _tap(tester, find.byTooltip('Remove').first);
    expect(find.text('Tea'), findsNothing);
    expect(_field('5.0'), findsNothing);
    expect(_field('7.0'), findsOneWidget);
    expect(_field('10'), findsOneWidget);

    await _tap(tester, find.text('Valid until'));
    expect(tester.takeException(), isNull);
    await _tap(tester, find.text('Cancel'));

    await _tap(tester, find.text('Save'));
    final entry = (shop.saved.single as PriceListModel).entries.single;
    expect((entry.productId, entry.value, entry.minQuantity), ('salt', 7, 10));
  });

  testWidgets(
    'the customers of a price list are ticked in a list of their own',
    (tester) async {
      final shop = MoneyShop();
      await shop.show(tester, const PriceListEditorScreen());
      expect(find.text('Nobody is on this list yet'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('choose-customers')));
      await tester.tap(find.byKey(const Key('choose-customers')));
      await tester.pumpAndSettle();
      final first = tester.widget<CheckboxListTile>(
        find.byType(CheckboxListTile).first,
      );
      final name = (first.title! as Text).data!;
      await tester.tap(find.byType(CheckboxListTile).first);
      await tester.pumpAndSettle();
      expect(find.text('1 customer'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('1 customer is on this list'), findsOneWidget);
      await tester.tap(find.byTooltip('Take $name off the list'));
      await tester.pumpAndSettle();
      expect(find.text('Nobody is on this list yet'), findsOneWidget);
    },
  );

  testWidgets('an expense has a simple name, and a budget saves the old one', (
    tester,
  ) async {
    BudgetModel quarter(int month) => BudgetModel(
      id: '',
      name: '',
      period: BudgetPeriod.quarter,
      periodStart: DateTime(2026, month),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    expect([1, 4, 7, 10].map((m) => quarter(m).periodLabel), [
      'Jan to Mar 2026',
      'Apr to Jun 2026',
      'Jul to Sep 2026',
      'Oct to Dec 2026',
    ]);
    // One that was saved before the names changed.
    const line = BudgetLine(
      type: BudgetLineType.expense,
      categoryKey: 'freightOut',
      label: 'Freight out',
    );
    expect(line.displayLabel, 'Sending goods');
    expect(
      const BudgetLine(
        type: BudgetLineType.purchases,
        label: 'Buying stock',
      ).displayLabel,
      'Buying stock',
    );

    final shop = MoneyShop();
    await shop.show(
      tester,
      const BudgetEditorScreen(),
      size: const Size(390, 1500),
    );
    await tester.enterText(find.byType(TextFormField).first, 'December plan');
    await _tap(tester, find.text('Add an expense'));
    await _tap(tester, find.text('Light, water, phone'));
    final amounts = find.widgetWithText(TextFormField, 'Amount');
    expect(amounts, findsNWidgets(3));
    await tester.enterText(amounts.last, '2500');
    await _tap(tester, find.text('Save'));
    final saved = (shop.saved.single as BudgetModel).lines.single;
    expect((saved.categoryKey, saved.amount), ('utilities', 2500));
    expect(saved.toMap()['label'], 'Utilities');
    expect(saved.displayLabel, 'Light, water, phone');
    expect(
      ExpenseModel.categoryLabelOf(ExpenseCategory.professionalFees),
      'Accountant and other fees',
    );
  });

  testWidgets('a number nobody touched is saved as it was, with its paise', (
    tester,
  ) async {
    const tall = Size(390, 1800);
    final shop = MoneyShop();
    final plan = shop.plans.first.copyWith(minimumSaleValue: 499.75);
    await shop.show(tester, CommissionPlanEditorScreen(plan: plan), size: tall);
    await _tap(tester, find.text('Save'));
    expect((shop.saved.last as CommissionPlanModel).minimumSaleValue, 499.75);

    final budget = shop.budgets.single;
    expect(budget.lines[1].amount, 5000.5);
    await shop.show(tester, BudgetEditorScreen(budget: budget), size: tall);
    expect(_field('5000.5'), findsOneWidget);
  });

  testWidgets('a total is the sum of what stands below it, to the paisa', (
    tester,
  ) async {
    final shop = MoneyShop()
      ..bills = [
        for (final (id, paid) in [('INV-1', 100.55), ('INV-2', 200.2)])
          MoneyShop.bill(id, total: paid, paid: paid, ago: 0),
      ];
    await shop.show(tester, const PaymentsLedgerScreen());
    expect(find.text('+₹100.55'), findsOneWidget);
    expect(find.text('₹300.75'), findsOneWidget);

    shop.expenses.removeWhere((e) => e.amount == hugeAmount);
    await shop.show(tester, const ExpenseListScreen());
    // 12,000 and 850 paid, 2,140.55 not.
    expect(find.text('₹14,990.55'), findsOneWidget);
    expect(find.text('₹2,140.55'), findsNWidgets(2));

    // Two and a half percent of both bills, without their tax.
    await shop.show(tester, const CommissionStatementScreen());
    final each = find.text('₹6.37');
    expect(each, findsNWidgets(2), reason: 'the total and the one person');
  });

  testWidgets('the list of bills says "none" and "not paid" only when true', (
    tester,
  ) async {
    final shop = MoneyShop()
      ..bills = []
      ..billsHaveCome = false;
    // What the shop spent is a payment too, and cash put into the drawer.
    shop.expenses = [];
    shop.shifts = [];
    for (final (page, none) in const [
      (InvoiceListScreen(), 'No bills yet'),
      (PaymentsLedgerScreen(), 'No payments yet'),
    ]) {
      shop.billsHaveCome = false;
      await shop.show(tester, page);
      expect(find.text(none), findsNothing);
      shop.billsHaveCome = true;
      await shop.show(tester, page);
      expect(find.text(none), findsOneWidget);
    }

    shop.bills = [
      MoneyShop.bill('INV-6', status: InvoiceStatus.cancelled),
      MoneyShop.bill('INV-7', status: InvoiceStatus.overdue, ago: 16),
    ];
    await shop.show(tester, const InvoiceListScreen());
    // Only the late one. Nobody owes a cancelled bill.
    expect(find.text('to pay'), findsOneWidget);
    expect(find.text('1 day late'), findsOneWidget);
    await _tap(
      tester,
      find.text('INV-7, ${AppDates.day.format(MoneyShop.day(16))}'),
    );
    expect(shop.opened, [(AppRoutes.invoiceDetail, 'INV-7')]);
  });

  testWidgets('what could not be done with a bill says why', (tester) async {
    for (final (bill, steps, done) in const [
      ('INV-3', ['Cancel this bill', 'Yes, cancel it'], 'Bill cancelled'),
      ('DC-1', ['Cancel this bill', 'Yes, cancel it'], 'Bill cancelled'),
    ]) {
      for (final why in ['There is no internet now.', null]) {
        final shop = MoneyShop()..refuses = why;
        await shop.show(tester, InvoiceDetailScreen(invoiceId: bill));
        await _tap(tester, find.byTooltip('What else can be done'));
        for (final step in steps) {
          await _tap(tester, find.text(step));
        }
        final where = '$steps, refused: ${why != null}';
        expect(find.text(why ?? done), findsOneWidget, reason: where);
        expect(shop.saved, hasLength(why == null ? 1 : 0), reason: where);
        await tester.pump(const Duration(seconds: 6));
        await _settle(tester);
      }
    }
  });

  testWidgets('the schedules show how often, and make what is due', (
    tester,
  ) async {
    final shop = MoneyShop();
    await shop.show(tester, const RecurringInvoiceListScreen());
    // In front of the name, which can be too long for the card.
    expect(
      find.textContaining('Quarterly, 1 thing, 2 bills made'),
      findsWidgets,
    );
    await _tap(tester, find.text('Make'));
    // Two at 118, and the shop's 18 percent on top, as on any bill of this shop.
    expect(find.textContaining('Total ₹278.48.'), findsOneWidget);
    await _tap(tester, find.text('Make').last);
    expect(shop.saved, ['made [s1]']);
    expect(find.text('1 bill made.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a part of a budget keeps its name on a small phone', (
    tester,
  ) async {
    final shop = MoneyShop();
    await shop.show(
      tester,
      BudgetEditorScreen(budget: shop.budgets.single),
      size: const Size(320, 1600),
    );
    final field = find.widgetWithText(TextFormField, '1000');
    final name = tester.getRect(find.text('Accountant and other fees'));
    expect(tester.getRect(field).top, greaterThanOrEqualTo(name.bottom));

    // Turned round, there is room beside it, and what was typed is still there.
    await tester.enterText(field, '77.50');
    tester.view.physicalSize = const Size(700, 1600);
    await _settle(tester);
    final typed = find.widgetWithText(TextFormField, '77.50');
    expect(typed, findsOneWidget);
    expect(
      tester.getRect(typed).left,
      greaterThan(
        tester.getRect(find.text('Accountant and other fees')).center.dx,
      ),
    );
  });

  testWidgets('a new bill keeps its lines apart and its dates readable', (
    tester,
  ) async {
    final shop = MoneyShop();
    await shop.show(
      tester,
      const CreateInvoiceScreen(
        start: NewBillStart(kind: InvoiceType.purchase),
      ),
      size: const Size(320, 1700),
    );
    for (final (i, name) in ['Assam Tea 250g', 'Tata Salt 1kg'].indexed) {
      if (i > 0) await _tap(tester, find.text('Add item'));
      await _tap(tester, find.text('Choose a product'));
      await _tap(tester, find.text(name));
    }
    // Room for the whole tax, and not for "18." of it.
    final tax = find.widgetWithText(TextFormField, 'Tax %');
    expect(tester.getSize(tax.first).width, greaterThan(100));
    final many = find.widgetWithText(TextFormField, 'How many (pcs)');
    await tester.enterText(many.last, '7');
    await _tap(tester, find.byTooltip('Remove line item').first);
    expect(find.text('Assam Tea 250g'), findsNothing);
    expect(_field('7'), findsOneWidget);
    // Seven times 22.40, and 18% on top.
    expect(find.text('₹185.02'), findsOneWidget);

    final today = find.text(AppDates.day.format(DateTime.now()));
    expect(
      tester.renderObject<RenderParagraph>(today.first).didExceedMaxLines,
      isFalse,
    );
    await _tap(tester, find.text('Save the bill'));
    expect(find.text('Which supplier is it from?'), findsOneWidget);
  });

  testWidgets('a statement of a whole year opens any of its bills', (
    tester,
  ) async {
    final shop = MoneyShop()
      ..bills = [
        for (var i = 1; i <= 365; i++) MoneyShop.bill('INV-$i', ago: 365 - i),
      ];
    await shop.show(tester, const CustomerStatementScreen(customerId: 'Asha'));
    await _tap(tester, find.byTooltip('Which days'));
    await _tap(tester, find.text('From the beginning'));
    // Only the page that is open gets built, not the year.
    expect(find.textContaining('Bill INV-').evaluate().length, lessThan(20));
    expect(find.text('Brought forward'), findsOneWidget);
    await _tap(tester, find.text('Bill INV-365'));
    expect(shop.opened, [(AppRoutes.invoiceDetail, 'INV-365')]);
  });
}
