import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/bom_model.dart';
import 'package:stock_management/models/job_work_model.dart';
import 'package:stock_management/models/price_list_model.dart';
import 'package:stock_management/models/recurring_invoice_model.dart';
import 'package:stock_management/models/service_job_model.dart';
import 'package:stock_management/screens/billing/billing_settings_screen.dart';
import 'package:stock_management/screens/billing/credit_note_screen.dart';
import 'package:stock_management/screens/billing/customer_statement_screen.dart';
import 'package:stock_management/screens/billing/payments_ledger_screen.dart';
import 'package:stock_management/screens/billing/record_payment_sheet.dart';
import 'package:stock_management/screens/billing/recurring_invoice_editor_screen.dart';
import 'package:stock_management/screens/billing/recurring_invoice_list_screen.dart';
import 'package:stock_management/screens/billing/vendor_statement_screen.dart';
import 'package:stock_management/screens/budgets/budget_detail_screen.dart';
import 'package:stock_management/screens/budgets/budget_editor_screen.dart';
import 'package:stock_management/screens/budgets/budget_list_screen.dart';
import 'package:stock_management/screens/commissions/commission_plan_editor_screen.dart';
import 'package:stock_management/screens/commissions/commission_plan_list_screen.dart';
import 'package:stock_management/screens/commissions/commission_statement_screen.dart';
import 'package:stock_management/screens/credit/credit_control_screen.dart';
import 'package:stock_management/screens/expenses/expense_editor_screen.dart';
import 'package:stock_management/screens/expenses/expense_list_screen.dart';
import 'package:stock_management/screens/jobwork/create_job_work_screen.dart';
import 'package:stock_management/screens/jobwork/job_work_detail_screen.dart';
import 'package:stock_management/screens/jobwork/job_work_list_screen.dart';
import 'package:stock_management/screens/manufacturing/bom_editor_screen.dart';
import 'package:stock_management/screens/manufacturing/bom_list_screen.dart';
import 'package:stock_management/screens/pricing/price_list_editor_screen.dart';
import 'package:stock_management/screens/pricing/price_list_screen.dart';
import 'package:stock_management/screens/register/register_session_detail_screen.dart';
import 'package:stock_management/screens/register/register_session_list_screen.dart';
import 'package:stock_management/screens/service/create_service_job_screen.dart';
import 'package:stock_management/screens/service/service_job_detail_screen.dart';
import 'package:stock_management/screens/service/service_job_list_screen.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/records.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/make_test_app.dart';
import '../inside/money_test_app.dart' hide longName;
import '../reports/report_test_app.dart' show ReportShop;

/// As a page stands on a computer, with the menu beside it.
Widget _desk(Widget page) => DeskScope(menu: true, child: page);

/// And beside the list it was opened from.
Widget _pane(Widget page) => _desk(PaneScope(close: () {}, child: page));

/// What a page has on a window of 1100, 1440 and 1920.
const _widths = [1028.0, 1216.0, 1696.0];

/// Nothing threw, and no words stand beyond the right edge, but for a row of
/// chips one can push along.
void _fits(WidgetTester tester, String where) {
  expect(tester.takeException(), isNull, reason: where);
  final width = tester.view.physicalSize.width;
  for (final text in find.byType(Text).evaluate()) {
    if (text.findAncestorWidgetOfExactType<SingleChildScrollView>()
        case final v? when v.scrollDirection == Axis.horizontal) {
      continue;
    }
    final box = text.renderObject! as RenderBox;
    final at = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    expect(at.right, lessThanOrEqualTo(width + .5), reason: '$where $text');
  }
}

/// A page, and what must be on it: the headings of its table, its buttons.
typedef _Page = (Widget, List<String>);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The names of the rows, from the top.
List<String> _names(WidgetTester tester) {
  final cells = find.byType(NameCell).evaluate().toList()
    ..sort((a, b) {
      double top(Element e) =>
          (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
      return top(a).compareTo(top(b));
    });
  return [for (final cell in cells) (cell.widget as NameCell).name];
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  Future<MoneyShop> money(
    WidgetTester tester,
    Widget page, {
    double width = 1216,
    double height = 900,
  }) async {
    final app = MoneyShop();
    await app.show(tester, page, size: Size(width, height));
    await _settle(tester);
    return app;
  }

  final parts = [
    const ServicePart(
      productId: 'long',
      productName: longName,
      unit: 'packets',
      quantity: 12345,
      unitPrice: 1234.5,
    ),
  ];
  final recipes = [
    recipe('a', made: 12),
    recipe(
      'long',
      name: longName,
      makes: 'long',
      makesName: '$longName Box',
      each: 1000,
      parts: const [
        BomComponent(
          productId: 'cloth',
          productName: longName,
          quantity: 1234567,
          unit: 'square feet',
          wastagePercent: 2.5,
        ),
      ],
    ),
    recipe('draft', name: 'Draft Shirt', status: BomStatus.draft),
    recipe('old', name: 'Shirt, last year', status: BomStatus.archived),
  ];
  MakeTestApp workshop() => MakeTestApp(
    recipes: recipes,
    jobs: [
      job('a', due: daysAgo(2)),
      job(
        'long',
        number: 'JW-2026-000123',
        product: longName,
        vendor: longName,
        status: JobWorkStatus.partiallyReceived,
        toMake: 1234567,
        back: 123456,
        sent: 9876543,
        due: daysAgo(-3),
        charge: 1234.5,
        unit: 'square feet',
      ),
      job('off', status: JobWorkStatus.cancelled, sentDaysAgo: null),
    ],
    repairs: [
      repair('a', warranty: daysAgo(-90), promised: daysAgo(-2)),
      repair(
        'long',
        number: 'SJ-2026-000123',
        customer: longName,
        product: longName,
        serial: 'MG5-26-0101-LONG-SERIAL-NUMBER-0001',
        status: ServiceJobStatus.awaitingParts,
        parts: parts,
        charges: const [ServiceCharge(label: longName, amount: 1234567.5)],
        promised: daysAgo(2),
      ),
      repair('bare', number: '', customer: '', product: '', serial: ''),
    ],
  );
  Future<MakeTestApp> make(
    WidgetTester tester,
    Widget page, {
    double width = 1216,
    double height = 900,
  }) async {
    final app = workshop();
    await app.pump(tester, page, size: Size(width, height));
    return app;
  }

  final shop = MoneyShop();
  final moneyPages = <_Page>[
    (
      const PaymentsLedgerScreen(),
      ['Who', 'In', 'Out', 'Received', 'Paid out', 'All days', 'UPI'],
    ),
    (
      const ExpenseListScreen(),
      ['What for', 'Day', 'State', 'Amount', 'Spent', 'Add expense', 'All'],
    ),
    (const ExpenseEditorScreen(), ['Total', 'Paid', 'Save expense']),
    (ExpenseEditorScreen(expense: shop.expenses[2]), ['Save changes']),
    (
      const RegisterSessionListScreen(),
      ['Counter', 'Opened', 'Counted', 'Open now', 'Open shift'],
    ),
    (
      const RegisterSessionDetailScreen(sessionId: 'open'),
      ['Count the drawer', 'Put cash in or take it out'],
    ),
    (const RegisterSessionDetailScreen(sessionId: 'short'), ['You counted']),
    (
      const CreditControlScreen(),
      ['Customer', 'Owes', 'How full', 'State', 'WhatsApp', 'Blocked'],
    ),
    (const CommissionPlanListScreen(), ['Plan', 'State', 'Rate', 'New plan']),
    (const CommissionPlanEditorScreen(), ['Create plan', 'Who gets it']),
    (CommissionPlanEditorScreen(plan: shop.plans.single), ['Save changes']),
    (
      const CommissionStatementScreen(),
      ['Who', 'Commission', 'Commission plans', 'Bills of Asha Kulkarni'],
    ),
    (const BudgetListScreen(), ['Budget', 'Spent', 'State', 'New budget']),
    (const BudgetDetailScreen(budgetId: 'b1'), ['Planned', 'So far', 'Result']),
    (const BudgetEditorScreen(), ['Planned result', 'Save budget']),
    (
      const PriceListScreen(),
      ['List', 'Customers', 'All others', 'State', 'New list'],
    ),
    (
      PriceListEditorScreen(list: shop.priceLists.first),
      ['Product', 'They pay', 'Save changes', 'Customers'],
    ),
    (
      const RecurringInvoiceListScreen(),
      ['Schedule', 'Next bill', 'Each time', 'Make', 'New schedule'],
    ),
    (
      RecurringInvoiceEditorScreen(schedule: shop.schedules.first),
      ['How many', 'Before tax', 'Each time', 'Save changes'],
    ),
    (
      const CustomerStatementScreen(),
      ['For which customer?', 'Om Sai Canteen'],
    ),
    (const VendorStatementScreen(), ['For which supplier?']),
    (
      CreditNoteScreen(invoice: shop.bills[2]),
      ['On the bill', 'Issue Credit Note'],
    ),
  ];
  final makePages = <_Page>[
    (
      const ServiceJobListScreen(),
      ['Customer', 'Ready by', 'State', 'To charge', 'New repair'],
    ),
    (const ServiceJobDetailScreen(jobId: 'a'), ['Problem found', 'Add part']),
    (const ServiceJobDetailScreen(jobId: 'long'), ['Cancel this repair']),
    (const CreateServiceJobScreen(), ['Save repair']),
    (
      const JobWorkListScreen(),
      ['What is made', 'Due back', 'Came back', 'State', 'New job'],
    ),
    (const JobWorkDetailScreen(orderId: 'long'), ['Goods came back']),
    (const CreateJobWorkScreen(), ['Save job', 'Use a recipe']),
    (
      const BomListScreen(),
      ['Recipe', 'Enough parts for', 'State', 'Make', 'New recipe'],
    ),
    (const BomEditorScreen(), ['Save recipe', 'Draft', 'Active']),
    (
      BomEditorScreen(bom: recipes[1]),
      ['How many', 'Waste %', 'Uses', 'You have', 'Save changes'],
    ),
  ];

  for (final width in _widths) {
    testWidgets('money pages at ${width.round()}', (tester) async {
      for (final (page, words) in moneyPages) {
        await money(tester, _desk(page), width: width);
        final where = '${page.runtimeType} at $width';
        _fits(tester, where);
        for (final word in words) {
          expect(find.text(word), findsWidgets, reason: 'no $word in $where');
        }
        tester.view.physicalSize = Size(width, 4000);
        await _settle(tester);
        _fits(tester, where);
      }
    });

    testWidgets('pages of making things at ${width.round()}', (tester) async {
      for (final (page, words) in makePages) {
        await make(tester, _desk(page), width: width);
        final where = '${page.runtimeType} at $width';
        _fits(tester, where);
        for (final word in words) {
          expect(find.text(word), findsWidgets, reason: 'no $word in $where');
        }
        tester.view.physicalSize = Size(width, 4000);
        await _settle(tester);
        _fits(tester, where);
      }
    });

    testWidgets('bills and GST at ${width.round()}', (tester) async {
      await ReportShop().pump(
        tester,
        _desk(const BillingSettingsScreen()),
        size: Size(width, 900),
      );
      _fits(tester, 'settings at $width');
      for (final group in ['Getting paid', 'Your bill looks like this']) {
        expect(find.text(group), findsOneWidget);
      }
      // On a big screen two groups stand beside each other.
      final shopTop = tester.getTopLeft(find.text('Your shop, on every bill'));
      final paidTop = tester.getTopLeft(find.text('Getting paid'));
      expect(paidTop.dy == shopTop.dy, width >= 1200);
    });
  }

  testWidgets('records and forms fit beside a list', (tester) async {
    for (final page in [
      const RegisterSessionDetailScreen(sessionId: 'open'),
      const BudgetDetailScreen(budgetId: 'b1'),
      ExpenseEditorScreen(expense: shop.expenses[2]),
      CommissionPlanEditorScreen(plan: shop.plans.single),
    ]) {
      await money(tester, _pane(page), width: 480);
      _fits(tester, '$page in a pane');
    }
    for (final page in const [
      ServiceJobDetailScreen(jobId: 'long'),
      JobWorkDetailScreen(orderId: 'long'),
    ]) {
      await make(tester, _pane(page), width: 480);
      _fits(tester, '$page in a pane');
    }
  });

  testWidgets('the button of a form is in view without scrolling', (
    tester,
  ) async {
    for (final page in [
      const ExpenseEditorScreen(),
      const CommissionPlanEditorScreen(),
      const BudgetEditorScreen(),
      const PriceListEditorScreen(),
      const RecurringInvoiceEditorScreen(),
      CreditNoteScreen(invoice: shop.bills[2]),
    ]) {
      await money(tester, _desk(page));
      final button = tester.getRect(find.byType(ShimmerButton));
      expect(button.bottom, lessThan(900), reason: '$page');
    }
    for (final page in const [
      CreateServiceJobScreen(),
      CreateJobWorkScreen(),
      BomEditorScreen(),
    ]) {
      await make(tester, _desk(page));
      final button = tester.getRect(find.byType(ShimmerButton));
      expect(button.bottom, lessThan(900), reason: '$page');
    }
    // Beside the list of expenses it stands under the form.
    await money(
      tester,
      _pane(ExpenseEditorScreen(expense: shop.expenses[0])),
      width: 480,
    );
    expect(tester.getRect(find.byType(ShimmerButton)).bottom, lessThan(901));
  });

  testWidgets('a click on a heading puts the expenses in order', (
    tester,
  ) async {
    await money(tester, _desk(const ExpenseListScreen()));
    await tester.tap(find.text('Amount'));
    await tester.pump();
    expect(_names(tester).first, 'Accountant and other fees');
    await tester.tap(find.text('Amount'));
    await tester.pump();
    expect(_names(tester), [
      'Sending goods',
      'Light, water, phone',
      'Rent & premises',
      'Accountant and other fees',
    ]);
  });

  testWidgets('a payment is found by its bill, and by its days', (
    tester,
  ) async {
    final app = await money(tester, _desk(const PaymentsLedgerScreen()));
    expect(find.byType(NameCell), findsNWidgets(3));
    await tester.enterText(find.byType(TextField), 'inv-2 500');
    await tester.pump();
    expect(find.byType(NameCell), findsOneWidget);
    await tester.tap(find.byType(NameCell));
    await _settle(tester);
    expect(app.opened.single, (AppRoutes.invoiceDetail, 'INV-2'));

    await money(tester, _desk(const PaymentsLedgerScreen()));
    await tester.tap(find.text('All days'));
    await _settle(tester);
    await tester.tap(find.text('Today').last);
    await _settle(tester);
    expect(find.text('No payments found'), findsOneWidget);
  });

  testWidgets('credit is worked down in a table', (tester) async {
    final app = await money(tester, _desk(const CreditControlScreen()));
    await tester.tap(find.text('Om Sai Canteen'));
    await _settle(tester);
    expect(find.text('Stop credit'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(app.saved, hasLength(1));
  });

  testWidgets('somebody is chosen beside their statement', (tester) async {
    await money(tester, _desk(const CustomerStatementScreen()));
    await tester.tap(find.text('Asha Tea Stall'));
    await _settle(tester);
    _fits(tester, 'the statement');
    for (final word in ['Bill', 'Billed', 'Balance', 'Make PDF']) {
      expect(find.text(word), findsWidgets, reason: word);
    }
    // The last line says what the page says above.
    final figures = [
      for (final cell in tester.widgetList<FigureCell>(find.byType(FigureCell)))
        cell.text,
    ];
    expect(find.text(figures.last!), findsNWidgets(2));
  });

  testWidgets('prices are typed one after the other with Enter', (
    tester,
  ) async {
    final app = await money(
      tester,
      _desk(
        PriceListEditorScreen(
          list: PriceListModel(
            id: 'l',
            name: 'Shopkeeper rate',
            entries: const [
              PriceListEntry(
                productId: 'tea',
                productName: 'Assam Tea 250g',
                mode: PriceListMode.fixedPrice,
                value: 110,
              ),
              PriceListEntry(
                productId: 'salt',
                productName: 'Tata Salt 1kg',
                mode: PriceListMode.fixedPrice,
                value: 27,
              ),
            ],
            createdAt: MoneyShop.day(9),
            updatedAt: MoneyShop.day(9),
          ),
        ),
      ),
    );
    Future<void> enter() async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
    }

    await tester.tap(find.widgetWithText(TextFormField, '110.0'));
    await tester.pump();
    tester.testTextInput.enterText('105');
    await enter();
    // Now the price of the next one has the cursor.
    tester.testTextInput.enterText('26.5');
    await enter();
    // And then the search box, for another product.
    tester.testTextInput.enterText('gift');
    await _settle(tester);
    await enter();
    tester.testTextInput.enterText('999');
    await _settle(tester);
    await tester.tap(find.text('Save changes'));
    await _settle(tester);
    final entries = (app.saved.single as PriceListModel).entries;
    expect(
      [for (final e in entries) (e.productId, e.mode, e.value)],
      [
        ('tea', PriceListMode.fixedPrice, 105.0),
        ('salt', PriceListMode.fixedPrice, 26.5),
        ('gift', PriceListMode.fixedPrice, 999.0),
      ],
    );
  });

  testWidgets('goods of a schedule are typed, and taken out again', (
    tester,
  ) async {
    final app = await money(
      tester,
      _desk(RecurringInvoiceEditorScreen(schedule: shop.schedules.first)),
    );
    await tester.tap(find.byKey(const Key('goods-search')));
    await tester.pump();
    tester.testTextInput.enterText('salt');
    await _settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    tester.testTextInput.enterText('6');
    await _settle(tester);
    await tester.tap(find.byTooltip('Remove').first);
    await _settle(tester);
    await tester.tap(find.text('Save changes'));
    await _settle(tester);
    final item = (app.saved.single as RecurringInvoiceModel).items.single;
    expect((item.productId, item.quantity), ('salt', 6));
  });

  testWidgets('a recipe says how many the shop has parts for', (tester) async {
    final app = await make(tester, _desk(BomEditorScreen(bom: recipes.first)));
    expect(find.text('You have enough parts for 20 now.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('goods-search')));
    await tester.pump();
    tester.testTextInput.enterText('button');
    await _settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    tester.testTextInput.enterText('100');
    await _settle(tester);
    expect(find.text('You have enough parts for 5 now.'), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    await _settle(tester);
    expect(
      [
        for (final c in app.boms.saved.single.components)
          (c.productId, c.quantity),
      ],
      [('cloth', 2), ('button', 100)],
    );
  });

  testWidgets('the row of a recipe keeps its buttons', (tester) async {
    await make(tester, _desk(const BomListScreen()));
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    for (final word in ['Edit', 'Take apart', 'Delete']) {
      expect(find.text(word), findsOneWidget);
    }
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make').first);
    await tester.pumpAndSettle();
    expect(find.text('Make Blue Shirt'), findsOneWidget);
  });

  testWidgets('a repair is found by the phone of the customer', (tester) async {
    final app = await make(tester, _desk(const ServiceJobListScreen()));
    expect(find.byType(NameCell), findsNWidgets(3));
    await tester.enterText(find.byType(TextField), '0123');
    await tester.pump();
    expect(find.byType(NameCell), findsOneWidget);
    await tester.tap(find.byType(NameCell));
    await tester.pumpAndSettle();
    expect(app.opened.single, (AppRoutes.serviceJobDetail, 'long'));
  });

  testWidgets('a payment is typed right away, over the whole amount', (
    tester,
  ) async {
    final app = await money(
      tester,
      _desk(
        const Scaffold(
          body: RecordPaymentSheet(invoiceId: 'INV-2', amountDue: 679.5),
        ),
      ),
    );
    final box = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(box.focusNode.hasFocus, isTrue);
    expect(box.controller.selection.textInside('679.50'), '679.50');
    await tester.tap(find.text('Record Payment').last);
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);
    expect(app.saved, hasLength(1));
  });

  testWidgets('bills and GST show the bill beside them in Settings too', (
    tester,
  ) async {
    await ReportShop().pump(
      tester,
      _pane(const BillingSettingsScreen()),
      size: const Size(916, 900),
    );
    _fits(tester, 'in Settings');
    final bill = tester.getTopLeft(find.text('Your bill looks like this'));
    final rows = tester.getTopRight(find.text('Your shop, on every bill'));
    expect(bill.dx, greaterThan(rows.dx));
    expect(bill.dy, lessThan(200));
  });

  testWidgets('a schedule is paused from its row', (tester) async {
    await money(tester, _desk(const RecurringInvoiceListScreen()));
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Resume'), findsOneWidget);
  });
}
