import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/screens/bills/bill_review_screen.dart';
import 'package:stock_management/services/bill_scan_service.dart';

import '../helpers/firebase_test_setup.dart';

BillScanResult _scan({
  BillLineStatus apples = BillLineStatus.matched,
  bool includeAmbiguous = true,
  bool includeUnmatched = true,
}) {
  return BillScanResult(
    supplierName: 'Metro Cash',
    billNumber: 'INV-1042',
    billDate: '2026-12-20',
    totalAmount: 186.5,
    lines: [
      BillScanLine(
        lineId: 'line-1',
        rawName: 'Fresh Apples (kg)',
        qty: 10,
        unit: 'kg',
        buyRate: 1.4,
        status: apples,
        matchedProduct: const BillCandidate(
          productId: 'p_apples',
          name: 'Fresh Apples (kg)',
          barcode: '89010001',
          currentStock: 15,
        ),
        beforeStock: 15,
        afterStock: 25,
      ),
      if (includeAmbiguous)
        BillScanLine(
          lineId: 'line-2',
          rawName: 'Cannula',
          qty: 5,
          unit: 'pcs',
          buyRate: 12,
          status: BillLineStatus.ambiguous,
          lowConfidenceQty: true,
          candidates: const [
            BillCandidate(
              productId: 'c18',
              name: 'Cannula 18G',
              currentStock: 100,
            ),
            BillCandidate(
              productId: 'c20',
              name: 'Cannula 20G',
              currentStock: 80,
            ),
          ],
        ),
      if (includeUnmatched)
        BillScanLine(
          lineId: 'line-3',
          rawName: 'Unknown Masala 200g',
          qty: 3,
          unit: 'pcs',
          buyRate: 40,
          status: BillLineStatus.unmatched,
          createNew: true,
          lowConfidenceRate: true,
          newItem: BillNewItem(
            name: 'Unknown Masala 200g',
            qty: 3,
            unit: 'pcs',
            buyRate: 40,
          ),
        ),
    ],
  );
}

Widget _host(BillScanResult scan, {BillCommitFn? onCommit}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: BillReviewScreen(scan: scan, onCommit: onCommit),
  );
}

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('matched row shows SKU, qty, rate and before-after preview', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(
      _host(_scan(includeAmbiguous: false, includeUnmatched: false)),
    );
    expect(find.text('In your shop'), findsOneWidget);
    expect(find.textContaining('Fresh Apples (kg)'), findsWidgets);
    expect(find.text('Stock goes from 15 to 25'), findsOneWidget);
    expect(find.text('Add 1 item to stock'), findsOneWidget);
  });

  testWidgets('amber row blocks commit until a candidate is picked', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(_host(_scan(includeUnmatched: false)));
    expect(find.text('Choose which'), findsOneWidget);
    expect(find.text('1 item still needs a choice'), findsOneWidget);
    final blocked = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, '1 item still needs a choice'),
    );
    expect(blocked.onPressed, isNull);

    await tester.tap(find.text('Cannula 18G'));
    await tester.pump();
    expect(find.text('Choose which'), findsNothing);
    expect(find.text('Add 2 items to stock'), findsOneWidget);
    final open = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Add 2 items to stock'),
    );
    expect(open.onPressed, isNotNull);
  });

  testWidgets('unmatched row is prefilled and can stay as create-new', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(_host(_scan(includeAmbiguous: false)));
    expect(find.text('New item'), findsOneWidget);
    expect(find.text('Unknown Masala 200g'), findsWidgets);
    expect(find.text('Create & add stock'), findsOneWidget);
    expect(find.text('Link to a product you have'), findsOneWidget);
    expect(find.text('Check the price'), findsOneWidget);
  });

  testWidgets('confirm writes only after tap and then locks the screen', (
    tester,
  ) async {
    var writes = 0;
    await _phone(tester);
    await tester.pumpWidget(
      _host(
        _scan(includeAmbiguous: false, includeUnmatched: false),
        onCommit: (bill) async {
          writes += 1;
          return const BillCommitResult(success: true, added: 1);
        },
      ),
    );
    expect(writes, 0);
    await tester.tap(find.text('Add 1 item to stock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(writes, 1);
    expect(find.text('1 item added to stock'), findsOneWidget);
    expect(find.text('Scan next bill'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Add 1 item to stock'), findsNothing);
  });

  testWidgets('typing 12 in qty keeps focus and updates preview', (
    tester,
  ) async {
    await _phone(tester);
    final scan = _scan(includeAmbiguous: false, includeUnmatched: false);
    await tester.pumpWidget(_host(scan));

    final qtyField = find.widgetWithText(TextFormField, '10');
    await tester.tap(qtyField);
    await tester.pump();
    await tester.enterText(qtyField, '12');
    await tester.pump();

    expect(scan.lines.first.qty, 12);
    expect(find.text('Stock goes from 15 to 27'), findsOneWidget);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.widgetWithText(TextFormField, '12'),
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
  });

  testWidgets('success false shows error and does not lock as success', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(
      _host(
        _scan(includeAmbiguous: false, includeUnmatched: false),
        onCommit: (_) async => const BillCommitResult(
          success: false,
          added: 0,
          message: 'Backend rejected bill',
        ),
      ),
    );
    await tester.tap(find.text('Add 1 item to stock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Backend rejected bill'), findsOneWidget);
    expect(find.text('Scan next bill'), findsNothing);
    expect(find.text('Add 1 item to stock'), findsOneWidget);
  });

  testWidgets('cancelling Link to a product does not flip createNew to false', (
    tester,
  ) async {
    await _phone(tester);
    final scan = _scan(includeAmbiguous: false);
    final unmatched = scan.lines.last;
    expect(unmatched.createNew, isTrue);

    await tester.pumpWidget(_host(scan));
    await tester.tap(find.text('Link to a product you have'));
    await tester.pumpAndSettle();
    // Dismiss bottom sheet without selecting a product.
    Navigator.of(tester.element(find.text('Search'))).pop();
    await tester.pumpAndSettle();

    expect(unmatched.createNew, isTrue);
  });

  testWidgets('zero qty disables confirm button', (tester) async {
    await _phone(tester);
    await tester.pumpWidget(
      _host(_scan(includeAmbiguous: false, includeUnmatched: false)),
    );

    await tester.enterText(find.widgetWithText(TextFormField, '10'), '0');
    await tester.pump();

    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Add 1 item to stock'),
    );
    expect(button.onPressed, isNull);
  });

  /// Two boxes, and the server is not sure of which product.
  BillScanResult boxes({
    bool? addsUp = true,
    String checkNote = 'The rows add up to the total of the bill.',
    bool? gstInPrice,
    DateTime? alreadyAdded,
    String status = 'ambiguous',
  }) => BillScanResult.fromJson({
    'supplier_name': 'Om Sai Agencies',
    'adds_up': addsUp,
    'check_note': checkNote,
    'gst_in_price': gstInPrice,
    'already_added': alreadyAdded?.toIso8601String(),
    'lines': [
      {
        'line_id': 'line-1',
        'raw_name': 'KURKURE MM',
        'qty': 48,
        'unit': 'pcs',
        'buy_rate': 7.6,
        'status': status,
        'said_qty': 2,
        'said_unit': 'BOX',
        'note': 'Please check this one.',
        'before_stock': status == 'matched' ? 30 : null,
        'after_stock': status == 'matched' ? 78 : null,
        'matched_product': status == 'matched' ? _small : null,
        'candidates': [_small, if (status != 'matched') _large],
        'new_item': status == 'matched'
            ? null
            : {
                'name': 'KURKURE MM',
                'qty': 2,
                'unit': 'box',
                'buy_rate': 182.4,
              },
      },
    ],
  });

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  String textIn(WidgetTester tester, String label) =>
      tester.widget<TextFormField>(field(label)).controller!.text;

  testWidgets('another product brings its own count and price', (tester) async {
    await _phone(tester);
    final scan = boxes();
    await tester.pumpWidget(_host(scan));
    expect(textIn(tester, 'How many'), '48');
    expect(find.text('2 BOX = 48 pcs'), findsOneWidget);
    expect(find.text('Please check this one.'), findsOneWidget);

    await tester.tap(find.text('Kurkure Masala Munch 85g'));
    await tester.pump();
    expect(textIn(tester, 'How many'), '24');
    expect(textIn(tester, 'Buying price'), '15.20');
    expect(find.text('2 BOX = 24 pcs'), findsOneWidget);
    expect(find.text('Stock goes from 5 to 29'), findsOneWidget);
    expect(find.text('Please check this one.'), findsNothing);
  });

  testWidgets('a number the owner wrote stays when a product is chosen', (
    tester,
  ) async {
    await _phone(tester);
    final scan = boxes();
    await tester.pumpWidget(_host(scan));
    await tester.enterText(field('How many'), '50');
    await tester.pump();
    await tester.tap(find.text('Kurkure Masala Munch 85g'));
    await tester.pump();
    expect(textIn(tester, 'How many'), '50');
    expect(find.text('Stock goes from 5 to 55'), findsOneWidget);
  });

  testWidgets('a wrong match can be changed, and blocks until it is', (
    tester,
  ) async {
    await _phone(tester);
    final scan = boxes(status: 'matched');
    await tester.pumpWidget(_host(scan));
    expect(find.text('Stock goes from 30 to 78'), findsOneWidget);
    await tester.tap(find.text('Not this one?'));
    await tester.pump();
    expect(find.text('Which of your products is it?'), findsOneWidget);
    expect(find.text('1 item still needs a choice'), findsOneWidget);
    await tester.tap(find.text('It is new'));
    await tester.pump();
    expect(scan.lines.single.createNew, isTrue);
    expect(find.text('Add 1 item to stock'), findsOneWidget);
  });

  testWidgets('the table of a computer tells the same as the phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await setupFirebaseForTests();
    final scan = boxes(gstInPrice: false);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => BillingSettingsProvider(),
        child: _host(scan),
      ),
    );
    expect(tester.takeException(), isNull);
    // One heading over all lines: this is the table.
    expect(find.text('Buying price'), findsOneWidget);
    expect(find.text('Please check this one.'), findsOneWidget);
    expect(
      find.text('The buying prices here are without GST.'),
      findsOneWidget,
    );
    expect(find.textContaining(', without GST.'), findsOneWidget);

    await tester.tap(find.text('Kurkure Masala Munch 85g'));
    await tester.pump();
    expect(find.text('2 BOX = 24 pcs'), findsOneWidget);
    expect(find.text('Please check this one.'), findsNothing);

    // Chosen wrongly: that can be taken back here too.
    await tester.tap(find.text('Not this one?'));
    await tester.pump();
    expect(find.text('Which of your products is it?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('whether the bill adds up is told once, at the top', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(_host(boxes(gstInPrice: false)));
    expect(
      find.text('The rows add up to the total of the bill.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(
      find.text('The buying prices here are without GST.'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _host(boxes(addsUp: false, checkNote: 'A row may be missing.')),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
  });

  testWidgets('a bill that was added before says so, and can still be added', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(
      _host(boxes(status: 'matched', alreadyAdded: DateTime(2026, 12, 18))),
    );
    expect(
      find.text(
        'You added this bill on 18 Dec 2026. '
        'If you add it again, the stock goes in twice.',
      ),
      findsOneWidget,
    );
    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Add 1 item to stock'),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('a reply from an older server shows no empty box', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(_host(_scan()));
    expect(find.textContaining('total of the bill'), findsNothing);
    expect(find.byIcon(Icons.info_rounded), findsNothing);
  });
}

const _small = {
  'product_id': 'small',
  'name': 'Kurkure Masala Munch 40g',
  'current_stock': 30,
  'unit': 'pcs',
  'qty': 48,
  'buy_rate': 7.6,
  'note': 'Please check this one.',
};
const _large = {
  'product_id': 'large',
  'name': 'Kurkure Masala Munch 85g',
  'current_stock': 5,
  'unit': 'pcs',
  'qty': 24,
  'buy_rate': 15.2,
  'note': '',
};
