import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/activity/activity_timeline_screen.dart';
import 'package:stock_management/screens/bulk/bulk_edit_screen.dart';
import 'package:stock_management/screens/bulk/bulk_stock_in_screen.dart';
import 'package:stock_management/screens/scanner/barcode_scanner_screen.dart';
import 'package:stock_management/screens/stock/damage_report_screen.dart';
import 'package:stock_management/screens/stock/hold_list_screen.dart';
import 'package:stock_management/screens/stock/low_stock_screen.dart';
import 'package:stock_management/screens/stock/stock_adjustment_screen.dart';
import 'package:stock_management/screens/stock/stock_hold_screen.dart';
import 'package:stock_management/screens/stock/stock_in_screen.dart';
import 'package:stock_management/screens/stock/stock_out_screen.dart';
import 'package:stock_management/screens/stock/stock_release_screen.dart';
import 'package:stock_management/screens/stock/stock_transfer_screen.dart';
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
  ('stock in', ['Add Stock'], () => StockInScreen(product: gift), []),
  ('stock in, empty', ['Add Stock'], () => const StockInScreen(), []),
  (
    'stock out',
    ['Remove Stock'],
    () => StockOutScreen(product: gift),
    [find.text('Select location'), find.text(longPlace), find.text('+48')],
  ),
  (
    'send kept-aside stock',
    ['Send stock', 'Kept-aside stock'],
    () => StockOutScreen(holdAction: HoldActionArgs(hold: holds.first)),
    [],
  ),
  (
    'damage',
    ['Report Damage', 'Water damage'],
    () => DamageReportScreen(product: gift),
    [],
  ),
  (
    'transfer',
    ['Transfer Stock', 'Choose the place it goes to'],
    () => StockTransferScreen(product: gift),
    [find.text('Choose the place it leaves'), find.text('Main Store')],
  ),
  (
    'correct stock',
    ['Save correction', 'The app says'],
    () => StockAdjustmentScreen(product: gift),
    [find.text('Select location'), find.text('Main Store')],
  ),
  (
    'keep aside',
    ['Keep 2 products aside'],
    () => StockHoldScreen(product: gift),
    [find.text('Add another product'), find.text(tea.name)],
  ),
  ('kept aside', ['Keep aside', order.customerName], HoldListScreen.new, []),
  (
    'free some',
    ['Free stock', 'How many to free'],
    HoldListScreen.new,
    [find.text('Free')],
  ),
  (
    'free or send',
    ['Its order is gone. You can free this stock.', 'Unknown product'],
    StockReleaseScreen.new,
    [],
  ),
  ('low stock', ['2 finished, 1 running low'], LowStockScreen.new, []),
  ('history', ['−3', '+4', '5'], TransactionHistoryScreen.new, []),
  (
    'activity',
    ['−3', 'Where', 'Counted by hand'],
    ActivityTimelineScreen.new,
    [find.text(tea.name)],
  ),
  (
    'bulk in',
    ['Save all 2 items', 'How many *', 'Enter how many', 'Item 2'],
    BulkStockInScreen.new,
    [
      find.text('Tap to select a product'),
      find.text(longName),
      find.text('Add Another Item'),
      find.textContaining('Save all'),
    ],
  ),
  (
    'bulk edit, choose',
    ['Next', '5 chosen', 'Choose none'],
    BulkEditScreen.new,
    [find.text('Choose all')],
  ),
  (
    'bulk edit, values',
    ['New Category', 'New Company / Brand', 'New low stock limit'],
    () => const BulkEditScreen(initialIds: {'gift', 'tea'}),
    [
      find.text('Category'),
      find.text('Company / Brand'),
      find.text('Low stock limit'),
      find.text('Next'),
    ],
  ),
  (
    'bulk edit, save',
    ['Change 2 products', 'What will change', 'Beverages'],
    () => const BulkEditScreen(initialIds: {'gift', 'tea'}),
    [
      find.text('Category'),
      find.text('Next'),
      find.text('Tap to select'),
      find.text('Beverages'),
      find.text('Next'),
    ],
  ),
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
      'What is in Main Store is kept aside. Free it first.',
    );
    expect(tea.onlyFrom(longPlace), 'There is nothing in $longPlace.');
    expect(bare.noPlaceLine, 'There is no stock of this product in any place.');

    final some = tea.copyWith(
      heldQuantity: 20,
      heldLocationQuantities: {kUnassignedHoldLocation: 20},
    );
    for (final screen in [
      StockOutScreen(product: some),
      StockTransferScreen(product: some),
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

  testWidgets('goods that are all kept aside are found and sent', (
    tester,
  ) async {
    final app = MovesApp([rice], holds: holds.take(2).toList());
    await app.pump(tester, const StockOutScreen());
    // It said that there is no stock at all.
    expect(find.text('No Stock Available'), findsNothing);
    await press(tester, find.text('Tap to select a product'));
    await press(tester, find.text(rice.name));
    await press(tester, find.text('No, other stock'));
    expect(
      find.text('All of it is kept aside. Free it first.'),
      findsOneWidget,
    );
    expect(ready(tester), isFalse);

    await press(tester, find.text('Send what is kept aside'));
    await press(tester, find.text('Challan CH-1'));
    // The number and the only place stand there already.
    expect(find.text('20 pcs can leave here'), findsOneWidget);
    await press(tester, find.text('Send stock'));
    await press(tester, find.text('Confirm'));
    expect(app.stock.calls, ['send h1 20 Main Store']);

    // Nothing is left to sell. The page is closed by now, the note is not.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('the page before'), findsOneWidget);
    expect(find.text('${rice.name} is finished. Order more?'), findsOneWidget);
    await press(tester, find.text('Order more'));
    expect(app.opened.single.$1, AppRoutes.createPurchaseOrder);
  });

  testWidgets('what is kept aside in one place leaves from that place', (
    tester,
  ) async {
    final hold = movesHold('h9', gift, 5, place: 'Main Store');
    final app = MovesApp([gift], holds: [hold]);
    await app.pump(
      tester,
      StockOutScreen(holdAction: HoldActionArgs(hold: hold)),
    );
    await press(tester, find.text('Main Store'));
    // The other place could be chosen, and the goods left Main Store anyway.
    expect(find.text('1 option'), findsOneWidget);
    expect(find.text(longPlace), findsNothing);

    // Kept aside without a place, it leaves from any, but not with what is kept
    // there for an order.
    final mixed = tea.copyWith(
      locationQuantities: {'Main Store': 10, longPlace: 18},
      heldQuantity: 13,
      heldLocationQuantities: {'Main Store': 8, kUnassignedHoldLocation: 5},
    );
    final loose = movesHold('h8', mixed, 5);
    await MovesApp(
      [mixed],
      holds: [loose],
    ).pump(tester, StockOutScreen(holdAction: HoldActionArgs(hold: loose)));
    await press(tester, find.text('Choose the place to send from'));
    expect(find.text('10 pcs there now, 2 pcs can leave'), findsOneWidget);
    await press(tester, find.text('Main Store'));
    expect(find.text('Only 2 pcs can leave Main Store.'), findsOneWidget);
    expect(ready(tester), isFalse);
  });

  testWidgets('Stock In tells what came of Undo', (tester) async {
    final app = MovesApp([tea], places: ['Main Store']);
    await app.pump(tester, StockInScreen(product: tea));
    await press(tester, find.text('+5'));
    await tester.ensureVisible(find.text('Add Stock'));
    await tester.tap(find.text('Add Stock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(app.stock.calls, ['in tea 5 Main Store']);
    // The products are being loaded again. That is not "none".
    expect(app.products.refreshed, 1);
    expect(find.text('No Products Yet'), findsNothing);

    // The page closes itself, and Undo is still there.
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('the page before'), findsOneWidget);
    expect(find.text('Stock In'), findsNothing);
    app.stock.failWith = 'Some of it was sold already.';
    await tester.tap(find.text('Undo'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Some of it was sold already.'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('places and numbers follow the product', (tester) async {
    final app = MovesApp([
      tea,
      movesProduct('oil', 'Oil 1L', at: const {longPlace: 9}),
    ]);
    await app.pump(tester, StockTransferScreen(product: tea));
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

  testWidgets('three boxes and nothing loose is a count', (tester) async {
    final app = MovesApp([gift]);
    await app.pump(tester, StockAdjustmentScreen(product: gift));
    await press(tester, find.text('Select location'));
    await press(tester, find.text('Main Store'));
    await tester.enterText(find.byType(TextField).first, '3');
    await tester.pumpAndSettle();
    expect(find.text('1 box 4 pcs less than the app says'), findsOneWidget);
    await press(tester, find.text('Save correction'));
    expect(app.stock.calls, ['count gift 72 Main Store']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('kept-aside stock is found by name, and freed in part', (
    tester,
  ) async {
    for (final screen in const [HoldListScreen(), StockReleaseScreen()]) {
      await shop().pump(tester, screen);
      // The name that stands on the card.
      await tester.enterText(find.byType(TextField).first, 'ganesh');
      await tester.pumpAndSettle();
      expect(find.textContaining('Shree Ganesh'), findsOneWidget);
      expect(find.text(rice.name), findsNothing);
    }

    final app = MovesApp([rice], holds: [holds.first]);
    await app.pump(tester, const StockReleaseScreen());
    final field = find.widgetWithText(TextField, 'How many');
    expect(valueOf(tester, field).text, '20');
    await tester.enterText(field, '5');
    await press(tester, find.text('Free'));
    expect(app.stock.calls, ['free h1 5']);
    app.stock.show([movesHold('h1', rice, 15, challan: 'CH-1')]);
    await tester.pumpAndSettle();
    // It still said 20, which is more than there is.
    expect(valueOf(tester, field).text, '15');
  });

  testWidgets('goods of an order are free only when it is really gone', (
    tester,
  ) async {
    final hold = [holds.last];
    // Not loaded yet. It offered to free the goods of a live order.
    await MovesApp(
      [gift],
      holds: hold,
      ordersLoading: true,
    ).pump(tester, const StockReleaseScreen(), still: true);
    expect(find.text('Free'), findsNothing);
    expect(find.text('Cancel the order to free this stock.'), findsOneWidget);

    await MovesApp([
      gift,
    ], holds: hold).pump(tester, const StockReleaseScreen());
    expect(find.text('Free'), findsOneWidget);
    final app = MovesApp([gift], holds: hold);
    await app.pump(tester, const HoldListScreen());
    expect(find.text('Open the order'), findsNothing);
    await press(tester, find.text('Free or send').last);
    expect(app.opened.single.$1, AppRoutes.stockRelease);

    // A live one is sent from where its goods stand, without asking for it.
    final live = MovesApp([gift], holds: [holds[2]], orders: [order]);
    await live.pump(tester, const StockReleaseScreen());
    await press(tester, find.text('Send'));
    await press(tester, find.widgetWithText(FilledButton, 'Send'));
    expect(live.stock.calls, ['dispatch so1abc {0: 5} Main Store']);
  });

  testWidgets("the last button stands clear of the phone's own", (
    tester,
  ) async {
    const size = Size(390, 640);
    tester.view.padding = const FakeViewPadding(bottom: 48);
    for (final screen in [
      StockInScreen(product: tea),
      StockOutScreen(product: tea),
      DamageReportScreen(product: tea),
      StockTransferScreen(product: tea),
      StockAdjustmentScreen(product: tea),
      StockHoldScreen(product: tea),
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

  testWidgets('activity goes back to the very first change', (tester) async {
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
    await app.pump(tester, const ActivityTimelineScreen(), still: true);
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
    // The wheel at the end turned for ever.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('+99'), findsOneWidget);
  });

  testWidgets('bulk edit changes what was found and chosen', (tester) async {
    final green = movesProduct('green', 'Green Chai');
    final app = MovesApp([tea, green, soap, gift]);
    await app.pump(tester, const BulkEditScreen());
    await tester.enterText(find.byType(TextField), 'chai');
    await tester.pumpAndSettle();
    await press(tester, find.text('Choose all'));
    // It chose the whole shop.
    expect(find.text('2 chosen'), findsOneWidget);
    await press(tester, find.text('Next'));

    // Back again: the word is still there, and so is what it found.
    await press(tester, find.text('Back'));
    expect(find.widgetWithText(TextField, 'chai'), findsOneWidget);
    expect(find.text(soap.name), findsNothing);
    await press(tester, find.text('Next'));

    await press(tester, find.text('Low stock limit'));
    await press(tester, find.text('Next'));
    await press(tester, find.text('Next'));
    expect(find.text('Set a value for Low stock limit'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '25');
    await press(tester, find.text('Next'));
    expect(find.text('In 2 products'), findsOneWidget);
    expect(cut(tester, find.text('Change 2 products')), isFalse);
    await press(tester, find.text('Change 2 products'));
    expect(app.products.patches.single, {
      'tea': {'lowStockThreshold': 25},
      'green': {'lowStockThreshold': 25},
    });
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('bulk stock in does not add twice what was saved', (
    tester,
  ) async {
    final app = MovesApp([tea, soap, rice], places: ['Main Store']);
    await app.pump(tester, const BulkStockInScreen());
    for (final (i, product) in [tea, soap, rice].indexed) {
      if (i > 0) await press(tester, find.text('Add Another Item'));
      await press(tester, find.text('Tap to select a product'));
      await press(tester, find.text(product.name).last);
      await tester.enterText(find.byType(TextField).last, '${i + 1}');
      await tester.pumpAndSettle();
    }
    // A slip of the thumb on "back" does not throw it all away.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await press(tester, find.text('Cancel'));

    // Taking one out leaves each number with its product.
    await press(tester, find.byTooltip('Remove row').first);
    expect(valueOf(tester, find.byType(TextField).first).text, '2');

    app.stock
      ..failWith = 'No internet'
      ..failFor = 'rice';
    await press(tester, find.text('Save all 2 items'));
    expect(find.text('1 of 2 done. No internet'), findsOneWidget);
    expect(find.text(soap.name), findsNothing);
    app.stock.failWith = null;
    await press(tester, find.text('Save 1 item'));
    expect(app.stock.calls, ['in soap 2 Main Store', 'in rice 3 Main Store']);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('the page before'), findsOneWidget);
  });

  testWidgets('bulk stock in misses no row, also not one out of view', (
    tester,
  ) async {
    final app = MovesApp([tea, soap], places: ['Main Store']);
    await app.pump(
      tester,
      const BulkStockInScreen(),
      size: const Size(390, 520),
      still: true,
    );
    const rows = 9;
    for (var i = 0; i < rows; i++) {
      if (i > 0) await press(tester, find.text('Add Another Item'));
      await press(tester, find.text('Tap to select a product'));
      await press(tester, find.text(i == 0 ? soap.name : tea.name).last);
      // The first one gets no number.
      if (i > 0) await tester.enterText(find.byType(TextField).last, '1');
    }
    expect(find.text(soap.name), findsNothing);
    await press(tester, find.text('Save all $rows items'));
    // The other eight were saved, and nobody was told.
    expect(app.stock.calls, isEmpty);
    expect(find.text('Write how many for ${soap.name}.'), findsOneWidget);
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
