import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/screens/products/product_list_screen.dart';
import 'package:stock_management/screens/products/widgets/product_row.dart';
import 'package:stock_management/screens/products/widgets/product_table.dart';

import '../../helpers/firebase_test_setup.dart';
import 'package:stock_management/screens/products/widgets/list_header.dart';
import 'product_test_app.dart';

const _laptop = Size(1280, 800);

List<String> _shown(WidgetTester tester) => [
  for (final row in tester.widgetList<ProductRow>(find.byType(ProductRow)))
    row.product.id,
];

List<String> _tabled(WidgetTester tester) => [
  for (final row in tester.widgetList<ProductTableRow>(
    find.byType(ProductTableRow),
  ))
    row.product.id,
];

/// Has only its first products, until all of them are asked for.
class _SlowProducts extends TestProducts {
  _SlowProducts(super.items, {required this.rest});

  final List<ProductModel> rest;
  bool _full = false;

  @override
  bool get isFullCatalogLoaded => _full;

  @override
  Future<void> loadAnalytics({bool force = false}) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    _full = true;
    debugLoad([...analyticsProducts, ...rest]);
  }
}

/// The internet was slow at the start: the first page has to stand in for all.
class _Part extends TestProducts {
  _Part(super.items);
  bool asked = false;
  @override
  bool get isOnlyPart => !asked;
  @override
  Future<void> loadAnalytics({bool force = false}) async {
    if (!force) return;
    asked = true;
    notifyListeners();
  }
}

void main() {
  setUpAll(setupFirebaseForTests);

  group('on a phone', () {
    testWidgets('names are in a human order, with prices', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen());
      expect(_shown(tester), ['long', 'coffee', 'held', 'mango', 'chai']);
      expect(find.text('₹140'), findsOneWidget);
      expect(find.text('₹12,34,567.50'), findsOneWidget);
    });

    testWidgets('low and out are one tap away, and agree with the rows', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen());
      await tester.tap(find.text('Low stock'));
      await tester.pumpAndSettle();
      expect(_shown(tester), ['coffee']);
      await tester.tap(find.text('Out of stock'));
      await tester.pumpAndSettle();
      // The one kept aside is out, and its own row says so too.
      expect(_shown(tester), ['held', 'mango']);
      expect(
        find.bySemanticsLabel(RegExp('^Out of stock: 0 of 30 pcs')),
        findsOneWidget,
      );
      // A second tap goes back to everything.
      await tester.tap(find.text('Out of stock'));
      await tester.pumpAndSettle();
      expect(_shown(tester), hasLength(5));
    });

    testWidgets('a tap opens the product', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen());
      await tester.tap(find.text('Masala Chai 250g'));
      await tester.pumpAndSettle();
      expect(app.opened.single.$1, AppRoutes.productDetail);
      expect((app.opened.single.$2! as ProductModel).id, 'chai');
    });

    testWidgets('somebody who may only look can only look', (tester) async {
      final app = ProductTestApp(
        user: staffWithout({
          AppPermissions.stockIn,
          AppPermissions.stockOut,
          AppPermissions.adjustStock,
          AppPermissions.addProducts,
          AppPermissions.editProducts,
          AppPermissions.deleteProducts,
          AppPermissions.bulkEdit,
        }),
      );
      await app.pump(tester, const ProductListScreen());
      expect(find.byTooltip('Add products'), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
      expect(find.text('±'), findsNothing);
      await tester.longPress(find.text('Masala Chai 250g'));
      await tester.pumpAndSettle();
      expect(find.text('Change prices'), findsNothing);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Delete'), findsNothing);
      expect(find.text('Add to favourites'), findsOneWidget);
    });

    testWidgets('a swipe only does what the role allows', (tester) async {
      final app = ProductTestApp(user: staffWithout({AppPermissions.stockOut}));
      await app.pump(tester, const ProductListScreen());
      final row = tester.widget<Dismissible>(find.byType(Dismissible).first);
      expect(row.direction, DismissDirection.startToEnd);
    });

    testWidgets('a word that finds nothing can be added at once', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen());
      await tester.enterText(
        find.byKey(const Key('product-search')),
        'zzz hammer',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Nothing called "zzz hammer"'), findsOneWidget);
      await tester.tap(find.text('Add it'));
      await tester.pumpAndSettle();
      final (route, extra) = app.opened.single;
      expect(route, AppRoutes.addProduct);
      expect((extra! as ProductModel).name, 'zzz hammer');
      expect((extra as ProductModel).id, isEmpty);
    });

    testWidgets('an unknown barcode is handed to the form as a barcode', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen());
      await tester.enterText(
        find.byKey(const Key('product-search')),
        '8909999999999',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('No product has this code'), findsOneWidget);
      await tester.tap(find.text('Add it'));
      await tester.pumpAndSettle();
      expect(app.opened.single, (AppRoutes.addProduct, '8909999999999'));
    });
  });

  group('sorting', () {
    StockTransactionModel out(String id, int n) => StockTransactionModel(
      id: '$id$n',
      productId: id,
      type: TransactionType.stockOut,
      quantity: n,
      userId: 'u',
      date: DateTime.now().subtract(const Duration(days: 2)),
    );

    Future<void> bySales(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Change the order'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sells most'));
      await tester.pump();
    }

    testWidgets('by what sells most', (tester) async {
      final app = ProductTestApp(
        history: [out('coffee', 9), out('chai', 4), out('coffee', 3)],
      );
      await app.pump(tester, const ProductListScreen());
      await bySales(tester);
      await tester.pumpAndSettle();
      expect(_shown(tester).take(2), ['coffee', 'chai']);
    });

    testWidgets('by what sells most, also of what loads later', (tester) async {
      final app = ProductTestApp(
        products: _SlowProducts(
          [shopProduct('chai', 'Chai'), shopProduct('salt', 'Salt')],
          rest: [shopProduct('milk', 'Milk')],
        ),
        history: [out('chai', 4), out('milk', 30)],
      );
      await app.pump(tester, const ProductListScreen());
      await bySales(tester);
      expect(_shown(tester), ['chai', 'salt']);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(_shown(tester), ['milk', 'chai', 'salt']);
    });

    test('every order is steady and complete', () {
      final products = TestProducts(shopProducts());
      for (final by in [
        ProductSort.stockLow,
        ProductSort.stockHigh,
        ProductSort.priceLow,
        ProductSort.priceHigh,
        ProductSort.newest,
        ProductSort.sellsMost,
        ProductSort.name,
      ]) {
        products.sortProducts(by);
        expect(products.products, hasLength(5), reason: by);
        expect(products.sortBy, by);
      }
      products.sortProducts(ProductSort.stockLow);
      // By what can be sold, with names deciding between equals.
      expect(products.products.take(3).map((p) => p.id), [
        'held',
        'mango',
        'coffee',
      ]);
    });

    test('a search finds all of them, also past 150', () async {
      final products = TestProducts([
        for (var i = 0; i < 400; i++)
          shopProduct('$i', 'Tea no $i', brand: i == 399 ? 'Tata' : 'Other'),
      ]);
      await products.search('tea');
      expect(products.products, hasLength(400));
      products.filterByCompany('Tata');
      expect(products.products.single.id, '399');
    });

    test('clearing the filters keeps the order that was chosen', () {
      final products = TestProducts(shopProducts())
        ..sortProducts(ProductSort.priceHigh)
        ..filterByCategory('bev')
        ..clearFilters();
      expect(products.sortBy, ProductSort.priceHigh);
      expect(products.products.first.id, 'long');
    });
  });

  group('picking many on a phone', () {
    testWidgets('begins beside the number, and the ticks add up', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen());
      final n = app.products.products.length;
      await tester.tap(find.byKey(const Key('pick-many')));
      await tester.pumpAndSettle();
      expect(find.text('Tap to pick'), findsOneWidget);
      expect(find.text('Pick all $n'), findsOneWidget);
      // Nothing to do yet with none of them.
      await tester.tap(find.text('Change prices'));
      await tester.pumpAndSettle();
      expect(app.opened, isEmpty);

      // The search is still there, and what was ticked stays ticked.
      await tester.enterText(find.byKey(const Key('product-search')), 'chai');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(find.text('Pick these 1'), findsOneWidget);
      await tester.tap(find.text('Masala Chai 250g'));
      await tester.enterText(find.byKey(const Key('product-search')), 'coffee');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('pick-all')));
      await tester.pumpAndSettle();
      expect(find.text('2 picked'), findsOneWidget);
      expect(find.text('Untick these 1'), findsOneWidget);
      await tester.tap(find.text('Change prices'));
      await tester.pumpAndSettle();
      expect(app.opened.single.$1, AppRoutes.changePrices);
      expect(app.opened.single.$2, {'chai', 'coffee'});

      // Back without a change: the ticks are still there.
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.text('2 picked'), findsOneWidget);
      // After a change they have done their work.
      await tester.tap(find.text('Change prices'));
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(find.byType(Navigator).first).pop(true);
      await tester.pumpAndSettle();
      expect(find.text('Products'), findsOneWidget);
    });

    testWidgets(
      'a long press begins with that one, and More does more with it',
      (tester) async {
        final app = ProductTestApp();
        await app.pump(tester, const ProductListScreen());
        await tester.longPress(find.text('Masala Chai 250g'));
        await tester.pumpAndSettle();
        expect(find.text('1 picked'), findsOneWidget);
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();
        expect(find.text('Change together'), findsOneWidget);
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(app.opened.single.$1, AppRoutes.editProduct);
        expect((app.opened.single.$2! as ProductModel).id, 'chai');
      },
    );

    testWidgets('back lets go of the ticks, not of the page, and gives them '
        'back', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen());
      await tester.tap(find.byKey(const Key('pick-many')));
      await tester.pumpAndSettle();
      final some = app.products.products.take(3).toList();
      for (final p in some) {
        await tester.tap(find.text(p.name));
      }
      await tester.pumpAndSettle();
      expect(find.text('3 picked'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Products'), findsOneWidget);
      expect(find.byType(ProductListScreen), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('3 picked'), findsOneWidget);
    });

    testWidgets('a part of the list is not called all', (tester) async {
      final products = _Part(shopProducts());
      final app = ProductTestApp(products: products);
      await app.pump(tester, const ProductListScreen());
      expect(
        find.textContaining('of your products are here. The internet was slow'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('pick-many')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pick-all')), findsNothing);
      await tester.tap(find.text('Load the rest'));
      await tester.pumpAndSettle();
      expect(products.asked, isTrue);
      expect(find.byKey(const Key('pick-all')), findsOneWidget);
    });

    testWidgets('shows only what the role allows', (tester) async {
      await ProductTestApp(
        user: staffWithout({
          AppPermissions.editProducts,
          AppPermissions.bulkEdit,
        }),
      ).pump(tester, const ProductListScreen());
      await tester.longPress(find.text('Masala Chai 250g'));
      await tester.pumpAndSettle();
      expect(find.text('Change prices'), findsNothing);
      expect(find.text('Labels'), findsOneWidget);
    });
  });

  testWidgets('clearing the filters keeps the search', (tester) async {
    final app = ProductTestApp();
    await app.pump(tester, const ProductListScreen());
    await tester.enterText(find.byKey(const Key('product-search')), 'chai');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['chai']);
    app.products.filterByCompany('Acme');
    await tester.pumpAndSettle();
    expect(find.text('Nothing called "chai"'), findsOneWidget);
    await tester.tap(find.byTooltip('More filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 1 product'));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['chai']);
  });

  group('on a laptop', () {
    testWidgets('a table with prices and what is earned', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen(), size: _laptop);
      expect(_tabled(tester), ['long', 'coffee', 'held', 'mango', 'chai']);
      expect(find.text('You sell at'), findsOneWidget);
      expect(find.text('You buy at'), findsOneWidget);
      expect(find.text('₹45'), findsOneWidget, reason: '140 less 95');
    });

    testWidgets('a helper does not see what is paid or earned', (tester) async {
      final app = ProductTestApp(
        user: staffWithout({
          AppPermissions.editProducts,
          AppPermissions.viewReports,
          AppPermissions.viewCosts,
        }),
      );
      await app.pump(tester, const ProductListScreen(), size: _laptop);
      expect(find.text('You sell at'), findsOneWidget);
      expect(find.text('You buy at'), findsNothing);
      expect(find.text('You earn'), findsNothing);
      await tester.tap(find.text('Masala Chai 250g'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('page-chai')), findsOneWidget);
      expect(find.text('You buy at'), findsNothing);
      expect(find.text('₹95'), findsNothing);
      expect(find.text('₹45'), findsNothing);
    });

    testWidgets('headings sort, and turn round', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen(), size: _laptop);
      await tester.tap(find.text('You sell at'));
      await tester.pumpAndSettle();
      expect(_tabled(tester).first, 'long');
      await tester.tap(find.text('You sell at'));
      await tester.pumpAndSettle();
      expect(_tabled(tester).first, 'mango');
    });

    testWidgets('a product opens beside the list, and keys move on', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen(), size: _laptop);
      await tester.tap(find.text('Filter Coffee 500g'));
      await tester.pumpAndSettle();
      expect(app.opened, isEmpty, reason: 'the list stays where it was');
      expect(find.byKey(const ValueKey('page-coffee')), findsOneWidget);
      expect(_tabled(tester), hasLength(5));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('page-held')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('page-held')), findsNothing);
    });

    testWidgets('a narrower window opens a page of its own', (tester) async {
      final app = ProductTestApp();
      await app.pump(
        tester,
        const ProductListScreen(),
        size: const Size(940, 800),
      );
      expect(_tabled(tester), hasLength(5));
      await tester.tap(find.text('Filter Coffee 500g'));
      await tester.pumpAndSettle();
      expect(app.opened.single.$1, AppRoutes.productDetail);
    });
  });

  group('picking many', () {
    testWidgets('hands the picked ones to Change prices', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen(), size: _laptop);
      await tester.tap(find.bySemanticsLabel('Pick Masala Chai 250g'));
      await tester.tap(find.bySemanticsLabel('Pick mango Drink 1L'));
      await tester.pumpAndSettle();
      expect(find.text('2 picked'), findsOneWidget);
      await tester.tap(find.text('Change prices'));
      await tester.pumpAndSettle();
      expect(app.opened.single.$1, AppRoutes.changePrices);
      expect(app.opened.single.$2, {'chai', 'mango'});
    });

    testWidgets('in a table the ticks add up, over any search', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen(), size: _laptop);
      await tester.tap(find.bySemanticsLabel('Pick Masala Chai 250g'));
      await tester.pumpAndSettle();
      expect(find.text('1 picked'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('product-search')), 'coffee');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('pick-all')));
      await tester.pumpAndSettle();
      expect(find.text('2 picked'), findsOneWidget);
      // Behind the dots where the head of the page has no room for it.
      if (find.text('Change together').evaluate().isEmpty) {
        await tester.tap(find.byTooltip('More for these'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Change together'));
      await tester.pumpAndSettle();
      expect(app.opened.single.$1, AppRoutes.bulkEdit);
      expect(app.opened.single.$2, {'chai', 'coffee'});
    });

    testWidgets('with Shift, all from one tick to the next', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen(), size: _laptop);
      final shown = app.products.products;
      await tester.tap(find.bySemanticsLabel('Pick ${shown[1].name}'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.bySemanticsLabel('Pick ${shown[4].name}'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('4 picked'), findsOneWidget);
      // The last box emptied ends it: they are always there in a table.
      for (final p in shown.sublist(1, 5)) {
        await tester.tap(find.bySemanticsLabel('Pick ${p.name}'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Products'), findsOneWidget);
    });
  });

  group('fix your list', () {
    testWidgets('says the most important thing, and can be put away', (
      tester,
    ) async {
      final app = ProductTestApp(
        items: [
          ...shopProducts(),
          shopProduct('none', 'No Price Yet', price: 0),
          shopProduct('loss', 'Sold At A Loss', price: 50, cost: 60),
        ],
      );
      await app.pump(tester, const ProductListScreen());
      expect(
        find.text('1 product sells for less than you paid'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Not now'));
      await tester.pumpAndSettle();
      expect(find.byType(TidyCard), findsNothing);
    });

    testWidgets('goes when somebody had a look', (tester) async {
      final app = ProductTestApp(
        items: [shopProduct('none', 'No Price Yet', price: 0)],
      );
      await app.pump(tester, const ProductListScreen());
      await tester.tap(find.text('1 product has no price'));
      await tester.pumpAndSettle();
      expect(app.opened.single.$1, AppRoutes.productTidy);
      expect(find.byType(TidyCard, skipOffstage: false), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.byType(TidyCard), findsNothing);
    });

    testWidgets('is not shown when there is nothing to fix', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const ProductListScreen());
      expect(find.byType(TidyCard), findsNothing);
    });

    testWidgets('is not shown to somebody who cannot fix it', (tester) async {
      final app = ProductTestApp(
        items: [shopProduct('none', 'No Price Yet', price: 0)],
        user: staffWithout({AppPermissions.editProducts}),
      );
      await app.pump(tester, const ProductListScreen());
      expect(find.byType(TidyCard), findsNothing);
      expect(find.text('No price'), findsOneWidget);
    });
  });
}
