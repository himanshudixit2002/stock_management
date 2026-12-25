import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/bill_scan_model.dart';

/// A row as the server sends it: two boxes of 24, and one of two products.
Map<String, dynamic> _row({
  String status = 'ambiguous',
  Map<String, dynamic> more = const {},
}) => {
  'line_id': 'line-1',
  'raw_name': 'KURKURE MM',
  'qty': 48,
  'unit': 'pcs',
  'buy_rate': 7.6,
  'status': status,
  'said_qty': 2,
  'said_unit': 'BOX',
  'note': 'Going by the price, this is 48 pcs. Please check.',
  'candidates': [
    {
      'product_id': 'small',
      'name': 'Kurkure Masala Munch 40g',
      'current_stock': 30,
      'unit': 'pcs',
      'qty': 48,
      'buy_rate': 7.6,
      'note': 'Going by the price, this is 48 pcs. Please check.',
    },
    {
      'product_id': 'large',
      'name': 'Kurkure Masala Munch 85g',
      'current_stock': 5,
      'unit': 'pcs',
      'qty': 24,
      'buy_rate': 15.2,
      'note': '',
    },
  ],
  'new_item': {
    'name': 'KURKURE MM',
    'qty': 2,
    'unit': 'box',
    'buy_rate': 182.4,
  },
  ...more,
};

BillScanLine _line({Map<String, dynamic> more = const {}}) =>
    BillScanLine.fromJson(_row(more: more));

const _loose = BillCatalogItem(
  productId: 'chatka',
  name: 'Kurkure Chilli Chatka 40g',
  currentStock: 12,
  unitsPerPack: 24,
);

void main() {
  group('choosing a product', () {
    test('takes the count and price for that product', () {
      final line = _line()..applyMatch(_line().candidates[1]);
      expect((line.qty, line.buyRate, line.note), (24, 15.2, ''));
      expect((line.beforeStock, line.afterStock), (5, 29));
      expect(line.countedText, '2 BOX = 24 pcs');
      expect(line.toCommitJson(), containsPair('product_id', 'large'));
      expect(line.toCommitJson(), containsPair('create_new', false));
    });

    test('never changes a number the owner wrote', () {
      final line = _line()
        ..touched = true
        ..qty = 50
        ..applyMatch(_line().candidates[1]);
      expect(line.qty, 50);
      expect(line.afterStock, 55);
      line
        ..reopen()
        ..applyNewItem();
      expect(
        (line.qty, line.newItem?.qty, line.newItem?.unit),
        (50, 50, 'pcs'),
      );
    });

    test('an answer from an older server has no numbers of its own', () {
      final line = _line()
        ..applyMatch(
          const BillCandidate(productId: 'old', name: 'Old', currentStock: 1),
        );
      expect((line.qty, line.buyRate, line.afterStock), (48, 7.6, 49));
    });
  });

  group('a product chosen by hand', () {
    BillScanLine asNew() => _line()..applyNewItem();

    test('boxes become as many pieces as the shop has in them', () {
      final line = asNew();
      expect((line.qty, line.unit), (2, 'box'));
      line.applyMatch(line.asStockOf(_loose));
      expect((line.qty, line.buyRate), (48, 7.6));
      expect(line.countedText, '2 BOX = 48 pcs');
    });

    test('pieces stay pieces', () {
      final line = _line();
      final found = line.asStockOf(_loose);
      expect((found.qty, found.buyRate), (48, 7.6));
    });

    test('a shop that counts in boxes keeps the boxes', () {
      final found = asNew().asStockOf(
        const BillCatalogItem(
          productId: 'tiles',
          name: 'Tiles',
          unit: 'Box',
          unitsPerPack: 10,
        ),
      );
      expect((found.qty, found.buyRate), (2, 182.4));
    });
  });

  test('a new item goes back to how the bill counts it', () {
    final line = _line()..applyNewItem();
    expect((line.qty, line.buyRate), (2, 182.4));
    expect(line.toCommitJson(), containsPair('unit', 'box'));
    expect(line.toCommitJson(), containsPair('create_new', true));
  });

  test('a wrong match opens the question again', () {
    final line = _line()..applyMatch(_line().candidates[1]);
    line.reopen();
    expect(line.isAmbiguousUnresolved, isTrue);
    expect(line.matchedProduct, isNull);
    expect([for (final c in line.candidates) c.productId], ['large', 'small']);
  });

  group('how the bill counts it', () {
    String text(Map<String, dynamic> more) => _line(more: more).countedText;

    test('is only said when it is not how the shop does', () {
      expect(text({'said_qty': 48, 'said_unit': 'PCS'}), '');
      expect(text({'said_qty': null}), '');
      expect(text({}), '2 BOX = 48 pcs');
    });

    test('names what came free and what lay beside the boxes', () {
      expect(
        text({'qty': 22, 'said_qty': 20, 'said_unit': '', 'free_qty': 2}),
        '20 + 2 free = 22 pcs',
      );
      expect(
        text({'qty': 60, 'said_qty': 1, 'said_unit': 'Cs', 'loose_qty': 12}),
        '1 Cs + 12 loose = 60 pcs',
      );
    });
  });

  test('a bill keeps the supplier as printed', () {
    final bill = BillScanResult.fromJson({
      'supplier_name': 'OM SAI AGENCIES',
      'adds_up': false,
      'check_note': 'The rows come to 200.',
      'gst_in_price': true,
      'already_added': '2026-12-18',
      'lines': [_row()],
    })..supplierName = 'Sai uncle';
    expect(bill.printedSupplier, 'OM SAI AGENCIES');
    expect((bill.addsUp, bill.gstInPrice), (false, true));
    expect(bill.alreadyAdded, DateTime(2026, 12, 18));
  });

  test('a reply from an older server says none of the new things', () {
    final bill = BillScanResult.fromJson({
      'supplier_name': 'Metro',
      'lines': [
        {'line_id': '1', 'raw_name': 'Tea', 'qty': 2, 'status': 'unmatched'},
      ],
    });
    expect(bill.addsUp, isNull);
    expect(bill.checkNote, '');
    expect(bill.alreadyAdded, isNull);
    expect(bill.lines.single.countedText, '');
    expect(bill.lines.single.newItem?.qty, 2);
  });
}
