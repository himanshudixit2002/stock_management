import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/screens/billing/invoice_list_screen.dart';
import 'package:stock_management/widgets/record_card.dart';

import '../../helpers/firebase_test_setup.dart';
import 'bill_shop.dart';

/// The list of bills: what is left to pay in front, and any bill found by what
/// somebody remembers of it.
void main() {
  setUpAll(setupFirebaseForTests);

  late BillShop shop;
  Finder key(String name) => find.byKey(Key(name));

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String words) async {
    await tester.enterText(find.byType(TextField), words);
    await tester.pumpAndSettle();
  }

  /// The words on each card, from the top.
  List<List<String>> cards(WidgetTester tester) => [
    for (final card in find.byType(RecordCard).evaluate())
      [
        for (final text in tester.widgetList<Text>(
          find.descendant(
            of: find.byWidget(card.widget),
            matching: find.byType(Text),
          ),
        ))
          text.data ?? '',
      ],
  ];

  Future<void> bill(
    String number,
    String name, {
    required double total,
    double paid = 0,
    int ago = 0,
    int days = 0,
    InvoiceStatus status = InvoiceStatus.sent,
    InvoiceType type = InvoiceType.sales,
    String phone = '',
  }) async {
    final now = DateTime.now();
    final on = DateTime(now.year, now.month, now.day - ago, 11);
    final buys = type == InvoiceType.purchase;
    await shop.books
        .col('invoices')
        .doc(number)
        .set(
          InvoiceModel(
            id: number,
            invoiceType: type,
            invoiceNumber: status == InvoiceStatus.draft ? '' : number,
            customerId: buys ? '' : name,
            customerName: buys ? '' : name,
            customerPhone: phone,
            vendorId: buys ? name : '',
            vendorName: buys ? name : '',
            status: status,
            grandTotal: total,
            amountPaid: paid,
            amountDue: total - paid,
            invoiceDate: on,
            dueDate: on.add(Duration(days: days)),
            createdAt: on,
            updatedAt: on,
          ).toMap(),
        );
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 2400),
    double text = 1,
    bool dark = false,
  }) async {
    await tester.runAsync(() async {
      await bill('INV-0056', 'Om Sai Canteen', total: 7628, paid: 2000);
      await bill('INV-0055', 'Asha Stores', total: 590, ago: 1);
      await bill(
        'INV-0054',
        'Walk-in Customer',
        total: 845,
        paid: 845,
        ago: 2,
        status: InvoiceStatus.paid,
      );
      await bill(
        'INV-0590',
        'Mehta',
        total: 5905,
        paid: 5905,
        ago: 3,
        status: InvoiceStatus.paid,
        phone: '98590 00001',
      );
      await bill('INV-0040', 'Patel', total: 300, ago: 20, days: 7);
      await bill('d1', 'Nakoda', total: 1200, status: InvoiceStatus.draft);
      await bill(
        'INV-0039',
        'Gone',
        total: 77,
        status: InvoiceStatus.cancelled,
      );
      await bill(
        'PUR-0008',
        'Konkan Foods',
        total: 3024,
        paid: 1000,
        ago: 4,
        type: InvoiceType.purchase,
      );
      await bill('CN-0001', 'Mehta', total: 90, type: InvoiceType.creditNote);
    });
    await shop.show(
      tester,
      const InvoiceListScreen(),
      size: size,
      text: text,
      dark: dark,
    );
  }

  List<String> cardOf(WidgetTester tester, String name) =>
      cards(tester).firstWhere((words) => words.contains(name));

  setUp(() => shop = BillShop());

  testWidgets('what is left to pay stands in front', (tester) async {
    await open(tester);
    expect(
      cardOf(tester, 'Om Sai Canteen'),
      containsAll(['₹5,628.00', 'left of ₹7,628.00', 'Part paid']),
    );
    expect(
      cardOf(tester, 'Asha Stores'),
      containsAll(['₹590.00', 'to pay', 'Not paid']),
    );
    expect(cardOf(tester, 'Patel'), contains('13 days late'));
    // A paid one says what it was, and nothing else.
    final paid = cardOf(tester, 'Walk-in customer');
    expect(paid, containsAll(['₹845.00', 'Paid']));
    expect(paid, isNot(contains('to pay')));
    // Nobody owes what is not finished, or a paper.
    expect(cardOf(tester, 'Nakoda'), contains('Not finished'));
    expect(
      cards(tester).where((words) => words.contains('to pay')),
      hasLength(2),
    );
    expect(cards(tester).expand((words) => words), contains('Goods came back'));
  });

  testWidgets('one tap: all that is left to pay', (tester) async {
    await open(tester);
    await tap(tester, key('bills-left'));
    final names = [for (final words in cards(tester)) words.join(' ')];
    expect(names, hasLength(4));
    for (final name in ['Om Sai', 'Asha', 'Patel', 'Konkan']) {
      expect(names.any((words) => words.contains(name)), isTrue, reason: name);
    }
    // Only our own customers.
    await tap(tester, key('bills-kind'));
    await tap(tester, find.text("Customers' bills").last);
    expect(cards(tester), hasLength(3));
    await tap(tester, key('bills-late'));
    expect(cards(tester), hasLength(1));
    // What was chosen stands there, and goes with one tap.
    await tap(tester, find.byTooltip('All papers again'));
    await tap(tester, key('bills-paid'));
    expect(cards(tester), hasLength(2));
  });

  testWidgets('found by words of a name, a phone, a number, an amount', (
    tester,
  ) async {
    await open(tester);
    for (final (typed, first) in [
      ('om sai', 'Om Sai Canteen'),
      ('56', 'Om Sai Canteen'),
      ('₹7,628', 'Om Sai Canteen'),
      ('5628', 'Om Sai Canteen'),
      ('98590', 'Mehta'),
      ('konkan', 'Konkan Foods'),
    ]) {
      await type(tester, typed);
      expect(cards(tester).first, contains(first), reason: typed);
    }
    // INV-0590 and the bill of 590 are what was meant. 5,905 only begins so.
    await type(tester, '590');
    expect([
      for (final words in cards(tester).take(2)) words.join(' '),
    ], everyElement(contains('590')));
  });

  testWidgets('it says when it is among the others', (tester) async {
    await open(tester);
    await tap(tester, key('bills-late'));
    await type(tester, 'asha');
    expect(find.text('No bill found'), findsOneWidget);
    // One button that shines.
    expect(find.text('New bill'), findsNothing);
    await tap(tester, find.text('Show it'));
    expect(cards(tester).single, contains('Asha Stores'));
    expect(find.text('New bill'), findsOneWidget);
    await type(tester, 'nobody of that name');
    expect(find.text('No bill found'), findsOneWidget);
    expect(find.textContaining('Show'), findsNothing);
  });

  testWidgets('an unfinished one opens where somebody stopped', (tester) async {
    await open(tester);
    await tap(tester, find.text('1 not finished'));
    await tap(tester, find.text('Nakoda'));
    expect(shop.opened.last.$1, AppRoutes.createInvoice);
    expect((shop.opened.last.$2! as Map)['draftId'], 'd1');
  });

  testWidgets('who may not see buying prices sees no supplier here', (
    tester,
  ) async {
    shop = BillShop(
      user: BillShop.helper({
        AppPermissions.viewInvoices: true,
        AppPermissions.createInvoices: true,
        AppPermissions.viewCosts: false,
        AppPermissions.viewVendors: false,
      }),
    );
    await open(tester);
    expect(find.text('Konkan Foods'), findsNothing);
    await type(tester, 'konkan');
    expect(find.text('No bill found'), findsOneWidget);
    expect(find.textContaining('among the others'), findsNothing);
    await tap(tester, key('bills-kind'));
    expect(find.text("Suppliers' bills"), findsNothing);
  });

  testWidgets('the look of it, small and large, by day and by night', (
    tester,
  ) async {
    for (final (size, text, dark) in const [
      (Size(320, 568), 1.4, false),
      (Size(360, 640), 2.0, true),
      (Size(820, 1100), 1.3, true),
      (Size(1028, 760), 1.0, false),
      (Size(1216, 860), 1.3, true),
      (Size(1696, 1040), 1.0, false),
    ]) {
      await open(tester, size: size, text: text, dark: dark);
      expect(tester.takeException(), isNull, reason: '$size at $text');
      await tap(tester, key('bills-kind'));
      expect(tester.takeException(), isNull, reason: 'menu, $size at $text');
      await tap(tester, find.text("Customers' bills").last);
      expect(tester.takeException(), isNull, reason: 'kind, $size at $text');
    }
  });
}
