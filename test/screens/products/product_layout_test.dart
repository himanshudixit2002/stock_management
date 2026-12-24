import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/products/add_edit_product_screen.dart';
import 'package:stock_management/screens/products/product_detail_screen.dart';
import 'package:stock_management/screens/products/product_list_screen.dart';
import 'package:stock_management/screens/products/product_tidy_screen.dart';
import 'package:stock_management/screens/products/widgets/change_prices_sheet.dart';
import 'package:stock_management/screens/products/widgets/price_sheet.dart';
import 'package:stock_management/screens/products/widgets/quick_stock_sheet.dart';

import '../../helpers/firebase_test_setup.dart';
import 'product_test_app.dart';

/// Every size where the screens change shape, a bit on either side.
const _sizes = [
  Size(320, 640),
  Size(390, 844),
  Size(620, 900),
  Size(844, 390),
  Size(900, 700),
  Size(1100, 720),
  Size(1440, 900),
  Size(1920, 1080),
];

void main() {
  setUpAll(setupFirebaseForTests);

  final history = [
    for (var i = 0; i < 12; i++)
      StockTransactionModel(
        id: 't$i',
        productId: 'long',
        type: TransactionType.values[i % TransactionType.values.length],
        quantity: 123456,
        quantityDelta: -123456,
        location: 'Second Warehouse Near The Station',
        reason: 'Correction: a reason that somebody wrote at some length',
        userId: 'u',
        userName: 'Somebody With A Long Name',
        date: DateTime.now().subtract(Duration(days: i)),
      ),
  ];

  // The long product, in the unhappiest state it can be in.
  ProductTestApp app() {
    final items = [
      ...shopProducts(),
      shopProduct('none', 'No Price Or Kind', category: '', price: 0, cost: 0),
    ];
    return ProductTestApp(
      items: items,
      history: history,
      places: const ['Main', 'Second Warehouse Near The Station'],
    );
  }

  final screens = <String, Widget Function(ProductTestApp)>{
    'list': (_) => const ProductListScreen(),
    'page': (a) =>
        ProductDetailScreen(product: a.products.productById('long')!),
    'new': (_) => const AddEditProductScreen(),
    'edit': (a) =>
        AddEditProductScreen(product: a.products.productById('long')),
    'fix': (_) => const ProductTidyScreen(),
  };

  // An overflow is an exception in a test, so drawing each one is the check.
  for (final MapEntry(key: name, value: screen) in screens.entries) {
    for (final scale in [1.0, 1.6]) {
      testWidgets('$name fits every size at text x$scale', (tester) async {
        for (final size in _sizes) {
          final a = app();
          await a.pump(tester, screen(a), size: size, textScale: scale);
          expect(tester.takeException(), isNull, reason: '$name $size');
          final scrollable = find.byType(Scrollable).first;
          for (var i = 0; i < 4; i++) {
            await tester.drag(
              scrollable,
              const Offset(0, -500),
              warnIfMissed: false,
            );
            await tester.pump(const Duration(milliseconds: 300));
          }
          expect(tester.takeException(), isNull, reason: '$name $size below');
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  }

  testWidgets('the list draws in the dark', (tester) async {
    for (final size in [_sizes[1], _sizes[6]]) {
      await app().pump(
        tester,
        const ProductListScreen(),
        size: size,
        dark: true,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final scale in [1.0, 1.6]) {
    testWidgets('the sheets fit a small phone at text x$scale', (tester) async {
      final a = app();
      final long = a.products.productById('long')!;
      await a.pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => showQuickStock(context, long),
                  child: const Text('stock'),
                ),
                TextButton(
                  onPressed: () => showPriceSheet(context, long),
                  child: const Text('price'),
                ),
                TextButton(
                  onPressed: () => showChangePrices(context, shopProducts()),
                  child: const Text('prices'),
                ),
              ],
            ),
          ),
        ),
        size: const Size(320, 640),
        textScale: scale,
      );
      for (final name in ['stock', 'price', 'prices']) {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      }
    });
  }
}
