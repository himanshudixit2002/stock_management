import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/screens/excel/bring_list_screen.dart';
import 'package:stock_management/screens/excel/excel_export_screen.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/excel_service.dart';
import 'package:stock_management/services/lists/list_files.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/sheet_file.dart';
import 'package:stock_management/utils/date_formats.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/app_list_row.dart';

import '../../helpers/firebase_test_setup.dart';
import '../products/product_test_app.dart' show staffWithout;
import 'make_test_app.dart';

class _Bills extends BillingProvider {
  _Bills(this.invoices);

  @override
  final List<InvoiceModel> invoices;
}

final _now = DateTime.now();

InvoiceModel _bill(String number, {DateTime? day, bool bought = false}) =>
    InvoiceModel(
      id: number,
      invoiceNumber: number,
      invoiceType: bought ? InvoiceType.purchase : InvoiceType.sales,
      customerId: bought ? '' : 'c1',
      customerName: bought ? '' : 'Nakoda Stores',
      vendorId: bought ? 'v1' : '',
      status: InvoiceStatus.sent,
      items: [
        InvoiceItem(
          productId: 'p',
          productName: 'Soap',
          quantity: 1,
          unitPrice: 100,
          costPrice: 61,
        ),
      ],
      subtotal: 100,
      grandTotal: 100,
      amountDue: 100,
      invoiceDate: day ?? _now,
      dueDate: day ?? _now,
      createdAt: _now,
      updatedAt: _now,
    );

void main() {
  setUpAll(setupFirebaseForTests);

  late MakeTestApp app;
  final saved = <ExportResult>[];
  final sent = <ExportResult>[];

  setUp(() {
    saved.clear();
    sent.clear();
  });

  Future<void> open(
    WidgetTester tester, {
    UserModel? user,
    List<InvoiceModel>? bills,
    bool keeps = true,
    Size size = const Size(390, 1500),
    double letters = 1,
    bool dark = false,
    bool desk = false,
  }) async {
    app = MakeTestApp(user: user);
    final db = DatabaseService.on(app.db, companyId: 'c1');
    final shop = app.db.collection('companies').doc('c1');
    for (final p in makeGoods()) {
      await shop.collection('products').doc(p.id).set(p.toMap());
    }
    await shop
        .collection('customers')
        .doc('c1')
        .set(
          CustomerModel(
            id: 'c1',
            name: 'Nakoda Stores',
            phone: '9811100005',
            createdAt: _now,
            updatedAt: _now,
          ).toMap(),
        );
    await shop
        .collection('vendors')
        .doc('v1')
        .set(
          VendorModel(
            id: 'v1',
            name: 'Mangal Tailors',
            createdAt: _now,
            updatedAt: _now,
          ).toMap(),
        );
    final page = ChangeNotifierProvider<BillingProvider>.value(
      value: _Bills(
        bills ??
            [
              _bill('INV-1'),
              _bill('INV-0', day: DateTime(_now.year, _now.month - 1, 5)),
              _bill('PB-1', bought: true),
            ],
      ),
      child: ExcelExportScreen(
        db: db,
        save: (file) async {
          saved.add(file);
          return keeps;
        },
        send: (file) async => sent.add(file),
      ),
    );
    await app.pump(
      tester,
      desk ? DeskScope(menu: true, child: page) : page,
      size: size,
      letters: letters,
      dark: dark,
    );
  }

  Future<void> tap(WidgetTester tester, String words) async {
    final found = find.textContaining(words);
    await tester.ensureVisible(found.last);
    await tester.pumpAndSettle();
    await tester.tap(found.hitTestable().last);
    // The file is made after a moment, so that the wheel can turn.
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
  }

  List<SheetTable> sheetsOf(ExportResult file) =>
      openSheets(Uint8List.fromList(file.bytes));
  List<String> headingsOf(SheetTable sheet) => [
    for (final cell in sheet.rows.first.cells) cell?.text ?? '',
  ];
  Future<List<Map<String, dynamic>>> notes() async => [
    for (final doc
        in (await app.db.collection('companies/c1/auditLogs').get()).docs)
      doc.data(),
  ];

  testWidgets('the products, and a line for the book', (tester) async {
    await open(tester);
    await tap(tester, 'Save on this phone');
    final file = saved.single;
    expect(file.fileName, contains('products'));
    expect(file.fileName, endsWith('.xlsx'));
    final sheets = sheetsOf(file);
    expect([for (final s in sheets) s.name], ['Products', 'As it was']);
    expect(sheets.first.rows, hasLength(makeGoods().length + 1));
    expect(headingsOf(sheets.first), contains('Buying price'));
    expect(find.textContaining('Your file is out'), findsOneWidget);
    final note = (await notes()).single;
    expect(note['action'], 'list_taken');
    expect(note['entityName'], 'Products');
    expect(note['userName'], app.user.name);
    expect(note['changes']['lines'], makeGoods().length);
    // It is said of this file, and of no other.
    await tap(tester, 'Customers');
    expect(find.textContaining('Your file is out'), findsNothing);
  });

  testWidgets('closing the window that asks where to is no file', (
    tester,
  ) async {
    await open(tester, keeps: false);
    await tap(tester, 'Save on this phone');
    expect(find.textContaining('Your file is out'), findsNothing);
    expect(await notes(), isEmpty);
  });

  testWidgets('customers with what they owe, and sent on', (tester) async {
    await open(tester);
    await tap(tester, 'Customers');
    await tap(tester, 'Send it');
    final sheets = sheetsOf(sent.single);
    expect(sheets.first.name, 'Customers');
    final row = sheets.first.rows[1];
    final headings = headingsOf(sheets.first);
    expect(row[0]?.text, 'Nakoda Stores');
    // Two bills of ₹100, whatever month they are of.
    expect(row[headings.indexOf('They owe you')]?.number, 200);
    expect((await notes()).single['entityName'], 'Customers');
  });

  testWidgets('the bills of a month', (tester) async {
    await open(tester);
    await tap(tester, 'Bills');
    final month = AppDates.of('MMMM yyyy');
    expect(find.text(month.format(_now)), findsOneWidget);
    expect(find.text('2 bills'), findsOneWidget);
    await tester.tap(find.byTooltip('The month before'));
    await tester.pumpAndSettle();
    expect(find.text('1 bill'), findsOneWidget);
    await tap(tester, 'Save on this phone');
    expect(
      saved.single.fileName,
      contains(month.format(DateTime(_now.year, _now.month - 1))),
    );
    expect(sheetsOf(saved.single).first.rows[1][1]?.text, 'INV-0');
    await tester.tap(find.byTooltip('The month before'));
    await tester.pumpAndSettle();
    expect(find.text('No bills'), findsOneWidget);
    await tap(tester, 'Save on this phone');
    expect(saved, hasLength(1), reason: 'an empty file is no use');
  });

  testWidgets('stock changes of a month without any', (tester) async {
    await open(tester);
    await tap(tester, 'Stock changes');
    await tap(tester, 'Save on this phone');
    expect(saved, isEmpty);
    expect(find.textContaining('No stock changed in'), findsOneWidget);
  });

  testWidgets('all of it, and as CSV', (tester) async {
    await open(tester);
    await tap(tester, 'All my lists');
    await tap(tester, 'Save on this phone');
    expect(
      [for (final s in sheetsOf(saved.single)) s.name],
      [
        'Products',
        'As it was',
        'Customers',
        'Customers, as it was',
        'Suppliers',
        'Suppliers, as it was',
        'Bills',
        'Goods on bills',
        'Supplier bills',
        'Goods on supplier bills',
        'Stock changes',
      ],
    );
    await tap(tester, 'Suppliers');
    await tap(tester, 'Another kind');
    await tap(tester, 'CSV file');
    await tap(tester, 'Save on this phone');
    expect(saved.last.fileName, endsWith('.csv'));
  });

  testWidgets('a helper takes out only what they may see', (tester) async {
    await open(
      tester,
      user: staffWithout({
        AppPermissions.viewCosts,
        AppPermissions.viewVendors,
        AppPermissions.viewCreditControl,
        AppPermissions.viewReports,
      }),
    );
    expect(find.text('Suppliers'), findsNothing);
    expect(find.textContaining('with what they owe'), findsNothing);
    await tap(tester, 'All my lists');
    await tap(tester, 'Save on this phone');
    final sheets = sheetsOf(saved.single);
    expect(
      [for (final s in sheets) s.name],
      [
        'Products',
        'As it was',
        'Customers',
        'Customers, as it was',
        'Bills',
        'Goods on bills',
        'Stock changes',
      ],
    );
    // Not in the sheet that is not shown either.
    for (final sheet in sheets) {
      final headings = headingsOf(sheet);
      for (final secret in [
        'Buying price',
        'Supplier',
        'They owe you',
        'You owe them',
      ]) {
        expect(headings, isNot(contains(secret)), reason: sheet.name);
      }
      for (final row in sheet.rows) {
        expect(
          row.cells.any((c) => c?.text == '61' || c?.number == 61),
          isFalse,
          reason: 'what it costs, on ${sheet.name}',
        );
      }
    }
  });

  testWidgets('without the right there is no page', (tester) async {
    await open(tester, user: staffWithout({AppPermissions.exportData}));
    expect(find.text('Save on this phone'), findsNothing);
  });

  testWidgets('it fits', (tester) async {
    for (final (size, letters, dark, desk) in [
      (const Size(360, 640), 1.0, false, false),
      (const Size(360, 640), 1.3, true, false),
      (const Size(360, 640), 2.0, false, false),
      (const Size(1028, 760), 1.0, true, true),
      (const Size(1216, 820), 1.3, false, true),
      (const Size(1696, 1000), 1.0, false, true),
    ]) {
      await open(tester, size: size, letters: letters, dark: dark, desk: desk);
      expectFits(tester, '$size $letters');
      Future<void> toTheTop() async {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
        await tester.pumpAndSettle();
      }

      Future<void> choose(TakeOut what) async {
        final row = find.descendant(
          of: find.byType(AppListRow),
          matching: find.text(what.title),
        );
        await tester.scrollUntilVisible(
          row,
          90,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
      }

      for (final what in TakeOut.values) {
        await toTheTop();
        await choose(what);
        expect(tester.takeException(), isNull, reason: '$size $letters $what');
        // The button is in view, on a phone and beside the lists.
        expect(find.text('Save on this phone').hitTestable(), findsOneWidget);
        expectFits(tester, '$size $letters $what');
      }
      await toTheTop();
      await choose(TakeOut.bills);
      final kinds = find.text('Another kind');
      if (kinds.evaluate().isEmpty) {
        await tester.scrollUntilVisible(kinds, 90);
      }
      await tap(tester, 'Another kind');
      expectFits(tester, '$size $letters');
      await tester.pumpWidget(const SizedBox());
    }
  });

  // The way of a file: out, into Excel, and back.
  group('out, changed, and back', () {
    ProductModel now(ProductModel p, {double? price, int? stock}) => p.copyWith(
      sellingPrice: price,
      quantity: stock,
      locationQuantities: stock == null ? null : {'Main': stock},
    );

    Future<void> bring(
      WidgetTester tester, {
      required List<ProductModel> before,
      required List<ProductModel> after,
      required void Function(List<List<Object?>> rows, List<String> headings)
      edit,
    }) async {
      final sheets = productsFile(before, withCosts: true);
      edit(sheets.first.rows, sheets.first.headings);
      app = MakeTestApp();
      for (final p in after) {
        await app.db.doc('companies/c1/products/${p.id}').set(p.toMap());
      }
      willPick('Asha, products.xlsx', writeXlsx(sheets));
      await app.pump(
        tester,
        BringListScreen(
          loadShop: () async => ListShop(
            products: after,
            places: const ['Main'],
            mainPlace: 'Main',
          ),
          loadPeople: () async => const [],
        ),
        size: const Size(390, 1600),
      );
      await tap(tester, 'Choose a file');
    }

    final goods = makeGoods().take(3).toList();
    void Function(List<List<Object?>>, List<String>) write(
      Map<int, Map<String, Object?>> cells,
    ) =>
        (rows, headings) => cells.forEach(
          (r, by) => by.forEach((h, v) => rows[r][headings.indexOf(h)] = v),
        );

    testWidgets('nothing was changed', (tester) async {
      await bring(tester, before: goods, after: goods, edit: (_, _) {});
      expect(find.text('What you changed'), findsOneWidget);
      expect(find.text('Nothing was changed in this file.'), findsOneWidget);
      await tap(tester, 'Done');
      expect(find.text('Choose a file'), findsOneWidget);
    });

    testWidgets('a price, a count, and what a colleague did since', (
      tester,
    ) async {
      final first = goods.first;
      final dearer = goods[1].sellingPrice + 5;
      await bring(
        tester,
        before: goods,
        after: [
          // Somebody sold two of it and put its price up in the meantime.
          now(first, price: first.sellingPrice + 7, stock: first.quantity - 2),
          ...goods.skip(1),
        ],
        edit: write({
          0: {'Low stock at': 9},
          1: {'Selling price': dearer, 'New stock': 55},
        }),
      );
      expect(find.text('What you changed'), findsOneWidget);
      expect(find.text('1 price, 1 count, 1 other thing'), findsOneWidget);
      await tap(tester, 'Save the changes');
      expect(find.text('2 products are changed'), findsOneWidget);
      final stored = {
        for (final doc
            in (await app.db.collection('companies/c1/products').get()).docs)
          doc.id: doc.data(),
      };
      final one = stored[first.id]!;
      expect(one['lowStockThreshold'], 9);
      expect(one['sellingPrice'], first.sellingPrice + 7);
      expect(one['quantity'], first.quantity - 2);
      final two = stored[goods[1].id]!;
      expect((two['sellingPrice'], two['quantity']), (dearer, 55));
      // And out again, with the price of before.
      await tap(tester, 'Take it back');
      await tester.tap(find.text('Take it back').hitTestable().last);
      await tester.pumpAndSettle();
      final back =
          (await app.db.doc('companies/c1/products/${goods[1].id}').get())
              .data()!;
      expect(back['sellingPrice'], goods[1].sellingPrice);
      expect(back['quantity'], goods[1].quantity);
    });

    testWidgets('counted, and sold since: it asks', (tester) async {
      final first = goods.first;
      await bring(
        tester,
        before: goods,
        after: [
          now(first, stock: first.quantity - 2),
          ...goods.skip(1),
        ],
        edit: write({
          0: {'New stock': first.quantity + 10},
        }),
      );
      await tap(tester, 'waits for your answer');
      expect(find.text('Is this from before or after?'), findsOneWidget);
      await tap(tester, 'It was before: ${first.quantity + 8} now');
      await tap(tester, 'Save the changes');
      final stored =
          (await app.db.doc('companies/c1/products/${first.id}').get()).data()!;
      expect(stored['quantity'], first.quantity + 8);
    });

    testWidgets('the customers of a file with everything', (tester) async {
      await open(tester);
      await tap(tester, 'All my lists');
      await tap(tester, 'Save on this phone');
      final file = saved.single;
      willPick(file.fileName, file.bytes);
      await app.pump(
        tester,
        BringListScreen(
          loadShop: () async => ListShop(products: makeGoods()),
          loadPeople: () async => const [],
        ),
        size: const Size(390, 1600),
      );
      await tap(tester, 'Choose a file');
      expect(find.text('Nothing was changed in this file.'), findsOneWidget);
      expect(find.text('Also in this file:'), findsOneWidget);
      await tap(tester, 'Customers');
      expect(find.text('What you changed'), findsOneWidget);
      expect(find.text('1 is new'), findsOneWidget);
      expect(find.text('Products'), findsOneWidget);
    });
  });
}
