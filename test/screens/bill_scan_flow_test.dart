import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/screens/bills/bill_scan_flow.dart';
import 'package:stock_management/services/bill_scan_service.dart';
import 'package:stock_management/services/goods_from_photo.dart';

/// A one-point PNG, so that a page can be drawn; [mark] tells pages apart.
BillPage _photo(int mark) => BillPage(
  Uint8List.fromList([
    ...base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    ),
    mark,
  ]),
);

final _pdf = BillPage(Uint8List.fromList(utf8.encode('%PDF-1.7 bill')));

const _bill = BillScanResult(
  supplierName: 'Om Sai Agencies',
  billNumber: '7',
  billDate: '2026-12-19',
  totalAmount: 100,
  lines: [
    BillScanLine(
      rawName: 'Tea',
      qty: 5,
      unit: 'pcs',
      buyRate: 20,
      status: BillLineStatus.unmatched,
    ),
  ],
);

void main() {
  late List<int> asked;
  late List<List<BillPage>> scanned;
  late List<RouteSettings> opened;

  setUp(() {
    asked = [];
    scanned = [];
    opened = [];
  });

  /// What was read stands in "Goods came in", with its pages to look at.
  void expectList(int pages) {
    expect(opened.single.name, AppRoutes.goodsIn);
    final bill = opened.single.arguments! as BillOnPhoto;
    expect(bill.scan, _bill);
    expect(bill.pages, hasLength(pages));
  }

  /// Opens the flow, and answers each time photos are asked for with the next
  /// of [answers].
  Future<void> start(
    WidgetTester tester,
    String source,
    List<List<BillPage> Function()> answers, {
    BillScanFn? scanner,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final left = [...answers];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        onGenerateRoute: (settings) {
          opened.add(settings);
          return MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('the list')),
          );
        },
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => BillScanFlow.start(
                context,
                picker: (_, most) async {
                  asked.add(most);
                  return left.removeAt(0)();
                },
                scanner:
                    scanner ??
                    (pages) async {
                      scanned.add([...pages]);
                      return _bill;
                    },
              ),
              child: const Text('Scan'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(source));
    await tester.pumpAndSettle();
  }

  testWidgets('one photo is looked at, read, and shown to check', (
    tester,
  ) async {
    await start(tester, 'Camera', [
      () => [_photo(1)],
    ]);
    expect(find.text('1 page'), findsOneWidget);
    expect(scanned, isEmpty);
    await tester.tap(find.text('Read this bill'));
    await tester.pumpAndSettle();
    expect(scanned.single, hasLength(1));
    expectList(1);
  });

  for (final (code, again) in [('used_up', false), ('ocr_timeout', true)]) {
    testWidgets('after "$code" trying again is offered: $again', (
      tester,
    ) async {
      await start(
        tester,
        'Camera',
        [
          () => [_photo(1)],
        ],
        scanner: (_) async => throw BillScanException('Told why.', code: code),
      );
      await tester.tap(find.text('Read this bill'));
      await tester.pumpAndSettle();
      expect(find.text('Told why.'), findsOneWidget);
      expect(
        find.text('Try again'),
        again ? findsOneWidget : findsNothing,
        reason: 'the AI comes back next month, not in a minute',
      );
      await tester.tap(find.text(again ? 'Cancel' : 'OK'));
      await tester.pumpAndSettle();
      expect(find.text('Told why.'), findsNothing);
    });
  }

  testWidgets('a second page is read together with the first', (tester) async {
    final (one, two) = (_photo(1), _photo(2));
    await start(tester, 'Camera', [
      () => [one],
      () => [two],
    ]);
    await tester.tap(find.text('Add another page'));
    await tester.pumpAndSettle();
    expect(find.text('2 pages'), findsOneWidget);
    await tester.tap(find.text('Read this bill'));
    await tester.pumpAndSettle();
    expect(scanned.single, [one, two]);
    expect(asked, [6, 5]);
    expectList(2);
  });

  testWidgets('changing one\'s mind about a second page keeps the first', (
    tester,
  ) async {
    await start(tester, 'Camera', [
      () => [_photo(1)],
      () => [],
    ]);
    await tester.tap(find.text('Add another page'));
    await tester.pumpAndSettle();
    expect(find.text('1 page'), findsOneWidget);
    await tester.tap(find.text('Read this bill'));
    await tester.pumpAndSettle();
    expect(scanned.single, hasLength(1));
  });

  testWidgets('six pages are the most, whatever the gallery gives', (
    tester,
  ) async {
    await start(tester, 'Gallery', [
      () => [for (var i = 0; i < 9; i++) _photo(i)],
    ]);
    expect(find.text('6 pages'), findsOneWidget);
    await tester.tap(find.text('Add another page'));
    await tester.pumpAndSettle();
    expect(asked, [6]);
    await tester.tap(find.text('Read this bill'));
    await tester.pumpAndSettle();
    expect(scanned.single, hasLength(6));
  });

  testWidgets('a PDF is read at once: all its pages are in it', (tester) async {
    await start(tester, 'PDF', [
      () => [_pdf],
    ]);
    expect(find.text('Read this bill'), findsNothing);
    expect(scanned.single, [_pdf]);
  });

  testWidgets('nothing is sent when nothing was chosen, or on Cancel', (
    tester,
  ) async {
    await start(tester, 'Gallery', [() => []]);
    expect(find.text('Scan'), findsOneWidget);
    await start(tester, 'Camera', [
      () => [_photo(1)],
    ]);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(scanned, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a camera that will not open says so in simple words', (
    tester,
  ) async {
    await start(tester, 'Camera', [() => throw StateError('no camera')]);
    expect(find.text('Could not open that. Please try again.'), findsOneWidget);
    expect(find.textContaining('StateError'), findsNothing);
  });

  testWidgets('a bill that could not be read can be tried again', (
    tester,
  ) async {
    var times = 0;
    await start(
      tester,
      'Camera',
      [
        () => [_photo(1)],
      ],
      scanner: (_) async {
        if (++times == 1) throw BillScanException('This photo is too dark.');
        return _bill;
      },
    );
    await tester.tap(find.text('Read this bill'));
    await tester.pumpAndSettle();
    expect(find.text('This photo is too dark.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(times, 2);
    expectList(1);
  });
}
