import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/scanner/barcode_scanner_screen.dart';
import 'package:stock_management/screens/stock/damage_report_screen.dart';
import 'package:stock_management/screens/stock/low_stock_screen.dart';
import 'package:stock_management/screens/stock/stock_adjustment_screen.dart';
import 'package:stock_management/screens/stock/stock_out_screen.dart';
import 'package:stock_management/screens/stock/stock_words.dart';
import 'package:stock_management/screens/stock/transaction_history_screen.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/quantity_stepper.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../products/product_test_app.dart' show shopDay;
import 'moves_test_app.dart';

final tea = movesProduct('tea', 'Masala Chai 250g', vendor: 'v1');
final soap = movesProduct('soap', 'Soap 100g', at: const {'Main Store': 3});

/// Everything that can stretch a page: 60 letters, boxes, two places, some of it
/// kept aside.
final gift = movesProduct(
  'gift',
  longName,
  at: const {'Main Store': 100, longPlace: 27},
  aside: 5,
  perPack: 24,
);

/// All of it kept aside for two people.
final rice = movesProduct(
  'rice',
  'Basmati Rice 5kg',
  at: const {'Main Store': 30},
  aside: 30,
);

/// As little as a product can have.
final bare = movesProduct('bare', '?', at: const {}, category: '');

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
  movesHold('h1', rice, 20, challan: 'CH-1'),
  movesHold('h2', rice, 10, challan: 'CH-2'),
  movesHold(
    'h3',
    gift,
    5,
    challan: 'SO-abc',
    place: 'Main Store',
    order: 'so1abc',
  ),
  // Its order is not there any more, and it has no name and no challan.
  movesHold(
    'h4',
    movesProduct('gone', ''),
    1,
    place: 'Main Store',
    order: 'gone',
  ),
];

final changes = [
  movesChange(
    '1',
    gift,
    TransactionType.stockOut,
    125000,
    place: longPlace,
    reason: 'INV #INV-0006',
  ),
  movesChange(
    '2',
    tea,
    TransactionType.adjustment,
    3,
    delta: -3,
    reason: 'Correction: counted by hand',
  ),
  movesChange('3', soap, TransactionType.adjustment, 4, delta: 4),
  // Written before the app kept which way a correction went.
  movesChange('4', rice, TransactionType.adjustment, 5),
  movesChange(
    '5',
    gift,
    TransactionType.transfer,
    12,
    place: 'Main Store → $longPlace',
    date: DateTime.now().subtract(const Duration(days: 2)),
  ),
  movesChange(
    '6',
    movesProduct('gone', ''),
    TransactionType.damage,
    1,
    place: '',
    user: '',
    date: DateTime.now().subtract(const Duration(days: 60)),
  ),
];

MovesApp shop() => MovesApp(
  [tea, gift, soap, rice, bare],
  rows: changes,
  holds: holds,
  orders: [order],
);

/// Every page and sheet: what must be on it, and how to get there.
final pages = <(String, List<String>, Widget Function(), List<Finder> taps)>[
  (
    'goods went out',
    ['Take out ${gift.formatQuantity(48)}'],
    () => StockOutScreen(product: gift),
    [find.text('Main Store').first, find.text(longPlace), find.text('+48')],
  ),
  (
    'damage',
    ['Save', 'Water damage'],
    () => DamageReportScreen(product: gift),
    [],
  ),
  (
    'correct stock',
    ['Save', 'The app says'],
    () => StockAdjustmentScreen(product: gift),
    [],
  ),
  ('low stock', ['2 finished, 1 running low'], LowStockScreen.new, []),
  ('history', ['−3', '+4', '5'], TransactionHistoryScreen.new, []),
  ('scan', ['Point camera at a barcode'], BarcodeScannerScreen.new, []),
  (
    'scan, typing',
    ['Search'],
    BarcodeScannerScreen.new,
    [find.byTooltip('Type instead')],
  ),
];

/// The words of a line, and whether all of them are there to read.
bool cut(WidgetTester tester, Finder text) =>
    tester.renderObject<RenderParagraph>(text).didExceedMaxLines;

/// Whether the marigold button can be pressed.
bool ready(WidgetTester tester) =>
    tester.widget<ShimmerButton>(find.byType(ShimmerButton)).onPressed != null;

/// Taps [target] wherever it is on the page, and waits.
Future<void> press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Types into [field] one figure or letter after the other, as a thumb does.
Future<void> thumb(WidgetTester tester, Finder field, String text) async {
  await tester.showKeyboard(field);
  for (var i = 1; i <= text.length; i++) {
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text.substring(0, i),
        selection: TextSelection.collapsed(offset: i),
      ),
    );
    await tester.pump();
  }
}

TextEditingValue valueOf(WidgetTester tester, Finder field) =>
    tester.widget<TextField>(field).controller!.value;

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  for (final (width, letters, dark) in const [
    (320.0, 1.0, false),
    (320.0, 1.4, true),
    (390.0, 1.0, true),
    (390.0, 1.4, false),
  ]) {
    testWidgets('every page fits $width px with letters x$letters', (
      tester,
    ) async {
      for (final (name, words, screen, taps) in pages) {
        await shop().pump(
          tester,
          screen(),
          // Tall, so that all of it is drawn and nothing hides below.
          size: Size(width, 3000),
          textScale: letters,
          dark: dark,
          still: true,
        );
        for (final tap in taps) {
          await tester.tap(tap.last);
          await tester.pumpAndSettle();
        }
        // What does not fit is an exception in a test.
        expect(tester.takeException(), isNull, reason: name);
        for (final word in words) {
          expect(find.text(word), findsWidgets, reason: '$name: $word');
        }
        for (final button in find.byType(ShimmerButton).evaluate()) {
          final text = find.descendant(
            of: find.byWidget(button.widget),
            matching: find.byType(Text),
          );
          expect(cut(tester, text), isFalse, reason: '$name: button');
        }
        await shoot(
          tester,
          'moves_${name.replaceAll(RegExp('[ ,]+'), '_')}'
          '_${width.round()}_x$letters',
        );
      }
    });
  }

  testWidgets('boxes and pieces stay the way they are typed', (tester) async {
    final total = TextEditingController();
    Future<void> show(int perPack) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: QuantityStepper(controller: total, unitsPerPack: perPack),
        ),
      ),
    );
    await show(10);
    final boxes = find.byType(TextField).at(0);
    final pieces = find.byType(TextField).at(1);

    // 15 used to turn into "1 box 5" after the 5, with the cursor in front.
    await thumb(tester, pieces, '150');
    expect(valueOf(tester, pieces).text, '150');
    expect(valueOf(tester, pieces).selection.baseOffset, 3);
    expect(total.text, '150');
    // And an emptied field filled itself with a 0 again.
    tester.testTextInput.updateEditingValue(TextEditingValue.empty);
    await tester.pump();
    expect(valueOf(tester, pieces).text, isEmpty);
    await thumb(tester, boxes, '25');
    expect(valueOf(tester, boxes).text, '25');
    expect(total.text, '250');

    // The buttons sort it into whole boxes.
    await thumb(tester, pieces, '12');
    await tester.tap(find.text('+20'));
    await tester.pumpAndSettle();
    expect(total.text, '282');
    expect(valueOf(tester, boxes).text, '28');
    expect(valueOf(tester, pieces).text, '2');
    await tester.longPress(find.bySemanticsLabel('One less'));
    await tester.pumpAndSettle();
    expect(total.text, '272');

    // Without boxes: +5 to +100, and what is typed next comes behind.
    total.clear();
    await show(1);
    for (final (chip, sum) in const [
      ('+5', '5'),
      ('+10', '15'),
      ('+25', '40'),
      ('+50', '90'),
      ('+100', '190'),
    ]) {
      await tester.tap(find.text(chip));
      await tester.pumpAndSettle();
      expect(total.text, sum);
    }
    expect(total.selection.baseOffset, 3);
  });

  testWidgets('no more can go out than is not kept aside', (tester) async {
    expect(tea.placesLine, '28 pcs in Main Store');
    expect(rice.placesLine, '30 pcs in Main Store, 30 pcs kept aside');
    expect(bare.placesLine, '0 pcs in stock');
    // The sum and what is kept aside come before the places.
    expect(
      gift.placesLine,
      '5 box 7 pcs in all, 5 pcs kept aside, 4 box 4 pcs in Main Store, '
      '1 box 3 pcs in $longPlace',
    );
    expect(gift.freeAt('Main Store'), 100);
    expect(rice.freeAt('Main Store'), 0);
    expect(
      rice.onlyFrom('Main Store'),
      'What is in Main Store is kept aside for somebody.',
    );
    expect(tea.onlyFrom(longPlace), 'There is nothing in $longPlace.');
    expect(bare.noPlaceLine, 'There is no stock of this product in any place.');

    final some = tea.copyWith(
      heldQuantity: 20,
      heldLocationQuantities: {kUnassignedHoldLocation: 20},
    );
    for (final screen in [
      StockOutScreen(product: some),
      DamageReportScreen(product: some),
    ]) {
      await MovesApp([some]).pump(tester, screen);
      // It said 28, and saving 10 was then refused.
      expect(find.text('8 pcs can leave here'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(QuantityStepper),
          matching: find.byType(TextField),
        ),
        '10',
      );
      await tester.pump();
      expect(find.text('Only 8 pcs can leave Main Store.'), findsOneWidget);
      expect(ready(tester), isFalse);
    }
  });

  testWidgets('goods that are all kept aside lead to whom they are for', (
    tester,
  ) async {
    final app = MovesApp([rice], holds: holds.take(2).toList());
    await app.pump(tester, const StockOutScreen());
    // It said that there is no stock at all.
    expect(find.text('Nothing is on the shelves'), findsNothing);
    await press(tester, find.text('Choose a product'));
    await press(tester, find.text(rice.name));
    expect(find.text('All of it is kept aside for somebody.'), findsOneWidget);
    expect(ready(tester), isFalse);
    await press(tester, find.text('See for whom'));
    expect(app.opened.single.$1, AppRoutes.stockHolds);
    expect((app.opened.single.$2! as ProductModel).id, rice.id);
  });

  testWidgets('the last one going out asks to order more', (tester) async {
    final app = MovesApp([soap]);
    await app.pump(tester, StockOutScreen(product: soap));
    await tester.enterText(
      find.descendant(
        of: find.byType(QuantityStepper),
        matching: find.byType(TextField),
      ),
      '3',
    );
    await tester.pump();
    await press(tester, find.text('Take out 3 pcs'));
    expect(app.stock.calls, ['out soap 3 Main Store']);
    // The page is closed by now, the note is not.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('the page before'), findsOneWidget);
    expect(find.text('${soap.name} is finished. Order more?'), findsOneWidget);
    await press(tester, find.text('Order more'));
    // Straight to the list of whoever sells it, and nobody is known to.
    expect(find.text('Who sells this?'), findsOneWidget);
  });

  testWidgets('places and numbers follow the product', (tester) async {
    final app = MovesApp([
      tea,
      movesProduct('oil', 'Oil 1L', at: const {longPlace: 9}),
    ]);
    await app.pump(tester, StockOutScreen(product: tea));
    expect(find.text('28 pcs in Main Store'), findsOneWidget);
    // Somebody sells eight meanwhile, or this form has just moved them.
    app.products.replace(
      tea.copyWith(quantity: 20, locationQuantities: {'Main Store': 20}),
    );
    await tester.pumpAndSettle();
    expect(find.text('20 pcs in Main Store'), findsOneWidget);
    expect(find.text('20 pcs can leave here'), findsOneWidget);

    await app.pump(tester, DamageReportScreen(product: tea));
    expect(find.text('20 pcs can leave here'), findsOneWidget);
    await press(tester, find.text(tea.name));
    await press(tester, find.text('Oil 1L'));
    // It stayed on Main Store, where there is no oil.
    expect(find.text(longPlace), findsOneWidget);
    expect(find.text('9 pcs can leave here'), findsOneWidget);
  });

  testWidgets('a count begins where the product lies', (tester) async {
    final far = movesProduct('sugar', 'Sugar 1kg', at: const {'Godown': 50});
    final two = movesProduct(
      'rice',
      'Rice 5kg',
      at: const {'Godown': 4, 'Van': 6},
    );
    final none = movesProduct('new', 'New Tea', at: const {});
    final app = MovesApp(
      [tea, far, two, none],
      places: const ['Main Store', 'Godown', 'Van'],
    );
    Finder place(String name) => find.descendant(
      of: find.byType(InputDecorator),
      matching: find.text(name),
    );

    // In the shop there is none of it. Counted there it would be in the shop twice.
    await app.pump(tester, StockAdjustmentScreen(product: far));
    expect(place('Godown'), findsOneWidget);
    expect(find.text('50 pcs'), findsOneWidget);
    // In two places, and neither is this one: that has to be said.
    await app.pump(tester, StockAdjustmentScreen(product: two));
    expect(place('Choose the place'), findsOneWidget);
    // Nowhere yet: then it is found here.
    await app.pump(tester, StockAdjustmentScreen(product: none));
    expect(place('Main Store'), findsOneWidget);

    // What somebody chose stays for the next product.
    await app.pump(tester, const StockAdjustmentScreen());
    await press(tester, find.text('Choose a product'));
    await press(tester, find.text(tea.name));
    expect(place('Main Store'), findsOneWidget);
    await press(tester, place('Main Store'));
    await press(tester, find.text('Van').last);
    await press(tester, find.text(tea.name));
    await press(tester, find.text(far.name));
    expect(place('Van'), findsOneWidget);
  });

  testWidgets('three boxes and nothing loose is a count', (tester) async {
    final app = MovesApp([gift]);
    await app.pump(tester, StockAdjustmentScreen(product: gift));
    // The place of this device is chosen already.
    expect(find.text('Main Store'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '3');
    await tester.pumpAndSettle();
    expect(find.text('1 box 4 pcs less than the app says'), findsOneWidget);
    await press(tester, find.text('Save'));
    expect(app.stock.calls, ['count gift 72 Main Store']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets("the last button stands clear of the phone's own", (
    tester,
  ) async {
    const size = Size(390, 640);
    tester.view.padding = const FakeViewPadding(bottom: 48);
    for (final screen in [
      StockOutScreen(product: tea),
      DamageReportScreen(product: tea),
      StockAdjustmentScreen(product: tea),
    ]) {
      await MovesApp([tea]).pump(tester, screen, size: size);
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(ShimmerButton)).bottom,
        lessThan(size.height - 48),
        reason: '$screen',
      );
    }
  });

  testWidgets('history says which way, who, and opens the bill', (
    tester,
  ) async {
    final app = shop();
    await app.pump(tester, const TransactionHistoryScreen(), textScale: 1.4);
    // A correction has the sign of what it did, and none when that is unknown.
    for (final figure in ['−125000', '−3', '+4']) {
      expect(find.text(figure), findsOneWidget, reason: figure);
    }
    await press(tester, find.text(longName).first);
    expect(app.opened, [(AppRoutes.invoiceDetail, 'id of INV-0006')]);

    await app.pump(tester, const TransactionHistoryScreen(), textScale: 1.4);
    await press(tester, find.text('Moved'));
    expect(find.text('12'), findsOneWidget);
    // Two long names of places pushed out who had moved it.
    expect(cut(tester, find.textContaining('Asha Kulkarni')), isFalse);
    expect(find.text('Main Store → $longPlace'), findsOneWidget);
  });

  testWidgets('stock changes go back to the very first one', (tester) async {
    final noon = DateUtils.dateOnly(
      DateTime.now(),
    ).subtract(const Duration(hours: 12));
    DateTime at(int minutes) => noon.subtract(Duration(minutes: minutes));
    final app = MovesApp(
      [tea, soap],
      rows: [
        // Two slips of the finger, taken back. They count as rows here.
        for (final i in [0, 2]) ...[
          movesChange(
            'undo$i',
            tea,
            TransactionType.stockOut,
            7,
            reason: 'Undo stock-in',
            date: at(i),
          ),
          movesChange(
            'slip$i',
            tea,
            TransactionType.stockIn,
            7,
            date: at(i + 1),
          ),
        ],
        for (var i = 4; i < 33; i++)
          movesChange('$i', tea, TransactionType.stockIn, 1, date: at(i)),
        movesChange('first', soap, TransactionType.stockIn, 99, date: at(40)),
      ],
    );
    await app.pump(tester, const TransactionHistoryScreen(), still: true);
    for (var i = 0; i < 8; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -900));
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
    // The wheel at the end turned for ever.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('+99'), findsOneWidget);
  });

  testWidgets('the scanner lets people type, and its words look right', (
    tester,
  ) async {
    await MovesApp([
      tea,
    ]).pump(tester, const BarcodeScannerScreen(), still: true);
    final hint = find.text('Point camera at a barcode');
    // Words outside of a Material are drawn with yellow lines under them.
    expect(
      tester.renderObject<RenderParagraph>(hint).text.style?.decoration,
      isNot(TextDecoration.underline),
    );
    await press(tester, find.byTooltip('Type instead'));
    final field = find.byType(TextField);
    await thumb(tester, field, 'mas');
    // It searches while one is still typing. The cursor must stay.
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('1 product found'), findsOneWidget);
    expect(valueOf(tester, field).selection.baseOffset, 3);
  });
}
