import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/products/add_edit_product_screen.dart';
import 'package:stock_management/screens/products/product_detail_screen.dart';
import 'package:stock_management/screens/products/product_tidy_screen.dart';
import 'package:stock_management/screens/products/widgets/price_sheet.dart';
import 'package:stock_management/screens/products/widgets/quick_stock_sheet.dart';
import 'package:stock_management/widgets/barcode_view.dart';

import '../../helpers/firebase_test_setup.dart';
import 'package:stock_management/widgets/animations.dart';
import 'product_test_app.dart';

ProductModel _of(ProductTestApp app, String id) =>
    app.products.productById(id)!;

/// Long enough for sheets and messages, short enough that "Undo" stays.
Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<ProductTestApp> _sheet(
  WidgetTester tester,
  String id, {
  QuickStockMode? mode,
  List<String> places = const ['Main'],
  Set<String> without = const {},
}) async {
  final app = ProductTestApp(places: places, user: staffWithout(without));
  await app.pump(
    tester,
    Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showQuickStock(context, _of(app, id), mode: mode),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return app;
}

Finder _field(String key) => find.byKey(Key(key));

String _text(WidgetTester tester, String key) => tester
    .widget<EditableText>(
      find.descendant(of: _field(key), matching: find.byType(EditableText)),
    )
    .controller
    .text;

void main() {
  setUpAll(setupFirebaseForTests);

  group('changing stock', () {
    testWidgets('adds what was tapped together, and takes it back', (
      tester,
    ) async {
      final app = await _sheet(tester, 'coffee');
      await tester.tap(find.text('+10'));
      await tester.pump();
      expect(find.text('Add 11 pcs'), findsOneWidget);
      expect(find.text('17 pcs after'), findsOneWidget);
      await tester.tap(_field('quick-stock-save'));
      await _wait(tester);
      expect(app.stock.calls, ['in coffee 11 Main']);
      expect(find.text('Added 11 pcs to Filter Coffee 500g'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await _wait(tester);
      expect(app.stock.calls.last, 'out coffee 11 Main');
      await tester.pumpAndSettle(const Duration(seconds: 6));
    });

    testWidgets('cannot take out more than is free', (tester) async {
      final app = await _sheet(tester, 'coffee', mode: QuickStockMode.went);
      await tester.enterText(_field('quick-stock-count'), '7');
      await tester.pumpAndSettle();
      expect(find.text('Only 6 pcs free.'), findsOneWidget);
      await tester.tap(_field('quick-stock-save'));
      await tester.pumpAndSettle();
      expect(app.stock.calls, isEmpty);
    });

    testWidgets('what is kept aside cannot be taken', (tester) async {
      await _sheet(tester, 'held', mode: QuickStockMode.went);
      expect(
        tester.widget<ShimmerButton>(_field('quick-stock-save')).onPressed,
        isNull,
      );
    });

    testWidgets('a count sends the number counted, not the difference', (
      tester,
    ) async {
      final app = await _sheet(tester, 'coffee', mode: QuickStockMode.counted);
      expect(find.text('Same as now'), findsOneWidget);
      await tester.enterText(_field('quick-stock-count'), '4');
      await tester.pumpAndSettle();
      await tester.tap(_field('quick-stock-save'));
      await _wait(tester);
      expect(app.stock.calls, ['count coffee 4 Main']);
      await tester.tap(find.text('Undo'));
      await _wait(tester);
      expect(app.stock.calls.last, 'count coffee by 2 Main');
      await tester.pumpAndSettle(const Duration(seconds: 6));
    });

    testWidgets('asks where only when there is a choice', (tester) async {
      final app = await _sheet(tester, 'coffee', places: ['Main', 'Godown']);
      expect(find.text('Main · 6'), findsOneWidget);
      await tester.tap(find.text('Godown · 0'));
      await tester.pumpAndSettle();
      await tester.tap(_field('quick-stock-save'));
      await _wait(tester);
      expect(app.stock.calls, ['in coffee 1 Godown']);
      await tester.pumpAndSettle(const Duration(seconds: 6));
    });

    testWidgets('shows only what the role allows', (tester) async {
      await _sheet(
        tester,
        'coffee',
        without: {AppPermissions.stockOut, AppPermissions.adjustStock},
      );
      expect(find.text('Went out'), findsNothing);
      expect(find.text('Count'), findsNothing);
      expect(find.text('Add 1 pcs'), findsOneWidget);
    });

    testWidgets('says why when it could not be saved', (tester) async {
      final app = await _sheet(tester, 'coffee');
      app.stock.failWith = 'No internet';
      await tester.tap(_field('quick-stock-save'));
      await tester.pumpAndSettle();
      expect(find.text('No internet'), findsOneWidget);
      expect(_field('quick-stock-save'), findsOneWidget);
    });

    testWidgets('holding the button keeps counting', (tester) async {
      await _sheet(tester, 'coffee');
      final hold = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.add_rounded).last),
      );
      await tester.pump(const Duration(seconds: 2));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await hold.up();
      await tester.pumpAndSettle();
      final count = int.parse(_text(tester, 'quick-stock-count'));
      expect(count, greaterThan(10));
      await tester.pump(const Duration(seconds: 1));
      expect(int.parse(_text(tester, 'quick-stock-count')), count);
    });
  });

  group('the page of a product', () {
    StockTransactionModel move(
      TransactionType type,
      int quantity, {
      int? delta,
      int daysAgo = 1,
    }) => StockTransactionModel(
      id: '$type$quantity$daysAgo',
      productId: 'chai',
      type: type,
      quantity: quantity,
      quantityDelta: delta,
      userId: 'u',
      date: DateTime.now().subtract(Duration(days: daysAgo)),
    );

    testWidgets('a correction upwards shows a plus', (tester) async {
      final app = ProductTestApp(
        history: [
          move(TransactionType.adjustment, 5, delta: 5),
          move(TransactionType.adjustment, 3, delta: -3, daysAgo: 2),
          move(TransactionType.stockOut, 30, daysAgo: 3),
          move(TransactionType.transfer, 8, daysAgo: 4),
        ],
      );
      await app.pump(
        tester,
        ProductDetailScreen(product: _of(app, 'chai')),
        size: const Size(390, 3000),
      );
      expect(find.text('+5 pcs'), findsOneWidget);
      expect(find.text('−3 pcs'), findsOneWidget);
      expect(find.text('−30 pcs'), findsOneWidget);
      expect(find.text('8 pcs'), findsOneWidget);
    });

    testWidgets('loads its history once, whatever else changes', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, ProductDetailScreen(product: _of(app, 'chai')));
      app.products.replace(_of(app, 'mango').copyWith(name: 'Changed'));
      await tester.pumpAndSettle();
      app.products.replace(_of(app, 'chai').copyWith(sellingPrice: 150));
      await tester.pumpAndSettle();
      expect(find.text('₹150'), findsOneWidget);
      expect(app.stock.streams, 1);
    });

    testWidgets('draws the bars of the code it shows', (tester) async {
      final app = ProductTestApp(
        items: [shopProduct('b', 'With Code', barcode: '4006381333931')],
      );
      await app.pump(
        tester,
        ProductDetailScreen(product: _of(app, 'b')),
        size: const Size(390, 3000),
      );
      final paint = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((c) => c.painter)
          .whereType<BarcodePainter>()
          .single;
      expect(paint.code, '4006381333931');
      expect(paint.barcode.name, 'EAN 13');
    });

    // Nobody taps a button to read that the page behind it is closed.
    testWidgets('has no button for what is switched off in super admin', (
      tester,
    ) async {
      addTearDown(() => PlanCatalog.offFeatures = const {});
      Future<Set<String>> shown(Set<String> off) async {
        PlanCatalog.offFeatures = off;
        await tester.pumpWidget(const SizedBox.shrink());
        final app = ProductTestApp();
        await app.pump(tester, ProductDetailScreen(product: _of(app, 'chai')));
        final words = {
          if (find.byKey(const Key('page-stock-in')).evaluate().isNotEmpty)
            'came',
          if (find.byKey(const Key('page-stock-out')).evaluate().isNotEmpty)
            'went',
        };
        final more = find.byTooltip('More stock work');
        if (more.evaluate().isEmpty) return words;
        await tester.tap(more);
        await tester.pumpAndSettle();
        const all = [
          'Count and correct',
          'Send to another place',
          'Damaged or lost',
          'Keep for someone',
        ];
        words.addAll(all.where((w) => find.text(w).evaluate().isNotEmpty));
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        return words;
      }

      const everything = {
        'came',
        'went',
        'Count and correct',
        'Send to another place',
        'Damaged or lost',
        'Keep for someone',
      };
      expect(await shown(const {}), everything);
      expect(
        await shown({'damage', 'transfer'}),
        {...everything}
          ..removeAll(['Damaged or lost', 'Send to another place']),
      );
      expect(
        await shown({'stockIn', 'adjust', 'hold'}),
        {...everything}
          ..removeAll(['came', 'Count and correct', 'Keep for someone']),
      );
    });

    testWidgets('a delete that failed says so and stays', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, ProductDetailScreen(product: _of(app, 'chai')));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Make a copy'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('You still have 40 pcs'), findsOneWidget);
      app.products.failWith = 'No internet';
      await tester.tap(find.text('Delete').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('No internet'), findsOneWidget);
      expect(find.text('Masala Chai 250g'), findsOneWidget);
    });

    testWidgets('edit, copy and delete are three different rights', (
      tester,
    ) async {
      final app = ProductTestApp(
        user: staffWithout({
          AppPermissions.editProducts,
          AppPermissions.addProducts,
        }),
      );
      await app.pump(tester, ProductDetailScreen(product: _of(app, 'chai')));
      expect(find.byTooltip('Edit'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Make a copy'), findsNothing);
      expect(find.text('Change price'), findsNothing);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('a copy has no stock and no barcode', (tester) async {
      final app = ProductTestApp(
        items: [shopProduct('b', 'With Code', barcode: '4006381333931')],
      );
      await app.pump(tester, ProductDetailScreen(product: _of(app, 'b')));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make a copy'));
      await tester.pumpAndSettle();
      final copy = app.opened.single.$2! as ProductModel;
      expect(copy.id, isEmpty);
      expect(copy.quantity, 0);
      expect(copy.barcode, isEmpty);
      expect(copy.sellingPrice, 100);
    });
  });

  group('adding a product', () {
    testWidgets('name, price and stock are enough', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const AddEditProductScreen());
      await tester.enterText(find.byType(TextFormField).first, 'Zeta Nine');
      await tester.enterText(_field('form-price'), '60');
      await tester.enterText(_field('form-cost'), '45');
      await tester.enterText(_field('form-count'), '24');
      await tester.pumpAndSettle();
      expect(find.textContaining('You earn ₹15'), findsOneWidget);
      await tester.tap(_field('form-save'));
      await tester.pump(const Duration(milliseconds: 300));
      final (saved, withStock) = app.products.created.single;
      expect(saved.name, 'Zeta Nine');
      expect(saved.sellingPrice, 60);
      expect(saved.locationQuantities, {'Main': 24});
      expect(saved.quantity, 24);
      expect(withStock, isTrue);
      expect(saved.barcode, isEmpty, reason: 'none is made unless asked');
      expect(saved.categoryId, isEmpty, reason: 'not a must any more');
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });

    testWidgets('fills in its guess for the category, and says so', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const AddEditProductScreen());
      await tester.enterText(find.byType(TextFormField).first, 'Lemon Chai');
      await tester.pumpAndSettle();
      expect(find.text('My guess. Tap to change it'), findsOneWidget);
      await tester.tap(_field('form-save'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(app.products.created.single.$1.categoryName, 'Beverages');
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });

    testWidgets('shows what looks the same before it is added twice', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const AddEditProductScreen());
      await tester.enterText(
        find.byType(TextFormField).first,
        'masala chai 500g',
      );
      await tester.pumpAndSettle();
      expect(find.text('Already in your list?'), findsOneWidget);
      await tester.tap(find.text('Masala Chai 250g'));
      await tester.pumpAndSettle();
      expect(app.opened.single.$1, AppRoutes.productDetail);
    });

    testWidgets('never files the next product under the last category', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const AddEditProductScreen());
      final name = find.byType(TextFormField).first;
      await tester.enterText(name, 'Lemon Chai');
      await tester.enterText(_field('form-price'), '60');
      await tester.pumpAndSettle();
      await tester.tap(_field('form-save-next'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(_text(tester, 'form-price'), isEmpty);
      expect(find.text('Beverages'), findsNothing);
      await tester.enterText(name, 'Marie Biscuit');
      await tester.pump();
      expect(find.text('Snacks'), findsOneWidget);
      await tester.enterText(name, 'Something Unknown');
      await tester.pump();
      await tester.tap(_field('form-save-next'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        [for (final (p, _) in app.products.created) p.categoryName],
        ['Beverages', ''],
      );
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('a category that was chosen is left alone', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const AddEditProductScreen());
      final name = find.byType(TextFormField).first;
      await tester.enterText(name, 'Lemon');
      await tester.pump();
      await tester.tap(_field('form-category'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Snacks'));
      await tester.pumpAndSettle();
      await tester.enterText(name, 'Lemon Chai');
      await tester.pumpAndSettle();
      expect(find.text('My guess. Tap to change it'), findsNothing);
      expect(find.text('Snacks'), findsOneWidget);
    });

    testWidgets('the one just added is not called a repeat of itself', (
      tester,
    ) async {
      final app = ProductTestApp(items: []);
      await app.pump(tester, const AddEditProductScreen());
      expect(find.text('Many products?'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Lemon Chai');
      await tester.pump();
      await tester.tap(_field('form-save-next'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Your first product!'), findsOneWidget);
      expect(find.text('Many products?'), findsNothing);
      await tester.enterText(find.byType(TextFormField).first, 'Green Soap');
      await tester.pump();
      await tester.tap(_field('form-save'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Already in your list?'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('quick work leaves one message, not a line of them', (
      tester,
    ) async {
      final app = ProductTestApp();
      await app.pump(tester, const AddEditProductScreen());
      for (final name in ['Zeta One', 'Yark Two', 'Quil Three']) {
        await tester.enterText(find.byType(TextFormField).first, name);
        await tester.pump();
        await tester.tap(_field('form-save-next'));
        await tester.pump(const Duration(milliseconds: 600));
      }
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('Quil Three added'), findsOneWidget);
      expect(find.textContaining('Zeta One added'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('the earnings line has its own place for a screen reader', (
      tester,
    ) async {
      // On the web a new line next to the price boxes threw the cursor out of
      // them, and 543 was saved as 5.
      final handle = tester.ensureSemantics();
      final app = ProductTestApp();
      await app.pump(tester, const AddEditProductScreen());
      await tester.enterText(find.byType(TextFormField).first, 'Zeta Nine');
      await tester.enterText(_field('form-price'), '1000');
      await tester.enterText(_field('form-cost'), '5');
      await tester.pumpAndSettle();
      final line = tester.getSemantics(find.textContaining('You earn'));
      final box = tester.getSemantics(
        find.descendant(
          of: _field('form-cost'),
          matching: find.byType(EditableText),
        ),
      );
      expect(line.parent, isNotNull);
      expect(
        line.parent!.id,
        isNot(box.parent!.id),
        reason: 'side by side, the line pushes the box out of the page',
      );
      handle.dispose();
    });

    testWidgets('leaving an untouched form asks nothing', (tester) async {
      final app = ProductTestApp();
      await app.pump(tester, const Scaffold(body: Text('home')));
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const AddEditProductScreen()),
      );
      await tester.pumpAndSettle();
      await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsNothing);
      expect(find.text('home'), findsOneWidget);

      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const AddEditProductScreen()),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Something');
      await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
    });

    testWidgets('a barcode somebody else has is not saved in silence', (
      tester,
    ) async {
      final app = ProductTestApp(
        items: [shopProduct('b', 'With Code', barcode: '4006381333931')],
      );
      await app.pump(
        tester,
        const AddEditProductScreen(initialBarcode: '4006381333931'),
      );
      await tester.enterText(find.byType(TextFormField).first, 'Another One');
      await tester.tap(_field('form-save'));
      await tester.pumpAndSettle();
      expect(find.text('Barcode already used'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(app.products.created, isEmpty);
    });

    testWidgets('makes a barcode only when asked', (tester) async {
      final app = ProductTestApp();
      await app.pump(
        tester,
        const AddEditProductScreen(),
        size: const Size(390, 2000),
      );
      await tester.tap(_field('form-more'));
      await tester.pumpAndSettle();
      expect(_text(tester, 'form-barcode'), isEmpty);
      await tester.tap(_field('form-make-barcode'));
      await tester.pumpAndSettle();
      expect(_text(tester, 'form-barcode'), startsWith('2'));
      expect(_text(tester, 'form-barcode'), hasLength(13));
      expect(app.products.created, isEmpty);
    });

    testWidgets('warns above MRP', (tester) async {
      final app = ProductTestApp();
      await app.pump(
        tester,
        const AddEditProductScreen(),
        size: const Size(1280, 1400),
      );
      await tester.enterText(_field('form-price'), '50');
      await tester.enterText(_field('form-mrp'), '45');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This is more than the MRP of ₹45'),
        findsOneWidget,
      );
    });

    testWidgets('a price of a sixth of a paisa stays what it is', (
      tester,
    ) async {
      // ₹100 for a box of 12, shown as 8.33. Only the name is changed.
      final product = shopProduct('bis', 'Biscuits', price: 100 / 12, cost: 7);
      final app = ProductTestApp(items: [product]);
      await app.pump(
        tester,
        AddEditProductScreen(product: product),
        size: const Size(500, 2400),
      );
      await tester.enterText(find.byType(TextFormField).first, 'Biscuits 100g');
      await tester.tap(find.text('Save'));
      await _wait(tester);
      expect(app.products.updated.single.name, 'Biscuits 100g');
      expect(app.products.updated.single.sellingPrice, 100 / 12);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('what was paid is not shown to everybody', (tester) async {
      final product = shopProduct('bis', 'Biscuits', price: 40, cost: 61);
      for (final (user, shown) in [
        (null, findsOneWidget),
        (staffWithout({AppPermissions.viewCosts}), findsNothing),
      ]) {
        final app = ProductTestApp(items: [product], user: user);
        await app.pump(
          tester,
          AddEditProductScreen(product: product),
          size: const Size(500, 2400),
        );
        expect(find.byKey(const Key('form-cost')), shown);
        await app.pump(
          tester,
          Material(child: PriceSheet(product: product)),
          size: const Size(500, 1200),
        );
        expect(find.byKey(const Key('price-cost')), shown);
        await tester.tap(find.byKey(const Key('price-save')));
        await _wait(tester);
        // Nor does it get lost on the way.
        expect(app.products.updated.single.costPrice, 61);
        await app.pump(tester, const ProductTidyScreen());
        expect(find.textContaining('less than you paid'), shown);
        expect(find.textContaining('₹61'), shown);
      }
    });

    testWidgets('editing changes only what was changed', (tester) async {
      final app = ProductTestApp();
      await app.pump(
        tester,
        AddEditProductScreen(product: _of(app, 'chai')),
        size: const Size(390, 2400),
      );
      expect(_text(tester, 'form-price'), '140', reason: 'not 140.0');
      expect(_field('form-count'), findsNothing);
      await tester.enterText(_field('form-price'), '150');
      await tester.tap(_field('form-save'));
      await tester.pump(const Duration(milliseconds: 300));
      final saved = app.products.updated.single;
      expect(saved.sellingPrice, 150);
      expect(saved.costPrice, 95);
      expect(saved.quantity, 40);
      expect(saved.categoryId, 'bev');
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });
  });

  group('fixing the list one by one', () {
    testWidgets('asks one thing at a time and ends with a cheer', (
      tester,
    ) async {
      final app = ProductTestApp(
        items: [
          shopProduct('a', 'Alpha Tea', price: 0, cost: 50),
          shopProduct('b', 'Beta Chips', category: ''),
        ],
      );
      await app.pump(tester, const ProductTidyScreen());
      expect(find.text('What do you sell it for?'), findsOneWidget);
      expect(find.text('2 to go'), findsOneWidget);
      // Nothing written yet: says so instead of saving a nought.
      await tester.tap(_field('tidy-save'));
      await tester.pumpAndSettle();
      expect(app.products.updated, isEmpty);
      await tester.tap(find.text('₹60'));
      await tester.pumpAndSettle();
      await tester.tap(_field('tidy-save'));
      await tester.pumpAndSettle();
      expect(app.products.updated.single.sellingPrice, 60);

      expect(find.text('What kind of product is it?'), findsOneWidget);
      expect(find.text('1 fixed · 1 to go'), findsOneWidget);
      await tester.tap(find.text('Snacks'));
      await tester.pumpAndSettle();
      expect(app.products.updated.last.categoryName, 'Snacks');
      expect(find.text('Your list is perfect'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets('a skipped one can be done later', (tester) async {
      final app = ProductTestApp(
        items: [shopProduct('a', 'Alpha Tea', price: 0)],
      );
      await app.pump(tester, const ProductTidyScreen());
      await tester.tap(_field('tidy-skip'));
      await tester.pumpAndSettle();
      expect(find.text('That is all for now'), findsOneWidget);
      await tester.tap(find.text('Go through the skipped ones'));
      await tester.pumpAndSettle();
      expect(find.text('What do you sell it for?'), findsOneWidget);
    });
  });
}
