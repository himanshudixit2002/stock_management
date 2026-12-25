import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart' show Excel;
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/excel_service.dart';
import 'package:stock_management/services/lists/list_files.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/sheet_file.dart';

final _day = DateTime(2025, 12, 25, 16, 30);

ProductModel _thing(
  String id,
  String name, {
  String size = '',
  String company = '',
  Map<String, int> at = const {'Shop': 40},
  String unit = 'pcs',
  int inPack = 1,
  String barcode = '',
  String hsn = '',
  double? gst,
  double mrp = 0,
  String note = '',
  String supplier = '',
}) => ProductModel(
  id: id,
  name: name,
  categoryId: 'c',
  categoryName: 'Soap',
  company: company,
  size: size,
  quantity: at.values.fold(0, (a, b) => a + b),
  locationQuantities: at,
  sellingPrice: 36,
  costPrice: 33.2,
  mrp: mrp,
  unit: unit,
  baseUnit: unit,
  unitsPerPack: inPack,
  barcode: barcode,
  hsnCode: hsn,
  taxRate: gst,
  description: note,
  preferredVendorId: supplier.isEmpty ? '' : 'v1',
  preferredVendorName: supplier,
  createdAt: _day,
  updatedAt: _day,
);

/// Names, sizes and places that have broken a file before.
final _shop = [
  _thing(
    'lux',
    'Lux Soap',
    size: '100 g',
    company: 'HUL',
    barcode: '8901030704833',
    hsn: '0402',
    gst: 18,
    mrp: 38,
    supplier: 'Gupta, Traders',
  ),
  _thing('lens', '-1.25 lens', size: '-1.25', note: '=not a formula'),
  _thing('at', '@home +plus', note: 'two\nlines "quoted"'),
  _thing('hindi', 'पारले जी', at: {'Rack 1, top': 5, 'गोदाम': 7}),
  _thing('dal', 'Toor Dal', unit: 'kg', gst: 0),
  _thing('road', 'Rin', at: {'Shop': 12, 'In transit': 5}, inPack: 12),
  _thing('none', 'Vim', at: {}, barcode: '012345678905', gst: 0.25),
];

ListPlan _back(List<int> bytes, {List<ProductModel>? products}) => planList(
  readSheets(openSheets(Uint8List.fromList(bytes))),
  ListShop(
    products: products ?? _shop,
    places: const ['Shop', 'Rack 1, top', 'गोदाम'],
    mainPlace: 'Shop',
    categories: const {'soap': 'c'},
    suppliers: const {'gupta, traders': (id: 'v1', name: 'Gupta, Traders')},
  ),
);

void main() {
  for (final csv in [false, true]) {
    final kind = csv ? 'CSV' : 'Excel';
    List<int> file(List<ProductModel> products, {bool withCosts = true}) =>
        listFile('Shop', 'products', [
          productsSheet(products, withCosts: withCosts),
        ], csv: csv).bytes;

    test('$kind: out and back unchanged changes nothing', () {
      final plan = _back(file(_shop));
      expect(plan.lines, hasLength(_shop.length));
      for (final line in plan.lines) {
        expect(line.known, isNotNull, reason: line.goods.name);
        expect(line.write.toJson()..remove('id'), {
          'n': line.known!.name,
        }, reason: line.goods.name);
        expect(line.checks, isEmpty, reason: line.goods.name);
      }
      expect(plan.writes, isEmpty);
      expect(plan.newCategories, isEmpty);
      expect(plan.newSuppliers, isEmpty);
    });

    test('$kind: sold since it was made, and only a price was typed', () {
      final sold = [
        for (final p in _shop)
          p.id == 'lux'
              ? p.copyWith(quantity: 25, locationQuantities: {'Shop': 25})
              : p,
      ];
      final plan = _back(
        file([
          for (final p in _shop)
            p.id == 'lux' ? p.copyWith(sellingPrice: 37) : p,
        ]),
        products: sold,
      );
      final write = plan.writes.single;
      expect(write.set, {'sellingPrice': 37});
      // It went from 25 back to 40.
      expect(write.count, isNull);
      expect(write.add, isEmpty);
    });

    test('$kind: into an empty shop everything comes along', () {
      final plan = _back(file(_shop), products: const []);
      final fresh = {
        for (final line in plan.lines) line.goods.name: line.asProduct,
      };
      final lux = fresh['Lux Soap']!;
      expect(
        (lux.size, lux.company, lux.barcode, lux.hsnCode, lux.taxRate, lux.mrp),
        ('100 g', 'HUL', '8901030704833', '0402', 18.0, 38.0),
      );
      expect((lux.costPrice, lux.preferredVendorId), (33.2, 'v1'));
      expect(fresh['पारले जी']!.locationQuantities, {
        'Rack 1, top': 5,
        'गोदाम': 7,
      });
      expect(fresh['-1.25 lens']!.size, '-1.25');
      expect(fresh['Toor Dal']!.baseUnit, 'kg');
      expect(fresh['Toor Dal']!.taxRate, 0);
      expect(fresh['Vim']!.barcode, '012345678905');
      expect(fresh['Vim']!.taxRate, 0.25);
      expect(fresh['Rin']!.unitsPerPack, 12);
      // The parcel does not come along: its goods go on a shelf.
      expect(fresh['Rin']!.locationQuantities, {'Shop': 17});
    });

    test('$kind: buying prices stay in the shop', () {
      final list = readSheets(
        openSheets(Uint8List.fromList(file(_shop, withCosts: false))),
      );
      expect(list.goods.every((g) => g.cost == null), isTrue);
      expect(list.goods.every((g) => g.supplier.isEmpty), isTrue);
    });
  }

  /// The file as somebody has changed it in Excel.
  ListPlan typed(
    Map<String, Object?> changes, {
    List<ProductModel>? now,
    String id = 'lux',
  }) {
    final sheet = productsSheet(_shop, withCosts: true);
    final row = sheet.rows.firstWhere((r) => r.last == id);
    changes.forEach((heading, value) {
      row[sheet.headings.indexOf(heading)] = value;
    });
    return _back(writeXlsx([sheet]), products: now);
  }

  test('a new number in Quantity is what there is now', () {
    final plan = typed({'Stock now': 55});
    expect(plan.lines.first.stockAfter, 55);
    expect(plan.writes.single.count, {'Shop': 55});
    // In two places: for both together.
    expect(typed({'Stock now': 20}, id: 'hindi').writes.single.count, {'': 20});
    // Where there is none yet, it used to promise 20 and save nothing.
    expect(typed({'Stock now': 20}, id: 'none').writes.single.count, {
      'Shop': 20,
    });
    // By place.
    expect(
      typed({
        'Places': 'Rack 1, top:9, गोदाम:7',
      }, id: 'hindi').writes.single.count,
      {'Rack 1, top': 9, 'गोदाम': 7},
    );
  });

  test('a new number, and goods were sold since: asks', () {
    final now = [
      for (final p in _shop)
        p.id == 'lux'
            ? p.copyWith(quantity: 25, locationQuantities: {'Shop': 25})
            : p,
    ];
    final plan = typed({'Stock now': 30}, now: now);
    final line = plan.lines.first;
    expect(line.checks, [CheckKind.moved]);
    expect(line.movedFrom, (before: 40, now: 25, typed: 30));
    expect(line.goesIn, isFalse);
    expect(line.stockIfMoved, 15);
    line.typedBefore(true);
    expect(line.checks, isEmpty);
    expect(line.write.count, {'Shop': 15});
    line.typedBefore(false);
    expect(line.checks, isEmpty);
    expect(line.write.count, {'Shop': 30});
  });

  group('three ways: the file then, the file now, the shop now', () {
    /// The file with its copy, after [edit] in the sheet a person sees.
    ListPlan after(
      void Function(List<List<Object?>> rows, List<String> headings) edit, {
      List<ProductModel>? now,
    }) {
      final sheets = productsFile(_shop, withCosts: true);
      edit(sheets.first.rows, sheets.first.headings);
      return _back(writeXlsx(sheets), products: now);
    }

    void Function(List<List<Object?>>, List<String>) write(
      String id,
      Map<String, Object?> cells,
    ) => (rows, headings) {
      final row = rows.firstWhere((r) => r.last == id);
      cells.forEach((heading, value) => row[headings.indexOf(heading)] = value);
    };

    List<ProductModel> shopWith(
      String id,
      ProductModel Function(ProductModel) change,
    ) => [for (final p in _shop) p.id == id ? change(p) : p];

    test('what a colleague changed since does not go back', () {
      final now = shopWith(
        'lux',
        (p) => p.copyWith(
          name: 'Lux Rose',
          sellingPrice: 40,
          costPrice: 35,
          mrp: 42,
          company: 'Unilever',
          categoryName: 'Bath',
          barcode: '8901030999999',
          lowStockThreshold: 3,
          description: 'by the door',
          quantity: 12,
          locationQuantities: {'Shop': 12},
        ),
      );
      expect(after((_, _) {}, now: now).writes, isEmpty);
      final one = after(write('lux', {'MRP': 39}), now: now).writes.single;
      expect(one.productId, 'lux');
      expect(one.set, {'mrp': 39});
      expect(one.count, isNull);
      expect(one.add, isEmpty);
    });

    test('each cell by itself', () {
      for (final (cells, set) in [
        ({'Selling price': 37}, {'sellingPrice': 37}),
        ({'Buying price': 30.5}, {'costPrice': 30.5}),
        ({'GST rate': 5}, {'taxRate': 5}),
        ({'Low stock at': 4}, {'lowStockThreshold': 4}),
        ({'Product name': 'Lux Rose'}, {'name': 'Lux Rose'}),
        ({'Company': 'Unilever'}, {'company': 'Unilever'}),
        ({'Pack unit': 'carton'}, {'packUnit': 'carton'}),
        (
          {'Pack unit': 'carton', 'Units per pack': 48},
          {'packUnit': 'carton', 'unitsPerPack': 48},
        ),
      ]) {
        final id = cells.containsKey('Pack unit') ? 'road' : 'lux';
        final change = after(write(id, cells)).writes.single;
        expect(change.set, set, reason: '$cells');
        expect(change.fill, isEmpty, reason: '$cells');
        expect(change.count, isNull, reason: '$cells');
      }
    });

    test('a count in the yellow column', () {
      expect(after(write('lux', {'New stock, Shop': 55})).writes.single.count, {
        'Shop': 55,
      });
      // Only the godown was counted. The rack stays as it is.
      expect(
        after(write('hindi', {'New stock, गोदाम': 9})).writes.single.count,
        {'गोदाम': 9},
      );
      // None left is a count as well.
      expect(
        after(write('hindi', {'New stock, गोदाम': 0})).writes.single.count,
        {'गोदाम': 0},
      );
    });

    test('goods were moved in the cell for the places', () {
      expect(
        after(write('hindi', {'Places': 'गोदाम:12'})).writes.single.count,
        {'Rack 1, top': 0, 'गोदाम': 12},
      );
    });

    test('counted in the file, and sold since', () {
      final now = shopWith(
        'hindi',
        (p) => p.copyWith(
          quantity: 10,
          locationQuantities: {'Rack 1, top': 3, 'गोदाम': 7},
        ),
      );
      // The godown has not moved, so nobody has to be asked.
      expect(
        after(
          write('hindi', {'New stock, गोदाम': 9}),
          now: now,
        ).writes.single.count,
        {'गोदाम': 9},
      );
      final plan = after(
        write('hindi', {'New stock, Rack 1, top': 8}),
        now: now,
      );
      final line = plan.lines.firstWhere((l) => l.known?.id == 'hindi');
      expect(line.checks, [CheckKind.moved]);
      expect(line.movedFrom, (before: 5, now: 3, typed: 8));
      expect(plan.writes, isEmpty);
      line.typedBefore(true);
      expect(plan.writes.single.count, {'Rack 1, top': 6});
    });

    test('what was so before is not for the file to ask about', () {
      final shop = shopWith('lux', (p) => p.copyWith(sellingPrice: 0));
      final sheets = productsFile(shop, withCosts: true);
      sheets.first.rows.last[0] = 'Vim Bar';
      final plan = _back(writeXlsx(sheets), products: shop);
      expect(plan.toCheck, isEmpty);
      expect(plan.writes, hasLength(1));
    });

    test('a row that was copied is another product', () {
      final plan = after((rows, headings) {
        final copy = [...rows.first];
        copy[headings.indexOf('Product name')] = 'Lux Jasmine';
        copy[headings.indexOf('Selling price')] = 38;
        // Above the one it was copied from, as Excel does it.
        rows.insert(0, copy);
      });
      final write = plan.writes.single;
      expect((write.isNew, write.name), (true, 'Lux Jasmine'));
      final made = plan.lines.firstWhere((l) => l.known == null).asProduct;
      expect((made.barcode, made.sellingPrice, made.quantity), ('', 38, 0));
      expect(
        plan.lines.firstWhere((l) => l.known?.id == 'lux').write.isEmpty,
        isTrue,
      );
    });

    test('a row that was deleted stays in the shop', () {
      final sheets = productsFile(_shop, withCosts: true);
      sheets.first.rows.removeWhere((r) => r.last == 'dal');
      final list = readSheets(openSheets(writeXlsx(sheets)));
      expect(list.knowsChanges, isTrue);
      expect(list.gone, ['Toor Dal']);
      expect(_back(writeXlsx(sheets)).writes, isEmpty);
    });

    for (final keep in [
      ['Selling price', 'ID', 'Product name'],
      // The ids look like rubbish, so somebody has deleted them.
      ['Product name', 'Size', 'Selling price', 'Stock now', 'New stock, Shop'],
      ['Product name', 'Size', 'Selling price'],
    ]) {
      test('sorted another way, and only $keep are left', () {
        final sheets = productsFile(_shop, withCosts: true);
        final headings = sheets.first.headings;
        final rows = sheets.first.rows.reversed.toList();
        final price = headings.indexOf('Selling price');
        rows.firstWhere((r) => r.last == 'dal')[price] = 90;
        final small = OutSheet.of<List<Object?>>('Products', [
          for (final heading in keep)
            OutColumn(heading, (r) => r[headings.indexOf(heading)]),
        ], rows);
        final sold = shopWith(
          'lux',
          (p) => p.copyWith(
            sellingPrice: 40,
            quantity: 25,
            locationQuantities: {'Shop': 25},
          ),
        );
        final plan = _back(writeXlsx([small, sheets.last]), products: sold);
        expect(plan.writes.single.productId, 'dal');
        expect(plan.writes.single.set, {'sellingPrice': 90});
        expect(plan.writes.single.count, isNull);
      });
    }
  });

  test('a file from before December 2026 is known again', () {
    final sheet = productsSheet(_shop, withCosts: true);
    const old = {
      'Product name': 'Product Name',
      'Selling price': 'Selling Price',
      'Buying price': 'Cost Price',
      'Stock now': 'Quantity',
      'Places': 'Locations',
      'Low stock at': 'Low Stock Threshold',
      'GST rate': 'GST Rate',
      'HSN code': 'HSN Code',
      'Supplier': 'Preferred Vendor',
      'Pack unit': 'Pack Unit',
      'Units per pack': 'Units Per Pack',
      'Note': 'Description',
    };
    final before = OutSheet.of<List<Object?>>('Products', [
      for (final (i, heading) in sheet.headings.indexed)
        if (!heading.startsWith('New stock'))
          OutColumn(old[heading] ?? heading, (r) => r[i]),
    ], sheet.rows);
    final list = readSheets(openSheets(writeXlsx([before])));
    expect((list.ours, list.knowsChanges), (true, false));
    expect(_back(writeXlsx([before])).writes, isEmpty);
  });

  test('columns that were deleted change nothing', () {
    final sheet = productsSheet(_shop, withCosts: true);
    final keep = ['ID', 'Product name', 'Selling price'];
    final small = OutSheet.of<List<Object?>>('Products', [
      for (final heading in keep)
        OutColumn(heading, (r) => r[sheet.headings.indexOf(heading)]),
    ], sheet.rows);
    final plan = _back(writeXlsx([small]));
    expect(plan.lines.every((l) => l.known != null), isTrue);
    expect(plan.writes, isEmpty);
  });

  test('empty cells change nothing either', () {
    expect(
      typed({
        'Buying price': null,
        'Category': null,
        'Company': '',
        'Stock now': null,
        'Places': null,
        'Low stock at': null,
        'HSN code': null,
        'GST rate': null,
      }).writes,
      isEmpty,
    );
  });

  test('the file is one that Excel and older versions of the app open', () {
    final file = writeXlsx(productsFile(_shop, withCosts: true));
    // For a look at it by hand.
    final out = Platform.environment['KEEP_XLSX'];
    if (out != null) File(out).writeAsBytesSync(file);
    // The package the app read its files with until December 2026.
    final book = Excel.decodeBytes(file);
    expect(book.tables.keys, ['Products', 'As it was']);
    final rows = book.tables['Products']!.rows;
    final headings = [for (final cell in rows.first) '${cell?.value}'];
    expect(headings.first, 'Product name');
    expect(headings, containsAll(['New stock, Shop', 'New stock, गोदाम']));
    expect('${rows[1][0]?.value}', 'Lux Soap');
    expect(
      '${rows[1][headings.indexOf('Selling price')]?.value}',
      startsWith('36'),
    );
    // Signs that mean something in XML, letters of every script, two lines.
    final odd = OutSheet.of<String>(
      'A & B',
      [OutColumn('<Name>', (t) => t), OutColumn('Day', (_) => _day)],
      ['Tom & "Jerry" <x>', 'पारले जी', 'two\nlines', ' space ', 'a\u0001b'],
    );
    final back = openSheets(writeXlsx([odd])).single;
    expect(back.name, 'A & B');
    expect(
      [for (final row in back.rows.skip(1)) row[0]?.text],
      ['Tom & "Jerry" <x>', 'पारले जी', 'two\nlines', 'space', 'ab'],
    );
    final day = back.rows[1][1]!.day!;
    expect((day.year, day.month, day.day), (2025, 12, 25));
  });

  test('5,000 products are written in a moment', () {
    final many = [
      for (var i = 0; i < 5000; i++)
        _thing('id$i', 'Product number $i', size: '${i % 90} g', gst: 5),
    ];
    final clock = Stopwatch()..start();
    final bytes = writeXlsx(productsFile(many, withCosts: true));
    // ignore: avoid_print
    print(
      '5000 products in ${clock.elapsedMilliseconds} ms, '
      '${bytes.length ~/ 1024} KB',
    );
    expect(clock.elapsedMilliseconds, lessThan(6000));
  });

  test('stock changes with their direction and their day', () {
    StockTransactionModel change(TransactionType type, int n, [int? delta]) =>
        StockTransactionModel(
          id: '',
          productId: 'lux',
          productName: '=Lux',
          type: type,
          quantity: n,
          quantityDelta: delta,
          location: 'Shop → In transit',
          userId: 'u',
          userName: 'Asha',
          date: _day,
        );
    final sheet = stockChangesSheet([
      change(TransactionType.adjustment, 5, -5),
      change(TransactionType.stockIn, 3),
    ]);
    final csv = String.fromCharCodes(writeCsv(sheet).skip(3));
    expect(csv, contains("25/12/2025 16:30,'=Lux,Correction"));
    expect(csv, contains(',5,-5,'));
    final back = openSheets(writeXlsx([sheet])).single;
    expect(back.rows[1][0]!.day, DateTime.utc(2025, 12, 25));
    expect(back.rows[1][1]!.text, '=Lux');
    expect(back.rows[1][3]!.text, contains('On the way'));
    expect(back.rows[1][5]!.number, -5);
  });

  test('the first letters tell Excel how a CSV is written', () {
    final bytes = writeCsv(productsSheet(_shop, withCosts: true));
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
  });

  test('only what starts like a formula gets an apostrophe', () {
    for (final (text, safe) in const [
      ('=CMD()', "'=CMD()"),
      ('+1+1', "'+1+1"),
      ('-5', "'-5"),
      ('@SUM(A1)', "'@SUM(A1)"),
      ('Normal Text', 'Normal Text'),
      ('', ''),
    ]) {
      expect(ExcelService.neutralizeFormula(text), safe);
    }
  });

  test('a name for people', () {
    expect(
      listFileName('Sharma Kirana', 'products', 'xlsx', day: _day),
      'Sharma Kirana, products, 25 Dec 2025.xlsx',
    );
    expect(
      listFileName('A/B: "C"', 'products', 'csv', day: _day),
      'A B C, products, 25 Dec 2025.csv',
    );
    expect(
      listFileName('', 'products', 'csv', day: _day),
      'products, 25 Dec 2025.csv',
    );
  });

  test('the examples in the empty file stay out', () {
    final file = emptyListFile();
    final list = readSheets(openSheets(Uint8List.fromList(file.bytes)));
    expect(list.goods, isEmpty);
    expect(list.headings, isTrue);
  });
}
