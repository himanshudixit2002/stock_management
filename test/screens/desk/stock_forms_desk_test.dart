import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/labels/label_picture.dart';
import 'package:stock_management/screens/labels/label_print_screen.dart';
import 'package:stock_management/screens/products/add_edit_product_screen.dart';
import 'package:stock_management/screens/products/product_tidy_screen.dart';
import 'package:stock_management/screens/products/variant_generator_screen.dart';
import 'package:stock_management/screens/stock/damage_report_screen.dart';
import 'package:stock_management/screens/stock/stock_adjustment_screen.dart';
import 'package:stock_management/screens/stock/stock_out_screen.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/records.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/moves_test_app.dart';
import '../products/product_test_app.dart';

final tea = movesProduct('tea', 'Masala Chai 250g', vendor: 'v1');
final soap = movesProduct(
  'soap',
  'Soap 100g',
  at: const {'Main Store': 12, longPlace: 8},
);
final gift = movesProduct(
  'gift',
  longName,
  at: const {'Main Store': 100, longPlace: 27},
  aside: 5,
  perPack: 24,
);

final order = SalesOrderModel(
  id: 'so1abc',
  customerId: 'c',
  customerName: 'Shree Ganesh Wholesale Traders And Distributors Private Ltd',
  status: SOStatus.confirmed,
  items: [SOItem(productId: 'gift', quantity: 5)],
  createdAt: shopDay,
  updatedAt: shopDay,
);

final holds = [
  movesHold('h1', tea, 9, challan: 'CH-1'),
  movesHold('h2', soap, 10, challan: 'CH-1'),
  movesHold('h3', gift, 5, challan: 'SO-abc', order: 'so1abc'),
  movesHold('h4', movesProduct('gone', ''), 1, order: 'gone'),
];

MovesApp shop({List<ProductModel>? items}) => MovesApp(
  items ?? [tea, soap, gift],
  rows: [
    movesChange('1', gift, TransactionType.stockOut, 125000, place: longPlace),
    movesChange('2', tea, TransactionType.adjustment, 3, delta: -3),
  ],
  holds: holds,
  orders: [order],
);

/// Every page, and the words that must be seen without scrolling: mostly what
/// the marigold button says.
final pages = <(Widget Function(), List<String>)>[
  (StockOutScreen.new, ['Take it out']),
  (() => StockOutScreen(product: gift), ['Take it out', 'Last changes']),
  (DamageReportScreen.new, ['Save', 'Water damage']),
  (() => DamageReportScreen(product: gift), ['Save']),
  (StockAdjustmentScreen.new, ['Save', 'Your count']),
  (() => StockAdjustmentScreen(product: gift), ['Save']),
  (LabelPrintScreen.new, ['Add low stock', 'Add product', 'Paper']),
  (
    () => LabelPrintScreen(initialProducts: [gift]),
    ['Print 1 label', 'Save PDF', 'How many labels'],
  ),
  (AddEditProductScreen.new, ['Add product', 'Add, then next', 'Details']),
  (() => AddEditProductScreen(product: gift), ['Save', 'Details']),
  (VariantGeneratorScreen.new, ['Add sizes and colours', 'What you will get']),
  (ProductTidyScreen.new, ['Save, next one', 'Still to do']),
];

Widget onDesk(Widget page) => DeskScope(menu: true, child: page);

Future<void> open(
  WidgetTester tester,
  MovesApp app,
  Widget page, {
  double width = 1216,
}) => app.pump(tester, onDesk(page), size: Size(width, 900), still: true);

/// Types [words] into the search for goods and presses Enter.
Future<void> find1(WidgetTester tester, String words) async {
  await tester.enterText(find.byKey(const Key('goods-search')), words);
  await tester.pumpAndSettle();
  await enter(tester);
}

/// Enter, in the field with the cursor.
Future<void> enter(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// Types into the field with the cursor.
Future<void> type(WidgetTester tester, String text) async {
  tester.testTextInput.enterText(text);
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, String words) async {
  await tester.tap(find.text(words).hitTestable().last);
  await tester.pumpAndSettle();
}

/// Enter on the keyboard, where no field has the cursor.
Future<void> enterKey(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

/// The snack bar of the last save is gone.
Future<void> later(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

bool searching() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<TextField>()
        ?.key ==
    const Key('goods-search');

/// The rows of a table from top to bottom, by the names in them.
List<String> order1(WidgetTester tester) {
  final cells = find.byType(NameCell).evaluate().toList()
    ..sort(
      (a, b) => tester
          .getTopLeft(find.byWidget(a.widget))
          .dy
          .compareTo(tester.getTopLeft(find.byWidget(b.widget)).dy),
    );
  return [for (final c in cells) (c.widget as NameCell).name];
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  for (final width in const [1028.0, 1216.0, 1696.0]) {
    testWidgets('every page fits $width, with its button in view', (
      tester,
    ) async {
      for (final (page, words) in pages) {
        await open(tester, shop(), page(), width: width);
        final name = '${page().runtimeType}';
        expect(tester.takeException(), isNull, reason: name);
        for (final word in words) {
          expect(
            find.text(word).hitTestable(),
            findsWidgets,
            reason: '$name: $word',
          );
        }
        // One thing to do next, and no more.
        expect(
          find.byType(ShimmerButton).hitTestable().evaluate().length,
          lessThan(2),
          reason: name,
        );
      }
    });
  }

  // A window of 1360 with the small menu and Nova open.
  testWidgets('every page fits beside Nova', (tester) async {
    for (final (page, _) in pages) {
      await open(tester, shop(), page(), width: 892);
      final name = '${page().runtimeType}';
      expect(tester.takeException(), isNull, reason: name);
      expect(find.byType(AppBar), findsOneWidget, reason: name);
    }
  });

  testWidgets('every page fits a pane beside a list', (tester) async {
    for (final (page, _) in pages) {
      await open(tester, shop(), page(), width: 480);
      expect(tester.takeException(), isNull, reason: '${page().runtimeType}');
    }
  });

  testWidgets('goods go out with Enter, and come back with Undo', (
    tester,
  ) async {
    final app = shop(items: [tea, soap]);
    app.stock.holds = [];
    await open(tester, app, const StockOutScreen());
    // What is wrong is said, and nothing is sent.
    await press(tester, 'Take it out');
    expect(find.text('Choose the product that goes out'), findsOneWidget);
    expect(find.text('Write how many'), findsOneWidget);

    await find1(tester, 'chai');
    await type(tester, '40');
    expect(find.text('Only 28 pcs can leave Main Store.'), findsOneWidget);
    await enter(tester);
    expect(app.stock.calls, isEmpty);
    await type(tester, '20');
    expect(find.text('8 pcs'), findsWidgets);
    expect(find.text('This is low. The limit is 10 pcs.'), findsOneWidget);
    expect(find.text('Take out 20 pcs'), findsOneWidget);
    // Not until everything is still: the way back is there for five seconds.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(app.stock.calls, ['out tea 20 Main Store']);
    expect(find.text('20 pcs of Masala Chai 250g went out'), findsOneWidget);
    expect(find.text('Order more'), findsOneWidget);
    expect(searching(), isTrue);
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.stock.calls.last, 'in tea 20 Main Store');
    await later(tester);
  });

  testWidgets('why they go is one tap, and a supplier is asked for only when '
      'goods go back to one', (tester) async {
    final app = shop(items: [tea])..stock.holds = [];
    await open(tester, app, StockOutScreen(product: tea));
    expect(find.text('Counts as sold in the reports.'), findsOneWidget);
    expect(find.text('Which supplier? (optional)'), findsNothing);
    await press(tester, 'Used in the shop');
    expect(find.text('Does not count as sold.'), findsOneWidget);
    await press(tester, 'Back to the supplier');
    expect(
      find.text('Does not count as sold. It waits for their next van.'),
      findsOneWidget,
    );
    // Whoever brings it takes it back. What is wrong with it nobody can guess.
    expect(find.text('Supplier v1'), findsOneWidget);
    await type(tester, '4');
    await enter(tester);
    expect(find.text('Say what is wrong with it.'), findsOneWidget);
    await press(tester, 'Too old');
    expect(app.stock.calls, isEmpty);
    await tester.tap(find.text('Take out 4 pcs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(app.stock.calls, ['back tea 4 Main Store to v1, old']);
    expect(
      find.text('4 pcs of Masala Chai 250g waits for Supplier v1'),
      findsOneWidget,
    );
    // The words from before make room first.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.stock.calls.last, '4 of s:1 on the shelf again');
    await later(tester);
  });

  testWidgets('without returns nobody is promised a van', (tester) async {
    addTearDown(() => PlanCatalog.offFeatures = const {});
    PlanCatalog.offFeatures = {'returns'};
    final app = shop(items: [tea])..stock.holds = [];
    await open(tester, app, StockOutScreen(product: tea));
    await press(tester, 'Back to the supplier');
    expect(find.text('Does not count as sold.'), findsOneWidget);
    expect(find.textContaining('their next van'), findsNothing);
    expect(find.text('What is wrong with it?'), findsNothing);
    // Switched on again in the meantime: it stays as they began it.
    PlanCatalog.offFeatures = const {};
    await type(tester, '4');
    await tester.pump();
    expect(find.textContaining('their next van'), findsNothing);
  });

  testWidgets('Damage: after the number comes what happened', (tester) async {
    final app = shop();
    await open(tester, app, const DamageReportScreen());
    await find1(tester, 'chai');
    await type(tester, '1');
    await enter(tester);
    await type(tester, 'Fell down');
    await press(tester, 'Save');
    await enterKey(tester);
    expect(app.stock.calls, ['damage tea 1 Main Store']);
    expect(searching(), isTrue);
    await later(tester);
  });

  testWidgets('a shelf is counted from one product to the next', (
    tester,
  ) async {
    final app = shop();
    await open(tester, app, const StockAdjustmentScreen());
    await find1(tester, 'soap');
    await enterKey(tester);
    await type(tester, '10');
    expect(find.text('2 pcs less than the app says'), findsOneWidget);
    expect(find.text('18 pcs'), findsOneWidget);
    await enter(tester);
    expect(app.stock.calls, ['count soap 10 Main Store']);
    await find1(tester, 'chai');
    await type(tester, '30');
    await enter(tester);
    expect(app.stock.calls.last, 'count tea 30 Main Store');
    await later(tester);
  });

  testWidgets('how many labels is typed, and the label is seen', (
    tester,
  ) async {
    await open(tester, shop(), const LabelPrintScreen());
    expect(find.byType(LabelPicture), findsNothing);
    await find1(tester, 'chai');
    expect(find.byType(LabelPicture), findsOneWidget);
    await type(tester, '30');
    expect(find.text('Print 30 labels'), findsOneWidget);
    await enter(tester);
    await find1(tester, 'soap');
    await tester.tap(find.byTooltip('One more').last);
    await tester.pumpAndSettle();
    expect(find.text('32 labels on 2 pages'), findsOneWidget);
    // An empty field is not "take it away".
    await type(tester, '');
    expect(find.text('Print 30 labels'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(find.text(tea.name), findsNothing);
    expect(
      tester.widget<ShimmerButton>(find.byType(ShimmerButton)).onPressed,
      isNull,
    );
  });

  testWidgets('sizes and colours are listed while they are typed', (
    tester,
  ) async {
    await open(tester, shop(), const VariantGeneratorScreen());
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Product name'),
      'Shirt',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Write them with commas: S, M, L'),
      'S, M, L, XL',
    );
    await tester.pumpAndSettle();
    expect(find.text('You will get 4 products'), findsOneWidget);
    expect(find.text('Add 4 products').hitTestable(), findsOneWidget);
  });

  testWidgets('one can choose what to fix first', (tester) async {
    await open(tester, shop(), const ProductTidyScreen());
    await tester.tap(find.text(soap.name).hitTestable().first);
    await tester.pumpAndSettle();
    // Big now, over the question.
    expect(
      find.byWidgetPredicate(
        (w) => w is Text && w.data == soap.name && w.style?.fontSize == 20,
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('tidy-skip')), findsOneWidget);
  });
}
