import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/utils/name_order.dart';
import 'package:stock_management/utils/price_change.dart';
import 'package:stock_management/utils/product_hints.dart';
import 'package:stock_management/utils/product_look.dart';
import 'package:stock_management/utils/product_pace.dart';
import 'package:stock_management/utils/product_search.dart';
import 'package:stock_management/utils/product_tidy.dart';
import 'package:stock_management/utils/shop_barcode.dart';

final _now = DateTime(2026, 12, 24, 15);

ProductModel product({
  String id = 'p',
  String name = 'Masala Chai 250g',
  String categoryId = 'tea',
  int quantity = 20,
  int held = 0,
  int limit = 10,
  double price = 0,
  double cost = 0,
  double mrp = 0,
  int daysOld = 60,
  DateTime? convertedAt,
}) => ProductModel(
  id: id,
  name: name,
  categoryId: categoryId,
  quantity: quantity,
  heldQuantity: held,
  lowStockThreshold: limit,
  sellingPrice: price,
  costPrice: cost,
  mrp: mrp,
  createdAt: _now.subtract(Duration(days: daysOld)),
  updatedAt: _now,
  unitsConvertedAt: convertedAt,
);

StockTransactionModel move(
  TransactionType type,
  int quantity, {
  required int daysAgo,
  int? delta,
  String reason = '',
}) => StockTransactionModel(
  id: '$type$daysAgo',
  productId: 'p',
  type: type,
  quantity: quantity,
  quantityDelta: delta,
  reason: reason,
  userId: 'u',
  date: _now.subtract(Duration(days: daysAgo)),
);

CategoryModel category(String id, String name) =>
    CategoryModel(id: id, name: name, createdAt: _now, updatedAt: _now);

void main() {
  group('how much is left', () {
    test('goes by what is free, not by what stands in the shop', () {
      // Twenty on the shelf, all of them promised to somebody.
      final p = product(quantity: 20, held: 20);
      expect(p.stockLevel, StockLevel.out);
      expect(p.isOutOfStock, isTrue);
      expect(p.isLowStock, isFalse, reason: 'never low and out together');
      expect(p.stockStatus, 'Out of Stock');
    });

    test('low includes the limit itself', () {
      expect(product(quantity: 10).stockLevel, StockLevel.low);
      expect(product(quantity: 11).stockLevel, StockLevel.good);
      expect(product(quantity: 14, held: 5).stockLevel, StockLevel.low);
      expect(product(quantity: 0).stockLevel, StockLevel.out);
    });

    test('a limit of nothing is never low', () {
      expect(product(quantity: 1, limit: 0).stockLevel, StockLevel.good);
    });
  });

  group('MRP', () {
    test('survives being saved and read', () {
      final p = product(mrp: 45.5);
      expect(ProductModel.fromMap(p.toMap(), 'p').mrp, 45.5);
      expect(p.toEditableMap()['mrp'], 45.5);
      expect(p.copyWith(name: 'x').mrp, 45.5);
    });

    test('is nothing for products saved before it existed', () {
      final old = product().toMap()..remove('mrp');
      expect(ProductModel.fromMap(old, 'p').mrp, 0);
      expect(ProductModel.fromMap(old, 'p').sellsAboveMrp, isFalse);
    });

    test('a price equal to it is fine', () {
      expect(product(price: 45, mrp: 45).sellsAboveMrp, isFalse);
      expect(product(price: 45.5, mrp: 45).sellsAboveMrp, isTrue);
    });
  });

  test('names go in the order a person would put them', () {
    final names = ['Zebra', 'amul Milk', 'Soap 150g', 'soap 75g', 'Amul Ghee'];
    expect(names..sort(compareNames), [
      'Amul Ghee',
      'amul Milk',
      'soap 75g',
      'Soap 150g',
      'Zebra',
    ]);
  });

  group('barcodes', () {
    test('a made one can be scanned and is in the shop range', () {
      for (var seed = 0; seed < 50; seed++) {
        final code = newShopBarcode(random: Random(seed));
        expect(code, startsWith('2'));
        expect(isEan13(code), isTrue, reason: code);
        expect(barcodeFor(code), isNotNull);
      }
    });

    test('a wrong last digit is not an EAN', () {
      expect(isEan13('4006381333931'), isTrue);
      expect(isEan13('4006381333932'), isFalse);
      // It is still drawn, as a kind of barcode that takes any text.
      expect(barcodeFor('4006381333932'), isNotNull);
      expect(barcodeFor('RACK-12 A'), isNotNull);
    });

    test('what no barcode can carry gives none', () {
      expect(barcodeFor(''), isNull);
      expect(barcodeFor('चाय'), isNull);
    });
  });

  group('looking for a scanned code', () {
    List<String> find(String code, ProductModel p) => [
      for (final r in searchProductsRanked([p], code)) r.product.id,
    ];

    test('a price inside the digits is not a match', () {
      expect(find('8907012345678', product(price: 70)), isEmpty);
      expect(find('70', product(price: 70)), ['p']);
    });

    test('nearly the same code is another product', () {
      final p = product().copyWith(barcode: '8901000000011');
      expect(find('8901000000028', p), isEmpty);
      expect(find('8901000000011', p), ['p']);
      expect(find('00000011', p), ['p'], reason: 'the last digits are enough');
    });
  });

  group('what is missing', () {
    test('mistakes come before gaps, prices before categories', () {
      final tidy = ProductTidy.of([
        product(id: 'nocat', categoryId: '', price: 10, cost: 5),
        product(id: 'nocost', price: 10),
        product(id: 'noprice', cost: 5),
        product(id: 'loss', price: 5, cost: 9),
        product(id: 'above', price: 50, cost: 9, mrp: 45),
      ]);
      expect(
        [for (final t in tidy.tasks) t.kind],
        [
          TidyKind.belowCost,
          TidyKind.aboveMrp,
          TidyKind.noPrice,
          TidyKind.noCost,
          TidyKind.noCategory,
        ],
      );
      expect(tidy.first, TidyKind.belowCost);
    });

    test('says 100 only when nothing is left', () {
      expect(ProductTidy.of([product(price: 9, cost: 5)]).percent, 100);
      expect(ProductTidy.of([product(price: 5, cost: 9)]).percent, 50);
      final many = [
        for (var i = 0; i < 500; i++) product(id: '$i', price: 9, cost: 5),
        product(id: 'last', price: 9),
      ];
      expect(ProductTidy.of(many).percent, 99);
      expect(ProductTidy.of(const []).percent, 100);
    });

    test('every answer moves the ring', () {
      final empty = ProductTidy.of([product(categoryId: '')]).percent;
      final priced = ProductTidy.of([
        product(categoryId: '', price: 9),
      ]).percent;
      final both = ProductTidy.of([
        product(categoryId: '', price: 9, cost: 5),
      ]).percent;
      expect(empty, 0);
      expect(priced, greaterThan(empty));
      expect(both, greaterThan(priced));
    });

    test('a shop that keeps no prices is not asked for them', () {
      final tidy = ProductTidy.of([product()], pricing: false);
      expect(tidy.isDone, isTrue);
    });
  });

  group('how fast it goes', () {
    test('counts only what went out in the last thirty days', () {
      final pace = ProductPace.of(product(quantity: 40), [
        move(TransactionType.stockOut, 100, daysAgo: 45),
        move(TransactionType.stockOut, 45, daysAgo: 10),
        move(TransactionType.stockOut, 15, daysAgo: 0),
        move(TransactionType.damage, 9, daysAgo: 4),
      ], now: _now);
      expect(pace.out, 60);
      expect(pace.speed, 'About 2 a day');
      expect(pace.daysLeft, 20);
      expect(pace.lasts, 'Ends in about 20 days');
    });

    test('a new product is judged by its own days', () {
      final pace = ProductPace.of(product(quantity: 50, daysOld: 4), [
        move(TransactionType.stockOut, 10, daysAgo: 1),
      ], now: _now);
      expect(pace.days, 5);
      expect(pace.speed, 'About 2 a day');
    });

    test('stock that came lately starts the clock', () {
      final pace = ProductPace.of(product(quantity: 50), [
        move(TransactionType.stockIn, 60, daysAgo: 4),
        move(TransactionType.stockOut, 10, daysAgo: 1),
      ], now: _now);
      expect(pace.days, 5);
    });

    test('a change that was taken back is not a sale', () {
      final history = [
        move(TransactionType.stockOut, 30, daysAgo: 9),
        // Added eleven by mistake, and undid it.
        move(TransactionType.stockIn, 11, daysAgo: 1),
        move(TransactionType.stockOut, 11, daysAgo: 1, reason: 'Undo'),
        // Took out forty by mistake, and undid it.
        move(TransactionType.stockOut, 40, daysAgo: 0),
        move(TransactionType.stockIn, 40, daysAgo: 0, reason: 'Undo'),
      ];
      final pace = ProductPace.of(product(), history, now: _now);
      expect(pace.out, 30);
      expect(soldLately(history, now: _now), {'p': 30});
    });

    test('two days say too little to promise an end', () {
      final pace = ProductPace.of(product(daysOld: 1), [
        move(TransactionType.stockOut, 10, daysAgo: 0),
      ], now: _now);
      expect(pace.daysLeft, isNull);
      expect(pace.lasts, isNull);
    });

    test('walks the level back from today', () {
      final pace = ProductPace.of(product(quantity: 30), [
        move(TransactionType.stockIn, 25, daysAgo: 5),
        move(TransactionType.stockOut, 5, daysAgo: 2),
        move(TransactionType.adjustment, 3, daysAgo: 1, delta: -3),
        move(TransactionType.transfer, 8, daysAgo: 1),
      ], now: _now);
      expect(pace.levels, hasLength(30));
      expect(pace.levels.last, 30);
      expect(pace.levels[28], 30, reason: 'end of yesterday');
      expect(pace.levels[27], 33);
      expect(pace.levels[26], 38);
      expect(pace.levels[24], 38);
      expect(pace.levels[23], 13);
    });

    test('a new product has no days before it was there', () {
      final pace = ProductPace.of(product(quantity: 40, daysOld: 0), [
        move(TransactionType.stockIn, 40, daysAgo: 0),
      ], now: _now);
      expect(pace.levels, [40]);
      expect(pace.isNew, isTrue);
      expect(pace.speed, 'Nothing yet, it is new');
      final week = ProductPace.of(
        product(quantity: 10, daysOld: 6),
        const [],
        now: _now,
      );
      expect(week.levels, hasLength(7));
    });

    test('draws nothing when a change of unknown size is in the way', () {
      final pace = ProductPace.of(product(), [
        move(TransactionType.adjustment, 3, daysAgo: 1),
      ], now: _now);
      expect(pace.levels, isEmpty);
    });

    test('leaves out what was counted in another unit', () {
      final pace = ProductPace.of(
        product(
          quantity: 100,
          convertedAt: _now.subtract(const Duration(days: 3)),
        ),
        [
          move(TransactionType.stockOut, 5, daysAgo: 10),
          move(TransactionType.stockOut, 30, daysAgo: 1),
        ],
        now: _now,
      );
      expect(pace.out, 30);
    });
  });

  group('changing many prices', () {
    PriceChange change(
      double amount, {
      bool up = true,
      bool percent = true,
      double round = 1,
    }) => PriceChange(
      field: PriceField.selling,
      amount: amount,
      up: up,
      percent: percent,
      roundTo: round,
    );

    test('moves by percent or by money, and rounds', () {
      expect(change(5).apply(product(price: 140)), 147);
      expect(change(5).apply(product(price: 45)), 47);
      expect(change(5, round: 5).apply(product(price: 99)), 105);
      expect(change(5, round: 0).apply(product(price: 45)), 47.25);
      expect(
        change(2, up: false, percent: false).apply(product(price: 45)),
        43,
      );
    });

    test('never invents a price or gives one away', () {
      expect(change(10).apply(product()), isNull);
      expect(change(100, up: false).apply(product(price: 40)), isNull);
      expect(
        change(10, up: false, round: 5).apply(product(price: 2)),
        closeTo(1.8, 0.001),
      );
    });

    test('leaves out those that stay the same', () {
      final plan = change(1).plan([
        product(id: 'small', price: 10),
        product(id: 'big', price: 1000),
      ]);
      expect(plan, {'big': 1010});
    });

    test('ideas for a price are round and never above MRP', () {
      expect(priceIdeas(210), [235, 255, 275]);
      expect(priceIdeas(95, mrp: 110), [105, 110]);
      expect(priceIdeas(0), isEmpty);
    });
  });

  group('while a name is typed', () {
    final list = [
      product(id: '1', name: 'Masala Chai 250g', categoryId: 'bev'),
      product(id: '2', name: 'Green Chai 100g', categoryId: 'bev'),
      product(id: '3', name: 'Potato Chips', categoryId: 'snk'),
    ];
    final categories = [
      category('bev', 'Beverages'),
      category('snk', 'Snacks'),
    ];

    test('finds the same thing under another size', () {
      expect(productsLike('masala chai 500 g', list).map((p) => p.id), ['1']);
      expect(productsLike('Masala ch', list).map((p) => p.id), ['1']);
    });

    test('stays quiet about different things', () {
      expect(productsLike('Chai cup', list), isEmpty);
      expect(productsLike('ma', list), isEmpty);
      expect(productsLike('250g', list), isEmpty);
    });

    test('learns the category from the shop itself', () {
      expect(
        likelyCategories('Lemon chai', list, categories).map((c) => c.id),
        ['bev'],
      );
      expect(likelyCategories('Hammer', list, categories), isEmpty);
    });

    test(
      'knows everyday goods on the first day, with nothing to learn from',
      () {
        final kirana = [
          category('st', 'Staples'),
          category('sn', 'Snacks'),
          category('bv', 'Beverages'),
          category('da', 'Dairy'),
          category('pc', 'Personal Care'),
          category('hh', 'Household'),
        ];
        String? first(String name) =>
            likelyCategories(name, const [], kirana).firstOrNull?.id;
        expect(first('Tata Salt 1kg'), 'st');
        expect(first('Parle-G Biscuit 70g'), 'sn');
        expect(first('Red Label Tea 250g'), 'bv');
        expect(first('Amul Butter 100g'), 'da');
        expect(first('Dettol Soap'), 'pc');
        expect(first('Surf Excel 1kg'), 'hh');
        // Asked for by the brand alone.
        expect(first('Colgate 100g'), 'pc');
        expect(first('Lays'), 'sn');
        expect(first('Frooti 200ml'), 'bv');
        expect(first('Ariel 1kg'), 'hh');
        expect(first('Something Else'), isNull);
      },
    );

    test('what the shop did before beats what is usual', () {
      final own = [product(id: '9', name: 'Rock Salt', categoryId: 'snk')];
      expect(
        likelyCategories('Tata Salt', own, [
          category('st', 'Staples'),
          category('snk', 'Snacks'),
        ]).first.id,
        'snk',
      );
    });
  });

  group('pictures', () {
    IconData? icon(String name, [String category = '']) =>
        ProductLook.named(name, category: category).icon;

    test('come from the word that says what it is', () {
      expect(icon('Masala Chai 250g'), Icons.local_cafe_rounded);
      expect(icon('Filter Coffee Powder 500g'), Icons.local_cafe_rounded);
      expect(icon('Mango Drink 1L'), Icons.local_drink_rounded);
      expect(icon('Salted Peanuts 200g'), Icons.fastfood_rounded);
      expect(icon('Tea Biscuits'), Icons.cookie_rounded);
      expect(icon('Ice Cream'), Icons.icecream_rounded);
      expect(icon('आटा 5kg'), Icons.grass_rounded);
      expect(icon('Amul Butter 100g'), isNotNull);
      expect(icon('Colgate 100g'), icon('Toothpaste'));
      expect(icon('Cream Biscuits', 'Snacks'), Icons.cookie_rounded);
      expect(icon('XR-200', 'Dairy'), isNotNull);
    });

    test('fall back to the category, then to a letter', () {
      expect(icon('XR-200', 'Medicines'), Icons.medication_rounded);
      final plain = ProductLook.named('zeta 9');
      expect(plain.icon, isNull);
      expect(plain.letter, 'Z');
      expect(ProductLook.named('').letter, '?');
    });

    test('do not find a word inside another word', () {
      expect(icon('Steam iron'), isNull, reason: 'no "tea" in steam');
      expect(icon('Pencil box'), Icons.edit_rounded);
    });
  });
}
