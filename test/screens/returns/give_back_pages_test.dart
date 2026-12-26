import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/screens/returns/give_back_screen.dart';
import 'package:stock_management/screens/returns/returns_list_screen.dart';
import 'package:stock_management/screens/returns/widgets/gave_form.dart';
import 'package:stock_management/services/give_back_service.dart';
import 'package:stock_management/utils/give_back.dart';
import 'package:stock_management/widgets/buying/slip_paper.dart';

import '../../helpers/book_shop.dart';
import '../../helpers/screen_shots.dart';
import '../buying/buying_shop.dart';

const _page = GiveBackScreen(supplierId: 'gupta');

/// A shop with Gupta's bill and three things on the pile for their van.
Future<BuyingShop> _shop({
  UserModel? user,
  bool pile = true,
  double paid = 0,
  List<String> places = const ['Shop'],
}) async {
  final shop = BuyingShop(
    user: user,
    places: places,
    products: [
      thing('soap', name: 'Lux Soap 100g', left: 30, cost: 30),
      thing('oil', name: 'Oil 1 L', left: 12, cost: 149),
      thing('tea', name: 'Tea 250 g', left: 5, cost: 118, from: 'verma'),
    ],
    history: [],
  );
  final books = shop.books;
  for (final p in shop.products.items) {
    await books.product(
      p.id,
      name: p.name,
      at: p.locationQuantities,
      cost: p.costPrice,
    );
  }
  final bill = await books.save(
    BookShop.paper([
      BookShop.line('soap', 24, 30),
      BookShop.line('oil', 12, 149),
    ]),
  );
  if (paid > 0) {
    await books.data.recordPaymentOnInvoice(
      bill!,
      PaymentRecord(id: 'p', amount: paid, date: ago(0), method: 'cash'),
    );
  }
  for (final p in shop.products.items) {
    await books.product(
      p.id,
      name: p.name,
      at: p.locationQuantities,
      cost: p.costPrice,
    );
  }
  books.billing.initialize(companyId: 'c1');
  if (pile) {
    await books.data.giveBacks.layDown(
      supplierId: 'gupta',
      supplierName: 'Gupta Traders',
      startPlace: 'Shop',
      userId: 'raju',
      userName: 'Raju',
      things: const [
        ToGiveBack(
          id: 's:1',
          productId: 'soap',
          name: 'Lux Soap 100g',
          quantity: 3,
          why: BackWhy.broken,
          place: 'Shop',
        ),
        ToGiveBack(
          id: 's:2',
          productId: 'oil',
          name: 'Oil 1 L',
          quantity: 1,
          why: BackWhy.old,
          place: 'Shop',
        ),
      ],
    );
    shop.products.applyStock({
      'soap': {'Shop': 27},
      'oil': {'Shop': 11},
    });
  }
  return shop;
}

Future<double> _owed(BuyingShop shop) async => shop.khatas
    .viewOf(
      'gupta',
      side: KhataSide.supplier,
      invoices: [
        for (final doc in (await shop.books.col('invoices').get()).docs)
          InvoiceModel.fromMap(doc.data(), doc.id),
      ],
    )
    .owed;

/// Long enough for a save, short enough that the words at the foot are still there.
Future<void> _press(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(what);
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Taps what may be further down, or up again: a long list does not build it before.
Future<void> _reach(WidgetTester tester, Finder what) async {
  for (final step in const [-140.0, 140.0]) {
    for (var i = 0; i < 14 && what.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, Offset(0, step));
      await tester.pumpAndSettle();
    }
  }
  await tap(tester, what);
}

void main() {
  setUpAll(loadAppFonts);
  setUp(setUpBuying);

  testWidgets('the van is here: all is ticked, and one tap ends it', (
    tester,
  ) async {
    final shop = await _shop();
    await shop.show(tester, _page);
    expect(find.text('2 things, about ₹239'), findsOne);
    expect(find.textContaining('Broken, Raju, today'), findsOne);
    expect(find.textContaining('Too old, Raju, today'), findsOne);
    // They take it off the bill, unless somebody says something else.
    expect(find.text('239'), findsOne);
    expect(
      find.text('You owe them ₹2,508. After this you owe them ₹2,269.'),
      findsOne,
    );
    await _press(tester, find.text('They took them'));
    expect(find.byType(SlipStamp), findsOne);
    expect(find.text('₹239 less to pay'), findsOne);
    expect(await _owed(shop), 2269);
    expect(await shop.books.shelf('soap'), {'Shop': 27});
    // Nothing moved at this step, for it left its shelf before.
    expect(shop.products.productById('soap')!.quantity, 27);
  });

  testWidgets('one is left here, and they take two of three', (tester) async {
    final shop = await _shop();
    await shop.show(tester, _page);
    await tap(tester, find.text('Oil 1 L'));
    expect(find.text('Stays here this time'), findsOne);
    expect(find.text('90'), findsOne);
    await tap(tester, find.text('3 pcs'));
    await tap(tester, find.byTooltip(RegExp('^One less ')));
    await tap(tester, find.text('Done'));
    expect(find.text('2 of 3'), findsOne);
    expect(find.text('60'), findsOne);
    await _press(tester, find.text('They took 1 thing'));
    expect(await _owed(shop), 2508 - 60);
    await tap(tester, find.text('Done'));
    // The rest is on the paper as before.
    expect(find.text('2 things, about ₹179'), findsOne);
    expect(find.text('1 pcs'), findsNWidgets(2));
  });

  testWidgets('it was wrong: Undo puts all of it back', (tester) async {
    final shop = await _shop(paid: 2500);
    await shop.show(tester, _page);
    expect(
      find.text('You owe them ₹8. After this they owe you ₹231.'),
      findsOne,
    );
    await _press(tester, find.text('They took them'));
    expect(await _owed(shop), -231);
    await _press(tester, find.text('Undo'));
    expect(await _owed(shop), 8);
    expect(find.byType(SlipStamp), findsNothing);
    expect(find.text('They took them'), findsOne);
  });

  testWidgets('money: by UPI, and another amount than it cost', (tester) async {
    final shop = await _shop();
    await shop.show(tester, _page);
    await tap(tester, find.text('Money'));
    await tap(tester, find.text('UPI'));
    await tester.enterText(find.byKey(const Key('gave-amount')), '200');
    await tester.pumpAndSettle();
    expect(find.textContaining('That stays as it is.'), findsOne);
    await _press(tester, find.text('They took them'));
    expect(find.text('₹200 in money'), findsOne);
    expect(await _owed(shop), 2508);
    final slip = (await shop.books.all('receipts')).single;
    expect((slip['kind'], slip['amount']), ('givenBack', 200));
    expect((slip['ways'] as List).single, {'method': 'upi', 'amount': 200});
  });

  testWidgets('an empty amount is asked for, and nothing is saved', (
    tester,
  ) async {
    final shop = await _shop();
    await shop.show(tester, _page);
    await tester.enterText(find.byKey(const Key('gave-amount')), '');
    await tester.pumpAndSettle();
    await _press(tester, find.text('They took them'));
    expect(find.text('Write how much they give.'), findsOne);
    expect(await _owed(shop), 2508);
    expect(await shop.books.all('returns'), hasLength(1));
    await tester.pumpAndSettle();
  });

  testWidgets('new ones go to a place, and are there at once', (tester) async {
    final shop = await _shop(places: const ['Shop', 'Godown']);
    await shop.show(tester, _page);
    await tap(tester, find.text('New ones'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Godown'));
    await _press(tester, find.text('They took them'));
    expect(find.text('4 new ones'), findsOne);
    expect(await shop.books.shelf('soap'), {'Shop': 27, 'Godown': 3});
    expect(shop.products.productById('soap')!.quantity, 30);
    expect(await _owed(shop), 2508);
  });

  testWidgets('nothing: asked once, for that is a loss', (tester) async {
    final shop = await _shop();
    await shop.show(tester, _page);
    await tap(tester, find.text('Nothing'));
    await tap(tester, find.text('They took them'));
    expect(find.text('They give nothing for it?'), findsOne);
    await tap(tester, find.text('No'));
    expect(await shop.books.all('returns'), hasLength(1));
    await tap(tester, find.text('They took them'));
    await _press(tester, find.text('It is a loss'));
    expect(find.text('They gave nothing'), findsOne);
    expect(find.text('Undo'), findsNothing);
    expect((await shop.books.report()).damageLoss, 3 * 30 + 149);
  });

  testWidgets('a helper writes down that they took it, and no money', (
    tester,
  ) async {
    final shop = await _shop(user: helper());
    await shop.show(tester, _page);
    expect(find.textContaining('₹'), findsNothing);
    expect(find.text('Less to pay'), findsNothing);
    expect(find.text('Money'), findsNothing);
    expect(find.text('New ones'), findsOne);
    expect(
      find.text(
        'Ask the owner to write down what they give, when you know it.',
      ),
      findsOne,
    );
    await _press(tester, find.text('They took them'));
    expect(find.text('They still owe you for it'), findsOne);
    expect(await _owed(shop), 2508);

    // The owner finds it, and says what came of it.
    shop.user = person();
    await shop.show(tester, _page);
    expect(find.text('Nothing waits for Gupta Traders'), findsOne);
    expect(find.text('They took this and still owe for it'), findsOne);
    await tap(tester, find.text('2 things'));
    expect(find.text('Gupta Traders took 2 things'), findsOne);
    await tap(tester, find.text('What did they give?'));
    await _press(tester, find.text('Write it down'));
    expect(find.text('₹239 less to pay'), findsOne);
    expect(await _owed(shop), 2269);
    // And finds that it was wrong.
    await _press(tester, find.text('They did not take it'));
    await tester.pumpAndSettle();
    expect(await _owed(shop), 2508);
    expect(find.text('2 things, about ₹239'), findsOne);
  });

  testWidgets('who may not change bills takes nothing back from one', (
    tester,
  ) async {
    final shop = await _shop(
      user: person(without: {AppPermissions.editInvoices}),
    );
    await shop.show(tester, _page);
    await _press(tester, find.text('They took them'));
    expect(find.text('₹239 less to pay'), findsOne);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('somebody without a right does not come in', (tester) async {
    final shop = await _shop(
      user: person(without: GiveBackScreen.rights.toSet()),
    );
    await shop.show(tester, _page);
    expect(find.byType(SlipPaper), findsNothing);
  });

  testWidgets('one goes back on its shelf after all', (tester) async {
    final shop = await _shop();
    await shop.show(tester, _page);
    await tap(tester, find.byTooltip('It does not go back').first);
    await _press(tester, find.text('Back on the shelf'));
    expect(await shop.books.shelf('soap'), {'Shop': 30});
    expect(find.text('Lux Soap 100g is on the shelf again.'), findsOne);
    expect(find.text('1 thing, about ₹149'), findsOne);
    await tester.pumpAndSettle();
  });

  group('something is laid down', () {
    testWidgets('from the page of the pile, theirs first', (tester) async {
      final shop = await _shop(pile: false);
      await shop.show(tester, _page);
      expect(find.text('Nothing waits for Gupta Traders'), findsOne);
      await tap(tester, find.text('Put something here'));
      double at(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(at('Oil 1 L'), lessThan(at('Tea 250 g')));
      await tap(tester, find.text('Lux Soap 100g').last);
      // Nobody has said what is wrong with it.
      await tap(tester, find.byKey(const Key('lay-aside')));
      expect(find.text('Say what is wrong with it.'), findsOne);
      await tap(tester, find.text('Broken'));
      await _press(tester, find.byKey(const Key('lay-aside')));
      expect(
        find.text('1 pcs of Lux Soap 100g waits for Gupta Traders'),
        findsOne,
      );
      expect(await shop.books.shelf('soap'), {'Shop': 29});
      expect(find.text('1 thing, about ₹30'), findsOne);
      await _press(tester, find.text('Undo'));
      expect(await shop.books.shelf('soap'), {'Shop': 30});
      await tester.pumpAndSettle();
      expect(find.text('Nothing waits for Gupta Traders'), findsOne);
    });

    testWidgets('not more than there is', (tester) async {
      final shop = await _shop(pile: false);
      await shop.show(tester, _page);
      await tap(tester, find.text('Put something here'));
      await tap(tester, find.text('Lux Soap 100g').last);
      await tap(tester, find.text('Too old'));
      await tester.enterText(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(EditableText),
            )
            .first,
        '99999',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('lay-aside')));
      expect(find.text('Only 30 pcs can leave Shop.'), findsOne);
      expect(await shop.books.all('returns'), isEmpty);
    });
  });

  test('what was given, in words, also for a return from before', () {
    String words(Gave gave, {double amount = 0, bool seesCosts = true}) =>
        gaveWords(
          ReturnModel(
            id: 'r',
            type: ReturnType.vendorReturn,
            status: ReturnStatus.processed,
            gave: gave,
            refundAmount: amount,
            createdAt: ago(3),
            updatedAt: ago(3),
          ),
          symbol: '₹',
          seesCosts: seesCosts,
        );
    expect(words(Gave.less, amount: 30), '₹30 less to pay');
    expect(words(Gave.less, amount: 30, seesCosts: false), 'Less to pay');
    expect(words(Gave.money, amount: 30, seesCosts: false), 'They gave money');
    expect(words(Gave.open, amount: 30), '₹30 less to pay');
    expect(words(Gave.open), 'Nobody wrote what they gave');
  });

  testWidgets('the list of returns has the pile, and no empty one', (
    tester,
  ) async {
    final shop = await _shop();
    await shop.show(tester, const ReturnsListScreen());
    await tap(tester, find.text('To suppliers'));
    expect(find.text('Waits here'), findsOne);
    await tap(tester, find.text('Gupta Traders'));
    expect(shop.opened.last, (AppRoutes.giveBack, 'gupta'));
    await shop.books.data.giveBacks.theyTook(
      const TheyTook(
        id: 'took_1',
        supplierId: 'gupta',
        supplierName: 'Gupta Traders',
        pieces: {'s:1': 3, 's:2': 1},
        gave: Gave.goods,
      ),
      startPlace: 'Shop',
      userId: 'asha',
      userName: 'Asha',
    );
    await shop.show(tester, const ReturnsListScreen());
    await tap(tester, find.text('To suppliers'));
    expect(find.text('Waits here'), findsNothing);
    expect(find.text('Gupta Traders'), findsOne);
    expect(find.text('Give something back'), findsOne);
  });

  group('fits', () {
    for (final (name, size, letters, dark, desk) in [
      ('a phone', const Size(390, 844), 1.0, false, false),
      ('a small phone', const Size(360, 640), 1.0, false, false),
      ('big letters', const Size(360, 640), 1.3, false, false),
      ('very big letters', const Size(360, 640), 2.0, false, false),
      ('the night', const Size(390, 844), 1.0, true, false),
      ('a laptop', const Size(1028, 800), 1.0, false, true),
      ('a computer', const Size(1216, 900), 1.0, false, true),
      ('a big screen', const Size(1696, 1000), 1.0, true, true),
    ]) {
      testWidgets(name, (tester) async {
        final shop = await _shop(places: const ['Shop', 'Godown']);
        await shop.books.data.giveBacks.theyTook(
          const TheyTook(
            id: 'took_1',
            supplierId: 'gupta',
            supplierName: 'Gupta Traders',
            pieces: {'s:1': 1},
          ),
          startPlace: 'Shop',
          userId: 'asha',
          userName: 'Asha',
        );
        await shop.show(
          tester,
          _page,
          size: size,
          letters: letters,
          dark: dark,
          desk: desk,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('They took them'), findsOne);
        await shoot(tester, 'back_${name.replaceAll(' ', '_')}');
        for (final choice in ['Money', 'New ones', 'Not yet']) {
          await _reach(tester, find.text(choice));
          expect(tester.takeException(), isNull, reason: choice);
        }
        await _reach(tester, find.text('Put something here'));
        await tap(tester, find.text('Lux Soap 100g').last);
        expect(tester.takeException(), isNull, reason: 'the sheet');
        await shoot(tester, 'lay_${name.replaceAll(' ', '_')}');
      });
    }
  });
}
