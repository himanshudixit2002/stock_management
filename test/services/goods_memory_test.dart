import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/brought_before.dart';
import 'package:stock_management/services/new_prices.dart';
import 'package:stock_management/utils/goods_message.dart';
import 'package:stock_management/utils/whatsapp_share.dart';

/// A Friday.
final today = DateTime(2026, 12, 25, 11);

ProductModel product(
  String id, {
  String preferred = '',
  String last = '',
  double cost = 0,
  double sells = 0,
  double mrp = 0,
  int inBox = 1,
  Map<String, double> prices = const {},
  DateTime? converted,
}) => ProductModel(
  id: id,
  name: id,
  categoryId: '',
  quantity: 0,
  unitsPerPack: inBox,
  costPrice: cost,
  sellingPrice: sells,
  mrp: mrp,
  preferredVendorId: preferred,
  lastVendorId: last,
  vendorPrices: prices,
  unitsConvertedAt: converted,
  createdAt: today,
  updatedAt: today,
);

StockTransactionModel came(
  String id,
  int n, {
  required int daysAgo,
  String from = 'sharma',
  String delivery = '',
  TransactionType type = TransactionType.stockIn,
  String reason = '',
}) => StockTransactionModel(
  id: '$id$daysAgo$n',
  productId: id,
  type: type,
  quantity: n,
  userId: 'u',
  reason: reason,
  date: today.subtract(Duration(days: daysAgo)),
  vendorId: from,
  deliveryId: delivery,
);

void main() {
  group('what a supplier usually brings', () {
    test('the most usual first, with how many the last time', () {
      final known = broughtBefore(
        'sharma',
        products: [product('lux'), product('vim'), product('oil')],
        history: [
          came('vim', 60, daysAgo: 7),
          came('lux', 72, daysAgo: 7),
          came('lux', 48, daysAgo: 14),
          came('lux', 24, daysAgo: 21),
          came('vim', 30, daysAgo: 21),
          // Not theirs, not coming in, and a slip that was undone.
          came('oil', 12, daysAgo: 1, from: 'gupta'),
          came('oil', 12, daysAgo: 1, type: TransactionType.stockOut),
          came('oil', 5, daysAgo: 1, reason: 'Undo stock-out'),
        ],
      );
      expect(known.map((k) => (k.product.id, k.pieces, k.times)), [
        ('lux', 72, 3),
        ('vim', 60, 2),
      ]);
    });

    test('one van that filled two places is one delivery', () {
      final known = broughtBefore(
        'sharma',
        products: [product('lux')],
        history: [
          came('lux', 48, daysAgo: 3, delivery: 'g1'),
          came('lux', 24, daysAgo: 3, delivery: 'g1'),
          came('lux', 10, daysAgo: 3, delivery: 'g0'),
        ],
      );
      expect((known.single.pieces, known.single.times), (72, 2));
    });

    test('a product that names them is there before anything came', () {
      final known = broughtBefore(
        'sharma',
        products: [
          product('a', preferred: 'sharma'),
          product('b', last: 'sharma'),
          product('c', prices: {'sharma': 5}),
          product('d', preferred: 'gupta'),
        ],
        history: const [],
      );
      expect(known.map((k) => k.product.id), ['a', 'b', 'c']);
      expect(known.every((k) => k.pieces == 0), isTrue);
    });

    test('a number from before the unit changed is not repeated', () {
      final known = broughtBefore(
        'sharma',
        products: [
          product('lux', converted: today.subtract(const Duration(days: 1))),
        ],
        history: [came('lux', 2, daysAgo: 7)],
      );
      expect(known.single.pieces, 0);
    });

    test('nobody chosen, nothing to say', () {
      expect(
        broughtBefore('', products: [product('a')], history: const []),
        isEmpty,
      );
    });
  });

  group('who stands at the door', () {
    test('whoever comes on this day of the week', () {
      expect(
        likelySuppliers([
          // Gupta comes more often, but never on a Friday.
          for (final ago in [1, 3, 8, 10])
            came('x', 1, daysAgo: ago, from: 'g'),
          for (final ago in [7, 14, 21]) came('x', 1, daysAgo: ago),
        ], now: today),
        ['sharma', 'g'],
      );
    });

    test('whoever was here this morning lets the other one go first', () {
      List<String> after(List<int> sharma) => likelySuppliers([
        for (final ago in sharma) came('x', 1, daysAgo: ago),
        for (final ago in [7, 14]) came('x', 1, daysAgo: ago, from: 'z'),
      ], now: today);
      expect(after([7, 14]).first, 'sharma');
      expect(after([0, 7, 14]).first, 'z');
    });

    test('nobody from half a year ago, and ten things are one visit', () {
      expect(
        likelySuppliers([came('x', 1, daysAgo: 180)], now: today),
        isEmpty,
      );
      final many = likelySuppliers([
        for (var i = 0; i < 10; i++) came('p$i', 1, daysAgo: 10, from: 'big'),
        came('x', 1, daysAgo: 3),
        came('x', 1, daysAgo: 6),
      ], now: today);
      expect(many.first, 'sharma');
    });
  });

  group('sold for how much now', () {
    for (final (was, now, sells, mrp, ideas) in [
      // Half a rupee dearer: the same half rupee on top, or the MRP.
      (12.0, 12.5, 14.0, 15.0, [14.5, 15.0]),
      (142.0, 149.0, 155.0, 170.0, [162.0, 170.0]),
      // The pack says no more than what it is sold for already.
      (12.0, 13.0, 15.0, 15.0, <double>[]),
      // Cheaper: it may stay, or be sold for less.
      (20.0, 18.0, 25.0, 0.0, [23.0]),
      (400.0, 420.0, 450.0, 0.0, [470.0]),
      // A rupee below the MRP is no idea of its own.
      (90.0, 95.0, 100.0, 106.0, [106.0]),
      // It was sold at a loss, and still would be.
      (100.0, 120.0, 90.0, 100.0, <double>[]),
    ]) {
      test('₹$was, now ₹$now, sold at ₹$sells', () {
        final found = sellingIdeas(was: was, now: now, sells: sells, mrp: mrp);
        for (final idea in found) {
          expect(idea, greaterThan(now));
          if (mrp > 0) expect(idea, lessThanOrEqualTo(mrp));
        }
        expect(found, ideas);
      });
    }

    test('only what moved, the worst first', () {
      final news = newPrices(
        GoodsIn(
          id: 'g',
          place: 'Shop',
          at: today,
          lines: const [
            GoodsLine(productId: 'maggi', name: 'Maggi', paid: 24, amount: 300),
            GoodsLine(productId: 'oil', name: 'Oil', paid: 12, amount: 1860),
            GoodsLine(productId: 'salt', name: 'Salt', paid: 10, amount: 220),
            GoodsLine(productId: 'new', name: 'New', paid: 10, amount: 220),
            GoodsLine(productId: 'soap', name: 'Soap', paid: 10),
          ],
        ),
        {
          'maggi': product('maggi', cost: 12, sells: 14, mrp: 15),
          'oil': product('oil', cost: 142, sells: 155),
          'salt': product('salt', cost: 22, sells: 25),
          'new': product('new', sells: 25),
          'soap': product('soap', cost: 30, sells: 35),
        },
      );
      expect(news.map((n) => (n.product.id, n.earns, n.earned)), [
        ('oil', 0.0, 13.0),
        ('maggi', 1.5, 2.0),
      ]);
    });
  });

  group('telling the supplier', () {
    const lines = [
      GoodsLine(productId: 'a', name: 'Lux', paid: 72, missing: 2),
      GoodsLine(productId: 'b', name: 'Vim', paid: 60, broken: 1),
      GoodsLine(productId: 'c', name: 'Salt', paid: 10),
    ];

    test('names what was wrong, with numbers, and nothing else', () {
      final text = goodsProblemsMessage(
        supplier: 'Sharma Traders',
        shop: 'Verma Store',
        lines: lines,
        billNumber: '4471',
      );
      expect(text, contains('(bill 4471)'));
      expect(text, contains('1. Lux: 2 pcs did not come'));
      expect(text, contains('2. Vim: 1 pcs broken'));
      expect(text, isNot(contains('Salt')));
      expect(text.trim().endsWith('Verma Store'), isTrue);
    });

    test('in Hinglish too', () {
      final text = goodsProblemsMessage(
        supplier: 'Sharma Traders',
        shop: '',
        lines: lines,
        language: WhatsAppShareLanguage.hinglish,
      );
      expect(text, startsWith('Namaste, Sharma Traders.'));
      expect(text, contains('1. Lux: 2 pcs nahi aaye'));
      expect(text, contains('2. Vim: 1 pcs toote hue'));
    });

    test('nothing wrong, nothing to say', () {
      expect(
        goodsProblemsMessage(supplier: 'S', shop: 'V', lines: [lines.last]),
        '',
      );
    });
  });
}
