import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/screens/products/product_detail_screen.dart';
import 'package:stock_management/widgets/finished_button.dart';

import '../helpers/firebase_test_setup.dart';
import '../screens/products/product_test_app.dart';

/// What a helper has in a new shop, and nothing about buying.
UserModel _helper({Set<String> more = const {}}) => testOwner().copyWith(
  uid: 'raju',
  name: 'Raju',
  role: 'staff',
  roleId: 'staff',
  permissions: {
    ...AppPermissions.allFalse(),
    AppPermissions.viewProducts: true,
    AppPermissions.stockIn: true,
    AppPermissions.stockOut: true,
    for (final right in more) right: true,
  },
);

ProductModel _coffee({DateTime? said, String by = 'raju', int left = 6}) =>
    shopProduct('coffee', 'Filter Coffee 500g', at: {'Main': left}).copyWith(
      finishedAt: said,
      finishedBy: said == null ? '' : by,
      finishedByName: said == null ? '' : 'Raju',
    );

Future<ProductTestApp> _show(
  WidgetTester tester, {
  ProductModel? product,
  UserModel? user,
  List<PurchaseOrderModel> buying = const [],
  bool stored = true,
}) async {
  final app = ProductTestApp(
    items: [product ?? _coffee()],
    user: user ?? _helper(),
    buying: buying,
    places: const ['Main'],
  );
  if (stored) await app.store();
  await app.pump(
    tester,
    Scaffold(
      body: FinishedButton(product: app.products.productById('coffee')!),
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

Future<void> _tap(WidgetTester tester, String words) async {
  await tester.tap(find.text(words));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('one tap of a helper is all, and it says who and when', (
    tester,
  ) async {
    final app = await _show(tester);
    await _tap(tester, 'Mark as finished');
    expect(find.text('Mark as finished'), findsNothing);
    expect(
      find.textContaining(
        RegExp(
          r'^You said at \d+:\d\d [AP]M that it is finished, but the app '
          r'counts 6\. It is on the list to buy\.$',
        ),
      ),
      findsOne,
    );
    final written = await app.stored('coffee');
    expect(written['finishedBy'], 'raju');
    expect(written['finishedByName'], 'Raju');
    expect(written['finishedAt'], isA<Timestamp>());
    // It moves nothing.
    expect(written['quantity'], 6);
    expect(app.stock.calls, isEmpty);
  });

  testWidgets('it can be taken back, and leaves nothing behind', (
    tester,
  ) async {
    final app = await _show(tester);
    await _tap(tester, 'Mark as finished');
    await _tap(tester, 'It is not finished');
    expect(find.text('Mark as finished'), findsOne);
    final written = await app.stored('coffee');
    expect(
      written.keys,
      isNot(anyOf(contains('finishedAt'), contains('finishedBy'))),
    );
  });

  testWidgets('somebody else reads the name and the day', (tester) async {
    final now = DateTime.now();
    await _show(
      tester,
      product: _coffee(said: DateTime(now.year, now.month, now.day - 1, 18)),
      user: testOwner(),
    );
    expect(
      find.text(
        'Raju said yesterday that it is finished, but the app counts 6. '
        'It is on the list to buy.',
      ),
      findsOne,
    );
  });

  testWidgets('whoever may correct the stock counts it there and then', (
    tester,
  ) async {
    final app = await _show(
      tester,
      product: _coffee(said: DateTime.now()),
      user: _helper(more: {AppPermissions.adjustStock}),
    );
    await _tap(tester, 'Count it');
    expect(find.byType(BottomSheet), findsOne);
    await tester.enterText(find.byKey(const Key('quick-stock-count')), '0');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-stock-save')));
    await tester.pumpAndSettle();
    expect(app.stock.calls, ['count coffee 0 Main']);
  });

  testWidgets('a count that finds what the app says ends it', (tester) async {
    final app = await _show(
      tester,
      product: _coffee(said: DateTime.now()),
      user: _helper(more: {AppPermissions.adjustStock}),
    );
    await _tap(tester, 'Count it');
    await _tap(tester, 'The app is right: 6 pcs');
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Mark as finished'), findsOne);
    // Nothing moved, so nothing is in the history.
    expect(app.stock.calls, isEmpty);
    expect((await app.stored('coffee')).keys, isNot(contains('finishedAt')));
  });

  testWidgets('a helper who may not correct it is not asked to', (
    tester,
  ) async {
    await _show(tester, product: _coffee(said: DateTime.now()));
    expect(find.text('Count it'), findsNothing);
    expect(find.text('It is not finished'), findsOne);
  });

  testWidgets('nothing is left, so nobody has to count', (tester) async {
    await _show(
      tester,
      product: _coffee(said: DateTime.now(), left: 0),
      user: testOwner(),
    );
    expect(find.textContaining('that it is finished. It is on'), findsOne);
    expect(find.text('Count it'), findsNothing);
  });

  testWidgets('what was asked for already is not asked for twice', (
    tester,
  ) async {
    final asked = DateTime.now().subtract(const Duration(days: 1));
    await _show(
      tester,
      product: _coffee(said: DateTime.now(), left: 0),
      buying: [
        PurchaseOrderModel(
          id: 'po1',
          vendorId: 'gupta',
          status: POStatus.sent,
          items: [POItem(productId: 'coffee', quantity: 12)],
          expectedDate: asked.add(const Duration(days: 3)),
          createdAt: asked,
          updatedAt: asked,
        ),
      ],
    );
    expect(find.textContaining('12 on the way.'), findsOne);
    expect(find.textContaining('on the list'), findsNothing);
  });

  testWidgets('who may not touch the stock does not see it', (tester) async {
    await _show(
      tester,
      user: testOwner().copyWith(
        role: 'viewer',
        roleId: 'viewer',
        permissions: {
          ...AppPermissions.allFalse(),
          AppPermissions.viewProducts: true,
        },
      ),
    );
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('what could not be saved is said, and is as before', (
    tester,
  ) async {
    // Somebody has deleted it on another phone.
    await _show(tester, stored: false);
    await tester.tap(find.text('Mark as finished'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Mark as finished'), findsOne);
    expect(find.byType(SnackBar), findsOne);
    await tester.pumpAndSettle();
  });

  for (final (name, size, letters, dark) in [
    ('a small phone', const Size(360, 640), 1.0, false),
    ('very big letters', const Size(360, 640), 2.0, false),
    ('the night', const Size(390, 844), 1.3, true),
    ('a computer', const Size(1216, 900), 1.0, false),
  ]) {
    testWidgets('stands on the page of the product, on $name', (tester) async {
      final app = ProductTestApp(
        items: [_coffee(said: DateTime.now())],
        user: _helper(more: {AppPermissions.adjustStock}),
      );
      await app.store();
      await app.pump(
        tester,
        ProductDetailScreen(product: app.products.productById('coffee')!),
        size: size,
        textScale: letters,
        dark: dark,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('It is not finished'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('that it is finished'), findsOne);
      expect(tester.takeException(), isNull);
    });
  }
}
