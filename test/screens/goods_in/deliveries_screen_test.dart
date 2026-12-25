import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/screens/goods_in/deliveries_screen.dart';
import 'package:stock_management/screens/goods_in/goods_in_screen.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'goods_app.dart';
import 'goods_in_page_test.dart' show order;

/// "Goods that came": what was put in, and what is left to do on it.
void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  final raju = person(
    name: 'Raju',
    may: const {
      AppPermissions.stockIn: true,
      AppPermissions.viewProducts: true,
    },
  );

  GoodsIn van({
    String id = 'goods_1',
    List<GoodsLine> lines = const [
      GoodsLine(productId: 'lux', name: 'Lux', paid: 72, amount: 2304),
      GoodsLine(productId: 'salt', name: 'Salt', paid: 10, free: 1, broken: 2),
    ],
    GoodsBill? bill = const GoodsBill(total: 2524, number: '4471', paid: 1000),
    bool pricesLeft = false,
    String by = 'Asha',
  }) => GoodsIn(
    id: id,
    place: 'Shop',
    at: shopDay,
    vendorId: 'sharma',
    vendorName: 'Sharma Traders',
    byId: 'u1',
    byName: by,
    lines: lines,
    bill: bill,
    pricesLeft: pricesLeft,
  );

  /// What Raju counted: no prices, and something that is in no list.
  final counted = van(
    by: 'Raju',
    pricesLeft: true,
    bill: null,
    lines: const [
      GoodsLine(productId: 'lux', name: 'Lux', paid: 72),
      GoodsLine(productId: '', name: 'blue soap', paid: 10),
    ],
  );

  /// The list, or with [id] one delivery, after [goods] came.
  Future<GoodsApp> open(
    WidgetTester tester, {
    List<GoodsIn> goods = const [],
    String id = '',
    UserModel? user,
    Size size = const Size(390, 844),
    double letters = 1,
    bool dark = false,
  }) async {
    final app = GoodsApp(user: user, orders: [order()]);
    Future<void> show(Widget page, {bool fresh = false}) => app.pump(
      tester,
      page: page,
      size: size,
      letters: letters,
      dark: dark,
      fresh: fresh,
    );
    await show(const SizedBox(), fresh: true);
    for (final one in goods) {
      await app.goods.service.post(
        one,
        userId: 'u1',
        userName: one.byName,
        mayMakeBill: true,
      );
    }
    await app.goods.loadToFinish();
    await show(DeliveriesScreen(openId: id));
    return app;
  }

  testWidgets('nothing came yet, and the way to the first one', (tester) async {
    final app = await open(tester);
    expect(find.text('Nothing came in yet'), findsOneWidget);
    await press(tester, 'Goods came in');
    expect(app.opened.last.$1, AppRoutes.goodsIn);
  });

  testWidgets('who, how much, by whom, and what is wrong with it', (
    tester,
  ) async {
    final app = await open(tester, goods: [van()]);
    expect(find.text('Sharma Traders'), findsOneWidget);
    expect(find.text('2 things, 81 pieces, Asha'), findsOneWidget);
    expect(find.text('₹2,524'), findsOneWidget);
    expect(find.text('Not all was right'), findsOneWidget);
    await press(tester, 'Sharma Traders');
    expect(app.opened.last, (AppRoutes.goodsCame, 'goods_1'));
  });

  testWidgets('one of them is taken back, with its bill', (tester) async {
    final app = await open(tester, goods: [van()], id: 'goods_1');
    expect(find.textContaining('their bill 4471'), findsOneWidget);
    expect(find.text('₹32 each'), findsOneWidget);
    expect(find.text('1 pcs free, 2 pcs broken'), findsOneWidget);
    expect((await app.saved('salt'))['quantity'], 14);

    await press(tester, 'Take it all back');
    expect(find.textContaining('81 pieces leave the stock'), findsOneWidget);
    expect(find.textContaining('the bill is cancelled'), findsOneWidget);
    await press(tester, 'Take it back');
    expect((await app.saved('lux'))['quantity'], 5);
    expect((await app.saved('salt'))['quantity'], 5);
    expect((await app.all('invoices')).single['status'], 'cancelled');
    expect(find.text('Taken back'), findsOneWidget);
    expect(find.text('Take it all back'), findsNothing);

    // One number was wrong. The rest is not typed once more.
    await press(tester, 'Put it right, and in again');
    final start = app.opened.last.$2! as GoodsInStart;
    expect((start.deliveryId, start.isAgain), ('goods_1', true));
    await app.pump(tester, fresh: false, page: GoodsInScreen(start: start));
    expect(find.text('Sharma Traders'), findsOneWidget);
    expect(find.text('₹2,524'), findsOneWidget);
    await press(tester, 'Salt');
    await pad(tester, '20');
    await press(tester, 'Next');
    await press(tester, 'Put 2 things in stock');
    expect((await app.saved('lux'))['quantity'], 77);
    // 20 and one for nothing, two of them broken.
    expect((await app.saved('salt'))['quantity'], 5 + 19);
    expect(await app.goods.service.book.latest(), hasLength(2));
  });

  testWidgets('some of it is sold: the rest can go back', (tester) async {
    final app = await open(tester, goods: [van()], id: 'goods_1');
    // 70 of the 77 were sold in the meantime.
    await app.company.collection('products').doc('lux').update({
      'quantity': 7,
      'locationQuantities': {'Shop': 7},
    });
    await press(tester, 'Take it all back');
    await press(tester, 'Take it back');
    expect(find.text('Some are sold already'), findsOneWidget);
    expect(find.textContaining('65 are sold already. 16 can go'), findsOne);
    await press(tester, 'Take 16 back');
    expect((await app.saved('lux'))['quantity'], 0);
    expect((await app.saved('salt'))['quantity'], 5);
    // The sold ones were bought, so they are still owed.
    expect((await app.all('invoices')).single['status'], isNot('cancelled'));
    // And they are still in, so the list cannot go in once more.
    expect(find.text('Taken back'), findsOneWidget);
    expect(find.text('Put it right, and in again'), findsNothing);
  });

  for (final size in const [Size(390, 844), Size(1440, 900)]) {
    testWidgets('their bill comes a day later, ${size.width}', (tester) async {
      final app = await open(
        tester,
        goods: [van(bill: null)],
        id: 'goods_1',
        size: size,
      );
      expect(find.text('Something is left to do'), findsNothing);
      await press(tester, 'Write down their bill');
      await app.pump(
        tester,
        fresh: false,
        size: size,
        page: const GoodsInScreen(start: GoodsInStart(deliveryId: 'goods_1')),
      );
      expect(find.text('Their bill'), findsOneWidget);
      // Not without the one thing it is about.
      if (size.width > 1000) await press(tester, 'Save their bill');
      expect(await app.all('invoices'), isEmpty);
      // The keys are for the total right away.
      if (size.width > 1000) {
        await tester.enterText(find.byKey(const Key('their-total')), '2524');
        await tester.pumpAndSettle();
      } else {
        await pad(tester, '2524');
        await press(tester, 'Done');
      }
      await press(tester, 'Save their bill');
      expect(find.text('the page before'), findsOneWidget);
      final bill = (await app.all('invoices')).single;
      expect((bill['grandTotal'], bill['vendorId']), (2524, 'sharma'));
      // The goods are not in a second time.
      expect((await app.saved('lux'))['quantity'], 77);
      expect((await app.saved('salt'))['quantity'], 14);
      await app.pump(
        tester,
        fresh: false,
        size: size,
        page: const DeliveriesScreen(openId: 'goods_1'),
      );
      expect(find.text('Write down their bill'), findsNothing);
      expect(find.text('Open the bill'), findsOneWidget);
    });
  }

  testWidgets('the list says at once what became of one', (tester) async {
    final app = await open(tester, goods: [van()]);
    expect(find.text('Taken back'), findsNothing);
    await app.goods.takeBack((await app.goods.service.book.read('goods_1'))!);
    await tester.pumpAndSettle();
    expect(find.text('Taken back'), findsOneWidget);
  });

  testWidgets('a helper counted it, and the owner writes the prices', (
    tester,
  ) async {
    final app = await open(tester, goods: [counted], id: 'goods_1');
    expect(find.text('Prices are missing'), findsOneWidget);
    expect(find.text('not in your list yet'), findsOneWidget);
    await press(tester, 'Write the prices');
    final (page, start) = app.opened.last;
    expect(page, AppRoutes.goodsIn);
    expect((start! as GoodsInStart).deliveryId, 'goods_1');

    await app.pump(
      tester,
      fresh: false,
      page: const GoodsInScreen(start: GoodsInStart(deliveryId: 'goods_1')),
    );
    expect(find.text('Write the prices'), findsOneWidget);
    // Line after line: only the price is asked.
    await press(tester, 'Lux');
    await pad(tester, '2304');
    await press(tester, 'Next');
    expect(find.text('What is "blue soap"?'), findsOneWidget);
    await press(tester, 'It is new, add it to my list');
    await press(tester, 'Next, the price');
    await pad(tester, '20');
    await press(tester, 'Next');
    await press(tester, 'Save the prices');
    expect(find.text('the page before'), findsOneWidget);

    // One box was typed as one price, and the count stands as Raju wrote it.
    final soap = (await app.all(
      'products',
    )).singleWhere((p) => p['name'] == 'Blue soap');
    expect((soap['quantity'], soap['costPrice']), (10, 20));
    final after = await app.saved('lux');
    expect((after['quantity'], after['costPrice']), (77, 32));
    expect(app.goods.toFinish, isEmpty);
  });

  testWidgets('a name nobody answered for is not forgotten without a word', (
    tester,
  ) async {
    final app = await open(tester, goods: [counted]);
    await app.pump(
      tester,
      fresh: false,
      page: const GoodsInScreen(start: GoodsInStart(deliveryId: 'goods_1')),
    );
    await press(tester, 'Save the prices');
    expect(find.text('"blue soap" is only a name'), findsOneWidget);
    await press(tester, 'Not yet');
    expect(app.goods.toFinish, hasLength(1));
    await press(tester, 'Save the prices');
    await press(tester, 'Leave it out');
    expect(find.text('the page before'), findsOneWidget);
    expect(app.goods.toFinish, isEmpty);
    expect(await app.all('products'), hasLength(4));
  });

  testWidgets('a name that means nothing goes, and leaves the to-do list', (
    tester,
  ) async {
    final app = await open(
      tester,
      id: 'goods_1',
      goods: [
        van(
          pricesLeft: true,
          bill: null,
          lines: const [GoodsLine(productId: '', name: 'xyz', paid: 1)],
        ),
      ],
    );
    expect(app.goods.toFinish, hasLength(1));
    await press(tester, 'Take it all back');
    expect(find.textContaining('Nothing of it is in the stock'), findsOne);
    await press(tester, 'Take it back');
    await tester.pumpAndSettle();
    expect(app.goods.toFinish, isEmpty);
  });

  testWidgets('a helper sees what came and no money', (tester) async {
    await open(tester, goods: [van()], user: raju);
    expect(find.text('Sharma Traders'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    await open(tester, goods: [van()], user: raju, id: 'goods_1');
    expect(find.text('Lux'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    expect(find.text('Write the prices'), findsNothing);
    expect(find.text('Open the bill'), findsNothing);
  });

  testWidgets('one that waits and was refused: thrown away, and back', (
    tester,
  ) async {
    final app = await open(tester);
    GoodsIn part(String id) => GoodsIn(
      id: id,
      place: 'Shop',
      at: shopDay,
      vendorId: 'sharma',
      vendorName: 'Sharma Traders',
      orderId: 'po1',
      orderSeen: 0,
      byName: 'Raju',
      restIsComing: true,
      lines: const [GoodsLine(productId: 'lux', name: 'Lux', paid: 36)],
    );
    app.sync.setOnline(false);
    await app.goods.putIn(part('goods_1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('waits on this phone'), findsOneWidget);
    // Somebody else has counted the same van.
    await app.goods.service.post(
      part('goods_0'),
      userId: 'u2',
      userName: 'Meena',
    );
    app.sync.setOnline(true);
    await tester.pumpAndSettle();
    expect(find.text('Look at this'), findsOneWidget);
    expect((await app.saved('lux'))['quantity'], 41);

    await tester.tap(find.text('It is in already, throw it away'));
    await shortly(tester);
    expect(find.text('Look at this'), findsNothing);
    await tester.tap(find.text('Undo').hitTestable());
    await shortly(tester);
    expect(find.text('Look at this'), findsOneWidget);
    await press(tester, 'Put it in as well');
    expect((await app.saved('lux'))['quantity'], 77);
    expect(app.goods.waiting, isEmpty);
  });

  group('fits', () {
    for (final (size, letters) in const [
      (Size(360, 640), 1.0),
      (Size(360, 640), 1.3),
      (Size(390, 844), 2.0),
      (Size(1028, 760), 1.0),
      (Size(1216, 900), 1.3),
      (Size(1696, 1000), 1.0),
    ]) {
      testWidgets('${size.width}, letters $letters', (tester) async {
        for (final id in ['', 'goods_1', 'goods_2']) {
          for (final dark in [false, true]) {
            await open(
              tester,
              id: id,
              size: size,
              letters: letters,
              dark: dark,
              goods: [
                van(),
                GoodsIn(
                  id: 'goods_2',
                  place: 'Shop',
                  at: shopDay,
                  vendorName: 'Shree Balaji Wholesale and Sons, Main Bazaar',
                  byName: 'Raju',
                  pricesLeft: true,
                  lines: const [
                    GoodsLine(
                      productId: '',
                      name: 'Extra long name of a thing nobody has typed yet',
                      paid: 99999,
                    ),
                  ],
                ),
              ],
            );
            expect(tester.takeException(), isNull, reason: '$id $dark');
          }
        }
      });
    }
  });
}
