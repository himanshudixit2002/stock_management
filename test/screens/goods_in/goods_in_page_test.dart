import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/screens/goods_in/goods_in_screen.dart';
import 'package:stock_management/services/goods_from_photo.dart';
import 'package:stock_management/widgets/animations.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'goods_app.dart';

PurchaseOrderModel order() => PurchaseOrderModel(
  id: 'po1',
  vendorId: 'sharma',
  vendorName: 'Sharma Traders',
  status: POStatus.sent,
  items: [
    POItem(productId: 'lux', productName: 'Lux', quantity: 72, unitPrice: 30),
    POItem(productId: 'salt', productName: 'Salt', quantity: 20, unitPrice: 22),
  ],
  totalAmount: 2600,
  expectedDate: shopDay,
  createdAt: shopDay,
  updatedAt: shopDay,
);

BillOnPhoto photo({double total = 0, String added = ''}) => BillOnPhoto(
  BillScanResult.fromJson({
    'supplier_name': 'SHARMA TRADERS PVT LTD',
    'bill_number': '4471',
    'bill_date': '',
    'total_amount': total,
    'already_added': added,
    'lines': [
      {
        'raw_name': 'VIM BAR 200G',
        'qty': 120,
        'unit': 'pcs',
        'buy_rate': 12,
        'status': 'matched',
        'matched_product': {'product_id': 'vim', 'name': 'Vim bar'},
        'said_qty': 2,
        'said_unit': 'BOX',
      },
      {
        'raw_name': 'LUX/SALT',
        'qty': 72,
        'unit': 'pcs',
        'buy_rate': 30,
        'status': 'ambiguous',
        'candidates': [
          {'product_id': 'lux', 'name': 'Lux', 'qty': 72, 'buy_rate': 30},
          {'product_id': 'salt', 'name': 'Salt', 'qty': 10, 'buy_rate': 216},
        ],
        'said_qty': 1,
        'said_unit': 'BOX',
      },
      {
        'raw_name': 'HALDIRAM BHUJIA 200G',
        'qty': 12,
        'unit': 'pcs',
        'buy_rate': 40,
        'status': 'unmatched',
        'mrp': 55,
        'said_qty': 12,
        'said_unit': 'PCS',
      },
    ],
  }),
);

const helper = {
  AppPermissions.bulkStockIn: true,
  AppPermissions.viewProducts: true,
};

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  testWidgets('one thing: how many, done, and it closes', (tester) async {
    final app = GoodsApp();
    await app.pump(
      tester,
      page: const GoodsInScreen(start: GoodsInStart(productIds: ['salt'])),
    );
    expect(find.text('Salt'), findsWidgets);
    await pad(tester, '48');
    // Not until all is still: the message goes away by itself.
    await tester.tap(find.text('Put 48 pcs in stock').hitTestable());
    await shortly(tester);
    expect(find.text('the page before'), findsOneWidget);
    expect(find.text('48 pcs of Salt are in'), findsOneWidget);
    expect((await app.saved('salt'))['quantity'], 53);

    // Thought better of it.
    await tester.tap(find.text('Undo').hitTestable());
    await shortly(tester);
    expect(find.text('Taken back'), findsOneWidget);
    expect((await app.saved('salt'))['quantity'], 5);
  });

  testWidgets('the keys stand still while a number is typed', (tester) async {
    final app = GoodsApp();
    await app.pump(
      tester,
      page: const GoodsInScreen(start: GoodsInStart(productIds: ['salt'])),
    );
    final before = tester.getCenter(find.text('5').hitTestable().last);
    await pad(tester, '4');
    expect(tester.getCenter(find.text('5').hitTestable().last), before);
    await press(tester, 'Price');
    expect(tester.getCenter(find.text('5').hitTestable().last), before);
  });

  testWidgets('a whole van, and the total that finds the slip', (tester) async {
    final app = GoodsApp();
    await app.pump(tester);
    await press(tester, 'Sharma Traders');
    expect(find.text('Sharma Traders usually brings'), findsOneWidget);
    // As much as the last time, in one tap.
    await asLastTime(tester, 'lux');
    // Typed, with a slip: 12 instead of 21.
    await look(tester, 'salt');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await pad(tester, '12');
    await press(tester, 'Next');
    expect(find.text('Put 2 things in stock'), findsOneWidget);

    await press(tester, 'Their bill');
    await pad(tester, '${72 * 30 + 21 * 22}');
    expect(find.text('Salt: 21 pcs, not 12 pcs?'), findsOneWidget);
    await press(tester, 'Make it 21 pcs');
    expect(find.textContaining('It matches'), findsOneWidget);
    await press(tester, 'All of it');
    await press(tester, 'Done');
    await press(tester, 'Put 2 things in stock');

    expect(find.text('2 things are in.'), findsOneWidget);
    expect((await app.saved('lux'))['quantity'], 5 + 72);
    expect((await app.saved('salt'))['quantity'], 5 + 21);
    final bill = (await app.all('invoices')).single;
    expect((bill['grandTotal'], bill['amountPaid']), (2622, 2622));
  });

  testWidgets('a double tap takes nothing else', (tester) async {
    final app = GoodsApp();
    await app.pump(tester);
    await press(tester, 'Sharma Traders');
    final button = tester.getCenter(find.text('+ 1 box').first);
    await tester.tapAt(button);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(button);
    await tester.pumpAndSettle();
    expect(find.text('Put 1 thing in stock'), findsOneWidget);
    // And no pad has opened for it.
    expect(find.text('Next'), findsNothing);
  });

  testWidgets('left for a customer, and all of it is there again', (
    tester,
  ) async {
    final app = GoodsApp();
    await app.pump(tester);
    await press(tester, 'Sharma Traders');
    await asLastTime(tester, 'lux');
    await tester.tap(find.byType(BackButton).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('the page before'), findsOneWidget);

    await app.pump(tester, fresh: false);
    expect(find.text('Sharma Traders'), findsOneWidget);
    expect(find.text('Put 1 thing in stock'), findsOneWidget);
  });

  testWidgets('an order: what did not come is told, and the rest goes in', (
    tester,
  ) async {
    final app = GoodsApp(orders: [order()]);
    await app.pump(
      tester,
      page: const GoodsInScreen(start: GoodsInStart(orderId: 'po1')),
    );
    expect(find.text('What you asked for'), findsOneWidget);
    expect(find.text('Put 2 things in stock'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    expect(find.text('did not come'), findsOneWidget);
    await press(tester, 'It comes another day');
    await press(tester, 'Put 1 thing in stock');
    expect(find.text('1 thing is in.'), findsOneWidget);
    final saved = (await app.all('purchaseOrders')).single;
    expect(saved['status'], 'partial');
  });

  testWidgets('who came was asked for something: one tap, and it is there', (
    tester,
  ) async {
    final app = GoodsApp(orders: [order()]);
    await app.pump(tester);
    expect(find.textContaining('You asked for'), findsNothing);
    await tester.tap(find.text('Sharma Traders'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You asked for 2 things'), findsOneWidget);
    expect(find.text('Lux, Salt'), findsOneWidget);
    await tester.tap(find.text('It came'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('What you asked for'), findsOneWidget);
    expect(find.textContaining('You asked for 2 things'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('What you asked for'), findsNothing);
    await press(tester, 'It came');
    await press(tester, 'Put 2 things in stock');
    expect(find.text('2 things are in.'), findsOneWidget);
    expect((await app.all('purchaseOrders')).single['status'], 'received');
  });

  testWidgets(
    'an order they wrote back to: what they said is what is awaited',
    (tester) async {
      final asked = order();
      final [first, second] = asked.items;
      final app = GoodsApp(
        orders: [
          asked.copyWith(
            answeredAt: shopDay,
            items: [
              first.copyWith(unitPrice: 33, priceBefore: 30),
              // They have none of it, so nobody waits for it at the van.
              second.copyWith(quantity: 0, askedQuantity: second.quantity),
            ],
          ),
        ],
      );
      await app.pump(
        tester,
        page: const GoodsInScreen(start: GoodsInStart(orderId: 'po1')),
      );
      expect(find.text('Put 1 thing in stock'), findsOneWidget);
      expect(
        find.textContaining('they said ₹33 each', findRichText: true),
        findsOneWidget,
      );
    },
  );

  group('two people count the same van', () {
    Future<GoodsApp> second(WidgetTester tester) async {
      final app = GoodsApp(orders: [order()]);
      await app.pump(
        tester,
        page: const GoodsInScreen(start: GoodsInStart(orderId: 'po1')),
      );
      // Meena was faster, on her own phone.
      await app.goods.service.post(
        GoodsIn(
          id: 'goods_1',
          place: 'Shop',
          at: shopDay,
          vendorId: 'sharma',
          vendorName: 'Sharma Traders',
          orderId: 'po1',
          orderSeen: 0,
          restIsComing: true,
          byName: 'Meena',
          lines: const [GoodsLine(productId: 'lux', name: 'Lux', paid: 72)],
        ),
        userId: 'u2',
        userName: 'Meena',
      );
      await press(tester, 'Put 2 things in stock');
      expect(find.text('Is this another van?'), findsOneWidget);
      expect(find.textContaining('Meena put goods in'), findsOneWidget);
      expect((await app.saved('lux'))['quantity'], 77);
      return app;
    }

    testWidgets('it was the same one: nothing goes in twice', (tester) async {
      final app = await second(tester);
      await press(tester, 'The same van');
      expect((await app.saved('lux'))['quantity'], 77);
      expect((await app.saved('salt'))['quantity'], 5);
      expect(find.text('Who came?'), findsOneWidget);
    });

    testWidgets('it was another one: it goes in as well', (tester) async {
      final app = await second(tester);
      await press(tester, 'Another van, put it in');
      expect((await app.saved('lux'))['quantity'], 149);
      expect((await app.saved('salt'))['quantity'], 25);
    });
  });

  testWidgets('a helper sees no money and leaves the prices', (tester) async {
    final app = GoodsApp(
      user: person(name: 'Raju', may: helper),
    );
    await app.pump(tester);
    await press(tester, 'Sharma Traders');
    await asLastTime(tester, 'lux');
    expect(find.textContaining('₹'), findsNothing);
    expect(find.text('Their bill'), findsNothing);
    // Something new is only written down.
    await look(tester, 'blue soap');
    await press(tester, 'Write "blue soap" down');
    await pad(tester, '10');
    expect(find.text('Price'), findsNothing);
    await press(tester, 'Next');
    await press(tester, 'Put 2 things in stock');
    expect(find.text('1 thing is in.'), findsOneWidget);
    expect(find.textContaining('Blue soap is not in your products'), findsOne);
    expect((await app.saved('lux'))['quantity'], 77);
    expect((await app.goods.service.book.toFinish()).single.pricesLeft, isTrue);
  });

  group('a message of the supplier on a phone', () {
    const message = '''
Namaste ji
Lux 1 box 2160
Vim bar 2 box + 1 free 1440
Salt 20 pcs @ 22
Bill no 4471
Total 4,040
Sharma Traders''';

    void expectRead(WidgetTester tester) {
      expect(find.text('Put 3 things in stock'), findsOneWidget);
      expect(find.text('Sharma Traders'), findsOneWidget);
      expect(find.text('₹4,040'), findsOneWidget);
      expect(find.textContaining('a question'), findsNothing);
    }

    testWidgets('pasted right into the search', (tester) async {
      final app = GoodsApp();
      await app.pump(tester);
      await look(tester, message);
      expectRead(tester);
      await press(tester, 'Put 3 things in stock');
      expect((await app.saved('vim'))['quantity'], 180);
      final bill = (await app.all('invoices')).single;
      expect(
        (bill['grandTotal'], bill['supplierBillNumber'], bill['vendorId']),
        (4040, '4471', 'sharma'),
      );
    });

    testWidgets('or with a button, out of what was copied', (tester) async {
      final app = GoodsApp();
      await app.pump(tester);
      var copied = '';
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': copied} : null,
      );
      await press(tester, 'Paste a list');
      await press(tester, 'Paste what I copied');
      expect(find.textContaining('Copy the message first'), findsOneWidget);
      copied = message;
      await press(tester, 'Paste what I copied');
      await press(tester, 'Read it');
      expectRead(tester);
    });

    testWidgets('a new line at the end is only Enter', (tester) async {
      final app = GoodsApp();
      await app.pump(tester);
      await look(tester, 'salt 20 pcs\n');
      expect(find.text('Put 1 thing in stock'), findsOneWidget);
    });
  });

  testWidgets('a bill on a photo: known, new, and one question', (
    tester,
  ) async {
    final app = GoodsApp();
    await app.pump(
      tester,
      page: GoodsInScreen(photo: photo(total: 120 * 12 + 2160 + 480)),
    );
    expect(find.text('Sharma Traders'), findsOneWidget);
    expect(find.textContaining('One line has a question'), findsOneWidget);
    // Bills shout. The shop does not.
    expect(find.text('Haldiram Bhujia 200g'), findsOneWidget);
    await press(tester, 'Show me');
    expect(find.text('What is "LUX/SALT"?'), findsOneWidget);
    await press(tester, 'Lux');
    expect(find.textContaining('question'), findsNothing);
    await press(tester, 'Put 3 things in stock');
    expect(find.text('3 things are in.'), findsOneWidget);
    expect((await app.saved('vim'))['quantity'], 120);
    expect((await app.saved('lux'))['quantity'], 77);
    final made = (await app.all(
      'products',
    )).singleWhere((p) => p['name'] == 'Haldiram Bhujia 200g');
    expect((made['quantity'], made['costPrice'], made['mrp']), (12, 40, 55));
    expect((await app.all('invoices')).single['grandTotal'], 4080);
  });

  testWidgets('something new is asked for its price while they are here', (
    tester,
  ) async {
    final app = GoodsApp();
    await app.pump(tester);
    await look(
      tester,
      'Blue soap 10 pcs @ 20\nRed soap 5 pcs @ 30\nlux 72 pcs',
    );
    await press(tester, 'Put 3 things in stock');
    expect(find.text('What do you sell them for?'), findsOneWidget);
    Future<Map<String, dynamic>> soap(String name) async =>
        (await app.all('products')).singleWhere((p) => p['name'] == name);
    Finder field(String name) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(Row)).first,
      matching: find.byType(TextField),
    );
    // Lux has its price already.
    expect(find.byKey(const ValueKey('sell-lux')), findsNothing);
    await tester.enterText(field('Blue soap'), '26');
    await tester.pump();
    expect(find.text('bought at ₹20, you earn ₹6'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await soap('Blue soap'))['sellingPrice'], 26);
    // Typed, and "Done" instead of Enter: they meant it.
    await tester.enterText(field('Red soap'), '35');
    await press(tester, 'Done');
    await tester.pumpAndSettle();
    expect((await soap('Red soap'))['sellingPrice'], 35);
  });

  testWidgets('a bill that was added before says so, and does not stop', (
    tester,
  ) async {
    final app = GoodsApp();
    await app.pump(
      tester,
      page: GoodsInScreen(photo: photo(added: '2026-12-18')),
    );
    expect(find.textContaining('This bill is in already'), findsOneWidget);
    await press(tester, 'It is another one');
    expect(find.textContaining('This bill is in already'), findsNothing);
  });

  testWidgets('in the money of the shop', (tester) async {
    final app = GoodsApp(
      billing: const BillingSettings(
        billingEnabled: true,
        enableTax: false,
        currencySymbol: r'$',
      ),
    );
    await app.pump(tester, page: GoodsInScreen(photo: photo(total: 4080)));
    expect(find.textContaining(r'$'), findsWidgets);
    expect(find.textContaining('₹'), findsNothing);
  });

  // "₹31 each, was ₹30": the ₹31 stands on their paper, the ₹30 is the owner's.
  for (final size in const [Size(390, 844), Size(1440, 900)]) {
    testWidgets('a helper is not told what it cost before, ${size.width}', (
      tester,
    ) async {
      final app = GoodsApp(
        user: person(name: 'Raju', may: helper),
      );
      await app.pump(tester, size: size);
      const message = 'Salt 20 pcs @ 25\nLux 1 box 2300\nTotal 2,800';
      size.width > 1000
          ? tester.testTextInput.enterText(message)
          : await look(tester, message);
      await tester.pumpAndSettle();
      expect(find.text('Put 2 things in stock'), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing);
      expect(find.textContaining('was'), findsNothing);
      await app.pump(
        tester,
        size: size,
        page: GoodsInScreen(
          photo: BillOnPhoto(
            BillScanResult.fromJson({
              'supplier_name': 'Sharma Traders',
              'lines': [
                {
                  'raw_name': 'VIM BAR',
                  'qty': 60,
                  'unit': 'pcs',
                  'buy_rate': 14,
                  'status': 'matched',
                  'matched_product': {'product_id': 'vim', 'name': 'Vim bar'},
                },
              ],
            }),
          ),
        ),
      );
      expect(find.text('Vim bar'), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing);
    });
  }

  testWidgets('no price on a photographed bill for a helper', (tester) async {
    final app = GoodsApp(
      user: person(name: 'Raju', may: helper),
    );
    final bill = photo(total: 4080);
    await app.pump(tester, page: GoodsInScreen(photo: bill));
    expect(find.textContaining('₹'), findsNothing);
    expect(find.text('Vim bar'), findsOneWidget);
    // Somebody who may not add products writes the new one down.
    expect(find.textContaining('HALDIRAM BHUJIA 200G'), findsWidgets);
  });

  group('on a computer', () {
    const size = Size(1440, 900);

    Future<void> type(WidgetTester tester, String text) async {
      tester.testTextInput.enterText(text);
      await tester.pumpAndSettle();
    }

    Future<void> enter(WidgetTester tester) async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    testWidgets('name, how many, price, next: without the mouse', (
      tester,
    ) async {
      final app = GoodsApp();
      await app.pump(tester, size: size);
      await press(tester, 'Sharma Traders');
      await type(tester, 'salt');
      await enter(tester);
      await type(tester, '10');
      // "10+1": the free one has a field of its own.
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd, character: '+');
      await tester.pumpAndSettle();
      await type(tester, '1');
      await enter(tester);
      await type(tester, '22');
      await enter(tester);
      // A whole line at once.
      await type(tester, 'vim bar 2 box 1440');
      await enter(tester);
      expect(find.text('Put 2 things in stock'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(find.text('2 things are in.'), findsOneWidget);
      final salted = await app.saved('salt');
      expect((salted['quantity'], salted['costPrice']), (16, 20));
      expect((await app.saved('vim'))['quantity'], 120);
    });

    testWidgets('one whole line after the other, as on a paper', (
      tester,
    ) async {
      final app = GoodsApp();
      await app.pump(tester, size: size);
      await press(tester, 'Sharma Traders');
      for (final words in ['salt 10 pcs', 'vim bar 2 box', 'oil 3 pcs']) {
        await type(tester, words);
        await enter(tester);
      }
      expect(find.text('Put 3 things in stock'), findsOneWidget);
    });

    testWidgets('fingers that are faster than the screen', (tester) async {
      final app = GoodsApp();
      await app.pump(tester, size: size);
      await press(tester, 'Sharma Traders');
      await type(tester, 'salt');
      await enter(tester);
      // How many, Enter, the price, Enter, before anything was drawn again. The 22
      // must not land where the 10 is.
      tester.testTextInput.enterText('10');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      tester.testTextInput.enterText('22');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      tester.testTextInput.enterText('vim');
      await tester.pumpAndSettle();
      expect(find.text('vim'), findsOneWidget);
      expect(find.text('₹220'), findsWidgets);
      await enter(tester);
      await type(tester, '3');
      await enter(tester);
      await press(tester, 'Put 2 things in stock');
      final salted = await app.saved('salt');
      expect((salted['quantity'], salted['costPrice']), (15, 22));
    });

    testWidgets('a scanner: the number after it counts, twice is two', (
      tester,
    ) async {
      final app = GoodsApp();
      await app.pump(tester, size: size);
      await type(tester, '8901030000011');
      await enter(tester);
      // The cursor stands on how many, with a marked 1.
      await type(tester, '8901030000011');
      await enter(tester);
      await type(tester, '24');
      await enter(tester);
      expect(find.text('Put 1 thing in stock'), findsOneWidget);
      await press(tester, 'Put 1 thing in stock');
      expect((await app.saved('vim'))['quantity'], 24);
    });

    testWidgets('the code of a carton is a box of it', (tester) async {
      final app = GoodsApp(
        products: [
          shopProduct('tea', 'Tea', inBox: 24, barcode: '8901030000010'),
          shopProduct('jam', 'Jam', barcode: '8901030000027'),
        ],
      );
      await app.pump(tester, size: size);
      for (var i = 0; i < 2; i++) {
        await type(tester, '18901030000017');
        await enter(tester);
      }
      await enter(tester);
      await enter(tester);
      // Nobody has said how many jars are in one.
      await type(tester, '18901030000024');
      await enter(tester);
      expect(find.textContaining('How many are in it?'), findsOneWidget);
      await type(tester, '12');
      await enter(tester);
      expect(find.textContaining('How many are in it?'), findsNothing);
      await press(tester, 'Put 2 things in stock');
      expect((await app.saved('tea'))['quantity'], 5 + 2 * 24);
      expect((await app.saved('jam'))['quantity'], 5 + 12);
    });

    testWidgets('boxes and loose pieces are typed one after the other', (
      tester,
    ) async {
      final app = GoodsApp();
      await app.pump(tester, size: size);
      await press(tester, 'Sharma Traders');
      await type(tester, 'lux');
      await enter(tester);
      // They came in boxes the last time, so the cursor is on the boxes.
      await type(tester, '2');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await type(tester, '5');
      await enter(tester);
      await enter(tester);
      await press(tester, 'Put 1 thing in stock');
      expect((await app.saved('lux'))['quantity'], 5 + 2 * 72 + 5);
    });

    testWidgets('a pasted list becomes lines', (tester) async {
      final app = GoodsApp();
      await app.pump(tester, size: size);
      await press(tester, 'Sharma Traders');
      await type(tester, 'Vim bar 2 box 1440\nSalt 20 pcs @ 22\nLux 1 box');
      expect(find.text('Put 3 things in stock'), findsOneWidget);
      // One line back with the keys, as in every table.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(find.text('Nothing on the list yet.'), findsOneWidget);
    });
  });

  group('fits', () {
    final starts = <String, GoodsInScreen>{
      'empty': const GoodsInScreen(),
      'one thing': const GoodsInScreen(
        start: GoodsInStart(productIds: ['vim']),
      ),
      'an order': const GoodsInScreen(start: GoodsInStart(orderId: 'po1')),
      'their list': const GoodsInScreen(
        start: GoodsInStart(vendorId: 'sharma', vendorName: 'Sharma Traders'),
      ),
      'a photo': GoodsInScreen(photo: photo(total: 4000)),
    };
    for (final (size, letters) in const [
      (Size(360, 640), 1.0),
      (Size(360, 640), 1.3),
      (Size(390, 844), 2.0),
      (Size(1028, 760), 1.0),
      (Size(1216, 900), 1.3),
      (Size(1696, 1000), 1.0),
    ]) {
      for (final dark in [false, true]) {
        testWidgets('${size.width}, letters $letters, night $dark', (
          tester,
        ) async {
          for (final MapEntry(key: name, value: page) in starts.entries) {
            final app = GoodsApp(orders: [order()]);
            await app.pump(
              tester,
              page: page,
              size: size,
              letters: letters,
              dark: dark,
            );
            expect(tester.takeException(), isNull, reason: name);
            // One thing to do next, and no more.
            expect(
              find.byType(ShimmerButton).hitTestable().evaluate().length,
              lessThan(2),
              reason: name,
            );
          }
        });
      }
    }

    testWidgets('done, with everything it can say', (tester) async {
      for (final size in const [Size(360, 640), Size(1216, 900)]) {
        final app = GoodsApp();
        await app.pump(
          tester,
          size: size,
          letters: 1.3,
          page: GoodsInScreen(photo: photo(total: 4080)),
        );
        await press(tester, 'Show me');
        await press(tester, 'Lux');
        await tester.ensureVisible(find.text('Put 3 things in stock'));
        await press(tester, 'Put 3 things in stock');
        expect(tester.takeException(), isNull);
        expect(find.text('3 things are in.'), findsOneWidget);
      }
    });
  });

  testWidgets('without a right to take goods in there is no page', (
    tester,
  ) async {
    final app = GoodsApp(
      user: person(may: const {AppPermissions.viewProducts: true}),
    );
    await app.pump(tester);
    expect(find.byKey(const Key('goods-in-words')), findsNothing);
  });

  testWidgets('GST on top is said, and the bill has it', (tester) async {
    final app = GoodsApp(
      products: [shopProduct('salt', 'Salt', cost: 20, tax: 5)],
      billing: const BillingSettings(
        billingEnabled: true,
        enableTax: true,
        defaultTaxRate: 18,
        costIncludesTax: false,
      ),
    );
    await app.pump(tester);
    await press(tester, 'Sharma Traders');
    await look(tester, 'salt');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await pad(tester, '100');
    await press(tester, 'Next');
    await press(tester, 'Their bill');
    expect(find.text('Your list, with GST'), findsOneWidget);
    await pad(tester, '2100');
    expect(find.textContaining('It matches'), findsOneWidget);
    await press(tester, 'Done');
    await press(tester, 'Put 1 thing in stock');
    final bill = (await app.all('invoices')).single;
    expect((bill['grandTotal'], bill['totalTax']), (2100, 100));
    expect((await app.saved('salt'))['costPrice'], 20);
    expect(app.opened.where((o) => o.$1 != AppRoutes.goodsCame), isEmpty);
  });
}
