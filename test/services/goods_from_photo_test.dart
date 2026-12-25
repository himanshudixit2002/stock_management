import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/models/goods_draft.dart';
import 'package:stock_management/services/goods_from_photo.dart';
import 'package:stock_management/services/goods_sums.dart';

import '../helpers/goods_shop.dart';

Map<String, dynamic> candidate(String id, {double? qty, double? rate}) => {
  'product_id': id,
  'name': id,
  'unit': 'pcs',
  'qty': qty,
  'buy_rate': rate,
};

Map<String, dynamic> row(
  String name, {
  String status = 'matched',
  String product = '',
  double qty = 0,
  double rate = 0,
  double? said,
  String unit = 'pcs',
  double? free,
  double? loose,
  double? amount,
  String note = '',
  bool doubtful = false,
  List<Map<String, dynamic>> candidates = const [],
}) => {
  'line_id': name,
  'raw_name': name,
  'qty': qty,
  'unit': unit,
  'buy_rate': rate,
  'status': status,
  'matched_product': product.isEmpty ? null : candidate(product),
  'candidates': candidates,
  'said_qty': said,
  'free_qty': free,
  'loose_qty': loose,
  'amount': amount,
  'note': note,
  'low_confidence_qty': doubtful,
};

GoodsDraft read(
  List<Map<String, dynamic>> rows, {
  String supplier = 'SHARMA TRADERS PVT. LTD.',
  double total = 0,
  String date = '',
}) => goodsFromPhoto(
  BillScanResult.fromJson({
    'supplier_name': supplier,
    'bill_number': '4471',
    'bill_date': date,
    'total_amount': total,
    'lines': rows,
  }),
  id: 'g1',
  now: shopDay,
  place: 'Shop',
  products: [lux, vim, oil, salt],
  vendors: [
    shopVendor('gupta', 'Gupta Agency'),
    shopVendor('sharma', 'Sharma Traders'),
  ],
);

void main() {
  test('boxes on the paper, pieces in the shop, and the price of a box', () {
    // 2 boxes of 60 at 720 each.
    final line = read([
      row('VIM BAR 200G', product: 'vim', qty: 120, rate: 12, said: 2),
    ]).lines.single;
    expect((line.productId, line.paid), ('vim', const Count(boxes: 2)));
    expect((line.price, line.per, line.amount), (12, PriceFor.piece, 1440));
  });

  test('free ones are free, and the money stays the same', () {
    // 20 paid and 2 free at 400 altogether; the server has 22 at 18.18.
    final line = read([
      row(
        'Salt',
        product: 'salt',
        qty: 22,
        rate: 18.18,
        said: 20,
        free: 2,
        amount: 400,
      ),
    ]).lines.single;
    expect(line.paid, const Count(loose: 20));
    expect(line.free, const Count(loose: 2));
    expect(line.amount, 400);
  });

  test('a free box is as many pieces as are in it', () {
    final line = read([
      row('Vim', product: 'vim', qty: 660, rate: 10.91, said: 10, free: 1),
    ]).lines.single;
    expect(
      (line.paid, line.free),
      (const Count(boxes: 10), const Count(boxes: 1)),
    );
  });

  test('a sum with GST on it is not the sum without', () {
    final line = read([
      row('Salt', product: 'salt', qty: 10, rate: 20, said: 10, amount: 236),
    ]).lines.single;
    expect(line.amount, 200);
  });

  test('two products could be meant, each with numbers of its own', () {
    final line = read([
      row(
        'LUX SOAP',
        status: 'ambiguous',
        qty: 144,
        rate: 30,
        said: 2,
        unit: 'BOX',
        candidates: [
          candidate('lux', qty: 144, rate: 30),
          candidate('vim', qty: 120, rate: 36),
        ],
      ),
    ]).lines.single;
    expect(line.isNote, isTrue);
    expect(line.said, 'LUX SOAP');
    final asVim = line.meaning(vim);
    expect((asVim.productId, asVim.pieces, asVim.amount), ('vim', 120, 4320));
    // Chosen wrong, and chosen again.
    final asLux = asVim.meaning(lux);
    expect((asLux.paid, asLux.amount), (const Count(boxes: 2), 4320));
  });

  group('a product picked by hand', () {
    DraftLine printed(double said, String unit) => read([
      row(
        'SOMETHING',
        status: 'unmatched',
        qty: said,
        rate: 360,
        said: said,
        unit: unit,
      )..['said_unit'] = unit,
    ]).lines.single;

    test('two boxes are as many pieces as this shop has in them', () {
      final line = printed(2, 'BOX').meaning(oil);
      expect((line.paid, line.pieces), (const Count(boxes: 2), 24));
      expect((line.amount, line.each), (720, 30));
    });

    test('pieces stay pieces', () {
      final line = printed(24, 'PCS').meaning(oil);
      expect((line.pieces, line.amount), (24, 8640));
    });

    test('a shop that counts in boxes keeps the boxes', () {
      final sold = shopProduct('lamp', 'Lamp').copyWith(baseUnit: 'box');
      expect(printed(2, 'BOX').meaning(sold).paid, const Count(loose: 2));
    });

    test('two boxes of something without boxes: a person counts', () {
      final line = printed(2, 'BOX').meaning(salt);
      expect((line.pieces, line.price), (0, null));
      expect(line.isOpen, isTrue);
    });

    test('a number that somebody typed stays', () {
      final line = printed(
        2,
        'BOX',
      ).copyWith(paid: const Count(loose: 30), isTyped: true).meaning(oil);
      expect(line.pieces, 30);
    });
  });

  test('a doubt stands beside its line, a half piece is no number', () {
    final lines = read([
      row(
        'Salt',
        product: 'salt',
        qty: 10,
        rate: 45,
        note: 'You paid 22 last time. Please check.',
        doubtful: true,
      ),
      row('Oil', product: 'oil', qty: 2.5, rate: 142),
    ]).lines;
    expect(lines.first.look, contains('22'));
    expect((lines.last.pieces, lines.last.said), (0, 'Oil'));
  });

  test('something like nothing in the shop is new, with a quiet name', () {
    final draft = goodsFromPhoto(
      BillScanResult.fromJson({
        'supplier_name': 'S',
        'lines': [
          {
            ...row('HALDIRAM BHUJIA 200G 1L', status: 'unmatched', qty: 12),
            'mrp': 55,
          },
          row('LUX', status: 'ambiguous', qty: 1),
        ],
      }),
      id: 'g1',
      now: shopDay,
      place: 'Shop',
      products: [lux],
      vendors: const [],
      makeNew: (name, {unit = 'pcs', mrp = 0}) =>
          shopProduct('new', name, mrp: mrp),
    );
    final [made, asked] = draft.lines;
    expect((made.isNew, made.name), (true, 'Haldiram Bhujia 200g 1L'));
    expect(made.newProduct!['mrp'], 55);
    expect((asked.isNew, asked.isNote), (false, true));
    expect(draft.open.length, 1);
    expect(tidyName('KCP Cement'), 'KCP Cement');
  });

  test('who, how much, which number and which day', () {
    final draft = read([], total: 4180.4, date: '24/12/26');
    expect((draft.vendorId, draft.vendorName), ('sharma', 'Sharma Traders'));
    expect((draft.total, draft.billNumber), (4180.4, '4471'));
    expect(draft.billDate, DateTime(2026, 12, 24));
    // Somebody new keeps the name on the paper, and a day in 2062 is none.
    final other = read([], supplier: 'Balaji Stores', date: '2062-12-24');
    expect((other.vendorId, other.vendorName), ('', 'Balaji Stores'));
    expect(other.billDate, isNull);
  });

  test('all of it is still there after the phone was switched off', () {
    final draft = read([
      row(
        'LUX SOAP',
        status: 'ambiguous',
        qty: 144,
        rate: 30,
        note: 'Look',
        candidates: [candidate('lux', qty: 144, rate: 30)],
      ),
    ]);
    final again = GoodsDraft.fromMap(draft.toMap());
    expect(again.toMap(), draft.toMap());
    expect(again.lines.single.couldBe.single.pieces, 144);
  });
}
