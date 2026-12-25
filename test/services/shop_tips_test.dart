import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/batch_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/shop_tips.dart';
import 'package:stock_management/services/stock_plan.dart';

final _now = DateTime(2026, 12, 25, 15);

DateTime _day(int fromToday) =>
    DateTime(_now.year, _now.month, _now.day + fromToday);

ProductModel _product(
  String name, {
  Map<String, int> at = const {'Shop': 40},
  int held = 0,
  int limit = 10,
  double cost = 8,
  double price = 10,
}) => ProductModel(
  id: name,
  name: name,
  categoryId: 'c',
  quantity: at.values.fold(0, (a, b) => a + b),
  heldQuantity: held,
  locationQuantities: at,
  lowStockThreshold: limit,
  costPrice: cost,
  sellingPrice: price,
  createdAt: _day(-200),
  updatedAt: _now,
);

/// [quantity] of [name] sold every day for two months.
List<StockTransactionModel> _sells(
  String name,
  int quantity, {
  String at = 'Shop',
}) => [
  for (var ago = 1; ago <= 60; ago++)
    StockTransactionModel(
      id: '$name$ago$at',
      productId: name,
      type: TransactionType.stockOut,
      quantity: quantity,
      location: at,
      userId: 'u',
      date: _day(-ago).add(const Duration(hours: 11)),
    ),
];

BatchModel _batch(
  String of,
  int quantity,
  int expiresIn, {
  BatchStatus status = BatchStatus.active,
}) => BatchModel(
  id: '$of$expiresIn',
  productId: of,
  batchNumber: '$expiresIn',
  quantity: quantity,
  expiryDate: _day(expiresIn),
  status: status,
  createdAt: _day(-60),
  updatedAt: _day(-60),
);

PurchaseOrderModel _ordered(String name, int quantity) => PurchaseOrderModel(
  id: name,
  vendorId: 'v',
  status: POStatus.sent,
  items: [POItem(productId: name, quantity: quantity)],
  expectedDate: _now,
  createdAt: _now,
  updatedAt: _now,
);

List<ShopTip> _tips(
  List<ProductModel> products,
  List<StockTransactionModel> moves, {
  List<BatchModel> batches = const [],
  List<PurchaseOrderModel> orders = const [],
  bool seesCosts = true,
}) => shopTips(
  StockPlan.of(products, moves, purchaseOrders: orders, now: _now),
  transactions: moves,
  batches: batches,
  seesCosts: seesCosts,
  now: _now,
);

void main() {
  group('finished', () {
    test('says how fast it goes and how many to buy', () {
      final tip = _tips([
        _product('Maggi', at: {'Shop': 0}),
      ], _sells('Maggi', 3)).single;
      expect(tip, isA<FinishedTip>());
      expect(tip.text, 'Finished. You sell about 3 a day.');
      final many = tip.plan.demand.quantity;
      expect(many, greaterThan(20));
      expect(tip.badge, 'Buy $many');
      expect(tip.question, 'Order $many Maggi');
      expect(tip.urgent, isTrue);
    });

    test('is not ordered again when it is on its way', () {
      final tip = _tips(
        [
          _product('Maggi', at: {'Shop': 0}),
        ],
        _sells('Maggi', 3),
        orders: [_ordered('Maggi', 200)],
      ).single;
      expect(tip.text, 'Finished. 200 are on the way.');
      expect(tip.badge, 'On its way');
      expect(tip.question, 'How many Maggi do I have and when will it finish?');
    });

    test('does not call it finished when it stands on the shelf', () {
      expect(
        _tips([
          _product('Maggi', at: {'Shop': 5}, held: 5),
        ], _sells('Maggi', 3)).single.text,
        'All 5 are kept aside. You sell about 3 a day.',
      );
    });
  });

  test('sold for less than it costs, without showing the prices', () {
    final tip = _tips(
      [
        _product('Salt', at: {'Shop': 900}, cost: 24, price: 20),
        _product('Rice', at: {'Shop': 900}, cost: 0, price: 20),
      ],
      [..._sells('Salt', 2), ..._sells('Rice', 2)],
    ).single;
    expect(tip, isA<BelowCostTip>());
    expect(tip.product.name, 'Salt');
    expect(tip.text, 'You sell it for less than you pay for it.');
    expect(tip.badge, 'Check price');
    expect(tip.question, 'How much do I earn on each Salt?');
  });

  group('time to buy', () {
    test('before it is finished', () {
      final tip = _tips([
        _product('Maggi', at: {'Shop': 12}),
      ], _sells('Maggi', 3)).single;
      expect(tip, isA<BuyTip>());
      expect(tip.text, '12 left. You sell about 3 a day.');
      final many = tip.plan.demand.quantity;
      expect(tip.badge, 'Buy $many');
      expect(tip.question, 'Order $many Maggi');
      expect(tip.urgent, isFalse);
    });

    test('says what is coming, when that is not enough', () {
      final tip = _tips(
        [
          _product('Maggi', at: {'Shop': 2}),
        ],
        _sells('Maggi', 3),
        orders: [_ordered('Maggi', 5)],
      ).single;
      expect(tip.text, '2 left, 5 on the way. You sell about 3 a day.');
      expect(tip.urgent, isTrue, reason: 'it finishes today');
    });

    test('says so when it is the owner who wants more there', () {
      final tip = _tips([
        _product('Diya', at: {'Shop': 60}, limit: 80),
      ], _sells('Diya', 1)).single;
      expect(tip.text, '60 left, your limit is 80. You sell about 1 a day.');
    });
  });

  group('going off', () {
    ShopTip? noticed(List<BatchModel> batches, {int left = 60, int aDay = 2}) =>
        _tips(
          [
            _product('Curd', at: {'Shop': left}),
          ],
          _sells('Curd', aDay),
          batches: batches,
        ).firstOrNull;

    test('is noticed when it cannot be sold in time', () {
      final tip = noticed([_batch('Curd', 30, 5)])!;
      expect(tip, isA<ExpiryTip>());
      expect(tip.text, '30 expire by 30 Dec. You sell about 2 a day.');
      expect(tip.badge, '5 days left');
      expect(tip.question, 'When does Curd expire?');
    });

    test('is nothing to look at when it will be sold in time', () {
      expect(noticed([_batch('Curd', 30, 20)]), isNull);
      expect(noticed([_batch('Curd', 60, 300)]), isNull);
    });

    test('and gone off already', () {
      final tip = noticed([_batch('Curd', 60, -22)])!;
      expect(tip.text, '60 expired on 3 Dec.');
      expect(tip.badge, 'Expired');
      expect(noticed([_batch('Curd', 60, 0)])!.badge, 'Last day');
    });

    test('takes the oldest to be sold first', () {
      // The newer batch is all that is left, so the old one is long gone.
      expect(
        noticed([_batch('Curd', 60, 300), _batch('Curd', 40, -30)]),
        isNull,
      );
      expect(
        noticed([_batch('Curd', 50, 300), _batch('Curd', 40, -30)])!.text,
        '10 expired on 25 Nov.',
      );
    });

    test('leaves out what was taken off the shelf', () {
      expect(
        noticed([
          _batch('Curd', 60, -3, status: BatchStatus.recalled),
          _batch('Curd', 60, -3, status: BatchStatus.expired),
        ]),
        isNull,
      );
    });
  });

  group('in the wrong place', () {
    test('is moved to where it sells', () {
      final tip = _tips([
        _product('Soap', at: {'Shop': 2, 'Godown': 90}),
      ], _sells('Soap', 3)).single;
      expect(tip, isA<MoveTip>());
      expect(tip.text, '2 left at Shop, 90 at Godown.');
      // Three a day for ten days, less the two that are there. Six of the last
      // seven days had a sale: nothing went out today.
      expect(tip.badge, 'Move 24');
      expect(tip.question, 'Move 24 Soap from Godown to Shop');
      final none = _tips([
        _product('Soap', at: {'Shop': 0, 'Godown': 44}),
      ], _sells('Soap', 3)).single;
      expect(none.text, 'Finished at Shop, 44 at Godown.');
      expect(none.badge, 'Move 22', reason: 'half, at most');
    });

    test('is not told of a store room that sells nothing', () {
      expect(
        _tips([
          _product('Soap', at: {'Shop': 90, 'Godown': 0}),
        ], _sells('Soap', 3)),
        isEmpty,
      );
    });

    test('is not told while there is enough for some days', () {
      expect(
        _tips([
          _product('Soap', at: {'Shop': 12, 'Godown': 90}),
        ], _sells('Soap', 3)),
        isEmpty,
      );
    });
  });

  test('what never sells is left out', () {
    expect(
      _tips(
        [
          _product('Never', at: {'Shop': 0}),
          _product('Loss', cost: 90),
          _product('Old'),
          _product('Far', at: {'Shop': 0, 'Godown': 90}),
        ],
        _sells('Another', 1),
        batches: [_batch('Old', 40, -3)],
      ),
      isEmpty,
    );
  });

  test('one tip for a product, the most useful one', () {
    // Finished, sold at a loss, and with an old batch on the list.
    final tips = _tips(
      [
        _product('Maggi', at: {'Shop': 0, 'Godown': 0}, cost: 90),
      ],
      _sells('Maggi', 3),
      batches: [_batch('Maggi', 5, -3)],
    );
    expect(tips.single, isA<FinishedTip>());
    // The same with some left: first the price, then buying more.
    expect(
      _tips([
        _product('Maggi', at: {'Shop': 6}, cost: 90),
      ], _sells('Maggi', 3)).single,
      isA<BelowCostTip>(),
    );
    // Whoever does not see what goods cost hears the next thing.
    expect(
      _tips(
        [
          _product('Maggi', at: {'Shop': 6}, cost: 90),
        ],
        _sells('Maggi', 3),
        seesCosts: false,
      ).single,
      isA<BuyTip>(),
    );
  });

  test('the worst of every kind first, then the second of each', () {
    final tips = _tips(
      [
        // Finished: the one that brings in most a day is missed most.
        _product('Matches', at: {'Shop': 0}, cost: 1, price: 2),
        _product('Ghee', at: {'Shop': 0}, cost: 500, price: 600),
        _product('Loss', at: {'Shop': 900}, cost: 30),
        // To buy: the one that finishes first.
        _product('Later', at: {'Shop': 12}),
        _product('Sooner', at: {'Shop': 4}),
        _product('Latest', at: {'Shop': 15}),
        _product('Old', at: {'Shop': 200}),
        _product('Far', at: {'Shop': 0, 'Godown': 200}),
      ],
      [
        ..._sells('Matches', 9),
        for (final name in [
          'Ghee',
          'Loss',
          'Later',
          'Sooner',
          'Latest',
          'Old',
          'Far',
        ])
          ..._sells(name, 3),
      ],
      batches: [_batch('Old', 200, 9)],
    );
    expect(
      [for (final tip in tips) tip.product.name],
      ['Ghee', 'Loss', 'Sooner', 'Old', 'Far', 'Matches', 'Later', 'Latest'],
    );
  });
}
