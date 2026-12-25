import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/screens/inventory/reorder_suggestions_screen.dart';
import 'package:stock_management/screens/inventory/stock_forecast_screen.dart';
import 'package:stock_management/screens/orders/create_purchase_order_screen.dart';
import 'package:stock_management/screens/products/product_detail_screen.dart';
import 'package:stock_management/services/stock_plan.dart';
import 'package:stock_management/utils/date_formats.dart';
import 'package:stock_management/utils/shop_plan.dart';

import '../../helpers/firebase_test_setup.dart';
import 'product_test_app.dart';

final _today = DateTime.now();

DateTime _day(int ago) =>
    DateTime(_today.year, _today.month, _today.day - ago, 11);

StockTransactionModel _sold(String id, int quantity, int daysAgo) =>
    StockTransactionModel(
      id: '$id$daysAgo',
      productId: id,
      type: TransactionType.stockOut,
      quantity: quantity,
      userId: 'u',
      date: _day(daysAgo),
    );

final _biscuits = shopProduct(
  'biscuits',
  'Glucose Biscuits',
  at: {'Main': 5},
).copyWith(preferredVendorId: 'v1');

/// A shop that has written everything down for sixty days. The biscuits are in
/// the app for forty of them and began to sell ten days ago: two a day for who
/// sees only their own history, but one a day with the days before.
ProductTestApp _shop({
  bool listed = true,
  int supplierNeeds = 0,
  int usualLimit = 10,
}) => ProductTestApp(
  items: [...shopProducts(), if (listed) _biscuits],
  history: [
    for (var ago = 1; ago <= 60; ago++) ...[
      _sold('chai', 1, ago),
      if (ago <= 10) _sold('biscuits', 2, ago),
    ],
  ],
  usualLimit: usualLimit,
  suppliers: [
    VendorModel(
      id: 'v1',
      name: 'Metro Supplies',
      leadTimeDays: supplierNeeds,
      createdAt: shopDay,
      updatedAt: shopDay,
    ),
  ],
  buying: [
    PurchaseOrderModel(
      id: 'o1',
      vendorId: 'v1',
      status: POStatus.sent,
      items: [POItem(productId: 'biscuits', quantity: 3)],
      expectedDate: _day(-2),
      createdAt: _day(1),
      updatedAt: _day(1),
    ),
  ],
);

/// What [app] says of [product].
Future<ProductPlan> _planIn(
  WidgetTester tester,
  ProductTestApp app, [
  ProductModel? product,
]) async {
  late ProductPlan plan;
  await app.pump(
    tester,
    Builder(
      builder: (context) {
        plan = productPlan(context, product ?? _biscuits);
        return const SizedBox();
      },
    ),
  );
  return plan;
}

/// How many "Buy again" says to buy, of the only product on it.
int _toBuy(WidgetTester tester) {
  final box = find.ancestor(
    of: find.text('to buy'),
    matching: find.byType(Column),
  );
  final number = find.descendant(of: box.first, matching: find.byType(Text));
  return int.parse(tester.widget<Text>(number.first).data!);
}

/// Every page goes by the one plan of the shop, so a product cannot last four
/// days on one of them and two on the next.
void main() {
  setUpAll(setupFirebaseForTests);

  final until = AppDates.of('d MMM').format(_day(-4));

  testWidgets('its page says what "Buy again" says', (tester) async {
    final app = _shop();
    await app.pump(tester, const ReorderSuggestionsScreen());
    expect(
      find.text('5 left, limit 10. 3 on the way. Sells about 1 a day.'),
      findsOneWidget,
    );
    expect(find.text('Lasts 4 days'), findsOneWidget);
    final many = _toBuy(tester);
    expect(many, greaterThan(5));

    await app.pump(
      tester,
      ProductDetailScreen(product: _biscuits),
      size: const Size(390, 3000),
    );
    expect(find.text('About 1 a day'), findsOneWidget);
    expect(find.text('4 days, until $until'), findsOneWidget);
    expect(
      find.text('Time to buy $many pcs. 3 pcs on the way.'),
      findsOneWidget,
    );

    await app.pump(
      tester,
      const StockForecastScreen(),
      size: const Size(390, 3000),
    );
    expect(find.text('About 1 a day · 5 left · buy $many'), findsOneWidget);
    expect(find.text('4 days'), findsOneWidget);
    expect(find.text('until $until'), findsOneWidget);
  });

  testWidgets('a new order and the text to the supplier ask for as many', (
    tester,
  ) async {
    final sent = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        sent.add((call.arguments as Map)['text'] as String);
        return 'sent';
      },
    );
    final app = _shop();
    await app.pump(tester, const ReorderSuggestionsScreen());
    final many = _toBuy(tester);

    await app.pump(
      tester,
      const CreatePurchaseOrderScreen(),
      size: const Size(390, 2400),
    );
    await tester.tap(find.text('Fill with low stock items'));
    await tester.pumpAndSettle();
    expect(find.text('Glucose Biscuits'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '$many'), findsOneWidget);

    await app.pump(tester, ProductDetailScreen(product: _biscuits));
    await tester.tap(find.text('Ask the supplier on WhatsApp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(sent.single, contains('Please reorder $many pcs.'));
  });

  testWidgets('one that has not loaded with the others has the same plan', (
    tester,
  ) async {
    final listed = await _planIn(tester, _shop());
    final alone = await _planIn(tester, _shop(listed: false));
    expect(alone.daysKnown, listed.daysKnown);
    expect(alone.perDay, listed.perDay);
    expect(alone.daysLeft, 4);
    expect(alone.onTheWay, 3);
    expect(alone.demand.quantity, listed.demand.quantity);
  });

  testWidgets('nothing the shop has written down is left out', (tester) async {
    final plan = await _planIn(tester, _shop());
    expect(plan.onTheWay, 3);
    expect(plan.daysKnown, 40);
    // Who takes three weeks is asked for more.
    final slow = await _planIn(tester, _shop(supplierNeeds: 21));
    expect(slow.demand.quantity, greaterThan(plan.demand.quantity));
    // A limit that every new product gets is nobody's wish, another one is.
    final still = shopProduct('still', 'Still', at: {'Main': 4}, limit: 5);
    expect((await _planIn(tester, _shop(), still)).demand.buyNow, isTrue);
    final usual = await _planIn(tester, _shop(usualLimit: 5), still);
    expect(usual.demand.buyNow, isFalse);
    // Of the oldest day in a cut history only the evening is there.
    final cut = _shop();
    cut.stock
      ..cut = true
      ..history = [for (var ago = 1; ago <= 9; ago++) _sold('chai', 1, ago)];
    expect((await _planIn(tester, cut)).daysKnown, 8);
  });

  testWidgets('its page waits for the history of the whole shop', (
    tester,
  ) async {
    final app = _shop();
    app.stock.reading = true;
    await app.pump(
      tester,
      ProductDetailScreen(product: _biscuits),
      size: const Size(390, 3000),
    );
    expect(find.text('Stock history'), findsOneWidget);
    expect(find.text('How it goes'), findsNothing);
    app.stock.change(() => app.stock.reading = false);
    await tester.pumpAndSettle();
    expect(find.text('How it goes'), findsOneWidget);
    expect(find.text('About 1 a day'), findsOneWidget);
  });

  testWidgets('its page has words for what there is nothing to buy of', (
    tester,
  ) async {
    Future<void> shows(
      String words,
      ProductModel product, {
      List<StockTransactionModel> history = const [],
    }) async {
      await ProductTestApp(
        items: [product],
        history: [
          ...history,
          // The shop has written things down for sixty days.
          _sold('something else', 1, 60),
        ],
      ).pump(tester, ProductDetailScreen(product: product));
      expect(find.text(words), findsOneWidget);
    }

    await shows('Enough in the shop.', shopProduct('a', 'Full'));
    await shows(
      'Few left, but nobody buys it now.',
      shopProduct('b', 'Forgotten', at: {'Main': 4}),
    );
    await shows(
      'Few left, but they last 60 days.',
      shopProduct('c', 'Slow', at: {'Main': 6}),
      history: [_sold('c', 1, 1), _sold('c', 1, 21)],
    );
    // Nobody bought it for weeks, and somebody did today.
    await shows(
      'Few left.',
      shopProduct('f', 'First buyer', at: {'Main': 4}),
      history: [_sold('f', 1, 0)],
    );
    expect(find.text('Too early to say'), findsOneWidget);
    await shows('Finished.', shopProduct('d', 'Gone', at: {'Main': 0}));
    // Whoever chose a limit wants to keep that many, sold or not.
    await shows(
      'Finished. Time to buy 24 pcs. You like to keep more than 12 pcs.',
      shopProduct('e', 'Wanted', at: {'Main': 0}, limit: 12),
    );
  });
}
