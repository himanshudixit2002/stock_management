import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/screens/buying/put_on_list.dart';
import 'package:stock_management/screens/buying/sent_list_screen.dart';
import 'package:stock_management/screens/buying/slip_screen.dart';
import 'package:stock_management/screens/buying/to_buy_screen.dart';
import 'package:stock_management/services/goods_in_service.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/buying/slip_paper.dart';
import 'package:stock_management/widgets/buying/supplier_slip.dart';

import '../../helpers/book_shop.dart';
import '../../helpers/screen_shots.dart';
import 'buying_shop.dart';

void main() {
  setUpAll(loadAppFonts);
  setUp(setUpBuying);

  Finder slip(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(SupplierSlip));
  Finder on(String name, String words) =>
      find.descendant(of: slip(name), matching: find.text(words));

  group('To buy', () {
    testWidgets('has a slip for each supplier, and one for nobody', (
      tester,
    ) async {
      final shop = BuyingShop();
      await shop.show(tester, const ToBuyScreen());
      expect(on('Gupta Traders', 'Oil 1 L'), findsOne);
      expect(on('Gupta Traders', 'Tata Salt 1 kg'), findsOne);
      expect(on('Verma Agency', 'Tea 250 g'), findsOne);
      expect(on('No supplier yet', 'Lux Soap 100g'), findsOne);
      expect(find.text('Sugar 1 kg'), findsNothing);
      // One button in marigold: the next slip to send.
      expect(find.byType(ShimmerButton), findsOne);
      expect(find.text('Send on WhatsApp'), findsNWidgets(2));
    });

    testWidgets('opens the chat with the whole list, and says it was asked', (
      tester,
    ) async {
      final shop = BuyingShop();
      await shop.show(tester, const ToBuyScreen());
      await tap(tester, on('Gupta Traders', 'Send on WhatsApp'));

      final (phone, text) = shop.chat;
      expect(phone, '919811100001');
      expect(text, startsWith('Namaste Suresh Gupta, this is Sharma Store.'));
      expect(text, contains('\n1. Oil 1 L - '));
      expect(text, contains('\n2. Tata Salt 1 kg - '));
      expect(text, isNot(contains('₹')));
      // The slip stays with its stamp until somebody says that it went out.
      expect(find.text('Did you send it?'), findsOne);
      expect(find.byType(SlipStamp), findsOne);
      final [sent] = await shop.orders();
      expect(sent, startsWith('gupta sent: oil '));

      await tap(tester, find.text('Yes, sent'));
      expect(find.text('Did you send it?'), findsNothing);
      expect(slip('Gupta Traders'), findsNothing);
      expect(find.text('On the way'), findsOne);
      expect(find.text('2 things, asked today'), findsOne);
      // Nobody is asked for it again.
      expect(find.text('Oil 1 L'), findsNothing);
    });

    testWidgets('"Not yet" brings the slip back as it was', (tester) async {
      final shop = BuyingShop();
      await shop.show(tester, const ToBuyScreen());
      await tap(tester, on('Verma Agency', 'Send on WhatsApp'));
      await tap(tester, find.text('Not yet'));
      expect(on('Verma Agency', 'Tea 250 g'), findsOne);
      expect(find.text('On the way'), findsNothing);
      expect(await shop.orders(), ['verma draft: ']);
      // And the next time it is the same order, not a second one.
      await tap(tester, on('Verma Agency', 'Send on WhatsApp'));
      expect(await shop.orders(), hasLength(1));
    });

    testWidgets('nothing is asked when no chat can be opened', (tester) async {
      final shop = BuyingShop()..links.works = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (_) async => 'dev.fluttercommunity.plus/share/unavailable',
      );
      await shop.show(tester, const ToBuyScreen());
      await tap(tester, on('Verma Agency', 'Send on WhatsApp'));
      expect(find.textContaining('Could not open WhatsApp'), findsOne);
      expect(on('Verma Agency', 'Tea 250 g'), findsOne);
      expect(find.text('On the way'), findsNothing);
    });

    testWidgets('asks for the language once, with the first words of each', (
      tester,
    ) async {
      await setUpBuying(language: '');
      final shop = BuyingShop();
      await shop.show(tester, const ToBuyScreen());
      await tap(tester, on('Gupta Traders', 'Send on WhatsApp'));
      expect(find.text('How do you write to them?'), findsOne);
      expect(shop.links.opened, isEmpty);
      await tap(tester, find.text('Hinglish'));
      expect(shop.chat.$2, contains('Jo nahi hai, uska number likh dena.'));
      await tap(tester, find.text('Yes, sent'));
      // The next supplier gets the same without a question.
      await tap(tester, on('Verma Agency', 'Send on WhatsApp'));
      expect(find.text('How do you write to them?'), findsNothing);
      expect(shop.chat.$2, startsWith('Namaste Verma Agency'));
      expect(shop.chat.$2, contains('Hamari list'));
    });

    testWidgets('a long list is copied, and the chat opens for it', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      final shop = BuyingShop(
        products: [
          for (var i = 0; i < 90; i++)
            thing('p$i', name: 'पार्ले जी बिस्कुट $i', left: 0),
        ],
        history: [for (var i = 0; i < 90; i++) ...goes('p$i', 1).take(4)],
      );
      await shop.show(tester, const ToBuyScreen());
      await tap(tester, on('Gupta Traders', 'Send on WhatsApp'));
      expect(find.text('This list is long'), findsOne);
      expect('\n'.allMatches(copied!).length, greaterThan(90));
      await tap(tester, find.text('Open the chat'));
      expect(shop.chat, ('919811100001', ''));
      expect(find.text('Did you send it?'), findsOne);
    });

    testWidgets('who sells these is asked once for each thing', (tester) async {
      final shop = BuyingShop();
      await shop.show(tester, const ToBuyScreen());
      await tap(tester, find.text('Who sells these?'));
      await tap(tester, find.widgetWithText(ChoiceChip, 'Verma Agency'));
      expect(shop.products.changes, ['Supplier: Verma Agency: soap']);
      await tap(tester, find.text('Done'));
      expect(slip('No supplier yet'), findsNothing);
      expect(on('Verma Agency', 'Lux Soap 100g'), findsOne);
    });

    testWidgets('a helper sees the lists, no prices, and who sends them', (
      tester,
    ) async {
      final shop = BuyingShop(user: helper());
      await shop.books.ask({'sugar': 10}, supplier: 'verma');
      await shop.show(tester, const ToBuyScreen());
      expect(find.text('Oil 1 L'), findsOne);
      expect(find.textContaining('₹'), findsNothing);
      expect(find.text('Send on WhatsApp'), findsNothing);
      expect(find.text('Ask the owner to send this list.'), findsNWidgets(2));
      expect(find.text('Ask the owner who sells these.'), findsOne);
      expect(find.byTooltip('Add something'), findsNothing);
      // The van can come when only the helper is there.
      expect(find.text('It came'), findsOne);
    });

    testWidgets('stays shut without a right', (tester) async {
      final shop = BuyingShop(
        user: person(without: ToBuyScreen.rights.toSet()),
      );
      await shop.show(tester, const ToBuyScreen());
      expect(find.byType(SupplierSlip), findsNothing);
    });

    testWidgets('says so when there is nothing', (tester) async {
      final shop = BuyingShop(products: [thing('oil', left: 900)], history: []);
      await shop.show(tester, const ToBuyScreen());
      expect(find.text('Nothing to buy now'), findsOne);
      expect(find.text('Add something'), findsOne);
    });

    testWidgets('shows what is late first, and what came lately', (
      tester,
    ) async {
      final shop = BuyingShop();
      await shop.books.ask({'sugar': 10}, supplier: 'verma', on: ago(1));
      await shop.books.ask({'sugar': 5, 'tea': 2}, on: ago(20));
      final came = await shop.books.ask({'sugar': 7}, on: ago(30));
      await shop.books.col('purchaseOrders').doc(came).update({
        'status': 'received',
      });
      await shop.show(tester, const ToBuyScreen());
      final cards = tester
          .widgetList<OnTheWayCard>(find.byType(OnTheWayCard))
          .map((c) => c.order.vendorId);
      expect(cards, ['gupta', 'verma']);
      expect(find.text('13 days late'), findsOne);
      expect(find.textContaining('Comes on '), findsOne);
      expect(find.text('Lists before'), findsOne);
      await tap(tester, find.text('All'));
      expect(shop.opened.last.$1, AppRoutes.sentLists);
    });
  });

  group('one slip', () {
    const page = SlipScreen(supplierId: 'gupta');

    testWidgets('is changed line by line, and the next one goes on it', (
      tester,
    ) async {
      final shop = BuyingShop();
      await shop.show(tester, page);
      await tap(tester, find.byTooltip('More Oil 1 L'));
      await tap(tester, find.byTooltip('More Oil 1 L'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final [first] = await shop.orders();
      final boxes = int.parse(first.split(' ').last);
      expect(boxes % 12, 0);

      await tap(tester, find.byTooltip('Not now').last);
      expect(find.text('Put back'), findsOne);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(await shop.orders(), ['gupta draft: oil $boxes, salt 0']);
      expect(await shop.books.all('purchaseOrders'), hasLength(1));

      await tap(tester, find.text('Send on WhatsApp'));
      expect(shop.chat.$2, contains('1. Oil 1 L - ${boxes ~/ 12} box'));
      expect(shop.chat.$2, isNot(contains('Salt')));
      expect(await shop.orders(), ['gupta sent: oil $boxes']);
    });

    Future<void> add(WidgetTester tester, String name) async {
      await tap(tester, find.text('Add something'));
      await tester.enterText(find.byType(TextField).last, name);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    testWidgets('has what is added at once, and gives back what went', (
      tester,
    ) async {
      final shop = BuyingShop();
      await shop.show(tester, page);
      await add(tester, 'Sugar 1 kg');
      final row = find.ancestor(
        of: find.text('Sugar 1 kg'),
        matching: find.byType(SlipEditLine),
      );
      expect(row, findsOne);
      expect(await shop.orders(), ['gupta draft: sugar 1']);
      await tap(tester, find.byTooltip('More Sugar 1 kg'));

      // Nothing but the tap brought it here, so crossed out it is gone.
      await tester.tap(
        find.descendant(of: row, matching: find.byTooltip('Not now')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Sugar 1 kg'), findsNothing);
      expect(find.text('Sugar 1 kg is off the list.'), findsOne);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(row, findsOne);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(await shop.orders(), ['gupta draft: sugar 2']);
    });

    testWidgets('shows a new line before the database answers', (tester) async {
      final shop = BuyingShop();
      await shop.show(tester, page);
      final answer = Completer<void>();
      shop.books.db.meanwhile = () => answer.future;
      await tap(tester, find.text('Add something'));
      await tester.enterText(find.byType(TextField).last, 'sugar');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sugar 1 kg').last);
      await tester.pumpAndSettle();
      expect(await shop.orders(), isEmpty);
      expect(find.byTooltip('More Sugar 1 kg'), findsOne);
      answer.complete();
      await tester.pumpAndSettle();
      expect(find.byTooltip('More Sugar 1 kg'), findsOne);
      expect(await shop.orders(), ['gupta draft: sugar 1']);
    });

    testWidgets('offers what they sell first', (tester) async {
      final shop = BuyingShop(
        products: [
          thing('a', name: 'Atta', from: 'verma', left: 900),
          thing('b', name: 'Besan', from: '', left: 900),
          thing('c', name: 'Cumin', left: 900),
          thing(
            'd',
            name: 'Dal',
            from: 'verma',
            left: 900,
            prices: {'gupta': 9},
          ),
        ],
        history: [],
      );
      await shop.show(tester, page);
      await tap(tester, find.text('Add something'));
      double at(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(at('Cumin'), lessThan(at('Dal')));
      expect(at('Dal'), lessThan(at('Atta')));
      expect(at('Atta'), lessThan(at('Besan')));
      // Whose it is otherwise, so that nobody orders it twice.
      expect(find.textContaining('From Verma Agency'), findsOne);
    });

    testWidgets('takes a number that is typed', (tester) async {
      final shop = BuyingShop();
      await shop.show(tester, page);
      final many = find.descendant(
        of: find.ancestor(
          of: find.text('Tata Salt 1 kg'),
          matching: find.byType(SlipEditLine),
        ),
        matching: find.textContaining(' pcs'),
      );
      await tap(tester, many.last);
      await tester.enterText(find.byType(TextField).last, '37');
      await tap(tester, find.text('Done'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(await shop.orders(), ['gupta draft: salt 37']);
    });

    testWidgets('shows the message as they get it', (tester) async {
      final shop = BuyingShop();
      await shop.show(tester, page);
      expect(find.textContaining('this is Sharma Store'), findsOne);
      await tap(tester, find.widgetWithText(ChoiceChip, 'हिंदी'));
      expect(find.textContaining('हमारी लिस्ट'), findsOne);
      await tester.enterText(find.byType(TextField), 'Kal subah bhejna.');
      await tester.pumpAndSettle();
      expect(find.textContaining('\n\nKal subah bhejna.\n\n'), findsOne);
      await tap(tester, find.text('Send on WhatsApp'));
      expect(shop.chat.$2, contains('Kal subah bhejna.'));
      final [order] = await shop.books.all('purchaseOrders');
      expect(order['language'], 'hindi');
      expect(order['notes'], 'Kal subah bhejna.');
    });

    testWidgets('can be told by phone, without a chat', (tester) async {
      final shop = BuyingShop();
      await shop.show(tester, page);
      await tap(tester, find.text('I told them myself'));
      expect(shop.links.opened, isEmpty);
      final [order] = await shop.orders();
      expect(order, startsWith('gupta sent: oil '));
      expect(find.text('Did you send it?'), findsNothing);
    });

    testWidgets('of a helper can only be read', (tester) async {
      final shop = BuyingShop(user: helper());
      await shop.show(tester, page);
      expect(find.text('Oil 1 L'), findsOne);
      expect(find.byTooltip('Not now'), findsNothing);
      expect(find.text('Add something'), findsNothing);
      expect(find.text('Send on WhatsApp'), findsNothing);
      expect(find.textContaining('₹'), findsNothing);
    });

    testWidgets('of somebody who may write but not send', (tester) async {
      final shop = BuyingShop(
        user: person(without: {AppPermissions.approvePurchaseOrders}),
      );
      await shop.show(tester, page);
      expect(find.byTooltip('Not now'), findsNWidgets(2));
      expect(find.text('Send on WhatsApp'), findsNothing);
      expect(find.text('Ask the owner to send this list.'), findsOne);
    });

    testWidgets('asks the owner to count what a helper calls finished', (
      tester,
    ) async {
      final shop = BuyingShop(
        products: [thing('oil', name: 'Oil 1 L', left: 8, finished: ago(0))],
        history: [],
      );
      await shop.show(tester, page);
      expect(
        find.text(
          'Raju said at 9:05 AM that it is finished, but the app counts 8.',
        ),
        findsOne,
      );
      await tap(tester, find.text('Count it'));
      // Right there, not on another page.
      expect(find.byType(BottomSheet), findsOne);
      expect(shop.opened, isEmpty);
    });
  });

  group('"order more"', () {
    Future<BuyingShop> put(WidgetTester tester, List<String> ids) async {
      final shop = BuyingShop();
      await shop.show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => putOnList(context, [
              for (final id in ids) shop.products.productById(id)!,
            ]),
            child: const Text('Order more'),
          ),
        ),
      );
      await tap(tester, find.text('Order more'));
      return shop;
    }

    testWidgets('puts it on the list of its supplier', (tester) async {
      final shop = await put(tester, ['sugar']);
      expect(await shop.orders(), ['gupta draft: sugar 1']);
      expect(shop.opened.last, (AppRoutes.buySlip, 'gupta'));
    });

    testWidgets('keeps the number of what is on it already', (tester) async {
      final shop = await put(tester, ['oil']);
      expect(await shop.orders(), isEmpty);
      expect(shop.opened.last, (AppRoutes.buySlip, 'gupta'));
    });

    testWidgets('asks who sells it when nobody is known', (tester) async {
      final shop = await put(tester, ['soap']);
      expect(find.text('Who sells this?'), findsOne);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Gupta Traders'));
      await tap(tester, find.text('Done'));
      expect(shop.opened.last, (AppRoutes.buySlip, 'gupta'));
    });
  });

  group('a list that was sent', () {
    Future<(BuyingShop, String)> sent(
      WidgetTester tester, {
      Map<int, int> came = const {},
      UserModel Function()? user,
    }) async {
      final shop = BuyingShop(user: user?.call());
      for (final id in ['oil', 'salt']) {
        await shop.books.product(id, name: id, at: {'Shop': 1}, cost: 10);
      }
      final id = await shop.books.ask({'oil': 24, 'salt': 10});
      if (came.isNotEmpty) await shop.books.receive(id, came);
      await shop.show(tester, SentListScreen(orderId: id));
      return (shop, id);
    }

    testWidgets('says what was asked, and is sent again as it was', (
      tester,
    ) async {
      final (shop, _) = await sent(tester);
      expect(find.byType(SlipStamp), findsOne);
      expect(find.text('2 box'), findsOne);
      expect(find.text('It came'), findsOne);
      await tap(tester, find.text('Send it again'));
      expect(
        shop.chat.$2,
        contains('1. oil - 2 box (24 pcs)\n2. salt - 10 pcs'),
      );
    });

    testWidgets('says line by line what came, and can be closed', (
      tester,
    ) async {
      final (shop, id) = await sent(tester, came: {0: 20});
      expect(find.text('20 of 24 came'), findsOne);
      expect(find.text('Still to come'), findsOne);
      expect(find.text('It was not sent'), findsNothing);
      await tap(tester, find.text('The rest is not coming'));
      expect((await shop.books.order(id)).status, POStatus.received);
      expect(find.text('Did not come'), findsOne);
      expect(find.text('It came'), findsNothing);
    });

    testWidgets('goods of a delivery go back where they were put in', (
      tester,
    ) async {
      final (shop, id) = await sent(tester);
      final goods = GoodsInService(companyId: 'c1', firestore: shop.books.db);
      await goods.post(
        GoodsIn(
          id: 'goods_1',
          place: 'Shop',
          orderId: id,
          restIsComing: true,
          at: BookShop.day,
          lines: const [GoodsLine(productId: 'oil', name: 'oil', paid: 20)],
        ),
        userId: 'u1',
        userName: 'Ravi',
      );
      await shop.show(tester, SentListScreen(orderId: id));
      expect(find.text('20 of 24 came'), findsOne);
      // It could only answer that the goods have to go back first.
      expect(find.text('Call it off'), findsNothing);
      await tap(tester, find.text('What came'));
      expect(shop.opened.last, (AppRoutes.goodsCame, 'goods_1'));

      await goods.takeBack(
        (await goods.book.read('goods_1'))!,
        userId: 'u1',
        userName: 'Ravi',
      );
      await shop.show(tester, SentListScreen(orderId: id));
      expect(find.text('What came'), findsNothing);
      expect(find.text('Call it off'), findsOne);
    });

    testWidgets('goes back to the open list when it was not sent', (
      tester,
    ) async {
      final (shop, id) = await sent(tester);
      await tap(tester, find.text('It was not sent'));
      expect((await shop.books.order(id)).status, POStatus.draft);
      // It is a part of the open list again, and that is what stands here now.
      expect(find.byType(SlipScreen), findsOne);
      expect(find.text('Send on WhatsApp'), findsOne);
    });

    testWidgets('is called off after a question', (tester) async {
      final (shop, id) = await sent(tester);
      await tap(tester, find.text('Call it off'));
      await tap(tester, find.widgetWithText(ElevatedButton, 'Call it off'));
      expect((await shop.books.order(id)).status, POStatus.cancelled);
    });

    testWidgets('has no prices for a helper, who may put it in', (
      tester,
    ) async {
      await sent(tester, user: helper);
      expect(find.textContaining('₹'), findsNothing);
      expect(find.text('As a PDF'), findsNothing);
      expect(find.text('Call it off'), findsNothing);
      expect(find.text('It came'), findsOne);
    });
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
        final shop = BuyingShop(
          suppliers: [
            BuyingShop.gupta(),
            BuyingShop.verma().copyWith(
              name: 'Shree Ganesh Wholesale Traders & Distributors Pvt Ltd',
            ),
          ],
        );
        await shop.books.ask({'sugar': 10}, supplier: 'verma', on: ago(1));
        final late = await shop.books.ask({'sugar': 5, 'tea': 2}, on: ago(20));
        for (final (page, shot) in <(Widget, String)>[
          (const ToBuyScreen(), 'to_buy'),
          (const SlipScreen(supplierId: 'gupta'), 'one'),
          (SentListScreen(orderId: late), 'sent'),
        ]) {
          await shop.show(
            tester,
            page,
            size: size,
            letters: letters,
            dark: dark,
            desk: desk,
          );
          expect(tester.takeException(), isNull, reason: shot);
          await shoot(tester, '${shot}_${name.replaceAll(' ', '_')}');
          for (var i = 0; i < 6; i++) {
            await tester.drag(
              find.byType(Scrollable).first,
              const Offset(0, -500),
              warnIfMissed: false,
            );
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull, reason: 'end of $shot');
        }
      });
    }
  });
}
