import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/next_price.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/products/change_prices_screen.dart';
import 'package:stock_management/screens/products/product_detail_screen.dart';
import 'package:stock_management/screens/products/product_list_screen.dart';
import 'package:stock_management/screens/products/product_tidy_screen.dart';
import 'package:stock_management/screens/products/widgets/price_sheet.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'product_test_app.dart';

ProductModel _parle({NextPrice? next}) => shopProduct(
  'parle',
  'Parle-G 70g',
  price: 10,
  cost: 8,
  mrp: 10,
  at: {'Main': 20},
).copyWith(nextPrice: next);

NextPrice _next(int daysAgo) => NextPrice(
  selling: 12,
  mrp: 12,
  old: 20,
  since: DateTime.now().subtract(Duration(days: daysAgo)),
);

List<StockTransactionModel> _sold(int quantity) => [
  StockTransactionModel(
    id: 's',
    productId: 'parle',
    type: TransactionType.stockOut,
    quantity: quantity,
    userId: 'u1',
    date: DateTime.now().subtract(const Duration(days: 1)),
  ),
];

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

NextPrice? _waiting(Map<String, dynamic> stored) =>
    NextPrice.from(stored[NextPrice.field]);

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  Future<ProductTestApp> sheet(WidgetTester tester, String mrp) async {
    final app = ProductTestApp(items: [_parle()]);
    await app.store();
    await app.pump(
      tester,
      Material(child: PriceSheet(product: _parle())),
      size: const Size(390, 1000),
    );
    await tester.enterText(find.byKey(const Key('price-mrp')), mrp);
    await tester.pumpAndSettle();
    return app;
  }

  testWidgets('a higher MRP asks about the packs on the shelf', (tester) async {
    final app = await sheet(tester, '12');
    expect(
      find.text('You still have 20 pcs with ₹10 on the pack.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('price-save')), findsNothing);
    await tester.tap(find.text('Sell those first, then ₹12'));
    await _wait(tester);
    final stored = await app.stored('parle');
    expect([stored['sellingPrice'], stored['mrp']], [10, 10]);
    final next = _waiting(stored)!;
    expect([next.selling, next.mrp, next.old], [12, 12, 20]);
    expect(app.products.productById('parle')!.nextPrice!.selling, 12);
  });

  testWidgets('or takes the new price at once, or only the MRP', (
    tester,
  ) async {
    var app = await sheet(tester, '12');
    await tester.tap(find.text('₹12 for all, from now'));
    await _wait(tester);
    expect(app.products.updated.single.sellingPrice, 12);
    expect(app.products.updated.single.mrp, 12);

    app = await sheet(tester, '12');
    await tester.tap(find.text('Go on selling at ₹10'));
    await _wait(tester);
    expect(app.products.updated.single.sellingPrice, 10);
    expect(app.products.updated.single.mrp, 12);

    // A lower one asks nothing.
    await sheet(tester, '9');
    expect(find.byKey(const Key('price-save')), findsOneWidget);
  });

  testWidgets('for many: what has old packs waits, the rest changes', (
    tester,
  ) async {
    final gone = shopProduct(
      'gone',
      'Finished Cola',
      price: 20,
      mrp: 20,
      at: {'Main': 0},
    );
    final app = ProductTestApp(items: [_parle(), gone]);
    await app.store();
    await app.pump(
      tester,
      const ChangePricesScreen(productIds: {'parle', 'gone'}),
      size: const Size(390, 1200),
    );
    await tester.tap(find.byKey(const Key('prices-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MRP').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finished Cola'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('price-of-gone')), '25');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prices-old-first')), findsNothing);
    await tester.enterText(find.byKey(const Key('price-of-parle')), '12');
    await tester.pumpAndSettle();
    expect(
      find.text('You still have 20 pcs of Parle-G 70g with ₹10 on it.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('prices-old-first')));
    await _wait(tester);
    final parle = await app.stored('parle');
    expect([parle['sellingPrice'], parle['mrp']], [10, 10]);
    expect(_waiting(parle)!.selling, 12);
    final cola = await app.stored('gone');
    expect([cola['sellingPrice'], cola['mrp']], [25, 25]);
    expect(_waiting(cola), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.text('After the 20 pcs with ₹10 on them'), findsOneWidget);
    expect(find.text('Print the new label'), findsOneWidget);
    // And all of it back.
    await tester.tap(find.byKey(const Key('prices-back')));
    await _wait(tester);
    expect(_waiting(await app.stored('parle')), isNull);
    expect((await app.stored('gone'))['mrp'], 20);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('asks when they should be gone, and begins the new price', (
    tester,
  ) async {
    final app = ProductTestApp(
      items: [_parle(next: _next(9))],
      history: _sold(20),
    );
    await app.store();
    await app.pump(tester, const ProductListScreen());
    expect(find.text('The old Parle-G 70g should be finished'), findsOneWidget);
    await app.pump(tester, const ProductTidyScreen());
    expect(
      find.text('The old packs should be finished. ₹12 from now?'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('old-gone')));
    await _wait(tester);
    final stored = await app.stored('parle');
    expect([stored['sellingPrice'], stored['mrp']], [12, 12]);
    expect(_waiting(stored), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });

  testWidgets('or waits for the ones that are still there', (tester) async {
    final app = ProductTestApp(
      items: [_parle(next: _next(9))],
      history: _sold(20),
    );
    await app.store();
    await app.pump(tester, const ProductTidyScreen());
    await tester.tap(find.text('Some old ones are left'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('old-left')), '6');
    await tester.tap(find.text('Save'));
    await _wait(tester);
    final stored = await app.stored('parle');
    expect(stored['sellingPrice'], 10);
    expect(_waiting(stored)!.old, 6);
    expect(_waiting(stored)!.since.day, DateTime.now().day);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });

  testWidgets('the page of the product tells it, and can begin now', (
    tester,
  ) async {
    final product = _parle(next: _next(9));
    final app = ProductTestApp(items: [product], history: _sold(13));
    await app.store();
    await app.pump(
      tester,
      ProductDetailScreen(product: product),
      size: const Size(390, 1600),
    );
    expect(
      find.text('₹12 after the old packs. About 7 pcs with ₹10 are left.'),
      findsOneWidget,
    );
    await tester.tap(find.text('₹12 now'));
    await _wait(tester);
    expect((await app.stored('parle'))['mrp'], 12);
    expect(find.textContaining('after the old packs'), findsNothing);
  });
}
