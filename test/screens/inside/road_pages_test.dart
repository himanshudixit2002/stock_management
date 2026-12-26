import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/products/product_detail_screen.dart';
import 'package:stock_management/screens/products/widgets/quick_stock_sheet.dart';
import 'package:stock_management/screens/stock/damage_report_screen.dart';
import 'package:stock_management/screens/stock/stock_adjustment_screen.dart';
import 'package:stock_management/screens/stock/stock_out_screen.dart';
import 'package:stock_management/screens/stock/stock_words.dart';
import 'package:stock_management/screens/stock/transaction_history_screen.dart';
import 'package:stock_management/utils/stock_places.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../products/product_test_app.dart' show ProductTestApp;
import 'moves_test_app.dart';

/// Four on the shelf and ten in a parcel nobody has opened.
final tea = movesProduct(
  'tea',
  'Masala Chai 250g',
  at: const {'Main Store': 4, roadPlace: 10},
);

/// All of it on the way.
final oil = movesProduct('oil', 'Oil 1L', at: const {roadPlace: 10});

/// Nobody can take, count or tie up what is on the way, so no page offers it.
void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  void noRoadToChoose(String page) {
    expect(find.textContaining(roadPlace), findsNothing, reason: page);
    expect(
      find.ancestor(
        of: find.textContaining('On the way'),
        matching: find.byType(ChoiceChip),
      ),
      findsNothing,
      reason: page,
    );
  }

  for (final (name, size) in const [
    ('a phone', Size(390, 844)),
    ('a computer', Size(1440, 1200)),
  ]) {
    testWidgets('the stock forms on $name know one place', (tester) async {
      for (final screen in [
        StockOutScreen(product: tea),
        DamageReportScreen(product: tea),
      ]) {
        await MovesApp([tea]).pump(tester, screen, size: size);
        // The only place is chosen already. There were two, and one was a truck.
        expect(find.text('4 pcs can leave here'), findsOneWidget);
        noRoadToChoose('$screen');
      }
      await MovesApp([
        tea,
      ]).pump(tester, StockAdjustmentScreen(product: tea), size: size);
      if (size.width < 600) {
        await tester.tap(find.text('Main Store').last);
        await tester.pumpAndSettle();
        // The shop has two. The road was the third.
        expect(find.byType(ListTile), findsNWidgets(2));
      }
      expect(find.textContaining('Main Store'), findsWidgets);
      noRoadToChoose('count');
    });
  }

  testWidgets('goods that are all on the way say so', (tester) async {
    expect(
      tea.placesLine,
      '14 pcs in all, 4 pcs in Main Store, 10 pcs on the way',
    );
    expect(oil.placesLine, '10 pcs on the way');
    expect(oil.noPlaceLine, contains('Open the parcel first.'));

    // It is found when it is searched for, and cannot be taken out.
    final app = MovesApp([oil, tea]);
    await app.pump(tester, StockOutScreen(product: oil));
    expect(find.textContaining('Open the parcel first.'), findsOneWidget);
  });

  testWidgets('history says "on the way", and is found by it', (tester) async {
    final app = MovesApp(
      [tea],
      rows: [
        movesChange(
          '1',
          tea,
          TransactionType.transfer,
          10,
          place: 'Godown → $roadPlace',
        ),
      ],
    );
    await app.pump(tester, const TransactionHistoryScreen());
    expect(find.text('Godown → On the way'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'on the way');
    await tester.pumpAndSettle();
    expect(find.text('Godown → On the way'), findsOneWidget);
  });

  Future<ProductTestApp> quick(
    WidgetTester tester,
    ProductModel product,
    QuickStockMode mode,
  ) async {
    final app = ProductTestApp(items: [product], places: const ['Main Store']);
    await app.pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showQuickStock(context, product, mode: mode),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return app;
  }

  testWidgets('the quick sheet works on the shelf, never on the parcel', (
    tester,
  ) async {
    for (final (mode, call) in const [
      (QuickStockMode.came, 'in tea 1 Main Store'),
      (QuickStockMode.went, 'out tea 1 Main Store'),
    ]) {
      final app = await quick(tester, tea, mode);
      noRoadToChoose('$mode');
      await tester.tap(find.byKey(const Key('quick-stock-save')));
      await tester.pump(const Duration(milliseconds: 300));
      // Most of it is in the parcel, so that is where it all used to go.
      expect(app.stock.calls, [call]);
      await tester.pumpAndSettle(const Duration(seconds: 6));
    }
    await quick(tester, tea, QuickStockMode.counted);
    // Counted against the four on the shelf, not against ten.
    expect(find.text('Same as now'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('the product page says what can be sold now', (tester) async {
    for (final (product, now, words) in [
      (tea, '4 pcs', '10 pcs on the way'),
      (oil, '0 pcs', '10 pcs on the way'),
    ]) {
      final app = ProductTestApp(items: [product]);
      await app.pump(
        tester,
        ProductDetailScreen(product: product),
        size: const Size(390, 3000),
      );
      expect(find.text(now), findsWidgets, reason: product.name);
      expect(find.text(words), findsOneWidget);
      expect(find.text('On the way'), findsOneWidget);
      expect(find.text(roadPlace), findsNothing);
      expect(tester.takeException(), isNull);
    }
    expect(
      find.textContaining('None to sell until the rest arrives.'),
      findsOneWidget,
    );
  });
}
