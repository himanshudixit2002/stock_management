import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/screens/products/change_prices_screen.dart';
import 'package:stock_management/screens/products/change_together_screen.dart';
import 'package:stock_management/screens/products/widgets/which_products.dart';
import 'package:stock_management/utils/desk.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'product_test_app.dart';

final _sharma = VendorModel(
  id: 'v1',
  name: 'Sharma Traders',
  createdAt: shopDay,
  updatedAt: shopDay,
);

/// Three of the chai a day.
List<StockTransactionModel> _sold() => [
  for (var day = 1; day <= 35; day++)
    StockTransactionModel(
      id: 'c$day',
      productId: 'chai',
      type: TransactionType.stockOut,
      quantity: 3,
      userId: 'u1',
      date: DateTime.now().subtract(Duration(days: day)),
    ),
];

Future<void> _choose(WidgetTester tester, String field, String value) async {
  await tester.tap(find.text(field));
  await tester.pumpAndSettle();
  await tester.tap(find.text(value).last);
  await tester.pumpAndSettle();
}

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Over another page, as it is opened in the app.
Future<void> _open(
  WidgetTester tester,
  ProductTestApp app,
  Widget page, {
  Size size = const Size(390, 1400),
}) async {
  await app.pump(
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
    size: size,
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The internet was slow at the start, and only the first products came.
class _Part extends TestProducts {
  _Part(super.items);
  bool _all = false;
  @override
  bool get isOnlyPart => !_all;
  @override
  Future<void> loadAnalytics({bool force = false}) async {
    if (!force) return;
    _all = true;
    notifyListeners();
  }
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  testWidgets('what it was and what it will be, saved, and undone', (
    tester,
  ) async {
    final app = ProductTestApp(history: _sold(), suppliers: [_sharma]);
    await app.store();
    await _open(
      tester,
      app,
      const ChangeTogetherScreen(productIds: {'chai', 'coffee', 'mango'}),
    );
    expect(find.text('Choose what is new'), findsOneWidget);
    expect(find.text('Beverages, limit 10'), findsNWidgets(3));

    await _choose(tester, 'Category', 'Snacks');
    expect(find.text('Beverages → Snacks'), findsNWidgets(3));
    await tester.tap(find.text('Low stock limit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(find.text('limit 10 → 21'), findsOneWidget);
    expect(
      find.text('Does not sell now. Its limit stays 10'),
      findsNWidgets(2),
    );
    expect(find.text('3 products. 2 keep their limit.'), findsOneWidget);

    // One of them stays out of it.
    await tester.tap(find.text('mango Drink 1L'));
    await tester.pumpAndSettle();
    expect(find.text('Stays as it is'), findsWidgets);
    await tester.tap(find.byKey(const Key('together-save')));
    await _wait(tester);
    final chai = await app.stored('chai');
    expect(
      [chai['categoryId'], chai['categoryName'], chai['lowStockThreshold']],
      ['snk', 'Snacks', 21],
    );
    final coffee = await app.stored('coffee');
    expect([coffee['categoryId'], coffee['lowStockThreshold']], ['snk', 10]);
    expect((await app.stored('mango'))['categoryId'], 'bev');
    expect(app.products.productById('chai')!.categoryName, 'Snacks');

    // The page is gone, and the way back is still there.
    expect(find.text('open'), findsOneWidget);
    expect(
      find.text('2 products: Category Snacks, low stock limit for 7 days'),
      findsOneWidget,
    );
    await tester.tap(find.text('Undo'));
    await _wait(tester);
    expect((await app.stored('chai'))['categoryId'], 'bev');
    expect((await app.stored('chai'))['lowStockThreshold'], 10);
    expect(find.text('It is as it was before.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('one limit for all, supplier and company', (tester) async {
    final app = ProductTestApp(suppliers: [_sharma]);
    await app.store();
    await _open(
      tester,
      app,
      const ChangeTogetherScreen(productIds: {'chai', 'long'}),
    );
    await _choose(tester, 'Supplier', 'Sharma Traders');
    await _choose(tester, 'Company', 'Tata');
    await tester.tap(find.text('Low stock limit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('together-limit')), '25');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take it'));
    await tester.pumpAndSettle();
    expect(find.text('25 for each'), findsOneWidget);
    // Changed the mind about one of them.
    await _choose(tester, 'Company', 'Stays as it is');
    // Somebody else was quicker: what is there now counts.
    app.db.meanwhile = () =>
        app.col('products').doc('long').update({'lowStockThreshold': 25});
    await tester.tap(find.byKey(const Key('together-save')));
    await _wait(tester);
    final long = await app.stored('long');
    expect(long['preferredVendorName'], 'Sharma Traders');
    expect(long['company'], 'A Company With A Rather Long Name Too');
    expect(long['lowStockThreshold'], 25);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('back asks once something was chosen', (tester) async {
    final app = ProductTestApp();
    await _open(
      tester,
      app,
      const ChangeTogetherScreen(productIds: {'chai', 'coffee'}),
    );
    await _choose(tester, 'Category', 'Snacks');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ChangeTogetherScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('suppliers are for those who may see them', (tester) async {
    await ProductTestApp(
      suppliers: [_sharma],
      user: staffWithout({AppPermissions.viewVendors}),
    ).pump(tester, const ChangeTogetherScreen(productIds: {'chai'}));
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('Supplier'), findsNothing);
    await ProductTestApp(
      user: staffWithout({AppPermissions.bulkEdit}),
    ).pump(tester, const ChangeTogetherScreen(productIds: {'chai'}));
    expect(find.byKey(const Key('together-save')), findsNothing);
  });

  testWidgets('opened without any, it asks which', (tester) async {
    final app = ProductTestApp();
    await app.pump(
      tester,
      const ChangePricesScreen(),
      size: const Size(390, 1400),
    );
    expect(find.text('All 5 products'), findsOneWidget);
    await tester.tap(find.text('Beverages 4'));
    await tester.pumpAndSettle();
    expect(find.textContaining('4 products.'), findsOneWidget);

    await app.pump(
      tester,
      const ChangeTogetherScreen(key: Key('again')),
      size: const Size(390, 1400),
    );
    await tester.tap(find.text('Pick them one by one'));
    await tester.pumpAndSettle();
    expect(app.opened.single.$1, AppRoutes.productList);
    expect(app.opened.single.$2, WhichProducts.pickSome);
  });

  testWidgets('all of a kind is not offered while some are missing', (
    tester,
  ) async {
    await ProductTestApp(
      products: _Part(shopProducts()),
    ).pump(tester, const ChangePricesScreen());
    expect(find.text('Not all of your products are here yet'), findsOneWidget);
    expect(find.textContaining('Beverages'), findsNothing);
    await tester.tap(find.text('Load the rest'));
    await tester.pumpAndSettle();
    expect(find.text('Beverages 4'), findsOneWidget);
  });

  testWidgets('fits every screen', (tester) async {
    for (final (size, text, dark, desk) in const [
      (Size(360, 640), 1.0, false, false),
      (Size(360, 640), 1.3, true, false),
      (Size(360, 640), 2.0, false, false),
      (Size(820, 1180), 1.0, false, false),
      (Size(1028, 760), 1.0, false, true),
      (Size(1216, 832), 1.3, true, true),
      (Size(1696, 1000), 1.0, false, true),
    ]) {
      final reason = '$size, letters x$text';
      for (final ids in const [
        <String>{},
        {'chai', 'coffee', 'mango', 'held', 'long'},
      ]) {
        final app = ProductTestApp(history: _sold(), suppliers: [_sharma]);
        final page = ChangeTogetherScreen(productIds: ids);
        await app.pump(
          tester,
          desk ? DeskScope(menu: true, child: page) : page,
          size: size,
          textScale: text,
          dark: dark,
        );
        expect(tester.takeException(), isNull, reason: '$reason, $ids');
        if (ids.isNotEmpty) {
          await _choose(tester, 'Category', 'Snacks');
          expect(tester.takeException(), isNull, reason: '$reason, chosen');
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
