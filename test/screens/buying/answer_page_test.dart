import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/screens/buying/answer_screen.dart';
import 'package:stock_management/screens/buying/sent_list_screen.dart';
import 'package:stock_management/widgets/buying/chat_bubble.dart';

import '../../helpers/screen_shots.dart';
import 'buying_shop.dart';

/// "Paste their answer": what is understood, what is not, and what becomes of it.
void main() {
  setUpAll(loadAppFonts);
  setUp(setUpBuying);

  /// Gupta was asked for four things: 1 oil, 2 salt, 3 sugar, 4 soap.
  Future<BuyingShop> asked({UserModel? user}) async {
    final shop = BuyingShop(
      user: user,
      products: [
        thing('oil', name: 'Oil 1 L', left: 2, pack: 12, cost: 142),
        thing('salt', name: 'Tata Salt 1 kg', left: 3, cost: 22),
        thing(
          'sugar',
          name: 'Sugar 1 kg',
          left: 4,
          cost: 41,
          prices: const {'gupta': 41, 'verma': 43},
        ),
        thing('soap', name: 'Lux Soap 100g', left: 2, cost: 30),
      ],
    );
    await shop.books.data.buyLists.send(
      orderId: 'list',
      supplierId: 'gupta',
      supplierName: 'Gupta Traders',
      lines: [
        for (final (id, name, many, price) in const [
          ('oil', 'Oil 1 L', 24, 142.0),
          ('salt', 'Tata Salt 1 kg', 20, 22.0),
          ('sugar', 'Sugar 1 kg', 10, 41.0),
          ('soap', 'Lux Soap 100g', 24, 30.0),
        ])
          POItem(
            productId: id,
            productName: name,
            quantity: many,
            unitPrice: price,
          ),
      ],
      papers: const [],
      at: ago(1),
      expected: ago(-3),
      language: null,
      userId: 'asha',
      userName: 'Asha',
    );
    return shop;
  }

  Future<PurchaseOrderModel> order(BuyingShop shop) async =>
      PurchaseOrderModel.fromMap(
        await shop.books.one('purchaseOrders', 'list'),
        'list',
      );
  Future<List<String>> lines(BuyingShop shop) async => [
    for (final line in (await order(shop)).items)
      '${line.productId} ${line.quantity}/${line.asked} ₹${line.unitPrice}',
  ];
  const page = AnswerScreen(orderId: 'list');

  Future<void> write(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
  }

  void copied(WidgetTester tester, String? text) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method != 'Clipboard.getData' || text == null
          ? null
          : {'text': text},
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  testWidgets('pasted, looked at, written down, and taken back', (
    tester,
  ) async {
    final shop = await asked();
    copied(tester, '3 nahi hai, 1 sirf 1 box, 4 ka rate 32');
    await shop.show(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => page)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tap(tester, find.text('open'));
    expect(find.textContaining('press long on their message'), findsOneWidget);
    await tap(tester, find.text('Paste their answer'));

    expect(find.byType(ChatBubble), findsOneWidget);
    expect(find.text('They wrote about 3 of 4 things'), findsOneWidget);
    expect(find.text('Only 1 box'), findsOneWidget);
    expect(find.text('“1 sirf 1 box”'), findsOneWidget);
    expect(find.text('They do not have it'), findsOneWidget);
    expect(find.text('“3 nahi hai”'), findsOneWidget);
    expect(find.text('₹32 each, before ₹30'), findsOneWidget);
    expect(
      find.text('Nothing about the other one, so it should come'),
      findsOneWidget,
    );
    // Nothing is written yet.
    expect(await lines(shop), [
      'oil 24/24 ₹142.0',
      'salt 20/20 ₹22.0',
      'sugar 10/10 ₹41.0',
      'soap 24/24 ₹30.0',
    ]);

    await tester.tap(find.text('Write down 3 changes'));
    // The page closes first, and then the words come up at the foot.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(await lines(shop), [
      'oil 12/24 ₹142.0',
      'salt 20/20 ₹22.0',
      'sugar 0/10 ₹41.0',
      'soap 24/24 ₹32.0',
    ]);
    expect(find.text('What they wrote is on the list'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await lines(shop)).last, 'soap 24/24 ₹30.0');
    expect((await order(shop)).answeredAt, isNull);
  });

  testWidgets('nothing copied: it says how', (tester) async {
    final shop = await asked();
    copied(tester, null);
    await shop.show(tester, page);
    await tester.tap(find.text('Paste their answer'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Nothing is copied yet'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('what could mean two things waits for a yes', (tester) async {
    final shop = await asked();
    await shop.show(tester, page);
    await write(tester, 'salt 40 packet, soap ka rate 90');
    expect(find.text('They would bring 40 pcs'), findsOneWidget);
    expect(find.text('Write it down'), findsOneWidget);
    // Neither counts yet, so there is nothing to write.
    await tester.tap(find.text('Write it down'));
    await tester.pumpAndSettle();
    expect((await order(shop)).answeredAt, isNull);

    await tap(tester, find.text('Yes, that is right').first);
    expect(find.text('Write down 1 change'), findsOneWidget);
    // The other one is put right: 32, and not 90.
    await tap(tester, find.text('No, change it'));
    await tester.enterText(find.byKey(const Key('told-price')), '32');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Done'));
    expect(find.text('₹32 each, before ₹30'), findsOneWidget);
    await tester.tap(find.text('Write down 2 changes'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(await lines(shop), [
      'oil 24/24 ₹142.0',
      'salt 40/20 ₹22.0',
      'sugar 10/10 ₹41.0',
      'soap 24/24 ₹32.0',
    ]);
    await tester.pumpAndSettle();
  });

  testWidgets('a line nobody wrote about is said by hand', (tester) async {
    final shop = await asked();
    await shop.show(tester, page);
    await write(tester, 'baki sab ok, kaju nahi hai');
    expect(find.text('They have everything'), findsOneWidget);
    expect(find.textContaining('“kaju”'), findsOneWidget);
    await tap(tester, find.text('Tata Salt 1 kg'));
    await tap(tester, find.text('Another number'));
    await tester.enterText(
      find.widgetWithText(TextField, 'How many come'),
      '15',
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Done'));
    expect(find.text('Only 15 pcs'), findsOneWidget);
    await tester.tap(find.text('Write down 1 change'));
    await tester.pump(const Duration(milliseconds: 600));
    expect((await lines(shop))[1], 'salt 15/20 ₹22.0');
    await tester.pumpAndSettle();
  });

  testWidgets('the day they name, unless somebody says no', (tester) async {
    final shop = await asked();
    await shop.show(tester, page);
    await write(tester, 'ok kal subah bhej denge');
    expect(find.text('They come tomorrow'), findsOneWidget);
    await tester.tap(find.text('Write it down'));
    await tester.pump(const Duration(milliseconds: 600));
    final now = await order(shop);
    expect(now.expectedDate, DateUtils.dateOnly(ago(-1)));
    expect(now.answeredAt, isNotNull);
    await tester.pumpAndSettle();
  });

  testWidgets('they have none of it: it says what becomes of the list', (
    tester,
  ) async {
    final shop = await asked();
    await shop.show(tester, page);
    await write(tester, '1 2 3 4 nahi hai');
    expect(
      find.text('Then nothing comes from them, and the list is called off.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Write down 4 changes'));
    await tester.pump(const Duration(milliseconds: 600));
    expect((await order(shop)).status, POStatus.cancelled);
    await tester.pumpAndSettle();
  });

  testWidgets('somebody who may not see costs writes no price', (tester) async {
    final shop = await asked(
      user: person(name: 'Raju', without: {AppPermissions.viewCosts}),
    );
    await shop.show(tester, page);
    await write(tester, '4 ka rate 32, 3 nahi hai');
    expect(find.textContaining('₹'), findsNothing);
    expect(
      find.text('They wrote a price. Ask the owner to look at it.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Write down 1 change'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(await lines(shop), [
      'oil 24/24 ₹142.0',
      'salt 20/20 ₹22.0',
      'sugar 0/10 ₹41.0',
      'soap 24/24 ₹30.0',
    ]);
    await tester.pumpAndSettle();
  });

  testWidgets('somebody who may not change lists is told whom to ask', (
    tester,
  ) async {
    final shop = await asked(
      user: person(
        without: {
          AppPermissions.editPurchaseOrders,
          AppPermissions.approvePurchaseOrders,
          AppPermissions.receivePurchaseOrders,
          AppPermissions.cancelPurchaseOrders,
        },
      ),
    );
    await shop.show(tester, page);
    expect(find.text('Ask the owner to write this down.'), findsOneWidget);
    await shop.show(tester, const SentListScreen(orderId: 'list'));
    expect(find.text('Paste their answer'), findsNothing);
  });

  testWidgets('what they do not have goes to somebody else with one tap', (
    tester,
  ) async {
    final shop = await asked();
    await shop.show(tester, const SentListScreen(orderId: 'list'));
    await tap(tester, find.text('Paste their answer'));
    expect(shop.opened.last, (AppRoutes.supplierAnswer, 'list'));

    await shop.show(tester, page);
    await write(tester, 'sugar nahi hai, oil 1 box, soap ka rate 32');
    await tester.tap(find.text('Write down 3 changes'));
    await tester.pumpAndSettle();

    await shop.show(tester, const SentListScreen(orderId: 'list'));
    expect(find.text('They wrote back today'), findsOneWidget);
    expect(find.text('They do not have it'), findsOneWidget);
    expect(find.text('Only 1 box'), findsOneWidget);
    expect(find.text('₹32 each, before ₹30'), findsOneWidget);
    expect(find.text('It was not sent'), findsNothing);
    // Verma has brought sugar before.
    await tester.tap(find.text('Ask Verma Agency'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.text('10 pcs Sugar 1 kg is on the list of Verma Agency'),
      findsOneWidget,
    );
    expect(await shop.orders(), contains('verma draft: sugar 10'));
    expect(find.text('On the list of Verma Agency'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Ask Verma Agency'), findsOneWidget);
    expect(await shop.orders(), contains('verma draft: '));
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
        final shop = await asked();
        await shop.show(
          tester,
          page,
          size: size,
          letters: letters,
          dark: dark,
          desk: desk,
        );
        expect(tester.takeException(), isNull);
        await shoot(tester, 'answer_empty_${name.replaceAll(' ', '_')}');
        await write(
          tester,
          '3 nahi hai, 1 sirf 1 box, soap ka rate 90, kal subah aayega, '
          'purana 5000 bhej do',
        );
        expect(tester.takeException(), isNull);
        await shoot(tester, 'answer_${name.replaceAll(' ', '_')}');
        await tap(tester, find.text('Sugar 1 kg'));
        expect(tester.takeException(), isNull, reason: 'a line that is open');
        await shoot(tester, 'answer_open_${name.replaceAll(' ', '_')}');
      });
    }
  });
}
