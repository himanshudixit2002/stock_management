import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/price_history_model.dart';
import 'package:stock_management/services/change_book.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/screens/products/what_changed_screen.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/record_card.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'product_test_app.dart';

/// A shop in which somebody raised two prices, moved one product to another
/// kind, changed a buying price for two, and deleted something.
Future<ProductTestApp> _shop({Set<String> without = const {}}) async {
  final app = ProductTestApp(
    user: without.isEmpty ? null : staffWithout(without),
  );
  await app.store();
  final book = ChangeBook(companyId: 'c1', firestore: app.db);
  Future<void> change(
    String kind,
    String title,
    List<String> ids,
    Map<String, Object?> Function(Map<String, dynamic> now) next,
  ) async {
    await book.change(
      kind: kind,
      title: title,
      productIds: ids,
      next: (_, now) => next(now),
      userId: 'u2',
      userName: 'Ramesh',
    );
  }

  await change(ChangeKind.prices, 'Beverages up 10%', [
    'chai',
    'coffee',
  ], (now) => {'sellingPrice': (now['sellingPrice'] as num) * 1.1});
  await change(ChangeKind.together, 'Snacks', [
    'mango',
  ], (_) => {'categoryId': 'snk', 'categoryName': 'Snacks'});
  await change(ChangeKind.costs, 'Buying prices up 4%', [
    'chai',
    'coffee',
  ], (now) => {'costPrice': 99.5});
  await DatabaseService.on(
    app.db,
    companyId: 'c1',
  ).deleteProduct('held', userId: 'u2', userName: 'Ramesh');
  await app
      .col('priceHistory')
      .add(
        PriceHistoryModel(
          id: '',
          productId: 'long',
          productName: 'Long',
          field: 'mrp',
          oldValue: 10,
          newValue: 12,
          changedBy: 'u2',
          changedByName: 'Sunita',
          timestamp: DateTime.now(),
        ).toMap(),
      );
  // The list on the screen is as fresh as the database.
  app.products.debugLoad([
    for (final p in app.products.analyticsProducts)
      if (p.id != 'held') p,
  ]);
  await app.products.refreshProductsByIds(['chai', 'coffee', 'mango']);
  return app;
}

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The button of the change called [title].
Finder _back(String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(RecordCard)),
  matching: find.text('Put back'),
);

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  testWidgets('one line for a change of many, and the way back', (
    tester,
  ) async {
    final app = await _shop();
    await app.pump(
      tester,
      const WhatChangedScreen(),
      size: const Size(390, 1800),
    );
    expect(find.text('Beverages up 10%'), findsOneWidget);
    expect(find.textContaining('2 products, today'), findsNWidgets(2));
    expect(find.textContaining('by Ramesh'), findsNWidgets(4));
    expect(
      find.textContaining(
        'Masala Chai 250g: ₹140 → ₹154, Filter Coffee 500g: ₹299 → ₹328.90',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Category Beverages → Snacks'), findsOneWidget);
    expect(find.textContaining('Deleted, today'), findsOneWidget);
    // Prices that belong to a change of many do not stand below once more.
    expect(find.text('MRP, by Sunita'), findsOneWidget);
    expect(find.text('₹10 → ₹12'), findsOneWidget);

    // Somebody set one of the two anew since: that one stays.
    await app.col('products').doc('coffee').update({'sellingPrice': 350.0});
    await tester.tap(_back('Beverages up 10%'));
    await _wait(tester);
    expect((await app.stored('chai'))['sellingPrice'], 140);
    expect((await app.stored('coffee'))['sellingPrice'], 350);
    expect(
      find.text(
        'It is as it was before. 1 was changed again since, and stays.',
      ),
      findsOneWidget,
    );
    expect(app.products.productById('chai')!.sellingPrice, 140);
    expect(find.text('Put back already'), findsOneWidget);
    expect(find.text('Put back: Beverages up 10%'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a deleted product comes back as the same one', (tester) async {
    final app = await _shop();
    await app.pump(
      tester,
      const WhatChangedScreen(),
      size: const Size(390, 1800),
    );
    expect((await app.col('products').doc('held').get()).exists, isFalse);
    await tester.tap(_back('Kept Aside Cola'));
    await _wait(tester);
    final back = await app.stored('held');
    expect(back['quantity'], 30);
    expect(back['heldQuantity'], 30);
    expect(app.products.productById('held')!.name, 'Kept Aside Cola');
    expect(find.text('Kept Aside Cola is back.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('every product of a change can be looked at', (tester) async {
    final app = await _shop();
    await app.col('products').doc('coffee').update({'sellingPrice': 350.0});
    await app.products.refreshProductsByIds(['coffee']);
    await app.pump(
      tester,
      const WhatChangedScreen(),
      size: const Size(390, 1800),
    );
    await tester.tap(find.text('Beverages up 10%'));
    await tester.pumpAndSettle();
    expect(find.text('₹140 → ₹154'), findsOneWidget);
    expect(find.text('₹299 → ₹328.90'), findsOneWidget);
    expect(find.text('Changed again since'), findsOneWidget);
    await tester.tap(find.text('Put all of it back'));
    await _wait(tester);
    expect((await app.stored('chai'))['sellingPrice'], 140);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('what the shop pays is not told by the back door', (
    tester,
  ) async {
    final app = await _shop(without: {AppPermissions.viewCosts});
    await app.pump(
      tester,
      const WhatChangedScreen(),
      size: const Size(390, 1800),
    );
    expect(find.text('Buying prices'), findsOneWidget);
    expect(find.textContaining('99.5'), findsNothing);
    expect(find.textContaining('4%'), findsNothing);
    expect(_back('Buying prices'), findsNothing);
    await tester.tap(find.text('Buying prices'));
    await tester.pumpAndSettle();
    expect(find.text('Put all of it back'), findsNothing);
  });

  testWidgets('buying prices are not among the single ones either', (
    tester,
  ) async {
    for (final size in const [Size(390, 1800), Size(1440, 1400)]) {
      for (final (without, shown) in [
        (<String>{}, findsWidgets),
        ({AppPermissions.viewCosts}, findsNothing),
      ]) {
        final app = await _shop(without: without);
        await app
            .col('priceHistory')
            .add(
              PriceHistoryModel(
                id: '',
                productId: 'chai',
                productName: 'Masala Chai 250g',
                field: 'costPrice',
                oldValue: 8,
                newValue: 41.37,
                changedBy: 'u2',
                timestamp: DateTime.now(),
              ).toMap(),
            );
        const page = WhatChangedScreen();
        await app.pump(
          tester,
          size.width > 900 ? const DeskScope(menu: true, child: page) : page,
          size: size,
        );
        expect(find.textContaining('41.37'), shown, reason: '$size $without');
        expect(find.textContaining('₹12'), findsWidgets);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('who may only look finds no button', (tester) async {
    final app = await _shop(
      without: {
        AppPermissions.editProducts,
        AppPermissions.bulkEdit,
        AppPermissions.addProducts,
      },
    );
    await app.pump(
      tester,
      const WhatChangedScreen(),
      size: const Size(390, 1800),
    );
    expect(find.text('Beverages up 10%'), findsOneWidget);
    expect(find.text('Put back'), findsNothing);
  });

  testWidgets('nothing yet, and every screen', (tester) async {
    await ProductTestApp().pump(tester, const WhatChangedScreen());
    expect(find.text('Nothing was changed yet'), findsOneWidget);
    for (final (size, text, dark, desk) in const [
      (Size(360, 640), 1.0, true, false),
      (Size(360, 640), 1.3, false, false),
      (Size(360, 640), 2.0, false, false),
      (Size(1028, 760), 1.0, false, true),
      (Size(1216, 832), 1.3, true, true),
      (Size(1696, 1000), 1.0, false, true),
    ]) {
      final app = await _shop();
      await app.pump(
        tester,
        desk
            ? const DeskScope(menu: true, child: WhatChangedScreen())
            : const WhatChangedScreen(),
        size: size,
        textScale: text,
        dark: dark,
      );
      final reason = '$size, letters x$text';
      expect(tester.takeException(), isNull, reason: reason);
      expect(find.text('Kept Aside Cola'), findsOneWidget, reason: reason);
      if (desk) expect(find.text('Put back'), findsNWidgets(4), reason: reason);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$reason, below');
    }
  });
}
