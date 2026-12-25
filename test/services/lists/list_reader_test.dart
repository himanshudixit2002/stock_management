import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart' hide Border;
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/list_words.dart';
import 'package:stock_management/services/lists/sheet_file.dart';

Uint8List _file(String name) =>
    File('test/fixtures/lists/$name').readAsBytesSync();
ReadList _read(String name, {bool? fromSupplier}) =>
    readSheets(openSheets(_file(name)), fromSupplier: fromSupplier);
ReadList _text(String text) => readSheets([openText(text)]);

void main() {
  test('a rate list with a name on top, shelves between, thanks below', () {
    final list = _read('wholesaler.xlsx');
    expect(list.kind, ListKind.goods);
    expect(list.askOwner, isTrue, reason: 'Rate can be either price');
    expect(list.supplierLikely, isTrue);
    expect(
      [for (final g in list.goods) (g.name, g.category, g.size, g.mrp, g.sell)],
      [
        ('Parle G', 'Biscuits', '70g', 10.0, 8.6),
        ('Good Day Cashew', 'Biscuits', '60g', 10.0, 8.75),
        ('Marie Gold', 'Biscuits', '250 g', 40.0, 34.5),
        ('Lux Soap', 'Soap', '100g', 38.0, 33.2),
        ('Dettol', 'Soap', '4x125g', 1200.0, 1050.5),
        ('Clinic Plus', 'Hair', '1 ltr', 620.0, 540.0),
      ],
    );
    expect([for (final g in list.goods) g.gst], [5, 5, 5, 5, 18, 5]);
    expect(list.shelves, ['BISCUITS', 'SOAP', 'HAIR']);
    expect(list.left.single.text, 'Prices may change without notice');
    expect(list.goods.first.row, 6);

    // In the wholesaler's list the rate is what the shop pays.
    final theirs = _read('wholesaler.xlsx', fromSupplier: true);
    expect(theirs.askOwner, isFalse);
    expect(theirs.goods.first.cost, 8.6);
    expect(theirs.goods.first.sell, isNull);
  });

  test('brand, place and supplier are names too, but not of the goods', () {
    final list = _read('own_stock.xlsx');
    expect(list.askOwner, isFalse);
    expect(
      [for (final g in list.goods) g.name],
      [
        'Lux Soap',
        'Parle G',
        'Amul Butter 100g',
        'Loose Sugar',
        'Old Mill Tea', //
      ],
    );
    final lux = list.goods.first;
    expect(
      (lux.company, lux.place, lux.supplier, lux.stock, lux.unit, lux.low),
      ('HUL', 'Main', 'Gupta Traders', 24.0, 'pcs', 6),
    );
    expect(
      (lux.cost, lux.sell, lux.mrp, lux.hsn, lux.gst, lux.barcode),
      (33.2, 36.0, 38.0, '34011110', 18.0, '8901030704833'),
    );
    final parle = list.goods[1];
    expect((parle.stock, parle.unit, parle.cost), (10.0, 'box', 206.4));
    final butter = list.goods[2];
    expect((butter.stock, butter.cost, butter.sell), (1200.0, 52.0, 60.0));
    expect((butter.hsn, butter.barcode), ('0402', ''));
    final sugar = list.goods[3];
    expect((sugar.stock, sugar.unit, sugar.gst), (12.5, 'kg', 0.0));
    expect(sugar.mrp, isNull);
    final tea = list.goods[4];
    expect((tea.stock, tea.hsn), (-7.0, '0902'));
  });

  test('Hindi headings, names and figures', () {
    final list = _read('hindi.xlsx');
    expect(
      [
        for (final g in list.goods)
          (g.name, g.stock, g.unit, g.cost, g.sell, g.mrp),
      ],
      [
        ('पारले जी', 24.0, 'pcs', 8.6, 10.0, 10.0),
        ('टाटा नमक 1 किलो', 12.0, '', 22.0, 25.0, 28.0),
        ('चीनी', 50.0, 'kg', 41.0, 45.0, null),
      ],
    );
  });

  test('a file last saved by WPS opens', () {
    final list = _read('wps_money.xlsx');
    expect(
      [for (final g in list.goods) (g.name, g.stock, g.cost, g.sell)],
      [('Lux Soap', 24.0, 33.2, 36.0), ('Dettol', 1200.0, 1050.5, 1200.0)],
    );
  });

  test('a formula is what it comes to', () {
    final list = _read('formulas.xlsx');
    expect(
      [for (final g in list.goods) (g.name, g.cost, g.sell, g.stock)],
      [
        ('Lux Soap', 100.0, 120.0, 24.0),
        ('Dettol', 50.0, 60.0, 6.0),
        // #N/A is nothing.
        ('Vim Bar', 8.0, null, 3.0),
      ],
    );
    expect(list.goods.first.category, 'Soap');
  });

  test('GST in cells shown as percentages', () {
    final list = _read('percent.xlsx');
    expect(
      {for (final g in list.goods) g.name: g.gst},
      {
        'Lux Soap': 5.0,
        'Cement': 18.0,
        'Rough diamond': 0.25,
        'Gold chain': 3.0,
        'Cola': 40.0,
        'Milk': 0.0,
        // Nothing said is not 0.
        'Pen': null,
        'Umbrella': 12.0,
        'Paint': 28.0,
      },
    );
  });

  test('numbers of Google Sheets have no point and no E', () {
    final goods = _read('google_sheets.xlsx').goods;
    expect(goods.first.barcode, '8901233018737');
    expect(goods.first.stock, 42);
    expect([for (final g in goods) g.hsn], ['1806', '34011110']);
  });

  test('CSV with semicolons, two-byte letters, letters of Windows', () {
    expect(
      [
        for (final g in _read('semicolons.csv').goods)
          (g.name, g.stock, g.cost, g.sell),
      ],
      [('Lux Soap', 24.0, 33.2, 36.5), ('Dettol; big', 1200.0, 105.5, 120.0)],
    );
    expect(
      [
        for (final g in _read('unicode_text.txt').goods)
          (g.name, g.stock, g.sell),
      ],
      [('पारले जी', 24.0, 10.0), ('Lux Soap', 12.0, 38.0)],
    );
    expect(
      [for (final g in _read('windows.csv').goods) (g.name, g.size, g.sell)],
      [
        ('Nescafé Classic', '50 g', 185.0),
        ('PVC Pipe – grey', '½ inch', 70.0),
        ('Tape 1/2" white', '', 10.0),
      ],
    );
  });

  test('zeros in front stay in a CSV', () {
    final list = _text(
      'Item,Barcode,HSN,Rate\nTea,012345678905,0902,120\n'
      '"Ghee, big",8.90123E+12,0405,600\n',
    );
    expect(list.goods.first.barcode, '012345678905');
    expect(list.goods.first.hsn, '0902');
    expect(list.goods.last.name, 'Ghee, big');
    expect(list.goods.last.barcode, '');
    expect(list.goods.last.barcodeCut, isTrue);
  });

  test('a size that Excel took for a date', () {
    final goods = _read('sizes_as_dates.xlsx').goods;
    expect([for (final g in goods) g.size], ['1/2', '3/4', '1 inch']);
    expect([for (final g in goods) g.sizeGuessed], [true, true, false]);
  });

  test('a sheet for each company', () {
    final list = _read('sheet_for_each.xlsx');
    expect(
      [for (final g in list.goods) (g.name, g.category, g.mrp, g.cost)],
      [
        ('Lux Soap', 'HUL', 38.0, 33.2),
        ('Surf Excel 1kg', 'HUL', 160.0, 141.0),
        ('Classmate Notebook', 'ITC', 60.0, 51.0),
      ],
    );
    expect(list.otherSheets, ['Our bank']);
  });

  test('"no barcode" in the words of other programs', () {
    final goods = _read('no_barcodes.xlsx').goods;
    expect(goods, hasLength(7));
    expect({for (final g in goods) g.barcode}, {''});
    expect(goods.last.barcodeCut, isTrue);
  });

  test('a category written once beside joined rows', () {
    expect(
      [for (final g in _read('joined_categories.xlsx').goods) g.category],
      ['Soap', 'Soap', 'Soap', 'Biscuits', 'Biscuits'],
    );
  });

  test('without headings it says what it does not know', () {
    final list = _read('no_headings.csv');
    expect(list.headings, isFalse);
    expect(list.goods.first.name, 'Lux Soap');
    expect(list.goods.first.category, 'Soap');
    // Not one number is guessed.
    expect(list.goods.first.stock, isNull);
    expect(list.goods.first.sell, isNull);
    expect(list.unsure, contains(ListField.sell));
    expect(list.unsure, contains(ListField.stock));

    var chosen = chooseColumn(list, const {}, ListField.sell, 4);
    var next = readSheets(openSheets(_file('no_headings.csv')), chosen: chosen);
    chosen = chooseColumn(next, chosen, ListField.stock, 2);
    next = readSheets(openSheets(_file('no_headings.csv')), chosen: chosen);
    expect((next.goods.first.sell, next.goods.first.stock), (38.0, 12.0));
  });

  test('two prices the wrong way round change places with one tap', () {
    const text = 'Item,Sale Rate,Purchase Rate\nLux,33.2,38\nVim,8,10\n';
    final list = _text(text);
    expect(list.goods.first.sell, 33.2);
    final chosen = chooseColumn(list, const {}, ListField.sell, 2);
    final next = readSheets([openText(text)], chosen: chosen);
    expect((next.goods.first.sell, next.goods.first.cost), (38.0, 33.2));
  });

  test('people and what they owe', () {
    final list = _read('google_people.xlsx');
    expect(list.kind, ListKind.people);
    expect(
      [
        for (final p in list.people)
          (p.name, p.phone, p.balance, p.theyOwe, p.minus),
      ],
      [
        ('Ramesh Kumar', '9876543210', 450.0, null, false),
        // -300: the other way round than Ramesh, whichever way that is.
        ('Suresh', '9123456789', 300.0, null, true),
        ('Meena Stores', '9811122233', 1250.0, true, false),
        ('Anil', '', 80.0, false, false),
      ],
    );
    final both = _read('parties.csv');
    expect(
      [for (final p in both.people) (p.name, p.balance, p.theyOwe, p.supplier)],
      [
        ('Ramesh Kumar', 450.0, true, false),
        ('Metro Distributors', 3200.0, false, true),
      ],
    );
  });

  test('suppliers under "Sundry Creditors"', () {
    final list = _text(
      'Sundry Creditors,,\n1-Apr-25 to 31-Mar-26,,\n'
      'Particulars,Debit,Credit\nMetro Distributors,,3200\nABC Oils,150,\n'
      'Grand Total,150,3200\n',
    );
    expect(list.kind, ListKind.people);
    expect(
      [for (final p in list.people) (p.name, p.balance, p.theyOwe, p.supplier)],
      [
        ('Metro Distributors', 3200.0, false, true),
        ('ABC Oils', 150.0, true, true),
      ],
    );
  });

  test('a web page that calls itself Excel', () {
    expect(
      [for (final g in _read('web_page.xls').goods) (g.name, g.stock, g.sell)],
      [('Lux & Dove', 24.0, 38.0), ('Dettol', 12.0, 120.0)],
    );
  });

  test('a column for each place', () {
    final list = readSheets(
      [openText('Item,Shop,Godown Stock,Rate\nLux,4,20,38\nVim,0,,10\n')],
      places: const ['Shop', 'Godown'],
    );
    expect(list.hasStock, isTrue);
    expect(list.goods.first.places, {'Shop': 4.0, 'Godown': 20.0});
    expect(list.goods.last.places, {'Shop': 0.0});
    expect(list.goods.first.sell, 38);
  });

  test('stock by place out of our own files, commas and all', () {
    final list = _text(
      'Product Name,Locations,Quantity,Low Stock Threshold\n'
      'Lux,"Rack 1, top:5, Shop:3",8,10\nVim,"Shop",4,10\n',
    );
    expect(list.ours, isTrue);
    expect(list.goods.first.places, {'Rack 1, top': 5.0, 'Shop': 3.0});
    expect((list.goods.last.place, list.goods.last.stock), ('Shop', 4.0));
  });

  test('headings again on each page, and sums', () {
    final list = _text(
      'Item,Qty,Rate\nLux,2,38\nSub Total,2,\nPage 1 of 2,,\nItem,Qty,Rate\n'
      'Total Engine Oil 1L,3,400\nGrand Total : 5,5,\n',
    );
    expect(
      [for (final g in list.goods) g.name],
      ['Lux', 'Total Engine Oil 1L'],
    );
    expect(list.left, isEmpty);
  });

  test('names alone are goods, not shelves', () {
    final list = _text('Item\nLux\nVim\nParle G\n');
    expect([for (final g in list.goods) g.name], ['Lux', 'Vim', 'Parle G']);
    final next = _text('Item,Rate,Qty\nLux,,\nVim,,\nParle G,,\nRin,20,4\n');
    expect(
      [for (final g in next.goods) g.name],
      ['Lux', 'Vim', 'Parle G', 'Rin'],
    );
  });

  test('what cannot be read is kept to be shown', () {
    final list = _text('Item,Rate,Qty\nLux,10-12,5+1\nVim,10,4\nRin,20,6\n');
    final lux = list.goods.first;
    expect(lux.sell, isNull);
    expect(lux.stock, isNull);
    expect(lux.strange, {ListField.sell: '10-12', ListField.stock: '5+1'});
  });

  test('says what is wrong with a file', () {
    String why(List<int> bytes) {
      try {
        openSheets(Uint8List.fromList(bytes));
      } on ListFileException catch (e) {
        return e.message;
      }
      return '';
    }

    expect(why([]), contains('nothing in this file'));
    expect(why(utf8.encode('\n ,, \n')), contains('nothing in this file'));
    expect(why([0x25, 0x50, 0x44, 0x46, 0x2d]), contains('PDF'));
    expect(why([0xFF, 0xD8, 0xFF, 0xE0]), contains('photo'));
    expect(why([0x50, 0x4B, 3, 4, 9, 9]), contains('Could not open'));
    expect(
      why([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1]),
      contains('old kind of Excel'),
    );
    expect(
      why([
        0xD0, 0xCF, 0x11, 0xE0, //
        for (final c in 'EncryptedPackage'.codeUnits) ...[c, 0],
      ]),
      contains('password'),
    );
  });

  test('5,000 goods are read at once', () {
    final book = Excel.createExcel();
    final sheet = book['Sheet1'];
    sheet.appendRow([
      for (final h in [
        'Item Name',
        'Barcode',
        'Qty',
        'Purchase Rate',
        'Sale Rate',
      ])
        TextCellValue(h),
    ]);
    for (var i = 0; i < 5000; i++) {
      sheet.appendRow([
        TextCellValue('Product $i'),
        TextCellValue('${8900000000000 + i}'),
        IntCellValue(i % 90),
        DoubleCellValue(i / 4),
        DoubleCellValue(i / 3),
      ]);
    }
    final bytes = Uint8List.fromList(book.encode()!);
    final watch = Stopwatch()..start();
    final list = readSheets(openSheets(bytes));
    watch.stop();
    expect(list.goods, hasLength(5000));
    expect(list.goods[4999].sell, 1666.33);
    // It took minutes. Far above what it needs now, for a busy machine.
    expect(watch.elapsedMilliseconds, lessThan(5000));
    // ignore: avoid_print
    print('Error-free 5000 rows in ${watch.elapsedMilliseconds} ms');
  });
}
