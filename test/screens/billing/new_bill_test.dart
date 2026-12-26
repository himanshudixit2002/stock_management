import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/screens/billing/create_invoice_screen.dart';
import 'package:stock_management/services/slip_service.dart';
import 'package:stock_management/utils/stock_rights.dart';
import 'package:stock_management/widgets/sale_joy.dart';

import '../../helpers/firebase_test_setup.dart';
import 'bill_shop.dart';

/// Has not got every product from the database yet.
class _SomeProducts extends ProductProvider {
  _SomeProducts({super.database});

  bool isWhole = false;

  @override
  bool get someAreMissing => !isWhole;

  void restCame() {
    isWhole = true;
    notifyListeners();
  }
}

class _SlowShop extends BillShop {
  @override
  // ignore: overridden_fields
  late final _SomeProducts products = _SomeProducts(database: books.data);
}

/// "New bill" on a phone and on a computer, on a pretend database: what is pressed,
/// and what is in the books afterwards.
void main() {
  setUpAll(setupFirebaseForTests);

  late BillShop shop;

  Future<void> stock(BillShop shop) async {
    await shop.product('tea', name: 'Masala Chai 250g', price: 100);
    await shop.product('oil', name: 'Sunflower Oil 1L', price: 150);
    await shop.product('soap', name: 'Lux Soap 100g', price: 8, box: 12);
  }

  Future<void> open(
    WidgetTester tester, {
    NewBillStart start = const NewBillStart(),
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = false,
  }) => shop.show(
    tester,
    CreateInvoiceScreen(start: start),
    size: size,
    text: text,
    dark: dark,
  );

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(Key(name));

  /// Types [figures] on the pad.
  Future<void> figures(WidgetTester tester, String figures) async {
    for (final one in figures.split('')) {
      await tester.tap(find.bySemanticsLabel(one).last);
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> find_(WidgetTester tester, String words, String name) async {
    await tester.enterText(key('bill-words'), words);
    await tester.pumpAndSettle();
    await tap(tester, find.text(name));
  }

  group('on a phone', () {
    testWidgets('somebody who came in: goods, paid, done', (tester) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester);

      expect(find.text('Who buys?'), findsOneWidget);
      await tap(tester, key('bill-walk-in'));
      expect(find.text('somebody who came in'), findsOneWidget);

      await find_(tester, 'chai', 'Masala Chai 250g');
      await figures(tester, '12');
      expect(find.text('comes to ₹1,200.00'), findsOneWidget);
      await tap(tester, key('bill-pad-next'));

      await find_(tester, 'lux', 'Lux Soap 100g');
      await figures(tester, '2');
      expect(find.text('24 pcs, comes to ₹192.00'), findsOneWidget);
      await tap(tester, key('bill-pad-next'));
      expect(find.text('2 box at ₹8 each'), findsOneWidget);

      await tap(tester, find.text('₹1,392, is it paid?'));
      expect(find.text('Save, ₹1,392 in cash'), findsOneWidget);
      await tap(tester, key('bill-save'));

      // The same end as at the counter: the elephant, the seconds and the day.
      expect(find.text('Your first bill!'), findsOneWidget);
      expect(find.byType(SoldScene), findsOneWidget);
      expect(find.textContaining('Bill made in'), findsOneWidget);
      expect(find.text('Today so far ₹1,392, 1 bill'), findsOneWidget);
      expect(find.text('INV-0001'), findsOneWidget);
      expect(find.text('PAID'), findsOneWidget);
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect(
        (bill.grandTotal, bill.amountPaid, bill.status),
        (1392, 1392, InvoiceStatus.paid),
      );
      expect(bill.payments.single.method, 'cash');
      expect(await shop.books.shelf('tea'), {'Shop': 88});
      expect(await shop.books.shelf('soap'), {'Shop': 76});
      // The next customer finds the new stock.
      expect(shop.products.productById('tea')!.quantity, 88);

      await tap(tester, key('bill-made-next'));
      expect(find.text('Nothing on it yet.'), findsOneWidget);
    });

    testWidgets('a customer: what they take, their price, as they pay', (
      tester,
    ) async {
      shop = BillShop();
      await tester.runAsync(() async {
        await stock(shop);
        await shop.sold('asha', {
          'tea': (6, 92),
          'oil': (2, 92),
        }, listPrice: 100);
      });
      await open(tester);

      expect(find.text('owes ₹736'), findsOneWidget);
      await tap(tester, key('bill-who-asha'));
      expect(find.text('Asha Stores often takes'), findsOneWidget);

      // As many as the last time, at their price of the last time.
      await tap(tester, key('bill-offer-tea'));
      expect(find.text('6 pcs at ₹92'), findsOneWidget);
      // Oil costs something else by now.
      await tap(tester, key('bill-offer-oil'));
      expect(find.text('2 pcs at ₹150'), findsOneWidget);

      await tap(tester, key('bill-next'));
      expect(find.textContaining('when they paid later'), findsOneWidget);
      expect(
        find.textContaining('owes ₹852 for this bill and ₹1,588 in all'),
        findsOneWidget,
      );
      await tap(tester, find.text('Somebody they sent'));
      await tester.enterText(key('bill-took-name'), 'Ramu');
      await tap(tester, find.text('Write it on the bill'));
      await tap(tester, find.text('Save, Asha Stores owes ₹852'));

      expect(find.text('NOT PAID'), findsOneWidget);
      final bill = (await tester.runAsync(shop.bills))!.last;
      expect(
        (bill.customerId, bill.outstanding, bill.collectedBy),
        ('asha', 852, 'Ramu'),
      );
      expect(bill.items.first.listPrice, 100);
      expect(bill.items.last.listPrice, isNull);
    });

    testWidgets('all of the last time in one tap, a part of it paid', (
      tester,
    ) async {
      shop = BillShop();
      await tester.runAsync(() async {
        await stock(shop);
        await shop.sold('asha', {'tea': (6, 100), 'oil': (2, 150)}, way: 'upi');
      });
      await open(tester, start: const NewBillStart(customerId: 'asha'));
      await tap(tester, key('bill-same-again'));
      await tap(tester, find.text('₹900, is it paid?'));
      expect(find.text('Save, ₹900 by UPI'), findsOneWidget);
      await tap(tester, key('bill-paid-part'));
      await tester.enterText(key('bill-part'), '500');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Save, ₹500 paid, ₹400 left'));
      expect(find.text('₹400 LEFT'), findsOneWidget);
      final bill = (await tester.runAsync(shop.bills))!.last;
      expect((bill.amountPaid, bill.payments.single.method), (500, 'upi'));
      // Back to the page of the customer.
      expect(key('bill-made-done'), findsOneWidget);
    });

    testWidgets('too few: it says so on the line, and where there are more', (
      tester,
    ) async {
      shop = BillShop(places: const ['Shop', 'Godown']);
      await tester.runAsync(
        () => shop.product(
          'tea',
          name: 'Masala Chai 250g',
          at: {'Shop': 2, 'Godown': 40},
        ),
      );
      await open(tester);
      await find_(tester, 'chai', 'Masala Chai 250g');
      await figures(tester, '9');
      // On the pad, and on the line behind it.
      expect(
        find.text('Only 2 pcs in Shop. 40 pcs in Godown.'),
        findsNWidgets(2),
      );
      await tap(tester, key('bill-pad-next'));
      await tap(tester, key('bill-next'));
      expect(find.textContaining('not enough of Masala Chai'), findsOneWidget);
      expect(key('bill-save'), findsNothing);

      await tap(tester, find.text('Take from Godown'));
      expect(find.text('9 pcs at ₹100, from Godown'), findsOneWidget);
      await tap(tester, key('bill-next'));
      await tap(tester, key('bill-save'));
      expect(await shop.books.shelf('tea'), {'Shop': 2, 'Godown': 31});
    });

    testWidgets(
      'somebody else sold it meanwhile: nothing is saved, all of it is '
      'still there',
      (tester) async {
        shop = BillShop();
        await tester.runAsync(() => stock(shop));
        await open(tester);
        await find_(tester, 'chai', 'Masala Chai 250g');
        await figures(tester, '12');
        await tap(tester, key('bill-pad-next'));
        await tap(tester, key('bill-next'));
        await tester.runAsync(
          () => shop.product(
            'tea',
            name: 'Masala Chai 250g',
            price: 110,
            at: {'Shop': 5},
          ),
        );
        await tap(tester, key('bill-save'));
        expect(find.textContaining('only 5 left at Shop'), findsOneWidget);
        expect(await tester.runAsync(shop.bills), isEmpty);
        expect(await shop.books.all('billingSequences'), isEmpty);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Only 5 pcs left.'), findsOneWidget);
        await tap(tester, find.text('Make it 5 pcs'));
        // And it costs what it costs now.
        expect(find.text('5 pcs at ₹110'), findsOneWidget);
      },
    );

    testWidgets('over the limit it is said before it is saved', (tester) async {
      shop = BillShop(user: BillShop.withRole('manager'));
      shop.people = [BillShop.person('asha', 'Asha Stores', limit: 500)];
      await tester.runAsync(() async {
        await stock(shop);
        await shop.sold('asha', {'tea': (4, 100)});
      });
      await open(tester, start: const NewBillStart(customerId: 'asha'));
      await tap(tester, key('bill-offer-tea'));
      await tap(tester, key('bill-next'));
      expect(
        find.textContaining('₹300.00 over the ₹500.00 limit'),
        findsOneWidget,
      );
      // The button does not offer what would be refused. Two quick taps on it also
      // do not turn into "paid in cash".
      expect(find.text('They have to pay now'), findsOneWidget);
      await tap(tester, key('bill-save'));
      await tap(tester, key('bill-save'));
      expect(await tester.runAsync(shop.bills), hasLength(1));
      expect(find.textContaining('over the ₹500.00 limit'), findsOneWidget);
      await tap(tester, key('bill-paid-full'));
      await tap(tester, key('bill-save'));
      expect(await tester.runAsync(shop.bills), hasLength(2));
      expect((await tester.runAsync(shop.bills))!.last.outstanding, 0);
    });

    testWidgets('a helper sees the most they may take off', (tester) async {
      shop = BillShop(
        user: BillShop.withRole('staff'),
        settings: const BillingSettings(
          enableTax: false,
          posMaxDiscountPercent: 5,
        ),
      );
      await tester.runAsync(() => stock(shop));
      await open(tester);
      await find_(tester, 'chai', 'Masala Chai 250g');
      await tap(tester, find.bySemanticsLabel(RegExp('^Price')));
      await figures(tester, '80');
      await tap(tester, key('bill-pad-next'));
      await tap(tester, key('bill-next'));
      expect(
        find.text('You can give up to 5% off. Ask Ramesh for more.'),
        findsOneWidget,
      );
    });

    testWidgets('who may not touch the stock writes it and leaves it', (
      tester,
    ) async {
      shop = BillShop(
        user: BillShop.helper({
          AppPermissions.createInvoices: true,
          AppPermissions.viewInvoices: true,
          for (final right in stockRights) right: false,
        }),
      );
      await tester.runAsync(() => stock(shop));
      await open(tester);
      expect(find.textContaining('ask Ramesh to let you'), findsOneWidget);
      await find_(tester, 'chai', 'Masala Chai 250g');
      await tap(tester, key('bill-pad-next'));
      await tap(tester, find.text('Leave it for the owner'));
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect((bill.isDraft, bill.invoiceNumber), (true, ''));
      expect(await shop.books.shelf('tea'), {'Shop': 100});
      expect(find.text('open the page'), findsOneWidget);
    });

    testWidgets('a bill of 50,000 asks who buys, and remembers it', (
      tester,
    ) async {
      shop = BillShop(
        settings: const BillingSettings(
          businessState: '27',
          taxInclusive: true,
          autoCreateSalesOrderForStandaloneSales: false,
        ),
      );
      await tester.runAsync(
        () => shop.product(
          'fan',
          name: 'Ceiling Fan',
          price: 2500,
          more: {'taxRate': 18},
        ),
      );
      await open(tester, start: const NewBillStart(customerId: 'asha'));
      await find_(tester, 'fan', 'Ceiling Fan');
      await figures(tester, '100');
      await tap(tester, key('bill-pad-next'));
      await tap(tester, key('bill-next'));
      await tap(tester, key('bill-paid-full'));
      expect(find.text('Who is it for?'), findsOneWidget);
      expect(find.textContaining('2 lakh or more in cash'), findsOneWidget);
      await tap(tester, key('bill-save'));
      expect(
        find.textContaining('needs their name, address and state'),
        findsOneWidget,
      );
      await tester.enterText(key('bill-buyer-address'), '4 Station Road');
      await tap(tester, key('bill-buyer-state'));
      await tap(tester, find.text('Himachal Pradesh').last);
      await tap(tester, key('bill-way-bank'));
      await tap(tester, key('bill-save'));
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect(
        (bill.customerAddress, bill.placeOfSupply),
        ('4 Station Road', '02'),
      );
      expect(shop.people.first.address, '4 Station Road');
      expect(shop.people.first.state, '02');
      expect(bill.igstTotal, greaterThan(0));
    });

    testWidgets('something that is in no list is written as it is', (
      tester,
    ) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester);
      await tester.enterText(key('bill-words'), 'Gift paper');
      await tester.pumpAndSettle();
      await tap(tester, key('bill-other'));
      await figures(tester, '15');
      await tap(tester, key('bill-pad-next'));
      expect(find.text('Gift paper'), findsOneWidget);
      expect(find.text('₹15, is it paid?'), findsOneWidget);
    });
  });

  group('leaving in the middle', () {
    testWidgets('it can be finished later, and is the same bill then', (
      tester,
    ) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester, start: const NewBillStart(customerId: 'asha'));
      await find_(tester, 'chai', 'Masala Chai 250g');
      await figures(tester, '3');
      await tap(tester, key('bill-pad-next'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, key('bill-leave-later'));
      final draft = (await tester.runAsync(shop.bills))!.single;
      expect((draft.isDraft, draft.invoiceNumber), (true, ''));
      expect(await shop.books.shelf('tea'), {'Shop': 100});

      await open(tester, start: NewBillStart(draftId: draft.id));
      expect(find.text('Finish the bill'), findsOneWidget);
      expect(find.text('3 pcs at ₹100'), findsOneWidget);
      expect(find.text('Asha Stores'), findsOneWidget);
      await tap(tester, key('bill-next'));
      await tap(tester, key('bill-paid-full'));
      await tap(tester, key('bill-save'));
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect((bill.id, bill.invoiceNumber), (draft.id, 'INV-0001'));
      expect(await shop.books.shelf('tea'), {'Shop': 97});
      final company = (await shop.books.company.get()).data()!;
      expect((company['counts'] as Map)['invoices'], 1);
    });

    testWidgets('or thrown away, and nothing is there', (tester) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester);
      await find_(tester, 'chai', 'Masala Chai 250g');
      await tap(tester, key('bill-pad-next'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, key('bill-leave-away'));
      expect(find.text('open the page'), findsOneWidget);
      expect(await tester.runAsync(shop.bills), isEmpty);
    });

    testWidgets('an empty one goes without a question', (tester) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('open the page'), findsOneWidget);
    });
  });

  group('made from something', () {
    testWidgets('a name slip: its goods, its price, its deposit', (
      tester,
    ) async {
      shop = BillShop();
      shop.shift = RegisterSessionModel(
        id: 'shift1',
        registerName: 'Main',
        openedBy: shop.user.uid,
        openedAt: DateTime.now(),
      );
      await tester.runAsync(() async {
        await shop.product(
          'saree',
          name: 'Silk Saree',
          at: {'Shop': 2},
          price: 1200,
        );
        await shop.slips.tie(
          const SlipDraft(
            id: 's1',
            customerId: 'asha',
            customerName: 'Asha Stores',
            place: 'Shop',
            goods: [
              SlipGoods(
                productId: 'saree',
                name: 'Silk Saree',
                quantity: 1,
                unit: 'pcs',
                price: 1000,
              ),
            ],
          ),
          userId: 'u1',
          userName: 'Owner',
        );
        await shop.lookAtHolds();
        await shop.books.col('khata').doc('asha').set({
          'partyId': 'asha',
          'side': 'customer',
          'partyName': 'Asha Stores',
          'kept': 700.0,
          'keptFor': {'s1': 300.0},
        });
      });
      await open(tester, start: const NewBillStart(slipId: 's1'));
      expect(find.text('1 pcs at ₹1,000'), findsOneWidget);
      await tap(tester, key('bill-next'));
      expect(find.textContaining('You hold ₹300 of theirs'), findsOneWidget);
      await tap(tester, key('bill-paid-full'));
      await tap(tester, find.text('Save, ₹700 in cash'));
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect((bill.grandTotal, bill.outstanding), (1000, 0));
      expect(
        {for (final p in bill.payments) p.method: p.amount},
        {'cash': 700, 'advance': 300},
      );
      // The 700 lie in the drawer of the shift that is open.
      expect(bill.registerSessionId, 'shift1');
      expect(await shop.books.shelf('saree'), {'Shop': 1});
      expect(await shop.books.aside('saree'), isEmpty);
      expect((await shop.books.one('khata', 'asha'))['kept'], 400);
    });

    /// Two sarees tied up for Asha Stores, who gave [given].
    Future<void> tiedUp(WidgetTester tester, {double given = 0}) async {
      shop = BillShop();
      await tester.runAsync(() async {
        await shop.product(
          'saree',
          name: 'Silk Saree',
          at: {'Shop': 2},
          price: 1200,
        );
        await shop.slips.tie(
          const SlipDraft(
            id: 's1',
            customerId: 'asha',
            customerName: 'Asha Stores',
            place: 'Shop',
            goods: [
              SlipGoods(
                productId: 'saree',
                name: 'Silk Saree',
                quantity: 2,
                unit: 'pcs',
                price: 1000,
              ),
            ],
          ),
          userId: 'u1',
          userName: 'Owner',
        );
        await shop.lookAtHolds();
        await shop.books.col('khata').doc('asha').set({
          'partyId': 'asha',
          'side': 'customer',
          'partyName': 'Asha Stores',
          'kept': given,
          'keptFor': {if (given > 0) 's1': given},
        });
      });
      await open(tester, start: const NewBillStart(slipId: 's1'));
    }

    testWidgets('whoever is chosen is told what lies here for them', (
      tester,
    ) async {
      await tiedUp(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await open(tester, start: const NewBillStart(customerId: 'asha'));
      expect(find.text('Tied up for them: Silk Saree.'), findsOneWidget);
      await tap(tester, find.text('Put it on the bill'));
      expect(find.text('2 pcs at ₹1,000'), findsOneWidget);
      expect(find.text('Tied up for them: Silk Saree.'), findsNothing);
    });

    testWidgets('looked at and left alone, it goes without a question', (
      tester,
    ) async {
      await tiedUp(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('open the page'), findsOneWidget);
      expect(await shop.books.aside('saree'), {'Shop': 2});
    });

    testWidgets('a part goes now: what stays tied up is shown', (tester) async {
      await tiedUp(tester, given: 1500);
      await tap(tester, find.text('2 pcs at ₹1,000'));
      await figures(tester, '1');
      await tap(tester, key('bill-pad-next'));
      if (key('bill-pad-next').evaluate().isNotEmpty) {
        await tap(tester, key('bill-pad-next'));
      }
      await tap(tester, key('bill-next'));
      // The money pays all of it, so nothing is asked but to save.
      await tap(tester, find.text('Save, paid with their money'));
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect((bill.grandTotal, bill.outstanding), (1000, 0));
      expect(find.text('This stays tied up'), findsOneWidget);
      expect((await shop.books.one('khata', 'asha'))['keptFor'], {'s1': 500});
      expect(await shop.books.aside('saree'), {'Shop': 1});
    });

    testWidgets(
      'an order: what is left of it, and nobody is asked for a name',
      (tester) async {
        shop = BillShop();
        late String order;
        await tester.runAsync(() async {
          await stock(shop);
          order = await shop.books.promise({'tea': 10}, price: 88);
          await shop.books.send(order, {0: 4});
          await shop.lookAtHolds();
        });
        await open(tester, start: NewBillStart(orderId: order));
        expect(find.text('10 pcs at ₹88'), findsOneWidget);
        expect(find.text('Mehta & Sons'), findsOneWidget);
        // All of it was agreed on, so the page begins with the last question.
        await tap(tester, find.text('Save, Mehta & Sons owes ₹880'));
        final bill = (await tester.runAsync(shop.bills))!.single;
        expect(bill.linkedSalesOrderId, order);
        expect(await shop.books.shelf('tea'), {'Shop': 90});
        expect((await shop.books.promised(order)).invoiceId, bill.id);
      },
    );
  });

  group('without internet', () {
    testWidgets('a plain bill waits on the device', (tester) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester);
      shop.sync.setOnline(false);
      await find_(tester, 'chai', 'Masala Chai 250g');
      await tap(tester, key('bill-pad-next'));
      await tap(tester, key('bill-next'));
      await tap(tester, key('bill-save'));
      expect(find.text('Kept on this device'), findsOneWidget);
      expect(shop.sync.waiting, hasLength(1));
      expect(await tester.runAsync(shop.bills), isEmpty);
    });

    testWidgets('one of a draft says that it needs it, and stays', (
      tester,
    ) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester);
      await find_(tester, 'chai', 'Masala Chai 250g');
      await tap(tester, key('bill-pad-next'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, key('bill-leave-later'));
      final draft = (await tester.runAsync(shop.bills))!.single;
      await open(tester, start: NewBillStart(draftId: draft.id));
      shop.sync.setOnline(false);
      await tap(tester, key('bill-next'));
      await tap(tester, key('bill-save'));
      expect(find.textContaining('needs the internet'), findsOneWidget);
    });
  });

  group('on a computer', () {
    testWidgets(
      'a name nobody knows is written on the bill, but not while some '
      'products are still on their way',
      (tester) async {
        final slow = _SlowShop();
        shop = slow;
        await tester.runAsync(() => stock(shop));
        await open(tester, size: const Size(1440, 900));
        final goods = find.byKey(const Key('goods-search'));
        await tester.enterText(goods, 'Dettol');
        await tester.pumpAndSettle();
        expect(find.text('Write "Dettol" on the bill'), findsNothing);
        slow.products.restCame();
        await tester.enterText(goods, 'Dettol ');
        await tester.pumpAndSettle();
        expect(find.textContaining('" on the bill'), findsOneWidget);
      },
    );

    testWidgets('it is typed from the name to the end', (tester) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester, size: const Size(1440, 900));
      // The cursor stands in the name.
      final name = find.widgetWithText(TextField, 'Who buys?');
      expect(tester.widget<TextField>(name).focusNode!.hasFocus, isTrue);
      await tester.enterText(name, 'meh');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('goods-search'));
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      await tester.enterText(search, 'chai');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final many = find.descendant(
        of: find.bySemanticsLabel('How many').last,
        matching: find.byType(TextFormField),
      );
      await tester.enterText(many, '7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      expect(find.text('₹700.00'), findsWidgets);
      // Nobody knows how a new customer pays.
      await tap(tester, key('bill-save'));
      expect(find.text('Is it paid? Choose one.'), findsOneWidget);
      await tap(tester, key('bill-paid-later'));
      expect(find.text('NOT PAID'), findsOneWidget);
      await tap(tester, key('bill-save'));
      expect(find.text('Your first bill!'), findsOneWidget);
      final bill = (await tester.runAsync(shop.bills))!.single;
      expect((bill.customerId, bill.outstanding), ('mehta', 700));
    });

    testWidgets('a box has a price of its own', (tester) async {
      shop = BillShop();
      await tester.runAsync(() => stock(shop));
      await open(tester, size: const Size(1440, 900));
      await tester.enterText(find.byKey(const Key('goods-search')), 'lux');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tap(tester, find.text('each'));
      expect(find.text('a box'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '96'), findsOneWidget);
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
        autoCreateSalesOrderForStandaloneSales: false,
      ),
    );
    shop.people = [
      BillShop.person(
        'asha',
        'Shree Ganesh Wholesale Traders & Distributors Private Limited',
        limit: 100,
      ),
      BillShop.person('mehta', 'मेहता और बेटे'),
    ];
    await tester.runAsync(() async {
      await shop.product(
        'tea',
        name: 'Extra Long Product Name Premium Assorted Dry Fruit Gift Box 1kg',
        price: 123456.5,
        at: {'Shop': 1, 'Godown': 2},
        box: 12,
      );
      await shop.sold('asha', {'tea': (24, 123456.5), 'oil': (2, 5)});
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
      final wide = size.width >= 1000;
      await open(tester, size: size, text: text, dark: dark);
      expect(tester.takeException(), isNull, reason: 'empty, $size at $text');
      await open(
        tester,
        start: const NewBillStart(customerId: 'asha'),
        size: size,
        text: text,
        dark: dark,
      );
      await tap(tester, key('bill-offer-tea'));
      expect(tester.takeException(), isNull, reason: 'goods, $size at $text');
      if (wide) {
        await tap(tester, key('bill-more'));
        await tap(tester, key('bill-paid-part'));
        await tap(tester, key('bill-way-both'));
        expect(key('bill-save').hitTestable(), findsOneWidget);
      } else {
        await tap(tester, find.textContaining('at ₹1,23,456.50'));
        expect(tester.takeException(), isNull, reason: 'pad, $size at $text');
        await tap(tester, key('bill-pad-next'));
        await tap(tester, find.text('Make it 3 pcs').first);
        await tap(tester, key('bill-next'));
        await tap(tester, key('bill-paid-part'));
        await tap(tester, key('bill-way-both'));
      }
      expect(tester.takeException(), isNull, reason: 'pay, $size at $text');
    }
  });

  testWidgets('a supplier has a page of its own', (tester) async {
    shop = BillShop();
    await tester.runAsync(() => stock(shop));
    await open(tester, start: const NewBillStart(kind: InvoiceType.purchase));
    expect(find.text("A supplier's bill"), findsOneWidget);
    expect(find.text('Number on their bill (optional)'), findsOneWidget);
  });

  test('what other pages pass along is understood', () {
    final from = CreateInvoiceScreen.from({
      'customerId': 'asha',
      'items': <InvoiceStartItem>[(productId: 'tea', name: 'Tea', quantity: 2)],
    });
    expect(
      (from.start.customerId, from.start.goods.single.quantity),
      ('asha', 2),
    );
    expect(CreateInvoiceScreen.from('o1').start.orderId, 'o1');
    expect(CreateInvoiceScreen.from(null).start.hasPurpose, isFalse);
    expect(AppRoutes.createInvoice, '/billing/invoices/create');
  });
}
