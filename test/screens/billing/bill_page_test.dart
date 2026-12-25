import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/screens/billing/invoice_detail_screen.dart';
import 'package:stock_management/screens/returns/return_detail_screen.dart';
import 'package:stock_management/utils/date_formats.dart';
import 'package:stock_management/utils/sale_refund.dart';
import 'package:stock_management/utils/stock_rights.dart';

import '../../helpers/firebase_test_setup.dart';
import 'bill_shop.dart';

/// The page of one bill: what it says, and goods that come back from it.
void main() {
  setUpAll(setupFirebaseForTests);

  late BillShop shop;

  Finder key(String name) => find.byKey(Key(name));

  Future<void> open(
    WidgetTester tester,
    String id, {
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
  }) => shop.show(
    tester,
    InvoiceDetailScreen(invoiceId: id),
    size: size,
    text: text,
    dark: dark,
  );

  Future<void> tap(WidgetTester tester, Finder what) async {
    // A list builds what is in view and a little more.
    for (var i = 0; i < 12 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -260));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  /// A bill of today for [who]: five teas at 60 and two oils at 150, 600 in all.
  Future<InvoiceModel> sold({String way = '', String who = 'asha'}) =>
      shop.sold(who, {'tea': (5, 60), 'oil': (2, 150)}, ago: 0, way: way);

  Future<List<InvoiceModel>> notes() async => [
    for (final bill in await shop.bills())
      if (bill.isCreditNote) bill,
  ];

  Future<double> kept(String who) async =>
      ((await shop.books.one('khata', who))['kept'] as num? ?? 0).toDouble();

  void newShop({
    List<String> places = const ['Shop'],
    Map<String, bool>? may,
  }) => shop = BillShop(
    places: places,
    user: may == null ? null : BillShop.helper(may),
  );

  Future<void> goods() async {
    await shop.product('tea', name: 'tea', price: 60);
    await shop.product('oil', name: 'oil', price: 150);
  }

  setUp(newShop);

  group('goods of a paid bill come back', () {
    testWidgets('and the money is given back', (tester) async {
      await tester.runAsync(() async {
        await goods();
        await sold(way: 'cash');
      });
      await open(tester, 'asha-0');
      expect(find.text('PAID'), findsOneWidget);
      expect(find.text('in cash'), findsOneWidget);
      expect(find.textContaining('Take money'), findsNothing);

      await tap(tester, key('bill-do-goodsBack'));
      expect(find.text('What came back?'), findsOneWidget);
      expect(find.text('Say what came back'), findsOneWidget);
      await tap(tester, key('back-line-0'));
      await tap(tester, key('back-more-many-0'));
      expect(find.text('- ₹120'), findsOneWidget);
      // First the goods, then the money.
      await tap(tester, key('back-save'));
      expect(find.text('₹120 is theirs'), findsOneWidget);
      // They had paid in cash. Nothing happens that the button does not say.
      expect(find.text('Take back, give ₹120 in cash'), findsOneWidget);
      await tap(tester, key('back-way-upi'));
      await tap(tester, find.text('Take back, give ₹120 by UPI'));

      expect(find.text('Give Asha Stores ₹120 by UPI'), findsOneWidget);
      final note = (await tester.runAsync(notes))!.single;
      expect((note.grandTotal, note.amountPaid), (120, 120));
      expect(note.payments.single.method, 'upi');
      expect(await shop.books.shelf('tea'), {'Shop': 102});
      await tap(tester, key('back-done'));

      // The bill says so by itself.
      expect(find.text('2 pcs came back'), findsOneWidget);
      expect(find.textContaining('Goods came back, '), findsOneWidget);
      expect(find.text('₹120.00 given back by UPI'), findsOneWidget);
      expect(find.text('PAID'), findsOneWidget);
      expect(find.text('Left to pay'), findsNothing);
      await tap(tester, find.textContaining('Goods came back, '));
      expect(shop.opened.last, (AppRoutes.invoiceDetail, note.id));
    });

    testWidgets('or stays with the shop for the next bill', (tester) async {
      await tester.runAsync(() async {
        await goods();
        await sold(way: 'cash');
      });
      await open(tester, 'asha-0');
      await tap(tester, key('bill-do-goodsBack'));
      await tap(tester, key('back-all'));
      await tap(tester, key('back-save'));
      await tap(tester, key('back-way-keep'));
      expect(find.textContaining('pays the next bill'), findsOneWidget);
      await tap(tester, find.text('Take back, keep ₹600 for them'));
      expect(
        find.text('₹600 is kept for Asha Stores. It pays the next bill.'),
        findsOneWidget,
      );
      expect(await tester.runAsync(() => kept('asha')), 600);
      expect(await shop.books.shelf('tea'), {'Shop': 105});
      expect(await shop.books.shelf('oil'), {'Shop': 102});
      await tap(tester, key('back-done'));
      expect(find.text('All of it came back'), findsNWidgets(2));
      // Nothing of it is with them any more.
      expect(key('bill-do-goodsBack'), findsNothing);
    });

    testWidgets('twice, a part of a line each time, and some is broken', (
      tester,
    ) async {
      newShop(places: ['Shop', 'Godown']);
      await tester.runAsync(() async {
        await goods();
        await sold(way: 'cash');
      });
      await open(tester, 'asha-0');
      await tap(tester, key('bill-do-goodsBack'));
      await tap(tester, key('back-line-0'));
      // Typed, and never more than they have.
      await tester.enterText(key('back-many-0'), '9');
      await tester.pumpAndSettle();
      expect(find.text('- ₹300'), findsOneWidget);
      await tester.enterText(key('back-many-0'), '3');
      await tester.pumpAndSettle();
      await tap(tester, key('back-broken-0'));
      expect(find.text('of 3 broken'), findsOneWidget);
      await tap(tester, key('back-place'));
      await tap(tester, find.text('Godown'));
      expect(find.text('They go to Godown'), findsOneWidget);
      await tap(tester, key('back-save'));
      await tap(tester, key('back-save'));
      await tap(tester, key('back-done'));
      expect(await shop.books.shelf('tea'), {'Shop': 100, 'Godown': 2});

      await tap(tester, key('bill-do-goodsBack'));
      expect(find.text('2 of 5 pcs still with them'), findsOneWidget);
      await tap(tester, key('back-line-0'));
      await tap(tester, key('back-more-many-0'));
      await tap(tester, key('back-save'));
      await tap(tester, key('back-save'));
      await tap(tester, key('back-done'));
      // Nobody chose a place: where such goods lie.
      expect(await shop.books.shelf('tea'), {'Shop': 102, 'Godown': 2});
      final all = (await tester.runAsync(notes))!;
      expect([for (final note in all) note.grandTotal], [180, 120]);
      expect(find.text('All of it came back'), findsOneWidget);
      final damage = [
        for (final line in await shop.books.history())
          if (line.startsWith('damage')) line,
      ];
      expect(damage.single, startsWith('damage 1 tea'));
    });

    testWidgets('and what is broken waits for the van of who brought it', (
      tester,
    ) async {
      shop.suppliers = [
        VendorModel(
          id: 'verma',
          name: 'Verma Agency',
          createdAt: BillShop.day,
          updatedAt: BillShop.day,
        ),
      ];
      Future<void> sale(WidgetTester tester) => tester.runAsync(() async {
        await shop.product('tea', name: 'tea', price: 60);
        await shop.books.col('products').doc('tea').update({
          'preferredVendorId': 'verma',
        });
        await shop.product('oil', name: 'oil', price: 150);
        await sold(way: 'cash');
      });
      Future<List<Map<String, dynamic>>> pile() async => [
        for (final line
            in (await shop.books.one('returns', 'pile_verma'))['items']
                    as List? ??
                const [])
          Map<String, dynamic>.from(line as Map),
      ];
      Future<int> written() async => [
        for (final line in await shop.books.history())
          if (line.startsWith('damage')) line,
      ].length;

      await sale(tester);
      await open(tester, 'asha-0');
      await tap(tester, key('bill-do-goodsBack'));
      await tap(tester, key('back-line-0'));
      // A good one goes to nobody.
      expect(key('back-to-supplier'), findsNothing);
      await tap(tester, key('back-more-many-0'));
      await tap(tester, key('back-broken-0'));
      expect(
        find.text('Verma Agency takes the broken ones back'),
        findsOneWidget,
      );
      expect(
        find.text('Now they are written down as your loss'),
        findsOneWidget,
      );
      await tap(tester, key('back-to-supplier'));
      expect(
        find.text('They wait for the next van, and are no loss'),
        findsOneWidget,
      );
      await tap(tester, key('back-save'));
      await tap(tester, key('back-save'));
      expect(
        find.textContaining(
          'What is broken waits for the next van of Verma Agency.',
        ),
        findsOneWidget,
      );
      await tap(tester, key('back-done'));
      final [line] = (await tester.runAsync(pile))!;
      expect((line['productId'], line['quantity']), ('tea', 1));
      expect(await tester.runAsync(written), 0);

      // Asked once: the next time it stands there as it was left.
      await tap(tester, key('bill-do-goodsBack'));
      await tap(tester, key('back-line-0'));
      await tap(tester, key('back-broken-0'));
      expect(
        find.text('They wait for the next van, and are no loss'),
        findsOneWidget,
      );
      // An oil that nobody is known to bring is a loss as before.
      await tap(tester, key('back-line-1'));
      await tap(tester, key('back-broken-1'));
      await tap(tester, key('back-save'));
      await tap(tester, key('back-save'));
      await tap(tester, key('back-done'));
      final lines = (await tester.runAsync(pile))!;
      expect([for (final line in lines) line['quantity']], [1, 1]);
      expect(await tester.runAsync(written), 1);
    });

    testWidgets('of a bill with one thing: nobody is asked which', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await goods();
        await shop.sold('asha', {'oil': (1, 150)}, ago: 0, way: 'cash');
      });
      await open(tester, 'asha-0');
      await tap(tester, key('bill-do-goodsBack'));
      expect(find.text('- ₹150'), findsOneWidget);
      await tap(tester, key('back-save'));
      await tap(tester, find.text('Take back, give ₹150 in cash'));
      expect(await shop.books.shelf('oil'), {'Shop': 101});
    });

    testWidgets('of the customer "Walk-in" is for nobody to keep', (
      tester,
    ) async {
      shop.people = [
        ...shop.people,
        BillShop.person('walk', 'Walk-in Customer'),
      ];
      await tester.runAsync(() async {
        await goods();
        await sold(way: 'cash', who: 'walk');
      });
      await open(tester, 'walk-0');
      await tap(tester, key('bill-do-goodsBack'));
      await tap(tester, key('back-line-1'));
      await tap(tester, key('back-save'));
      expect(key('back-way-keep'), findsNothing);
      expect(key('back-way-cash'), findsOneWidget);
    });

    testWidgets('of somebody nobody knows is given back, not kept', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await goods();
        await sold(way: 'cash', who: '');
      });
      await open(tester, '-0');
      await tap(tester, key('bill-do-goodsBack'));
      await tap(tester, key('back-line-1'));
      await tap(tester, key('back-save'));
      expect(find.text('How do they get it?'), findsOneWidget);
      expect(key('back-way-keep'), findsNothing);
      await tap(tester, key('back-save'));
      expect(find.text('Give the customer ₹150 in cash'), findsOneWidget);
    });

    testWidgets('looks again by itself when somebody was quicker', (
      tester,
    ) async {
      late InvoiceModel bill;
      await tester.runAsync(() async {
        await goods();
        bill = await sold(way: 'cash');
      });
      await open(tester, 'asha-0');
      await tap(tester, key('bill-do-goodsBack'));
      await tap(tester, key('back-all'));
      await tap(tester, key('back-save'));
      expect(find.text('₹600 is theirs'), findsOneWidget);
      // Another phone takes three of the teas back.
      await tester.runAsync(() async {
        await shop.books.data.bills.refund(
          source: bill,
          quote: quoteRefund(
            source: bill,
            lines: refundableLines(bill, const []),
            quantities: {0: 3},
          ),
          refundId: 'other',
          method: 'cash',
          defaultLocation: 'Shop',
          userId: 'u2',
          userName: 'Meena',
        );
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('Somebody else has changed'), findsOneWidget);
      expect(find.text('₹420 is theirs'), findsOneWidget);
      await tap(tester, find.text('Take back, give ₹420 in cash'));
      final all = (await tester.runAsync(notes))!;
      expect({for (final note in all) note.grandTotal}, {180, 420});
      expect(await shop.books.shelf('tea'), {'Shop': 105});
      expect(await shop.books.shelf('oil'), {'Shop': 102});
    });

    testWidgets('and says so when both press at once', (tester) async {
      late InvoiceModel bill;
      await tester.runAsync(() async {
        await goods();
        bill = await sold(way: 'cash');
      });
      await open(tester, 'asha-0');
      await tap(tester, key('bill-do-goodsBack'));
      await tap(tester, key('back-line-1'));
      await tap(tester, key('back-save'));
      shop.books.db.meanwhile = () => shop.books.data.bills.refund(
        source: bill,
        quote: quoteRefund(
          source: bill,
          lines: refundableLines(bill, const []),
          quantities: {1: 2},
        ),
        refundId: 'other',
        method: 'cash',
        defaultLocation: 'Shop',
        userId: 'u2',
        userName: 'Meena',
      );
      await tap(tester, key('back-save'));
      // Both oils are back by the other phone. Nothing of this one was written.
      expect(await shop.books.shelf('oil'), {'Shop': 102});
      expect((await tester.runAsync(notes))!, hasLength(1));
      expect(find.textContaining('Somebody else has changed'), findsOneWidget);
      expect(find.text('Say what came back'), findsOneWidget);
      // Back at the goods, of which the teas are still with them.
      expect(find.text('What came back?'), findsOneWidget);
      expect(find.text('All 2 came back'), findsOneWidget);
    });
  });

  group('some of a supplier\'s bill goes back', () {
    Future<void> bought({List<String> things = const ['tea', 'oil']}) async {
      await goods();
      shop.suppliers = [
        VendorModel(
          id: 'gupta',
          name: 'Gupta Traders',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ];
      final now = DateTime.now();
      await shop.books
          .col('invoices')
          .doc('p1')
          .set(
            InvoiceModel(
              id: 'p1',
              invoiceType: InvoiceType.purchase,
              invoiceNumber: 'PUR-0001',
              customerId: '',
              vendorId: 'gupta',
              vendorName: 'Gupta Traders',
              status: InvoiceStatus.sent,
              items: [
                for (final id in things)
                  InvoiceItem(
                    productId: id,
                    productName: id,
                    quantity: 24,
                    unitPrice: 50,
                    location: 'Shop',
                  ),
              ],
              subtotal: 1200.0 * things.length,
              grandTotal: 1200.0 * things.length,
              amountDue: 1200.0 * things.length,
              stockDeducted: true,
              invoiceDate: now,
              dueDate: now,
              createdAt: now,
              updatedAt: now,
            ).toMap(),
          );
    }

    testWidgets('onto the pile for their van, with one of its goods', (
      tester,
    ) async {
      await tester.runAsync(bought);
      await open(tester, 'p1');
      await tap(tester, key('bill-do-sendBack'));
      // Only what stands on this bill is offered.
      expect(find.text('What goes back?'), findsOneWidget);
      await tap(tester, find.text('oil').last);
      expect(find.text('What is wrong with it?'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      // Nothing was laid aside, so nothing opens.
      expect(shop.opened, isEmpty);
      expect(await shop.books.shelf('oil'), {'Shop': 100});
    });

    testWidgets('with one thing on it nobody is asked which', (tester) async {
      await tester.runAsync(() => bought(things: const ['tea']));
      await open(tester, 'p1');
      await tap(tester, key('bill-do-sendBack'));
      expect(find.text('What is wrong with it?'), findsOneWidget);
    });

    testWidgets('not for somebody who may not take it off a shelf', (
      tester,
    ) async {
      newShop(
        may: {
          AppPermissions.viewInvoices: true,
          AppPermissions.viewCosts: true,
          for (final right in pileRights) right: false,
        },
      );
      await tester.runAsync(bought);
      await open(tester, 'p1');
      expect(key('bill-do-sendBack'), findsNothing);
    });

    testWidgets('and the bill and the note say what became of it', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await bought();
        final bill = await shop.books.bill('p1');
        final now = DateTime.now();
        await shop.books.col('invoices').doc('p1').update({
          'creditedAmount': 300.0,
          'linkedCreditNoteId': 'took_1',
        });
        await shop.books
            .col('invoices')
            .doc('took_1')
            .set(
              bill
                  .copyWith(
                    id: 'took_1',
                    invoiceType: InvoiceType.debitNote,
                    invoiceNumber: 'DN-0001',
                    items: [bill.items.first.copyWith(quantity: 7)],
                    subtotal: 350,
                    grandTotal: 350,
                    amountPaid: 50,
                    payments: [
                      PaymentRecord(
                        id: 'back-took_1',
                        amount: 50,
                        date: now,
                        method: 'advance',
                      ),
                    ],
                    linkedSalesOrderId: 'p1',
                  )
                  .toMap(),
            );
      });
      await open(tester, 'p1');
      expect(find.text('7 pcs went back'), findsOneWidget);
      expect(
        find.text('₹50.00 stays with them for the next bill'),
        findsOneWidget,
      );
      await tap(tester, find.textContaining('Goods went back, '));
      expect(shop.opened.last, (AppRoutes.invoiceDetail, 'took_1'));

      await open(tester, 'took_1');
      expect(find.text('WENT BACK'), findsOneWidget);
      expect(find.text('stays with them'), findsOneWidget);
      expect(
        find.textContaining('Stays with them for the next bill'),
        findsOneWidget,
      );
      expect(find.text('They came with this bill'), findsOneWidget);
      // Their van took it, and there it is taken back.
      await tap(tester, key('bill-menu'));
      expect(find.text('Cancel this bill'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      // A slip of money says that they handed it over.
      final now = DateTime.now();
      await tester.runAsync(
        () => shop.books
            .col('receipts')
            .doc('took_1')
            .set(
              ReceiptModel(
                id: 'took_1',
                partyId: 'gupta',
                partyName: 'Gupta Traders',
                side: KhataSide.supplier,
                kind: ReceiptKind.givenBack,
                date: now,
                amount: 50,
                ways: const [MoneyWay('upi', 50)],
                takenBy: 'u1',
                takenByName: 'Ravi',
                sentBy: 'u1',
                createdAt: now,
              ).toMap(),
            ),
      );
      await tester.pumpAndSettle();
      expect(find.text('paid by UPI'), findsOneWidget);
      await open(tester, 'p1');
      expect(find.text('They gave ₹50.00 back by UPI'), findsOneWidget);
    });
  });

  testWidgets('cash that is given back belongs to the shift that is open', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await goods();
      // Yesterday's bill, from another shift.
      await shop.sold('asha', {'tea': (5, 60)}, ago: 1, way: 'cash');
    });
    shop.shift = RegisterSessionModel(
      id: 'till-1',
      registerName: 'Main',
      openedBy: shop.user.uid,
      openedAt: DateTime.now(),
    );
    await open(tester, 'asha-1');
    await tap(tester, key('bill-do-goodsBack'));
    await tap(tester, key('back-line-0'));
    await tap(tester, key('back-save'));
    await tap(tester, key('back-save'));
    final note = (await tester.runAsync(notes))!.single;
    expect((note.registerSessionId, note.amountPaid), ('till-1', 60));
    // It counts today, and the bill of yesterday stays as it was.
    expect(AppDates.daysUntil(note.invoiceDate), 0);
  });

  testWidgets('goods of a bill nobody has paid only make it smaller', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await goods();
      await sold();
    });
    await open(tester, 'asha-0');
    expect(find.text('NOT PAID'), findsOneWidget);
    expect(find.text('Take money, ₹600.00 left'), findsOneWidget);
    await tap(tester, key('bill-do-goodsBack'));
    await tap(tester, key('back-line-1'));
    // There is no money to ask about.
    await tap(tester, find.text('Take back, ₹150 less to pay'));
    expect(find.text('₹150 less to pay for Asha Stores'), findsOneWidget);
    await tap(tester, key('back-done'));
    expect(find.text('₹450 LEFT'), findsOneWidget);
    expect(find.text('Take money, ₹450.00 left'), findsOneWidget);
  });

  testWidgets('the price was wrong: money without goods', (tester) async {
    await tester.runAsync(() async {
      await goods();
      await sold(way: 'cash');
    });
    await open(tester, 'asha-0');
    await tap(tester, key('bill-do-goodsBack'));
    await tap(tester, key('back-only-money'));
    expect(find.text('The price was wrong'), findsOneWidget);
    await tester.enterText(key('back-amount'), '700');
    await tester.pumpAndSettle();
    // No more than the bill.
    await tap(tester, key('back-save'));
    expect(find.textContaining('has only ₹600 left on it'), findsOneWidget);
    await tester.enterText(key('back-amount'), '50');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Give ₹50 in cash'));
    expect(find.text('It is written down'), findsOneWidget);
    final note = (await tester.runAsync(notes))!.single;
    expect((note.grandTotal, note.stockDeducted), (50, false));
    expect(await shop.books.shelf('tea'), {'Shop': 100});
    await tap(tester, key('back-done'));
    expect(find.textContaining('Money off the bill, '), findsOneWidget);
  });

  testWidgets('without internet nothing is begun', (tester) async {
    await tester.runAsync(() async {
      await goods();
      await sold(way: 'cash');
    });
    await open(tester, 'asha-0');
    await tester.runAsync(() async => shop.sync.setOnline(false));
    await tap(tester, key('bill-do-goodsBack'));
    expect(find.text('What came back?'), findsNothing);
    expect(find.textContaining('needs internet'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  group('a return that was agreed on', () {
    Future<void> agree(List<ReturnItem> items, {String order = ''}) async {
      final now = DateTime.now();
      await shop.books
          .col('returns')
          .doc('ret-0001')
          .set(
            ReturnModel(
              id: 'ret-0001',
              type: ReturnType.customerReturn,
              relatedOrderId: order,
              customerId: 'asha',
              customerName: 'Asha Stores',
              items: items,
              status: ReturnStatus.approved,
              createdAt: now,
              updatedAt: now,
            ).toMap(),
          );
      shop.books.returns.initialize(companyId: 'c1');
    }

    Future<ReturnModel> stored() async => ReturnModel.fromMap(
      await shop.books.one('returns', 'ret-0001'),
      'ret-0001',
    );

    Future<void> finish(WidgetTester tester) async {
      await shop.show(tester, const ReturnDetailScreen(returnId: 'ret-0001'));
      await tap(tester, find.text('Finish return'));
    }

    testWidgets('is done with its money, in one step', (tester) async {
      await tester.runAsync(() async {
        await goods();
        // An older bill has them too. The newest one counts.
        await shop.sold('asha', {'tea': (9, 55)}, ago: 9, way: 'cash');
        await sold(way: 'cash');
        await agree([
          ReturnItem(
            productId: 'tea',
            productName: 'tea',
            quantity: 2,
            reason: 'Too much',
          ),
          ReturnItem(
            productId: 'oil',
            productName: 'oil',
            quantity: 1,
            condition: 'damaged',
          ),
          ReturnItem(productId: 'salt', productName: 'salt', quantity: 1),
        ]);
        await shop.product('salt', name: 'salt', price: 20);
      });
      await finish(tester);
      expect(find.text('Goods of Asha Stores come back'), findsOneWidget);
      expect(find.text('2 pcs came back'), findsOneWidget);
      expect(find.text('1 pcs came back, not for sale'), findsOneWidget);
      expect(find.textContaining('1 salt is not on this bill'), findsOneWidget);
      // Counts are not asked about again.
      expect(key('back-line-0'), findsNothing);
      await tap(tester, find.text('Take back, give ₹270 in cash'));
      await tap(tester, key('back-done'));

      final done = (await tester.runAsync(stored))!;
      expect((done.status, done.refundAmount), (ReturnStatus.processed, 270));
      expect(await shop.books.shelf('tea'), {'Shop': 102});
      expect(await shop.books.shelf('oil'), {'Shop': 100});
      expect(await shop.books.shelf('salt'), {'Shop': 101});
      final note = (await tester.runAsync(notes))!.single;
      expect((note.creditedInvoiceId, note.notes), ('asha-0', 'Too much'));
      expect(find.text('Finish return'), findsNothing);
    });

    testWidgets('waits for somebody who may give money back', (tester) async {
      newShop(
        may: {
          AppPermissions.viewReturns: true,
          AppPermissions.processReturns: true,
          AppPermissions.createInvoices: false,
        },
      );
      await tester.runAsync(() async {
        await goods();
        await sold(way: 'cash');
        await agree([
          ReturnItem(productId: 'tea', productName: 'tea', quantity: 2),
        ]);
      });
      await finish(tester);
      expect(find.textContaining('Ask Ramesh to finish'), findsOneWidget);
      expect((await tester.runAsync(stored))!.status, ReturnStatus.approved);
      expect(await shop.books.shelf('tea'), {'Shop': 100});
      await tester.pump(const Duration(seconds: 8));
    });

    testWidgets('of goods that are on no bill only brings the goods', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await goods();
        await agree([
          ReturnItem(productId: 'tea', productName: 'tea', quantity: 2),
        ]);
      });
      await finish(tester);
      expect(find.textContaining('nothing is written down'), findsOneWidget);
    });
  });

  group('who may', () {
    const sells = {
      AppPermissions.viewInvoices: true,
      AppPermissions.createInvoices: true,
      AppPermissions.recordPayments: true,
    };

    Future<void> asked(WidgetTester tester, Map<String, bool> rights) async {
      newShop(may: rights);
      await tester.runAsync(() async {
        await goods();
        await sold(way: 'cash');
      });
      await open(tester, 'asha-0');
    }

    testWidgets('take goods back', (tester) async {
      await asked(tester, {...sells, AppPermissions.processReturns: true});
      expect(key('bill-do-goodsBack'), findsOneWidget);
      await tap(tester, key('bill-menu'));
      expect(find.text('Cancel this bill'), findsNothing);
      expect(find.text('E-invoice and e-way bill'), findsNothing);
    });

    testWidgets('only correct a price', (tester) async {
      await asked(tester, {...sells, AppPermissions.processReturns: false});
      expect(key('bill-do-goodsBack'), findsNothing);
      await tap(tester, key('bill-menu'));
      await tap(tester, find.text('The price was wrong'));
      expect(key('back-amount'), findsOneWidget);
      // And is not led to the goods from there.
      expect(key('back-goods-too'), findsNothing);
    });

    testWidgets('do neither', (tester) async {
      await asked(tester, {
        AppPermissions.viewInvoices: true,
        AppPermissions.createInvoices: false,
        AppPermissions.recordPayments: false,
        AppPermissions.editInvoices: false,
        AppPermissions.processReturns: true,
      });
      expect(key('bill-do-goodsBack'), findsNothing);
      expect(key('bill-do-again'), findsNothing);
      await tap(tester, key('bill-menu'));
      for (final word in ['Goods came back', 'The price was wrong']) {
        expect(find.text(word), findsNothing);
      }
    });
  });

  group('the one next step', () {
    Future<InvoiceModel> paper(
      InvoiceType type, {
      String id = 'p1',
      InvoiceStatus status = InvoiceStatus.sent,
      String from = '',
    }) async {
      final base = await sold();
      await shop.books.col('invoices').doc(base.id).delete();
      final made = base.copyWith(
        id: id,
        invoiceType: type,
        status: status,
        invoiceNumber: status == InvoiceStatus.draft ? '' : 'NO-$id',
        fromPaperId: from,
      );
      await shop.books.col('invoices').doc(id).set(made.toMap());
      return made;
    }

    testWidgets('of a bill that is not finished', (tester) async {
      await tester.runAsync(
        () => paper(InvoiceType.sales, status: InvoiceStatus.draft),
      );
      await open(tester, 'p1');
      expect(find.text('NOT FINISHED'), findsOneWidget);
      expect(find.textContaining('Take money'), findsNothing);
      expect(find.text('Left to pay'), findsNothing);
      await tap(tester, find.text('Finish this bill'));
      expect(shop.opened.single.$1, AppRoutes.createInvoice);
      expect((shop.opened.single.$2! as Map)['draftId'], 'p1');
    });

    testWidgets('of a delivery slip: its bill, and only once', (tester) async {
      await tester.runAsync(() => paper(InvoiceType.deliveryChallan));
      await open(tester, 'p1');
      expect(find.text('Delivery slip'), findsWidgets);
      expect(find.text('NOT PAID'), findsNothing);
      await tap(tester, find.text('Make the bill'));
      expect((shop.opened.single.$2! as Map)['paperId'], 'p1');

      await tester.runAsync(
        () => paper(InvoiceType.sales, id: 'b1', from: 'p1'),
      );
      await open(tester, 'p1');
      expect(find.text('Make the bill'), findsNothing);
      expect(find.text('BILL MADE'), findsOneWidget);
      await tap(tester, find.text('Open bill NO-b1'));
      expect(shop.opened.last, (AppRoutes.invoiceDetail, 'b1'));
      // The bill leads back to it.
      await open(tester, 'b1');
      await tap(tester, find.text('Delivery slip NO-p1'));
      expect(shop.opened.last, (AppRoutes.invoiceDetail, 'p1'));
    });

    testWidgets('of a cancelled one: nothing', (tester) async {
      await tester.runAsync(
        () => paper(InvoiceType.sales, status: InvoiceStatus.cancelled),
      );
      await open(tester, 'p1');
      expect(find.text('CANCELLED'), findsOneWidget);
      for (final what in ['bill-take-money', 'bill-go-on', 'bill-make']) {
        expect(key(what), findsNothing);
      }
      expect(key('bill-do-goodsBack'), findsNothing);
      expect(key('upi-payment-qr'), findsNothing);
      expect(key('bill-do-again'), findsOneWidget);
    });
  });

  testWidgets('the look of it: small phones, big letters, night, computers', (
    tester,
  ) async {
    shop = BillShop(
      places: const ['Shop', 'Godown'],
      settings: const BillingSettings(
        businessState: '27',
        defaultTaxRate: 18,
        upiId: 'gupta@upi',
        businessName: 'Gupta Kirana',
      ),
    );
    shop.people = [
      BillShop.person(
        'asha',
        'Shree Ganesh Wholesale Traders & Distributors Private Limited',
        address: '14, Old Market Road, behind the big temple, Nashik 422001',
      ),
    ];
    const long =
        'Extra Long Product Name Premium Assorted Dry Fruit Gift Box 1kg';
    await tester.runAsync(() async {
      await shop.product(long, price: 123456.5);
      final bill = await shop.sold('asha', {
        long: (24, 123456.5),
        'oil': (2, 5),
      });
      await shop.books
          .col('invoices')
          .doc(bill.id)
          .set(
            bill
                .copyWith(
                  items: [
                    for (final item in bill.items)
                      item.copyWith(taxRate: 18, discountPercent: 2.5),
                  ],
                  taxEnabled: true,
                  totalTax: 533332.08,
                  cgstTotal: 266666.04,
                  sgstTotal: 266666.04,
                  subtotal: bill.grandTotal,
                  roundOff: -.08,
                  amountPaid: 1000000,
                  amountDue: bill.grandTotal - 1000000,
                  payments: [
                    PaymentRecord(
                      id: 'a',
                      amount: 1000000,
                      date: bill.invoiceDate,
                      method: 'bank',
                      referenceNumber: 'NEFT N359261234567890',
                    ),
                  ],
                  customerGstin: '27AAPFU0939F1ZV',
                  placeOfSupply: '27',
                  notes: 'Leave it with the watchman, not before four.',
                  vehicleNumber: 'MH15 AB 1234',
                  createdByName: 'Asha Kulkarni',
                )
                .toMap(),
          );
    });
    for (final (size, text, dark) in const [
      (Size(320, 568), 1.3, false),
      (Size(360, 640), 1.0, true),
      (Size(360, 640), 2.0, false),
      (Size(390, 844), 1.0, false),
      (Size(820, 1100), 1.3, true),
      (Size(1028, 760), 1.0, false),
      (Size(1216, 860), 1.3, true),
      (Size(1696, 1040), 1.0, false),
    ]) {
      final where = '$size at $text';
      await open(tester, 'asha-3', size: size, text: text, dark: dark);
      expect(tester.takeException(), isNull, reason: 'the bill, $where');
      expect(key('bill-take-money').hitTestable(), findsOneWidget);
      await tap(tester, key('bill-menu'));
      expect(tester.takeException(), isNull, reason: 'the menu, $where');
      await tap(tester, find.text('For another program'));
      expect(tester.takeException(), isNull, reason: 'the files, $where');
      await tap(tester, find.byTooltip('Close'));
      await tap(tester, key('bill-do-goodsBack'));
      expect(tester.takeException(), isNull, reason: 'what, $where');
      await tap(tester, key('back-line-0'));
      await tap(tester, find.text('All 24'));
      await tap(tester, key('back-broken-0'));
      expect(tester.takeException(), isNull, reason: 'broken, $where');
      if (size.width < 700) await tap(tester, key('back-save'));
      await tap(tester, key('back-way-keep'));
      expect(tester.takeException(), isNull, reason: 'the money, $where');
      expect(key('back-save').hitTestable(), findsOneWidget);
    }
  });
}
