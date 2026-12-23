import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/screens/bills/bill_review_screen.dart';
import 'package:stock_management/services/bill_scan_service.dart';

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
    expect(find.text('✓ Matched'), findsOneWidget);
    expect(find.textContaining('Fresh Apples (kg)'), findsWidgets);
    expect(find.textContaining('Before → After'), findsOneWidget);
    expect(find.textContaining('15 → 25'), findsOneWidget);
    expect(find.text('Confirm & Add 1 items'), findsOneWidget);
  });

  testWidgets('amber row blocks commit until a candidate is picked', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(_host(_scan(includeUnmatched: false)));
    expect(find.text('⚠ Pick item'), findsOneWidget);
    expect(find.text('Check 1 yellow items to go on'), findsOneWidget);
    final blocked = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Check 1 yellow items to go on'),
    );
    expect(blocked.onPressed, isNull);

    await tester.tap(find.text('Cannula 18G (100)'));
    await tester.pump();
    expect(find.text('⚠ Pick item'), findsNothing);
    expect(find.text('Confirm & Add 2 items'), findsOneWidget);
    final open = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Confirm & Add 2 items'),
    );
    expect(open.onPressed, isNotNull);
  });

  testWidgets('unmatched row is prefilled and can stay as create-new', (
    tester,
  ) async {
    await _phone(tester);
    await tester.pumpWidget(_host(_scan(includeAmbiguous: false)));
    expect(find.text('+ New item'), findsOneWidget);
    expect(find.text('Unknown Masala 200g'), findsWidgets);
    expect(find.text('Create & add stock'), findsOneWidget);
    expect(find.text('Link to a product you have'), findsOneWidget);
    expect(find.text('Check'), findsOneWidget);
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
    await tester.tap(find.text('Confirm & Add 1 items'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(writes, 1);
    expect(find.text('✓ 1 items added to stock'), findsOneWidget);
    expect(find.text('Scan next bill'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Confirm & Add 1 items'), findsNothing);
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
    expect(find.textContaining('15 → 27'), findsOneWidget);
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
    await tester.tap(find.text('Confirm & Add 1 items'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Backend rejected bill'), findsOneWidget);
    expect(find.text('Scan next bill'), findsNothing);
    expect(find.text('Confirm & Add 1 items'), findsOneWidget);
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
      find.widgetWithText(ElevatedButton, 'Confirm & Add 1 items'),
    );
    expect(button.onPressed, isNull);
  });
}
