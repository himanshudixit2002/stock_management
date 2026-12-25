import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/list_words.dart';
import 'package:stock_management/services/lists/sheet_file.dart';

/// One row of a list, as another app writes it.
ReadList _one(List<String> headings, List<String> row) =>
    readSheets([openText('${headings.join('\t')}\n${row.join('\t')}\n')]);

void main() {
  test('goods out of Vyapar', () {
    final list = _one(
      const [
        'Item Name',
        'Item Code',
        'HSN',
        'Sale Price',
        'Purchase Price',
        'Opening Stock Qty',
        'Min Stock Qty',
        'Tax Rate',
        'Unit',
      ],
      const [
        'Basmati Rice',
        'RICE-25',
        '1006',
        '85.5',
        '72',
        '40',
        '8',
        '5%',
        'kg',
      ],
    );
    final g = list.goods.single;
    expect((g.name, g.barcode, g.hsn), ('Basmati Rice', 'RICE-25', '1006'));
    expect((g.sell, g.cost, g.gst), (85.5, 72.0, 5.0));
    expect((g.stock, g.low, g.unit), (40.0, 8, 'kg'));
  });

  test('goods out of Vyapar, with boxes', () {
    const headings = [
      'Item name*',
      'Item code',
      'HSN',
      'Sale price',
      'Purchase price',
      'Discount Type',
      'Sale Discount',
      'Opening stock quantity',
      'Minimum stock quantity',
      'Item Location',
      'Tax Rate',
      'Inclusive Of Tax',
      'Base Unit (x)',
      'Secondary Unit (y)',
      'Conversion Rate (n) (x = ny)',
    ];
    final list = _one(
      headings,
      'Pepsi 250ml,,2202,480,400,Percentage,0,5,2,Rack A,GST@18%,Inclusive,Box,'
              'Pcs,24'
          .split(','),
    );
    final g = list.goods.single;
    expect(
      g.category,
      '',
      reason: 'how a discount is counted is no kind of goods',
    );
    expect((g.unit, g.packUnit, g.inPack), ('Box', 'Pcs', 24));
    expect((g.gst, g.stock, g.low, g.place), (18.0, 5.0, 2, 'Rack A'));
    final plan = planList(list, ListShop())..pricesAreForBox(true);
    final pepsi = plan.lines.single.asProduct;
    expect(
      (pepsi.baseUnit, pepsi.packUnit, pepsi.unitsPerPack),
      ('pcs', 'box', 24),
    );
    expect((pepsi.sellingPrice, pepsi.quantity), (20, 120));
  });

  test('goods out of myBillBook', () {
    final g = _one(
      const [
        'Item Name*',
        'Item code',
        'Category',
        'HSN/SAC',
        'Sales Price',
        'Purchase Price',
        'Opening Stock',
        'GST Tax Rate(%)',
        'Measuring Unit',
      ],
      const [
        'Sunflower Oil',
        'OIL-1',
        'Grocery',
        '1512',
        '160',
        '140',
        '18',
        '5',
        'ltr',
      ],
    ).goods.single;
    expect(
      (g.name, g.barcode, g.category, g.hsn),
      ('Sunflower Oil', 'OIL-1', 'Grocery', '1512'),
    );
    expect((g.sell, g.cost, g.gst), (160.0, 140.0, 5.0));
    expect((g.stock, g.unit), (18.0, 'ltr'));
  });

  test('goods out of TallyPrime', () {
    final list = _one(
      const [
        'Stock Item Name',
        'Part No',
        'Group',
        'Base Units',
        'Opening Qty',
        'Opening Rate',
        'Opening Value',
        'HSN/SAC',
        'GST Rate',
      ],
      const [
        'Copper Wire',
        'CW-2',
        'Electrical',
        'mtr',
        '120',
        '45.25',
        '5430',
        '8544',
        '18',
      ],
    );
    final g = list.goods.single;
    expect(
      (g.name, g.barcode, g.category, g.unit),
      ('Copper Wire', 'CW-2', 'Electrical', 'mtr'),
    );
    expect((g.stock, g.cost, g.gst, g.hsn), (120.0, 45.25, 18.0, '8544'));
    // The value of the stock is no price.
    expect(list.columns[6].field, isNull);
  });

  test('goods out of Khatabook', () {
    final g = _one(
      const [
        'Product Name',
        'Selling Price',
        'Purchase Price',
        'Quantity',
        'Unit',
      ],
      const ['Toor Dal', '140', '118', '25', 'kg'],
    ).goods.single;
    expect((g.sell, g.cost, g.stock, g.unit), (140.0, 118.0, 25.0, 'kg'));
  });

  test('goods out of our own empty file, as it was until 2025', () {
    final g = _one(
      const [
        'Product Name',
        'Category',
        'Company',
        'Size',
        'Barcode',
        'Locations',
        'Quantity',
        'Unit',
        'Cost Price',
        'Selling Price',
        'Low Stock Threshold',
        'Description',
        'Preferred Vendor',
      ],
      const [
        'Notebook',
        'Stationery',
        'Classmate',
        'A4',
        'NB-1',
        'Shop:12',
        '12',
        'pcs',
        '20',
        '35',
        '4',
        'Ruled',
        'Paper Mart',
      ],
    ).goods.single;
    expect(
      (g.name, g.category, g.company, g.size, g.barcode),
      ('Notebook', 'Stationery', 'Classmate', 'A4', 'NB-1'),
    );
    expect((g.cost, g.sell, g.low, g.note), (20.0, 35.0, 4, 'Ruled'));
    expect((g.supplier, g.stock), ('Paper Mart', 12.0));
    expect(g.places, {'Shop': 12.0});
  });

  test('people out of the four apps', () {
    for (final (headings, row, name, phone, gstin, balance, supplier) in const [
      (
        ['Party Name', 'Phone No.', 'GSTIN', 'Opening Balance', 'Party Type'],
        [
          'Sharma Traders',
          '+91 98765 43210',
          '27aapfu0939f1zv',
          '1,250.00',
          'Supplier',
        ],
        'Sharma Traders',
        '9876543210',
        '27AAPFU0939F1ZV',
        1250.0,
        true,
      ),
      (
        ['Party Name*', 'Mobile Number', 'GSTIN', 'Receivable Balance'],
        ['Anita Stores', '9988776655', '29BBBBB1111B1Z2', '800'],
        'Anita Stores',
        '9988776655',
        '29BBBBB1111B1Z2',
        800.0,
        null,
      ),
      (
        ['Ledger Name', 'GSTIN/UIN', 'Mobile', 'Closing Balance', 'Group'],
        [
          'Metro Distributors',
          '27AAPFU0939F1ZV',
          '9123456780',
          '3200',
          'Sundry Creditors',
        ],
        'Metro Distributors',
        '9123456780',
        '27AAPFU0939F1ZV',
        3200.0,
        true,
      ),
      (
        ['Customer Name', 'Phone', 'Balance'],
        ['Ramesh', '9000011111', '450'],
        'Ramesh',
        '9000011111',
        '',
        450.0,
        false,
      ),
      (
        ['Party Name', 'Phone', 'Balance'],
        ['Asha', '9876543210 / 9123456789', ''],
        'Asha',
        '9876543210',
        '',
        0.0,
        null,
      ),
      (
        ['Party Name', 'Phone', 'Balance'],
        ['Global Co', '+1 415 555 2671', '5'],
        'Global Co',
        '+14155552671',
        '',
        5.0,
        null,
      ),
    ]) {
      final list = _one(headings, row);
      expect(list.kind, ListKind.people, reason: name);
      final p = list.people.single;
      expect(
        (p.name, p.phone, p.gstin, p.balance, p.supplier),
        (name, phone, gstin, balance, supplier),
      );
    }
  });

  test('a person can say that another column is the price', () {
    const text = 'Item Name\tSale Price\tMRP\nSoap\t20\t25\n';
    final list = readSheets([openText(text)]);
    final chosen = chooseColumn(list, const {}, ListField.sell, 2);
    expect(readSheets([openText(text)], chosen: chosen).goods.single.sell, 25);
  });

  test('every row of a CSV, whatever ends its lines', () {
    for (final (name, end) in const [
      ('CRLF', '\r\n'),
      ('LF', '\n'),
      ('CR', '\r'),
    ]) {
      final list = readSheets(
        openSheets(
          Uint8List.fromList(
            [
              'Product Name,Category,Quantity,Description',
              'Assam Tea,Tea,20,"Loose leaf, 500g"',
              'Basmati Rice,Grains,8,',
              '',
            ].join(end).codeUnits,
          ),
        ),
      );
      expect(
        [for (final g in list.goods) (g.name, g.stock)],
        [('Assam Tea', 20.0), ('Basmati Rice', 8.0)],
        reason: name,
      );
      expect(list.goods.first.note, 'Loose leaf, 500g');
    }
  });

  test('a file that is too big is refused before it is read', () {
    expect(
      () => openSheets(Uint8List(maxListBytes + 1)),
      throwsA(isA<ListFileException>()),
    );
  });
}
