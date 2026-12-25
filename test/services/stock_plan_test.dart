import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/services/demand.dart';
import 'package:stock_management/services/stock_plan.dart';

final _now = DateTime(2026, 12, 25, 15);

DateTime _ago(int days, [int hour = 11]) =>
    DateTime(_now.year, _now.month, _now.day - days, hour);

ProductModel _product({
  String id = 'p',
  String? name,
  int left = 40,
  int held = 0,
  int limit = 10,
  int pack = 1,
  double price = 10,
  DateTime? added,
  String supplier = '',
  String lastSupplier = '',
}) => ProductModel(
  id: id,
  name: name ?? id,
  categoryId: 'c',
  quantity: left,
  heldQuantity: held,
  lowStockThreshold: limit,
  unitsPerPack: pack,
  sellingPrice: price,
  preferredVendorId: supplier,
  lastVendorId: lastSupplier,
  createdAt: added ?? _ago(200),
  updatedAt: _now,
);

StockTransactionModel _move(
  int daysAgo,
  int quantity, {
  String of = 'p',
  TransactionType type = TransactionType.stockOut,
  int? delta,
  int? factor,
  int hour = 11,
}) => StockTransactionModel(
  id: '$of$daysAgo$type$hour',
  productId: of,
  type: type,
  quantity: quantity,
  quantityDelta: delta,
  factor: factor,
  userId: 'u',
  date: _ago(daysAgo, hour),
);

/// [quantity] sold on each of the days from [from] to [to] days ago.
List<StockTransactionModel> _sold(
  int quantity, {
  required int from,
  int to = 1,
  String of = 'p',
}) => [for (var d = to; d <= from; d++) _move(d, quantity, of: of)];

PurchaseOrderModel _order(
  POStatus status,
  int quantity, {
  int received = 0,
  String of = 'p',
  int daysLate = 0,
}) => PurchaseOrderModel(
  id: '$status',
  vendorId: 'v',
  status: status,
  items: [
    POItem(productId: of, quantity: quantity, receivedQuantity: received),
  ],
  expectedDate: _now.subtract(Duration(days: daysLate)),
  createdAt: _now,
  updatedAt: _now,
);

VendorModel _supplier(String id, int days) => VendorModel(
  id: id,
  name: id,
  leadTimeDays: days,
  createdAt: _now,
  updatedAt: _now,
);

ProductPlan _planOf(
  ProductModel product,
  List<StockTransactionModel> moves, {
  List<VendorModel> suppliers = const [],
  List<PurchaseOrderModel> orders = const [],
  bool cut = false,
}) => StockPlan.of(
  [product],
  moves,
  vendors: suppliers,
  purchaseOrders: orders,
  now: _now,
  historyIsCut: cut,
)[product.id]!;

void main() {
  test('what is kept aside cannot be sold again', () {
    final moves = _sold(3, from: 49);
    final all = _planOf(_product(left: 40), moves);
    final some = _planOf(_product(left: 40, held: 25), moves);
    expect(all.perDay, closeTo(3, 1e-9));
    expect(some.perDay, all.perDay);
    expect(all.daysLeft, inInclusiveRange(12, 13));
    expect(some.daysLeft, inInclusiveRange(4, 5));
    expect(all.demand.buyNow, isFalse);
    expect(some.demand.buyNow, isTrue);
  });

  group('what is on its way', () {
    final moves = _sold(3, from: 49);
    ProductPlan after(List<PurchaseOrderModel> orders) =>
        _planOf(_product(left: 5), moves, orders: orders);

    test('is not ordered twice', () {
      expect(after(const []).demand.buyNow, isTrue);
      final sent = after([_order(POStatus.sent, 60)]);
      expect(sent.onTheWay, 60);
      expect(sent.demand.buyNow, isFalse);
      expect(sent.demand.quantity, 0);
      expect(sent.daysLeft, 1, reason: 'it is not on the shelf yet');
    });

    test('is what has not come yet', () {
      expect(after([_order(POStatus.partial, 60, received: 45)]).onTheWay, 15);
      expect(after([_order(POStatus.partial, 9, received: 12)]).onTheWay, 0);
      expect(
        after([
          _order(POStatus.sent, 5),
          _order(POStatus.partial, 9, received: 2),
        ]).onTheWay,
        12,
      );
    });

    test('is not an order that somebody forgot to close', () {
      expect(after([_order(POStatus.sent, 60, daysLate: 14)]).onTheWay, 60);
      expect(after([_order(POStatus.sent, 60, daysLate: 15)]).onTheWay, 0);
    });

    test('is not a draft, nor a cancelled or finished order', () {
      final plan = after([
        _order(POStatus.draft, 60),
        _order(POStatus.cancelled, 60),
        _order(POStatus.received, 60),
      ]);
      expect(plan.onTheWay, 0);
      expect(plan.demand.buyNow, isTrue);
    });
  });

  group('the days that count', () {
    test('begin with the oldest change that was loaded', () {
      // Two thousand changes back may be ten days in a busy shop. Six a day
      // then, not sixty in two hundred days.
      final moves = _sold(6, from: 10);
      final plan = _planOf(_product(), moves);
      expect(plan.daysKnown, 10);
      expect(plan.perDay, closeTo(6, 1e-9));
    });

    test('leave out the oldest one when its morning was not loaded', () {
      final moves = [..._sold(6, from: 9), _move(10, 1, hour: 21)];
      expect(_planOf(_product(), moves).perDay, lessThan(6));
      final cut = _planOf(_product(), moves, cut: true);
      expect(cut.daysKnown, 9);
      expect(cut.perDay, closeTo(6, 1e-9));
    });

    test('begin with the product, when that is younger', () {
      final moves = [
        _move(0, 1),
        _move(1, 4),
        ..._sold(2, from: 100, of: 'old'),
      ];
      final plan = _planOf(_product(added: _ago(1, 18)), moves);
      expect(plan.daysKnown, 1);
      expect(plan.perDay, closeTo(4, 1e-9), reason: 'four yesterday');
      expect(plan.speed, 'About 4 a day');
      // One that came yesterday and did not sell has not failed to.
      final still = _planOf(_product(id: 'new', added: _ago(1, 18)), moves);
      expect(still.sells, isFalse);
      expect(still.tooEarly, isTrue);
      expect(_planOf(_product(id: 'still'), moves).tooEarly, isFalse);
    });

    test('go back to the first sale of an imported product', () {
      final plan = _planOf(_product(added: _ago(0)), _sold(2, from: 30));
      expect(plan.daysKnown, 30);
      expect(plan.perDay, closeTo(2, 1e-9));
    });

    test('leave out today, but not what is gone since the morning', () {
      final plan = _planOf(_product(left: 12), [
        _move(0, 40),
        ..._sold(5, from: 29),
      ]);
      expect(plan.perDay, closeTo(5, 1e-9));
      expect(plan.daysLeft, inInclusiveRange(2, 3));
    });

    test('do not say "not selling" on the day of the first sale', () {
      final others = _sold(2, from: 60, of: 'other');
      final first = _planOf(_product(), [_move(0, 3), ...others]);
      expect(first.sells, isFalse);
      expect(first.tooEarly, isTrue);
      final broken = _move(0, 3, type: TransactionType.damage);
      expect(_planOf(_product(), [broken, ...others]).tooEarly, isFalse);
    });

    test('leave out the days with an empty shelf', () {
      // Five a day until it ran out twenty days ago.
      final plan = _planOf(_product(left: 0), _sold(5, from: 60, to: 21));
      expect(plan.perDay, closeTo(5, 1e-9));
      expect(plan.daysLeft, 0);
      expect(plan.finishesOn, isNull, reason: 'it already is');
      expect(plan.demand.buyNow, isTrue);
      // With some of it there all the time, those days say it slowed down.
      final there = _planOf(_product(left: 9), _sold(5, from: 60, to: 21));
      expect(there.perDay, lessThan(3));
    });
  });

  test('only what customers took is a sale', () {
    final plan = _planOf(_product(), [
      _move(1, 7, type: TransactionType.damage),
      _move(2, 9, type: TransactionType.adjustment, delta: -9),
      // An old row that does not say whether stock went up or down.
      _move(3, 9, type: TransactionType.adjustment),
      _move(4, 50, type: TransactionType.stockIn),
      _move(5, 20, type: TransactionType.transfer),
      _move(30, 1, of: 'other'),
    ]);
    expect(plan.daysKnown, 30);
    expect(plan.sells, isFalse);
    expect(plan.speed, 'Not selling');
    expect(plan.daysLeft, isNull);
    expect(plan.finishesOn, isNull);
  });

  test('sales from before a new unit are counted in the new one', () {
    // Two boxes a day; since five days ago the same in pieces, ten to a box.
    final plan = _planOf(_product(left: 60), [
      ..._sold(20, from: 5),
      _move(
        6,
        90,
        type: TransactionType.unitConversion,
        delta: 90,
        factor: 10,
        hour: 9,
      ),
      ..._sold(2, from: 30, to: 7),
    ]);
    expect(plan.perDay, greaterThan(19));
    expect(plan.perDay, lessThan(20.5));
  });

  group('the supplier', () {
    final moves = _sold(4, from: 60);
    final suppliers = [_supplier('near', 1), _supplier('far', 14)];

    test('who takes long is asked earlier', () {
      final near = _planOf(
        _product(supplier: 'near', lastSupplier: 'far'),
        moves,
        suppliers: suppliers,
      );
      final far = _planOf(
        _product(supplier: 'far'),
        moves,
        suppliers: suppliers,
      );
      expect(near.demand.buyNow, isFalse);
      expect(far.demand.buyNow, isTrue);
      expect(far.demand.buyAt, greaterThan(4 * 14));
    });

    test('is asked only for what comes from them', () {
      final plan = StockPlan.of(
        [
          _product(id: 'salt', left: 0, supplier: 'near'),
          _product(id: 'milk', left: 3, supplier: 'near'),
          _product(id: 'rice', left: 900, supplier: 'near'),
          _product(id: 'soap', left: 0, supplier: 'far'),
        ],
        [
          for (final id in ['salt', 'milk', 'rice', 'soap'])
            ..._sold(2, from: 60, of: id),
        ],
        vendors: suppliers,
        now: _now,
      );
      expect(
        [for (final line in plan.toBuyFrom('near')) line.product.id],
        ['salt', 'milk'],
      );
      expect(plan.toBuyFrom('nobody'), isEmpty);
    });

    test('is the last one, when none is chosen', () {
      final last = _planOf(
        _product(lastSupplier: 'far'),
        moves,
        suppliers: suppliers,
      );
      expect(last.demand.buyAt, greaterThan(4 * 14));
    });
  });

  test('buys whole packs', () {
    final plan = _planOf(_product(left: 8, pack: 12), _sold(3, from: 49));
    expect(plan.demand.quantity, greaterThan(0));
    expect(plan.demand.quantity % 12, 0);
  });

  test('tells the speed in words people use', () {
    String said(double perDay) =>
        ProductPlan(_product(), Demand(perDay: perDay)).speed;
    expect(said(12.4), 'About 12 a day');
    expect(said(1), 'About 1 a day');
    expect(said(3 / 7), 'About 3 a week');
    expect(said(1 / 7), 'About 1 a week');
    expect(said(4 / 30), 'About 4 a month');
    expect(said(0.001), 'About 1 a month');
    expect(said(0), 'Not selling');
  });

  test('says how long it lasts, and why it is time to buy', () {
    ProductPlan plan(int left, {int limit = 10, double perDay = 0}) =>
        ProductPlan(
          _product(left: left, limit: limit),
          Demand(
            perDay: perDay,
            daysLeft: left <= 0
                ? 0
                : perDay <= 0
                ? null
                : left ~/ perDay,
          ),
        );
    expect(plan(0, perDay: 2).lasts, 'Finished');
    expect(plan(1, perDay: 2).lasts, 'Today');
    expect(plan(3, perDay: 2).lasts, '1 day');
    expect(plan(40, perDay: 2).lasts, '20 days');
    expect(plan(900, perDay: 2).lasts, 'Over a year');
    expect(plan(40).lasts, '-');

    expect(plan(0, perDay: 2).why, 'Your limit is 10. Sells about 2 a day.');
    expect(plan(0, limit: 0, perDay: 2).why, 'Sells about 2 a day.');
    expect(plan(6).why, '6 left, limit 10.');
    // It goes so fast that it is time long before the limit.
    expect(plan(60, perDay: 9).why, '60 left. Sells about 9 a day.');
  });

  test('names the day it will finish', () {
    final plan = _planOf(_product(left: 35), _sold(4, from: 60));
    expect(plan.daysLeft, 8);
    expect(plan.finishesOn, DateTime(2027, 1, 2));
    // Nobody plans that far, and a calendar ends somewhere.
    final forEver = _planOf(_product(left: 2000000000), [_move(110, 1)]);
    expect(forEver.sells, isTrue);
    expect(forEver.finishesOn, isNull);
  });

  test('finished comes first, what does not sell last', () {
    // The milk will be gone tonight and brings in more, but the salt is gone.
    final today = StockPlan.of(
      [
        _product(id: 'milk', left: 1, price: 900),
        _product(id: 'salt', left: 0),
      ],
      [
        for (final id in ['milk', 'salt']) ..._sold(2, from: 60, of: id),
      ],
      now: _now,
    );
    expect([for (final line in today.lines) line.daysLeft], [0, 0]);
    expect(today.lines.first.product.id, 'salt');

    final plan = StockPlan.of(
      [
        _product(id: 'never', left: 0),
        _product(id: 'plenty', left: 900),
        _product(id: 'soon', left: 15),
        _product(id: 'cheap', left: 0, price: 1),
        _product(id: 'dear', left: 0, price: 600),
        _product(id: 'still', left: 5),
      ],
      [
        for (final id in ['plenty', 'soon', 'cheap', 'dear'])
          ..._sold(2, from: 60, of: id),
      ],
      now: _now,
    );
    expect(
      [for (final line in plan.lines) line.product.id],
      ['dear', 'cheap', 'soon', 'plenty', 'never', 'still'],
    );
    expect(
      [for (final line in plan.toBuy) line.product.id],
      ['dear', 'cheap', 'soon'],
    );
    expect(plan['nobody'], isNull);
  });

  test('is worked out once for the same lists', () {
    final products = [_product()];
    final moves = _sold(3, from: 20);
    StockPlan plan({DateTime? now, bool cut = false}) =>
        StockPlan.of(products, moves, now: now ?? _now, historyIsCut: cut);
    final first = plan();
    expect(plan(now: _now.add(const Duration(hours: 5))), same(first));
    expect(plan(cut: true), isNot(same(first)));
    expect(plan(now: _now.add(const Duration(days: 1))), isNot(same(first)));
    expect(StockPlan.of([...products], moves, now: _now), isNot(same(plan())));
  });

  test('a big shop does not keep anybody waiting', () {
    final any = Random(1);
    final products = [
      for (var i = 0; i < 2000; i++) _product(id: 'p$i', left: any.nextInt(80)),
    ];
    final moves = [
      for (var i = 0; i < 2000; i++)
        _move(i * 130 ~/ 2000, 1 + any.nextInt(6), of: 'p${any.nextInt(2000)}'),
    ];
    var best = const Duration(days: 1);
    for (var i = 0; i < 8; i++) {
      final watch = Stopwatch()..start();
      expect(
        StockPlan.of([...products], moves, now: _now).lines,
        hasLength(2000),
      );
      if (watch.elapsed < best) best = watch.elapsed;
    }
    // About 5 ms on a laptop. Going through all changes for each product would
    // take seconds.
    expect(best, lessThan(const Duration(milliseconds: 50)));
  });
}
