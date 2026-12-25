import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/bills/bill_review_screen.dart';
import 'package:stock_management/screens/bulk/bulk_edit_screen.dart';
import 'package:stock_management/screens/bulk/bulk_stock_in_screen.dart';
import 'package:stock_management/screens/excel/excel_export_screen.dart';
import 'package:stock_management/screens/excel/excel_import_screen.dart';
import 'package:stock_management/screens/excel/excel_update_screen.dart';
import 'package:stock_management/screens/labels/label_picture.dart';
import 'package:stock_management/screens/labels/label_print_screen.dart';
import 'package:stock_management/screens/products/add_edit_product_screen.dart';
import 'package:stock_management/screens/products/product_tidy_screen.dart';
import 'package:stock_management/screens/products/variant_generator_screen.dart';
import 'package:stock_management/screens/stock/damage_report_screen.dart';
import 'package:stock_management/screens/stock/stock_adjustment_screen.dart';
import 'package:stock_management/screens/stock/stock_hold_screen.dart';
import 'package:stock_management/screens/stock/stock_in_screen.dart';
import 'package:stock_management/screens/stock/stock_out_screen.dart';
import 'package:stock_management/screens/stock/stock_release_screen.dart';
import 'package:stock_management/screens/stock/stock_transfer_screen.dart';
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

BillScanResult bill() => BillScanResult(
  supplierName: 'Metro Cash',
  billNumber: 'INV-1042',
  billDate: '2026-12-20',
  totalAmount: 186.5,
  lines: [
    BillScanLine(
      lineId: '1',
      rawName: 'Fresh Apples',
      qty: 10,
      unit: 'kg',
      buyRate: 1.4,
      status: BillLineStatus.matched,
      matchedProduct: const BillCandidate(
        productId: 'a',
        name: longName,
        currentStock: 15,
      ),
      beforeStock: 15,
      afterStock: 25,
    ),
    BillScanLine(
      lineId: '2',
      rawName: 'Cannula',
      qty: 5,
      unit: 'pcs',
      buyRate: 12,
      status: BillLineStatus.ambiguous,
      lowConfidenceQty: true,
      candidates: const [
        BillCandidate(productId: 'c18', name: 'Cannula 18G', currentStock: 100),
      ],
    ),
    BillScanLine(
      lineId: '3',
      rawName: 'Unknown Masala 200g',
      qty: 3,
      unit: 'pcs',
      buyRate: 40,
      status: BillLineStatus.unmatched,
      createNew: true,
      newItem: BillNewItem(
        name: 'Unknown Masala 200g',
        qty: 3,
        unit: 'pcs',
        buyRate: 40,
      ),
    ),
  ],
);

/// Every page, and the words that must be seen without scrolling: mostly what
/// the marigold button says.
final pages = <(Widget Function(), List<String>)>[
  (StockInScreen.new, ['Add Stock', 'Scan Supplier Bill', 'Today']),
  (() => StockInScreen(product: gift), ['Add Stock', 'Last changes', '+48']),
  (StockOutScreen.new, ['Remove Stock']),
  (() => StockOutScreen(product: gift), ['Remove Stock', 'Last changes']),
  (
    () => StockOutScreen(holdAction: HoldActionArgs(hold: holds.first)),
    ['Send stock', 'Kept-aside stock', 'Cancel'],
  ),
  (StockTransferScreen.new, ['Transfer Stock']),
  (() => StockTransferScreen(product: gift), ['Transfer Stock', 'From *']),
  (DamageReportScreen.new, ['Report Damage', 'Water damage']),
  (() => DamageReportScreen(product: gift), ['Report Damage']),
  (StockAdjustmentScreen.new, ['Save correction', 'Your count']),
  (() => StockAdjustmentScreen(product: gift), ['Save correction']),
  (
    StockHoldScreen.new,
    ['Keep aside', 'Free or send what is kept aside', 'See what is kept aside'],
  ),
  (() => StockHoldScreen(product: gift), ['Keep aside', 'How many']),
  (StockReleaseScreen.new, ['Free', 'Send', 'Send it instead']),
  (BulkStockInScreen.new, ['Save', 'Where all of it goes']),
  (BulkEditScreen.new, ['Choose all', 'What to change', 'Low stock limit']),
  (
    () => const BulkEditScreen(initialIds: {'gift', 'tea'}),
    ['Change 2 products', '2 chosen', 'Only chosen'],
  ),
  (
    ExcelImportScreen.new,
    ['Choose a file', 'Get an empty file', 'What goes in the file'],
  ),
  (ExcelExportScreen.new, ['Make the file', 'CSV file']),
  (ExcelUpdateScreen.new, ['Get the file', 'I have the changed file']),
  (LabelPrintScreen.new, ['Add low stock', 'Add product', 'Paper']),
  (
    () => LabelPrintScreen(initialProduct: gift),
    ['Print 1 label', 'Save PDF', 'How many labels'],
  ),
  (
    () => BillReviewScreen(scan: bill()),
    ['1 item still needs a choice', 'Cancel'],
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

final class _File extends PlatformFile {
  _File(this.name, this._bytes);

  @override
  final String name;
  final Uint8List _bytes;

  @override
  Uri get uri => Uri.parse('content://documents/1');
  @override
  XFile get xFile => XFile.fromData(_bytes, name: name);
  @override
  int? lengthSync() => _bytes.length;
  @override
  Future<int?> length() async => _bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => _bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

class _Picker extends FilePickerPlatform {
  _Picker(this.file);
  final PlatformFile file;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => file;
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

  testWidgets('Stock In goes by keys, one product after the other', (
    tester,
  ) async {
    final app = shop();
    await open(tester, app, const StockInScreen());
    expect(searching(), isTrue);
    await find1(tester, 'soap');
    // Two places: the cursor is on the first of them.
    expect(find.text('20 pcs'), findsOneWidget);
    await enterKey(tester);
    await type(tester, '5');
    // What will be there is seen before it is saved.
    expect(find.text('25 pcs'), findsOneWidget);
    expect(find.text('17 pcs'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(app.stock.calls, ['in soap 5 Main Store']);
    expect(find.text('Added 5 pcs to Soap 100g. Undo?'), findsOneWidget);
    // The page stays, and waits for the next one.
    expect(find.text('Stock In'), findsOneWidget);
    expect(searching(), isTrue);

    // The place of the last one is chosen, so it is only the number.
    await find1(tester, 'chai');
    await type(tester, '7');
    await enter(tester);
    expect(app.stock.calls.last, 'in tea 7 Main Store');
    await later(tester);
  });

  testWidgets('Stock In for one product closes itself as before', (
    tester,
  ) async {
    final app = shop();
    await open(tester, app, StockInScreen(product: tea));
    expect(find.text('Change'), findsOneWidget);
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pumpAndSettle();
    await type(tester, '2');
    await enter(tester);
    expect(app.stock.calls, ['in tea 2 Main Store']);
    await later(tester);
    expect(find.text('the page before'), findsOneWidget);
  });

  testWidgets('boxes and loose pieces are typed one after the other', (
    tester,
  ) async {
    final app = shop();
    await open(tester, app, const StockInScreen());
    await find1(tester, 'ribbon');
    await enterKey(tester);
    await type(tester, '2');
    await enter(tester);
    await type(tester, '3');
    expect(find.text('= 51 pcs'), findsOneWidget);
    await enter(tester);
    expect(app.stock.calls, ['in gift 51 Main Store']);
    await later(tester);
  });

  testWidgets('Stock Out asks, and Enter says yes', (tester) async {
    final app = shop(items: [tea, soap]);
    app.stock.holds = [];
    await open(tester, app, const StockOutScreen());
    // What is wrong is said, and nothing is sent.
    await press(tester, 'Remove Stock');
    expect(find.text('Choose the product that goes out'), findsOneWidget);
    expect(find.text('Enter quantity'), findsOneWidget);

    await find1(tester, 'chai');
    await type(tester, '40');
    expect(find.text('Only 28 pcs can leave Main Store.'), findsOneWidget);
    await enter(tester);
    expect(find.text('Confirm Stock Out'), findsNothing);
    await type(tester, '20');
    expect(find.text('8 pcs'), findsWidgets);
    expect(find.text('This is low. The limit is 10 pcs.'), findsOneWidget);
    await enter(tester);
    expect(find.text('Confirm Stock Out'), findsOneWidget);
    await enterKey(tester);
    expect(app.stock.calls, ['out tea 20 Main Store']);
    expect(find.text('Removed 20 pcs of Masala Chai 250g.'), findsOneWidget);
    expect(find.text('Order more'), findsOneWidget);
    expect(searching(), isTrue);
    await later(tester);
  });

  testWidgets('No to the question sends nothing', (tester) async {
    final app = shop(items: [tea])..stock.holds = [];
    await open(tester, app, StockOutScreen(product: tea));
    await type(tester, '4');
    await enter(tester);
    // Tab stands on "Cancel", and Enter then presses that.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await enterKey(tester);
    expect(find.text('Confirm Stock Out'), findsNothing);
    expect(app.stock.calls, isEmpty);
    expect(find.text('24 pcs'), findsWidgets);
  });

  testWidgets('a second Transfer goes the same way', (tester) async {
    final app = shop();
    await open(tester, app, const StockTransferScreen());
    await find1(tester, 'soap');
    // It is in two places, so both are asked.
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pumpAndSettle();
    expect(find.text('12 pcs can leave here'), findsOneWidget);
    await enterKey(tester);
    await type(tester, '4');
    // Less here, more there.
    expect(find.text('8 pcs'), findsWidgets);
    expect(find.text('12 pcs'), findsWidgets);
    await enter(tester);
    await enterKey(tester);
    expect(app.stock.calls, ['move soap 4 Main Store to $longPlace']);

    await find1(tester, 'chai');
    await type(tester, '6');
    await enter(tester);
    await enterKey(tester);
    expect(app.stock.calls.last, 'move tea 6 Main Store to $longPlace');
    await later(tester);
  });

  testWidgets('Damage: after the number comes what happened', (tester) async {
    final app = shop();
    await open(tester, app, const DamageReportScreen());
    await find1(tester, 'chai');
    await type(tester, '1');
    await enter(tester);
    await type(tester, 'Fell down');
    await press(tester, 'Report Damage');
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

  testWidgets('what is kept aside is a table to type in', (tester) async {
    final app = shop();
    await open(tester, app, const StockHoldScreen());
    await find1(tester, 'chai');
    await type(tester, '40');
    expect(find.text('More than what you have (28)'), findsOneWidget);
    await type(tester, '4');
    await enter(tester);
    expect(searching(), isTrue);
    await find1(tester, 'soap');
    await type(tester, '2');
    // The same one again goes to its line.
    await find1(tester, 'chai');
    await type(tester, '5');
    expect(find.text('2 products, 7 in all'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Challan No. *'),
      'CH-9',
    );
    await press(tester, 'Keep 2 products aside');
    expect(app.stock.calls, ['aside CH-9 tea 5, soap 2']);
    expect(find.text('2 products kept aside'), findsOneWidget);
    await later(tester);
  });

  testWidgets('kept-aside stock is freed and sent from the table', (
    tester,
  ) async {
    final app = shop();
    await open(tester, app, const StockReleaseScreen(), width: 1696);
    for (final heading in ['Product', 'For', 'Challan', 'Order', 'Since']) {
      expect(find.text(heading), findsOneWidget, reason: heading);
    }
    expect(
      find.text('Its order is gone. You can free this stock.'),
      findsOneWidget,
    );
    await press(tester, 'Kept aside');
    expect(order1(tester).first, 'Soap 100g');
    await press(tester, 'Product');
    expect(order1(tester).first, 'Masala Chai 250g');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Free').first);
    await tester.pumpAndSettle();
    expect(app.stock.calls, ['free h1 9']);
    await later(tester);

    await press(tester, 'Send it instead');
    expect(app.opened.single.$1, AppRoutes.stockOut);
    expect(app.opened.single.$2, isA<HoldActionArgs>());
  });

  testWidgets('a whole challan is freed at once', (tester) async {
    final app = shop();
    await open(tester, app, const StockReleaseScreen(initialChallan: 'CH-1'));
    expect(find.byTooltip('Clear challan filter'), findsOneWidget);
    await press(tester, 'Free all in CH-1');
    await press(tester, 'Free all');
    expect(app.stock.calls, ['free h1 9', 'free h2 10']);
    await later(tester);
  });

  testWidgets('a delivery is typed as a table', (tester) async {
    final app = shop();
    await open(tester, app, const BulkStockInScreen());
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pumpAndSettle();
    await find1(tester, 'chai');
    await type(tester, '10');
    expect(find.text('28 pcs now, 38 pcs after'), findsOneWidget);
    await enter(tester);
    expect(searching(), isTrue);
    // The list under the field does not come back with the last one in it.
    expect(find.text('28 pcs in stock'), findsNothing);
    await find1(tester, 'ribbon');
    await type(tester, '1');
    await enter(tester);
    await type(tester, '2');
    await enter(tester);
    await find1(tester, 'soap');
    // Nothing typed yet: said, and nothing is sent.
    await press(tester, 'Save all 3 items');
    expect(find.text('Write how many for Soap 100g.'), findsOneWidget);
    expect(app.stock.calls, isEmpty);
    await tester.tap(find.byTooltip('Remove').last);
    await tester.pumpAndSettle();
    await press(tester, 'Save all 2 items');
    expect(app.stock.calls, ['in tea 10 Main Store', 'in gift 26 Main Store']);
    expect(find.text('2 items added'), findsOneWidget);
    expect(find.text('Bulk Stock In'), findsOneWidget);
    await later(tester);
  });

  testWidgets('Bulk Edit is one page, and shows the new value in the rows', (
    tester,
  ) async {
    await open(tester, shop(), const BulkEditScreen());
    expect(order1(tester).first, tea.name);
    await press(tester, 'Product');
    expect(order1(tester).first, tea.name);
    await press(tester, 'Product');
    expect(order1(tester).first, soap.name);

    // A click anywhere in the row.
    await press(tester, tea.name);
    await press(tester, soap.name);
    expect(find.text('2 chosen'), findsOneWidget);
    ShimmerButton save() => tester.widget(find.byType(ShimmerButton));
    expect(save().onPressed, isNull);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'New low stock limit'),
      '33',
    );
    await tester.pumpAndSettle();
    expect(find.text('33'), findsNWidgets(3));
    await press(tester, 'Change 2 products');
    expect(find.text('Change 2 products?'), findsOneWidget);
    expect(find.text('Low stock limit: 33'), findsOneWidget);
    await press(tester, 'Cancel');

    await press(tester, 'Only chosen');
    expect(order1(tester), [soap.name, tea.name]);
    await press(tester, 'Choose none');
    expect(find.text('None chosen yet'), findsWidgets);
  });

  testWidgets('Excel Import shows the file as a table beside the steps', (
    tester,
  ) async {
    final before = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _Picker(
      _File(
        'stock.csv',
        utf8.encode(
          'Product Name,Category,Company,Quantity,Cost Price,Selling Price\n'
          'Assam Tea,Tea,Tata,20,80,100\n'
          'Basmati Rice 5kg,Rice,,7,400,520\n',
        ),
      ),
    );
    addTearDown(() => FilePickerPlatform.instance = before);
    for (final width in const [1028.0, 1216.0, 1696.0]) {
      await open(tester, shop(), const ExcelImportScreen(), width: width);
      await press(tester, 'Choose a file');
      expect(tester.takeException(), isNull);
      for (final heading in ['Name', 'Category', 'Quantity', 'Cost', 'Sell']) {
        expect(find.text(heading), findsOneWidget, reason: heading);
      }
      expect(order1(tester), ['1. Assam Tea', '2. Basmati Rice 5kg']);
      await press(tester, 'Quantity');
      await press(tester, 'Quantity');
      expect(order1(tester).first, '2. Basmati Rice 5kg');
      expect(find.text('Import 2 products').hitTestable(), findsOneWidget);
      for (final words in [
        'Choose another file',
        'Something in the wrong place?',
        'Fill my lists from my products',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      expect(find.byTooltip('Remove'), findsOneWidget);
    }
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

  testWidgets('a scanned bill is a table with what is to choose under it', (
    tester,
  ) async {
    BillScanResult? sent;
    await open(
      tester,
      shop(),
      BillReviewScreen(
        scan: bill(),
        onCommit: (scan) async {
          sent = scan;
          return const BillCommitResult(success: true, added: 3);
        },
      ),
    );
    for (final heading in ['Product', 'How many', 'Buying price', 'In stock']) {
      expect(find.text(heading), findsOneWidget, reason: heading);
    }
    expect(find.text('Check how many'), findsOneWidget);
    expect(find.text('Another one'), findsOneWidget);
    expect(find.text('It is new'), findsOneWidget);
    expect(find.text('Link to a product you have'), findsOneWidget);
    await press(tester, 'Cannula 18G');
    await press(tester, 'Add 3 items to stock');
    expect(sent?.lines, hasLength(3));
    expect(find.text('3 items added to stock'), findsOneWidget);
    expect(find.text('Scan next bill'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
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
