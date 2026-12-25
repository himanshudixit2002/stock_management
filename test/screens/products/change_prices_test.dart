import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/products/change_prices_screen.dart';
import 'package:stock_management/screens/products/widgets/price_line.dart';
import 'package:stock_management/utils/desk.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'product_test_app.dart';

List<ProductModel> _shelf() => [
  shopProduct('parle', 'Parle-G 70g', price: 10, cost: 8, mrp: 10),
  shopProduct('monaco', 'Monaco 75g', price: 18, cost: 15, mrp: 20),
  shopProduct('toffee', 'Toffee', price: 5, cost: 3),
  shopProduct('rice', 'Rice 5kg', price: 300, cost: 260),
  shopProduct('loose', 'Loose Jaggery', price: 0, cost: 0),
];

/// Two bags of rice a day.
List<StockTransactionModel> _sold() => [
  for (var day = 1; day <= 35; day++)
    StockTransactionModel(
      id: 'r$day',
      productId: 'rice',
      type: TransactionType.stockOut,
      quantity: 2,
      userId: 'u1',
      date: DateTime.now().subtract(Duration(days: day)),
    ),
];

Widget _page() => const ChangePricesScreen(
  productIds: {'parle', 'monaco', 'toffee', 'rice', 'loose'},
);

/// What stands on the line of a product, one after the other.
List<String> _line(WidgetTester tester, String name) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(PriceLine)),
      matching: find.byType(Text),
    ),
  ))
    ?text.data,
];

Future<void> _amount(WidgetTester tester, String amount) async {
  await tester.enterText(find.byKey(const Key('prices-amount')), amount);
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String key, String words) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(words).last);
  await tester.pumpAndSettle();
}

/// Long enough for the page, not so long that messages are gone.
Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  testWidgets('every line is there, and what needs a look comes first', (
    tester,
  ) async {
    final app = ProductTestApp(items: _shelf(), history: _sold());
    await app.store();
    await app.pump(tester, _page(), size: const Size(390, 1400));
    expect(find.text('Write a new price'), findsOneWidget);
    await _amount(tester, '5');

    expect(_line(tester, 'Parle-G 70g'), [
      'Parle-G 70g',
      'Is at the MRP of ₹10 already',
      '₹10',
    ]);
    expect(_line(tester, 'Toffee'), [
      'Toffee',
      'Stays the same, 5% is less than ₹1',
      '₹5',
    ]);
    expect(_line(tester, 'Monaco 75g'), ['Monaco 75g', '₹18', '₹19']);
    expect(_line(tester, 'Rice 5kg'), ['Rice 5kg', '₹300', '₹315']);
    expect(_line(tester, 'Loose Jaggery'), contains('Has no price yet'));
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Parle-G 70g'), lessThan(top('Toffee')));
    expect(top('Toffee'), lessThan(top('Loose Jaggery')));
    expect(top('Loose Jaggery'), lessThan(top('Monaco 75g')));
    expect(top('Monaco 75g'), lessThan(top('Rice 5kg')));

    expect(
      find.text(
        '5 products. 1 stops at the MRP. 1 stays the same. '
        '1 has no price yet.',
      ),
      findsOneWidget,
    );
    expect(find.text('Change 2 prices'), findsOneWidget);
    // Two bags a day, fifteen rupees more.
    expect(
      find.text('About ₹900 more a month, as things sell now.'),
      findsOneWidget,
    );
    // Whoever types 50 for 5 sees it there.
    await _amount(tester, '50');
    expect(
      find.text('About ₹9,000 more a month, as things sell now.'),
      findsOneWidget,
    );

    // Above the MRP only when somebody says so.
    await _amount(tester, '5');
    await tester.tap(find.text('Never above the MRP'));
    await tester.pumpAndSettle();
    expect(_line(tester, 'Parle-G 70g'), contains('₹11'));
    expect(find.text('Change 3 prices'), findsOneWidget);

    await _choose(tester, 'prices-way', 'lower');
    await _choose(tester, 'prices-round', 'as it comes');
    expect(_line(tester, 'Monaco 75g'), ['Monaco 75g', '₹18', '₹17.10']);
    expect(_line(tester, 'Parle-G 70g'), contains('₹9.50'));
    expect(
      find.text('About ₹900 less a month, as things sell now.'),
      findsOneWidget,
    );
  });

  testWidgets('typed over, left out, saved from what is there now, put back', (
    tester,
  ) async {
    final app = ProductTestApp(items: _shelf());
    await app.store();
    await app.pump(tester, _page(), size: const Size(390, 1400));
    await _amount(tester, '10');
    await tester.tap(find.text('Rice 5kg'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('price-of-rice')), '329.5');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_line(tester, 'Rice 5kg'), contains('₹329.50'));
    await tester.tap(find.text('Toffee'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave it at ₹5'));
    await tester.pumpAndSettle();
    expect(_line(tester, 'Toffee'), contains('Stays as it is'));
    expect(find.text('Change 2 prices'), findsOneWidget);

    // Somebody on another phone was quicker with the Monaco.
    app.db.meanwhile = () =>
        app.col('products').doc('monaco').update({'sellingPrice': 10.0});
    await tester.tap(find.byKey(const Key('prices-save')));
    await _wait(tester);
    expect((await app.stored('monaco'))['sellingPrice'], 11);
    expect((await app.stored('rice'))['sellingPrice'], 329.5);
    expect((await app.stored('toffee'))['sellingPrice'], 5);
    expect((await app.stored('parle'))['sellingPrice'], 10);
    expect(app.products.productById('monaco')!.sellingPrice, 11);

    expect(find.text('2 new prices'), findsOneWidget);
    // It tells the price it really came from.
    expect(find.text('Was ₹10'), findsOneWidget);
    expect(find.text('₹11'), findsOneWidget);
    await tester.tap(find.text('Print 2 new labels'));
    await tester.pumpAndSettle();
    expect(app.opened.single.$1, AppRoutes.labelPrint);
    expect(
      {for (final p in app.opened.single.$2! as List<ProductModel>) p.id},
      {'monaco', 'rice'},
    );
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('prices-back')));
    await _wait(tester);
    expect((await app.stored('monaco'))['sellingPrice'], 10);
    expect((await app.stored('rice'))['sellingPrice'], 300);
    // Back at the lines, and what was typed is still there.
    expect(find.text('Change 2 prices'), findsOneWidget);
    expect(_line(tester, 'Rice 5kg'), contains('₹329.50'));
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('a pack that says more now', (tester) async {
    final app = ProductTestApp(items: _shelf());
    await app.store();
    await app.pump(tester, _page(), size: const Size(390, 1400));
    // By hand, one after the other: the next one opens by itself.
    await tester.tap(find.text('Monaco 75g'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('price-of-monaco')), '19');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('price-of-parle')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('price-of-parle')), '12');
    await tester.pumpAndSettle();
    expect(find.text('More than the MRP of ₹10'), findsOneWidget);
    expect(find.text('Change 1 price'), findsOneWidget);
    await tester.tap(find.text('The MRP is ₹12 now too'));
    await tester.pumpAndSettle();
    expect(find.text('Change 2 prices'), findsOneWidget);
    await tester.tap(find.byKey(const Key('prices-save')));
    await _wait(tester);
    final parle = await app.stored('parle');
    expect([parle['sellingPrice'], parle['mrp']], [12, 12]);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('a new MRP for each, and what sells at it goes along', (
    tester,
  ) async {
    final app = ProductTestApp(items: _shelf());
    await app.store();
    await app.pump(tester, _page(), size: const Size(390, 1400));
    await _choose(tester, 'prices-field', 'MRP');
    expect(find.byKey(const Key('prices-amount')), findsNothing);
    await tester.tap(find.text('Parle-G 70g'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('price-of-parle')), '12');
    await tester.pumpAndSettle();
    expect(find.text('You sell it at ₹12 then'), findsOneWidget);
    await tester.tap(find.byKey(const Key('prices-save')));
    await _wait(tester);
    final parle = await app.stored('parle');
    expect([parle['sellingPrice'], parle['mrp']], [12, 12]);
    expect(find.text('New MRP.'), findsNothing);
    expect(find.textContaining('new MRP'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('nobody is told what was paid who may not know', (tester) async {
    final items = [
      ..._shelf(),
      shopProduct('loss', 'Sold At A Loss', price: 50, cost: 60),
    ];
    Widget page() =>
        ChangePricesScreen(productIds: {for (final p in items) p.id});
    await ProductTestApp(
      items: items,
    ).pump(tester, page(), size: const Size(390, 1400));
    await _amount(tester, '5');
    expect(find.text('Less than the ₹60 you paid'), findsOneWidget);
    await tester.tap(find.byKey(const Key('prices-field')));
    await tester.pumpAndSettle();
    expect(find.text('buying price'), findsOneWidget);

    await ProductTestApp(
      items: items,
      user: staffWithout({AppPermissions.viewCosts}),
    ).pump(tester, page(), size: const Size(390, 1400));
    await _amount(tester, '5');
    expect(find.textContaining('you paid'), findsNothing);
    expect(find.textContaining('₹60'), findsNothing);
    await tester.tap(find.byKey(const Key('prices-field')));
    await tester.pumpAndSettle();
    expect(find.text('buying price'), findsNothing);
    expect(find.text('MRP'), findsOneWidget);

    // And who may not edit gets no further than the door.
    await ProductTestApp(
      items: items,
      user: staffWithout({AppPermissions.editProducts}),
    ).pump(tester, page());
    expect(find.byKey(const Key('prices-save')), findsNothing);
  });

  testWidgets('on a computer: type, Enter, the next one', (tester) async {
    final app = ProductTestApp(items: _shelf(), history: _sold());
    await app.store();
    await app.pump(
      tester,
      DeskScope(menu: true, child: _page()),
      size: const Size(1216, 832),
    );
    await _amount(tester, '5');
    // What it comes to stands in the fields already.
    TextField field(String id) =>
        tester.widget<TextField>(find.byKey(Key('price-of-$id')));
    expect(field('monaco').controller!.text, '19');
    expect(field('parle').controller!.text, '');
    // From how much into the first line.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field('parle').focusNode!.hasFocus, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(field('toffee').focusNode!.hasFocus, isTrue);
    tester.testTextInput.enterText('6');
    await tester.pumpAndSettle();
    expect(find.text('Change 3 prices'), findsOneWidget);
    // Emptied, it is the one from the sentence again.
    tester.testTextInput.enterText('');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(find.text('Change 2 prices'), findsOneWidget);
    // The tick leaves one out.
    await tester.tap(find.bySemanticsLabel('Change Rice 5kg'));
    await tester.pumpAndSettle();
    expect(find.text('Change 1 price'), findsOneWidget);
    // A scanner goes to the line, and does not become a price.
    app.products.replace(
      app.products.productById('loose')!.copyWith(barcode: '8901234567890'),
    );
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('8901234567890');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(field('loose').focusNode!.hasFocus, isTrue);
    expect(find.text('Change 1 price'), findsOneWidget);
  });

  testWidgets('leaving asks once there is work to lose', (tester) async {
    final app = ProductTestApp(items: _shelf());
    await app.pump(tester, _page(), size: const Size(390, 1400));
    await tester.tap(find.text('Monaco 75g'));
    await tester.pumpAndSettle();
    for (final id in ['monaco', 'parle']) {
      await tester.enterText(find.byKey(Key('price-of-$id')), '9');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave without changing?'), findsOneWidget);
  });

  testWidgets('fits every screen', (tester) async {
    final items = [
      ..._shelf(),
      ...shopProducts(),
      shopProduct(
        'pack',
        'Another Rather Long Name For A Pack With An MRP',
        price: 123456.5,
        cost: 130000,
        mrp: 123456.5,
      ),
    ];
    for (final (size, text, dark, desk) in const [
      (Size(360, 640), 1.0, false, false),
      (Size(360, 640), 1.3, true, false),
      (Size(360, 640), 2.0, false, false),
      (Size(820, 1180), 1.0, false, false),
      (Size(1028, 760), 1.0, false, true),
      (Size(1216, 832), 1.3, true, true),
      (Size(1696, 1000), 1.0, false, true),
    ]) {
      final app = ProductTestApp(items: items, history: _sold());
      await app.store();
      final page = ChangePricesScreen(
        productIds: {for (final p in items) p.id},
      );
      await app.pump(
        tester,
        desk ? DeskScope(menu: true, child: page) : page,
        size: size,
        textScale: text,
        dark: dark,
      );
      final reason = '$size, letters x$text';
      expect(tester.takeException(), isNull, reason: reason);
      await _amount(tester, '7');
      expect(tester.takeException(), isNull, reason: '$reason, up 7%');
      expect(find.textContaining('Change '), findsWidgets, reason: reason);
      if (!desk) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(PriceLine).first, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$reason, one open');
      }
      await tester.tap(find.byKey(const Key('prices-save')));
      await _wait(tester);
      expect(tester.takeException(), isNull, reason: '$reason, done');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle(const Duration(seconds: 6));
    }
  });
}
