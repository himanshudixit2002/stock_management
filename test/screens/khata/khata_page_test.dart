import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/screens/customers/customer_detail_screen.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/brand/toy_elephant.dart';
import 'package:stock_management/widgets/khata/khata_data.dart';
import 'package:stock_management/widgets/khata/khata_page.dart';
import 'package:stock_management/widgets/khata/khata_paper.dart';
import 'package:stock_management/widgets/khata/khata_picture.dart';
import 'package:stock_management/widgets/khata/khata_slip.dart';
import 'package:stock_management/widgets/khata/take_money_sheet.dart';
import 'package:stock_management/widgets/upi_qr_view.dart';

import '../../helpers/firebase_test_setup.dart';
import 'khata_shop.dart';

/// The khata of somebody: the page, and the money taken on it.
void main() {
  setUpAll(setupFirebaseForTests);

  const page = CustomerDetailScreen(customerId: 'sharma');

  /// 900 from the paper book, bills of 800 and 1,950. 3,650 in all.
  Future<KhataShop> shopOfSharma({KhataShop? shop}) async {
    final s = shop ?? KhataShop(people: [person('sharma', 'Sharma ji')]);
    await s.has([
      sale('101', 800, daysAgo: 40),
      sale('102', 1950, daysAgo: 12, goods: [('Atta', 1), ('Ghee', 2)]),
    ]);
    await s.of('khata').doc('sharma').set({
      'side': 'customer',
      'partyName': 'Sharma ji',
      'old': 900,
      'oldLeft': 900,
      'oldDate': Timestamp.fromDate(ago(60)),
      'oldNote': 'Red book, page 14',
    });
    return s;
  }

  String owed(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('khata-owed'))).data!;

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// Beside the list of customers, on a computer.
  Widget inPane(Widget child) => DeskScope(
    menu: true,
    child: PaneScope(
      close: () {},
      child: PaneFirstPage(child: child),
    ),
  );

  Future<List<ReceiptModel>> slips(KhataShop shop) async => [
    for (final d in (await shop.of('receipts').get()).docs)
      ReceiptModel.fromMap(d.data(), d.id),
  ];

  testWidgets('every rupee has its line, and the last one is the debt', (
    tester,
  ) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    expect(find.text('Old balance'), findsOneWidget);
    expect(find.textContaining('Red book, page 14'), findsOneWidget);
    expect(find.text('Bill INV-101'), findsOneWidget);
    expect(find.textContaining('Atta, Ghee ×2'), findsOneWidget);
    // What is left runs down the side.
    for (final left in ['900', '1,700', '3,650']) {
      expect(find.text(left), findsWidgets, reason: left);
    }
    expect(owed(tester), '₹3,650');
    expect(find.text('Left to pay'), findsOneWidget);
  });

  testWidgets('1,000 is typed, and it runs down the debts by itself', (
    tester,
  ) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    expect(
      find.text('Oldest first. Tap a line to pay that one first.'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('take-amount')), '1,000');
    await tester.pumpAndSettle();
    expect(find.text('₹100 of ₹800'), findsOneWidget);
    expect(find.text('₹2,650 will be left.'), findsOneWidget);
    await tester.tap(find.text('Take ₹1,000'));
    await tester.pumpAndSettle();

    // The slip, and what it says.
    expect(find.byType(KhataSlip), findsOneWidget);
    expect(find.text('Left now'), findsOneWidget);
    // And what the day has brought, for the courage to ask the next one.
    expect(
      find.text('₹1,000 came in today. Nobody else is left to ask.'),
      findsOneWidget,
    );
    await tapKey(tester, 'slip-done');
    expect(owed(tester), '₹2,650');
    expect(find.text('Cash'), findsOneWidget);

    final slip = (await slips(shop)).single;
    expect((slip.amount, slip.owedBefore, slip.owedAfter), (1000, 3650, 2650));
    expect((await shop.read('khata', 'sharma'))['oldLeft'], 0);
    final bill = await shop.read('invoices', '101');
    expect((bill['amountPaid'], bill['status']), (100, 'partiallyPaid'));
    expect((await shop.read('invoices', '102'))['amountPaid'], 0);
  });

  testWidgets('all of it: the stamp comes down and the elephant is glad', (
    tester,
  ) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    await tapText(tester, 'All ₹3,650');
    expect(find.text('All clear!'), findsOneWidget);
    await tester.tap(find.text('Take ₹3,650'));
    await tester.pumpAndSettle();
    expect(find.byType(ToyElephant), findsOneWidget);
    expect(find.text('Sharma ji has paid everything'), findsOneWidget);
    await tapKey(tester, 'slip-done');
    expect(find.byType(ClearStamp), findsOneWidget);
    expect(owed(tester), '₹0');
    expect((await shop.read('invoices', '102'))['status'], 'paid');
  });

  testWidgets('too much cash is change, too much by UPI is kept', (
    tester,
  ) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    await tester.enterText(find.byKey(const Key('take-amount')), '3700');
    await tester.pumpAndSettle();
    expect(find.text('All clear. Give ₹50 back.'), findsOneWidget);
    expect(find.text('Take ₹3,650'), findsOneWidget);

    await tapText(tester, 'UPI');
    expect(
      find.text('All clear, and ₹50 is kept for the next bill.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Take ₹3,700'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'slip-done');
    expect(find.text('You hold for them'), findsOneWidget);
    expect(owed(tester), '₹50');
    expect(find.text('₹50 of theirs is with you.'), findsOneWidget);
    expect((await shop.read('khata', 'sharma'))['kept'], 50);
  });

  testWidgets('money given before, with nothing to pay, stays with the shop', (
    tester,
  ) async {
    for (final way in ['Cash', 'UPI']) {
      final shop = KhataShop(people: [person('sharma', 'Sharma ji')]);
      await shop.show(tester, page);
      await tapText(tester, 'Take money');
      await tester.enterText(find.byKey(const Key('take-amount')), '500');
      await tester.pumpAndSettle();
      await tapText(tester, way);
      expect(find.text('You keep ₹500 for them.'), findsOneWidget, reason: way);
      await tester.tap(find.text('Take ₹500'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'slip-done');
      expect(find.text('You hold for them'), findsOneWidget);
      expect(owed(tester), '₹500');
      expect((await shop.read('khata', 'sharma'))['kept'], 500);
      expect((await slips(shop)).single.kept, 500);
    }
  });

  testWidgets('600 in cash and 400 by UPI are one slip', (tester) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    bool ready() =>
        tester
            .widget<ShimmerButton>(find.byKey(const Key('take-money')))
            .onPressed !=
        null;
    await tapKey(tester, 'khata-take');
    await tester.enterText(find.byKey(const Key('take-amount')), '1000');
    await tester.pumpAndSettle();
    await tapText(tester, 'In two ways');
    // Nobody has said how much: a slip now would say that all of it was cash.
    expect(find.text('How much of it was by UPI?'), findsOneWidget);
    expect(ready(), isFalse);
    // The place of the QR is there already, so nothing jumps while one types.
    expect(find.text('Type how much, and the QR is here'), findsOneWidget);
    final field = find.byKey(const Key('take-other'));
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    final before = tester.getTopLeft(field);

    await tester.enterText(field, '1200');
    await tester.pumpAndSettle();
    expect(find.text('This is more than all of it'), findsOneWidget);
    expect(ready(), isFalse);

    await tester.enterText(field, '400');
    await tester.pumpAndSettle();
    expect(find.text('₹600 by Cash'), findsOneWidget);
    expect(find.text('₹400 to verma@upi'), findsOneWidget);
    expect(find.byType(UpiQrView), findsOneWidget);
    expect(tester.getTopLeft(field), before);
    await tapKey(tester, 'take-money');
    await tapKey(tester, 'slip-done');
    expect(find.text('Cash and UPI'), findsOneWidget);
    expect(owed(tester), '₹2,650');

    final slip = (await slips(shop)).single;
    expect(
      [for (final way in slip.ways) (way.method, way.amount)],
      [('cash', 600), ('upi', 400)],
    );
    // 900 of the old book: all the cash, and 300 by UPI. 100 by UPI on the bill.
    final bill = await shop.read('invoices', '101');
    expect(
      [for (final p in bill['payments'] as List) (p['method'], p['amount'])],
      [('upi', 100)],
    );
  });

  testWidgets('the last few rupees can be let go, by a helper only a few', (
    tester,
  ) async {
    final shop = await shopOfSharma(
      shop: KhataShop(
        user: withRole('staff'),
        people: [person('sharma', 'Sharma ji')],
      ),
    );
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    await tester.enterText(find.byKey(const Key('take-amount')), '3632');
    await tester.pumpAndSettle();
    await tapKey(tester, 'let-go');
    expect(
      find.textContaining('Ask the owner for more').hitTestable(),
      findsOneWidget,
      reason: 'not under the sheet',
    );
    expect(find.text('₹18 will be left.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('take-amount')), '3645');
    await tester.pumpAndSettle();
    await tapKey(tester, 'let-go');
    expect(find.text('All clear. ₹5 is let go.'), findsOneWidget);
    await tester.tap(find.text('Take ₹3,645'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'slip-done');
    expect(owed(tester), '₹0');
    expect(find.text('Let go'), findsOneWidget);
    final bill = await shop.read('invoices', '102');
    expect((bill['letGoAmount'], bill['status']), (5, 'paid'));
  });

  testWidgets('wrong: struck through, everything opens again', (tester) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    await tester.enterText(find.byKey(const Key('take-amount')), '1000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take ₹1,000'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'slip-done');

    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'slip-wrong');
    expect(find.textContaining('Sharma ji then owes ₹3,650'), findsOneWidget);
    await tapText(tester, 'The person');
    expect(find.text('Who gave it?'), findsNothing, reason: 'nobody else');
    expect(owed(tester), '₹3,650');
    expect(find.textContaining('Taken back, by Owner'), findsOneWidget);
    expect((await slips(shop)).single.state, ReceiptState.takenBack);
    expect((await shop.read('khata', 'sharma'))['oldLeft'], 900);
  });

  testWidgets('written again, all but the mistake stays as it was', (
    tester,
  ) async {
    final shop = await shopOfSharma()
      ..shift = RegisterSessionModel(
        id: 'now',
        registerName: 'Main',
        openedAt: ago(0, 0),
      );
    final day = ago(3, 16);
    await shop.start();
    await KhataService(companyId: 'c1', firestore: shop.store).takeMoney(
      TakeMoney(
        receiptId: 'first',
        party: KhataParty.ofCustomer(shop.people.single),
        ways: const [MoneyWay('upi', 500), MoneyWay('cheque', 40)],
        openBillIds: const ['101', '102'],
        takenBy: const KhataActor(userId: 'raju', userName: 'Raju'),
        at: day,
        registerSessionId: 'then',
        note: 'Ramu brought it',
      ),
      actor: const KhataActor(userId: 'raju', userName: 'Raju'),
    );
    await shop.show(tester, page);
    await tapText(tester, 'UPI and Cheque');
    await tapKey(tester, 'slip-wrong');
    await tapText(tester, 'The amount, or how it was paid');
    String typed(String key) =>
        tester.widget<TextField>(find.byKey(Key(key))).controller!.text;
    expect((typed('take-amount'), typed('take-other')), ('540', '40'));
    await tester.enterText(find.byKey(const Key('take-amount')), '450');
    await tester.pumpAndSettle();
    await tapKey(tester, 'take-money');
    await tapKey(tester, 'slip-done');
    expect(owed(tester), '₹3,200');

    final all = {for (final slip in await slips(shop)) slip.id: slip};
    expect(all.remove('first')!.state, ReceiptState.takenBack);
    final again = all.values.single;
    expect(
      [for (final way in again.ways) (way.method, way.amount)],
      [('upi', 410), ('cheque', 40)],
    );
    expect((again.date, again.note), (day, 'Ramu brought it'));
    // It went into the till of that day, not into the one that is open now.
    expect(again.registerSessionId, 'then');
  });

  testWidgets('money of another day is not in the drawer that is open now', (
    tester,
  ) async {
    for (final another in [false, true]) {
      final shop = await shopOfSharma()
        ..shift = RegisterSessionModel(
          id: 'now',
          registerName: 'Main',
          openedAt: ago(0, 0),
        );
      await shop.show(tester, page);
      await tapKey(tester, 'khata-take');
      await tester.enterText(find.byKey(const Key('take-amount')), '100');
      await tester.pumpAndSettle();
      if (another) {
        await tapText(tester, 'Another day, or a note');
        await tapText(tester, 'Today');
        await tester.tap(find.byTooltip('Previous month'));
        await tester.pumpAndSettle();
        await tapText(tester, '15');
        await tapText(tester, 'OK');
      }
      await tapKey(tester, 'take-money');
      final slip = (await slips(shop)).single;
      expect(slip.registerSessionId, another ? '' : 'now');
      expect(slip.date.day == 15 && slip.date.hour == 12, another);
    }
  });

  testWidgets('in the wrong khata: struck through here, written there', (
    tester,
  ) async {
    final shop = await shopOfSharma(
      shop: KhataShop(
        people: [
          person('sharma', 'Sharma ji'),
          person('verma', 'Verma ji', phone: '9811100009'),
        ],
      ),
    );
    await shop.has([
      sale('201', 700, customer: 'verma', name: 'Verma ji', daysAgo: 5),
    ]);
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    await tester.enterText(find.byKey(const Key('take-amount')), '500');
    await tester.pumpAndSettle();
    await tapText(tester, 'UPI');
    await tapKey(tester, 'take-money');
    await tapKey(tester, 'slip-done');
    await tapText(tester, 'UPI');
    await tapKey(tester, 'slip-wrong');
    await tapText(tester, 'The person');
    expect(find.text('Who gave it?'), findsOneWidget);
    await tapText(tester, 'Verma ji');
    // Nothing is typed again: 500 by UPI, now for the other one.
    expect(find.text('Money from Verma ji'), findsOneWidget);
    expect(find.text('₹500 of ₹700'), findsOneWidget);
    await tapKey(tester, 'take-money');
    await tapKey(tester, 'slip-done');
    expect(owed(tester), '₹3,650');
    expect((await shop.read('invoices', '101'))['amountPaid'], 0);
    expect((await shop.read('invoices', '201'))['amountPaid'], 500);
    final stands = (await slips(shop)).singleWhere((s) => s.stands);
    expect((stands.partyId, stands.ways.single.method), ('verma', 'upi'));
  });

  testWidgets('a wrong slip whose kept part has paid a later bill', (
    tester,
  ) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    await tester.enterText(find.byKey(const Key('take-amount')), '4000');
    await tester.pumpAndSettle();
    await tapText(tester, 'Keep it for the next bill');
    await tapKey(tester, 'take-money');
    await tapKey(tester, 'slip-done');
    await shop.has([sale('130', 540, daysAgo: 0)]);
    await tester.pumpAndSettle();
    await tapText(tester, 'Use it for the open bills');
    expect(owed(tester), '₹190');
    expect((await shop.read('invoices', '130'))['amountPaid'], 350);

    await tapText(tester, 'Cash');
    await tapKey(tester, 'slip-wrong');
    expect(
      find.text(
        'The old balance, bill INV-101, bill INV-102 and bill INV-130 open '
        'again. Sharma ji then owes ₹4,190.',
      ),
      findsOneWidget,
    );
    await tapText(tester, 'The amount, or how it was paid');
    // Written again at once, with what it really was.
    await tester.enterText(find.byKey(const Key('take-amount')), '400');
    await tester.pumpAndSettle();
    await tapKey(tester, 'take-money');
    await tapKey(tester, 'slip-done');
    expect(owed(tester), '₹3,790');
    expect((await shop.read('invoices', '130'))['amountPaid'], 0);
    expect((await shop.read('khata', 'sharma'))['kept'], 0);
    expect((await shop.read('khata', 'sharma'))['oldLeft'], 500);
  });

  testWidgets('a slip that cannot be struck through says why', (tester) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    await tester.enterText(find.byKey(const Key('take-amount')), '4000');
    await tester.pumpAndSettle();
    await tapText(tester, 'Keep it for the next bill');
    await tapKey(tester, 'take-money');
    await tapKey(tester, 'slip-done');
    await tapText(tester, 'Give it back');
    await tapText(tester, 'Give back ₹350');
    await tester.pumpAndSettle();
    expect(owed(tester), '₹0');
    await tapText(tester, 'Cash');
    await tapKey(tester, 'slip-wrong');
    expect(find.textContaining('Strike that line'), findsOneWidget);
    expect(find.text('The person'), findsNothing);
    await tapText(tester, 'Back');
    expect(find.text('This was wrong'), findsOneWidget);
  });

  testWidgets('hidden, and back in the lists', (tester) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Delete customer');
    // Somebody who owes is never deleted.
    expect(find.text('Sharma ji still owes ₹3,650'), findsOneWidget);
    await tapText(tester, 'Hide');
    expect(shop.people.single.isActive, isFalse);

    await shop.show(tester, page);
    expect(find.text('Sharma ji is hidden.'), findsOneWidget);
    expect(owed(tester), '₹3,650');
    await tapText(tester, 'Bring them back');
    expect(shop.people.single.isActive, isTrue);
    expect(find.text('Sharma ji is hidden.'), findsNothing);
  });

  testWidgets('a helper sees the slip and is told who can strike it', (
    tester,
  ) async {
    final shop = await shopOfSharma(
      shop: KhataShop(
        user: withRole('staff'),
        people: [person('sharma', 'Sharma ji')],
      ),
    );
    await shop.show(tester, page);
    await tapKey(tester, 'khata-take');
    await tapText(tester, 'All ₹3,650');
    await tester.tap(find.text('Take ₹3,650'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'slip-done');
    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('slip-wrong')), findsNothing);
    expect(
      find.text('Is it wrong? Ask the owner to strike it through.'),
      findsOneWidget,
    );
  });

  testWidgets('a new khata asks for the balance of the paper book', (
    tester,
  ) async {
    final shop = KhataShop(people: [person('sharma', 'Sharma ji')]);
    await shop.show(tester, page);
    await tester.tap(find.text('Old balance?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('old-amount')), '900');
    await tester.pumpAndSettle();
    await tapText(tester, 'Write it in the khata');
    expect(owed(tester), '₹900');
    expect(find.text('From the paper book'), findsOneWidget);
    expect((await shop.read('khata', 'sharma'))['old'], 900);
  });

  testWidgets('without internet it waits, and the page says so', (
    tester,
  ) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    shop.sync.setOnline(false);
    await tapKey(tester, 'khata-take');
    await tapText(tester, 'All ₹3,650');
    await tester.tap(find.text('Take ₹3,650'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No internet'), findsOneWidget);
    await tapKey(tester, 'slip-done');
    expect(owed(tester), '₹0');
    expect(
      find.textContaining('Not sent yet, waits for the internet'),
      findsOneWidget,
    );
    expect(await slips(shop), isEmpty);
    shop.sync.setOnline(true);
    await tester.pumpAndSettle();
    expect(await slips(shop), hasLength(1));
    expect(
      find.textContaining('Not sent yet, waits for the internet'),
      findsNothing,
    );
    expect(owed(tester), '₹0');
  });

  testWidgets('a full page is turned, and the sum is brought forward', (
    tester,
  ) async {
    final shop = KhataShop(people: [person('sharma', 'Sharma ji')]);
    await shop.has([
      for (var i = 0; i < 40; i++)
        sale('$i'.padLeft(3, '0'), 100, daysAgo: 60 - i),
    ]);
    await shop.show(tester, page);
    expect(find.text('Brought forward'), findsOneWidget);
    expect(find.text('3,200'), findsOneWidget);
    expect(owed(tester), '₹4,000');
    await tapText(tester, 'Page 2');
    expect(find.text('Bill INV-016'), findsOneWidget);
    await tapText(tester, 'Page 1');
    expect(find.text('Brought forward'), findsNothing);
    expect(owed(tester), '₹4,000');
  });

  testWidgets('whoever may not see bills sees no khata', (tester) async {
    final shop = await shopOfSharma(
      shop: KhataShop(
        user: helper({AppPermissions.viewCustomers: true}),
        people: [person('sharma', 'Sharma ji')],
      ),
    );
    await shop.show(tester, page);
    expect(find.byType(KhataPageView), findsNothing);
    expect(find.textContaining('3,650'), findsNothing);
    expect(find.text('Sharma ji'), findsOneWidget);
  });

  testWidgets('the foot of the page says how late they are', (tester) async {
    final shop = await shopOfSharma();
    await shop.has([sale('103', 100, daysAgo: 10, dueIn: 7)]);
    await shop.show(tester, page);
    expect(find.text('Left to pay, 3 days late'), findsOneWidget);
    await tapKey(tester, 'khata-take');
    await tapText(tester, 'All ₹3,750');
    await tapKey(tester, 'take-money');
    await tapKey(tester, 'slip-done');
    expect(find.text('All clear'), findsOneWidget);
    expect(find.textContaining('late'), findsNothing);
  });

  testWidgets('a bill opens from its line', (tester) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tester.tap(find.text('Bill INV-101'));
    await tester.pumpAndSettle();
    expect(shop.opened.last, (AppRoutes.invoiceDetail, '101'));
  });

  testWidgets('for a supplier the words turn round', (tester) async {
    final shop = KhataShop();
    await shop.has([
      sale(
        'P1',
        5000,
        customer: 'gupta',
        name: 'Gupta Traders',
        type: InvoiceType.purchase,
        daysAgo: 9,
      ),
    ]);
    await shop.show(
      tester,
      const KhataPageView(
        party: KhataParty(
          id: 'gupta',
          name: 'Gupta Traders',
          side: KhataSide.supplier,
        ),
      ),
    );
    expect(find.text('You have to pay'), findsOneWidget);
    expect(owed(tester), '₹5,000');
    await tapKey(tester, 'khata-take');
    await tester.enterText(find.byKey(const Key('take-amount')), '2000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay ₹2,000'));
    await tester.pumpAndSettle();
    expect(find.text('Paid'), findsOneWidget);
    await tapKey(tester, 'slip-done');
    expect(owed(tester), '₹3,000');
    expect((await shop.read('invoices', 'P1'))['amountPaid'], 2000);
  });

  testWidgets('with the keyboard open the button and the sum stay in view', (
    tester,
  ) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page, width: 360, height: 640);
    await tapKey(tester, 'khata-take');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.reset);
    await tester.enterText(find.byKey(const Key('take-amount')), '1000');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final button = tester.getRect(find.byKey(const Key('take-money')));
    expect(button.bottom, lessThanOrEqualTo(640 - 260));
    final sum = tester.getRect(find.text('₹2,650 will be left.'));
    expect(sum.bottom, lessThan(button.top));
    final amount = tester.getRect(find.byKey(const Key('take-amount')));
    expect(amount.top, greaterThan(0));
    expect(amount.bottom, lessThan(sum.top));
  });

  testWidgets('somebody without a record pays the one bill they came with', (
    tester,
  ) async {
    final shop = KhataShop();
    await shop.has([
      sale('1', 300, customer: '', name: 'Walk-in', daysAgo: 9),
      sale('2', 500, customer: '', name: 'Walk-in', daysAgo: 1),
    ]);
    await shop.show(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showTakeMoney(
              context,
              KhataParty.ofBill(allBills(context, listen: false).last),
              first: '2',
            ),
            child: const Text('pay'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('pay'));
    await tester.pumpAndSettle();
    expect(find.text('All ₹500'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('take-amount')), '600');
    await tester.pumpAndSettle();
    await tapText(tester, 'UPI');
    // Nobody to keep it for.
    expect(find.text('Keep it for the next bill'), findsNothing);
    expect(find.text('All clear. Give ₹100 back.'), findsOneWidget);
    await tester.tap(find.text('Take ₹500'));
    await tester.pumpAndSettle();
    expect(find.byType(KhataSlip), findsOneWidget);
    expect((await shop.read('invoices', '2'))['status'], 'paid');
    expect((await shop.read('invoices', '1'))['amountPaid'], 0);
    expect((await shop.of('khata').get()).docs, isEmpty);
  });

  testWidgets('both agree, and a new page begins', (tester) async {
    final shop = await shopOfSharma();
    await shop.show(tester, page);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('We matched it'));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹3,650 is left to pay'), findsOneWidget);
    await tester.tap(find.text('Yes, we agree'));
    await tester.pumpAndSettle();
    final khata = await shop.read('khata', 'sharma');
    expect(khata['matchedAmount'], 3650);
    // It is there at once: what was before is folded away.
    expect(find.text('Brought forward'), findsOneWidget);
    expect(find.textContaining('Both agreed on this, '), findsOneWidget);
    expect(find.text('Bill INV-101'), findsNothing);
    expect(owed(tester), '₹3,650');
    // What comes after it stands on that page. A bill of a moment ago, whatever
    // the clock says while this test runs.
    final now = DateTime.now();
    await shop.has([
      sale(
        '103',
        100,
        daysAgo: 0,
      ).copyWith(invoiceDate: now, createdAt: now, updatedAt: now),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Brought forward'), findsOneWidget);
    expect(find.text('Bill INV-103'), findsOneWidget);
    expect(find.text('Bill INV-101'), findsNothing);
    expect(owed(tester), '₹3,750');
    // One of last week that somebody had forgotten belongs to the page before,
    // and the new page says what was agreed.
    await shop.has([sale('99', 50, daysAgo: 7)]);
    await tester.pumpAndSettle();
    expect(find.textContaining('Both agreed on ₹3,650, '), findsOneWidget);
    expect(find.text('Bill INV-99'), findsNothing);
    expect(owed(tester), '₹3,800');
    await tapText(tester, 'Page 1');
    expect(find.text('Bill INV-99'), findsOneWidget);
  });

  testWidgets('a match that was pressed by mistake is taken back', (
    tester,
  ) async {
    for (final earlier in [null, ago(30)]) {
      final shop = await shopOfSharma();
      if (earlier != null) {
        await shop.of('khata').doc('sharma').update({
          'matchedOn': Timestamp.fromDate(earlier),
          'matchedAmount': 1700,
        });
      }
      await shop.show(tester, page);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tapText(tester, 'We matched it');
      await tester.tap(find.text('Yes, we agree'));
      // "Undo" is there for five seconds, so nothing is waited for till the end.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect((await shop.read('khata', 'sharma'))['matchedAmount'], 3650);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      final khata = await shop.read('khata', 'sharma');
      expect(khata['matchedAmount'], earlier == null ? null : 1700);
      expect(khata.containsKey('matchedOn'), earlier != null);
      expect(khata['oldLeft'], 900, reason: 'the money is as it was');
      expect(find.text('Bill INV-102'), findsOneWidget);
    }
  });

  testWidgets('what a supplier gets is for those who may see what goods cost', (
    tester,
  ) async {
    final shop = KhataShop(user: withRole('staff'));
    await shop.has([
      sale(
        'P1',
        5000,
        customer: 'gupta',
        name: 'Gupta Traders',
        type: InvoiceType.purchase,
        daysAgo: 9,
      ),
    ]);
    await shop.show(
      tester,
      const KhataPageView(
        party: KhataParty(
          id: 'gupta',
          name: 'Gupta Traders',
          side: KhataSide.supplier,
        ),
      ),
    );
    expect(find.textContaining('5,000'), findsNothing);
    expect(find.text('You may not see this'), findsOneWidget);
    expect(find.byKey(const Key('khata-take')), findsNothing);
  });

  testWidgets('the page is sent in the words of whoever reads it', (
    tester,
  ) async {
    for (final (width, text) in [(390.0, 1.0), (360.0, 2.0)]) {
      final shop = await shopOfSharma();
      await shop.show(tester, page, width: width, height: 700, text: text);
      expect(find.text('You gave'), findsWidgets);
      await tapText(tester, 'Send page');
      expect(tester.takeException(), isNull);
      Finder inPicture(String words) => find.descendant(
        of: find.byType(KhataPicture),
        matching: find.text(words),
      );
      for (final words in [
        'Verma Kirana',
        'Sharma ji',
        'You took',
        'You paid',
        'Bill INV-101',
        'Left to pay',
        '₹3,650',
        'UPI verma@upi',
      ]) {
        expect(inPicture(words), findsOneWidget, reason: words);
      }
      expect(inPicture('You gave'), findsNothing);
      expect(inPicture('You got'), findsNothing);
      // On paper that somebody else holds, nothing is to be written.
      expect(inPicture('Old balance?'), findsNothing);
    }
  });

  testWidgets('who they are opens from their name and from the menu', (
    tester,
  ) async {
    final shop = await shopOfSharma(
      shop: KhataShop(
        people: [
          person(
            'sharma',
            'Sharma ji',
            address: 'FC Road, Shivajinagar, Pune 411005',
          ),
        ],
      ),
    );
    // The sheet comes from below on a phone, and stands in the middle of the
    // window when the khata lies beside the list on a computer.
    for (final (width, text, around) in [
      (390.0, 1.0, (Widget w) => w),
      (360.0, 2.0, (Widget w) => w),
      (520.0, 1.0, inPane),
    ]) {
      await shop.show(
        tester,
        around(page),
        width: width,
        height: 640,
        text: text,
      );
      for (final (from, open) in [
        ('name', find.text('Sharma ji')),
        ('menu', find.text('About Sharma ji')),
      ]) {
        final where = 'from the $from, $width';
        if (from == 'menu') {
          await tester.tap(find.byTooltip('More'));
          await tester.pumpAndSettle();
        }
        await tester.tap(open);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: where);
        expect(find.textContaining('FC Road'), findsOneWidget, reason: where);
        await tester.scrollUntilVisible(
          find.text('What they buy'),
          120,
          scrollable: find
              .descendant(
                of: find.byType(SlideUpSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(tester.takeException(), isNull, reason: where);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(SlideUpSheet), findsNothing, reason: where);
      }
    }
  });

  group('fits', () {
    Future<KhataShop> stretched() async {
      final shop = KhataShop(
        people: [
          person(
            'sharma',
            longName,
            phone: '+91 98111 00003',
            address: 'FC Road, Shivajinagar, Pune 411005',
          ),
        ],
      );
      await shop.has([
        sale('2026-27-000007', 12345678.5, name: longName, daysAgo: 30),
        sale('8', 99.99, name: longName, daysAgo: 2, paid: 50),
      ]);
      await shop.of('khata').doc('sharma').set({
        'side': 'customer',
        'partyName': longName,
        'old': 1234.5,
        'oldLeft': 1234.5,
        'kept': 500,
        'askedAt': Timestamp.fromDate(ago(2)),
        'askedByName': 'Raju',
      });
      return shop;
    }

    Widget desk(Widget child) => DeskScope(menu: true, child: child);

    for (final (name, width, height, text, dark, around) in [
      ('a small phone', 360.0, 640.0, 1.0, false, (Widget w) => w),
      ('letters 1.3', 360.0, 640.0, 1.3, true, (Widget w) => w),
      ('letters 2.0', 360.0, 640.0, 2.0, false, (Widget w) => w),
      ('a tablet', 820.0, 1100.0, 1.0, false, (Widget w) => w),
      ('a small laptop', 1028.0, 760.0, 1.0, false, desk),
      ('a laptop at night', 1216.0, 860.0, 1.0, true, desk),
      ('a big screen', 1696.0, 1000.0, 1.0, false, desk),
      ('beside the list', 520.0, 860.0, 1.0, false, inPane),
    ]) {
      testWidgets(name, (tester) async {
        final shop = await stretched();
        await shop.show(
          tester,
          around(page),
          width: width,
          height: height,
          text: text,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        // The one thing people come for is in view without a scroll.
        final key = tester.getRect(find.byKey(const Key('khata-take')));
        expect(key.bottom, lessThanOrEqualTo(height));
        await tapKey(tester, 'khata-take');
        expect(tester.takeException(), isNull);
        await tester.enterText(find.byKey(const Key('take-amount')), '20000');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tapKey(tester, 'take-money');
        expect(tester.takeException(), isNull);
        expect(find.byType(KhataSlip), findsOneWidget);
        await tapKey(tester, 'slip-done');
        expect(tester.takeException(), isNull);
      });
    }
  });
}
