import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/services/buy_lists.dart';
import 'package:stock_management/services/stock_plan.dart';

final _now = DateTime(2026, 12, 25, 15);
DateTime _ago(int days, [int hour = 11]) =>
    DateTime(_now.year, _now.month, _now.day - days, hour);

ProductModel _thing(
  String id, {
  int left = 0,
  int limit = 10,
  int pack = 1,
  double cost = 10,
  String from = 'gupta',
  String last = '',
  Map<String, double> prices = const {},
  DateTime? finished,
  String by = 'Raju',
}) => ProductModel(
  id: id,
  name: id,
  categoryId: 'c',
  quantity: left,
  lowStockThreshold: limit,
  unitsPerPack: pack,
  costPrice: cost,
  sellingPrice: cost * 1.2,
  preferredVendorId: from,
  lastVendorId: last,
  vendorPrices: prices,
  finishedAt: finished,
  finishedByName: by,
  createdAt: _ago(200),
  updatedAt: _now,
);

/// So many go each day, for a month.
List<StockTransactionModel> _sells(String id, int aDay) => [
  for (var d = 1; d <= 30; d++)
    StockTransactionModel(
      id: '$id$d',
      productId: id,
      type: TransactionType.stockOut,
      quantity: aDay,
      userId: 'u',
      date: _ago(d),
    ),
];

StockTransactionModel _row(
  String id,
  TransactionType type,
  DateTime at, {
  int quantity = 5,
}) => StockTransactionModel(
  id: '$id$at',
  productId: id,
  type: type,
  quantity: quantity,
  userId: 'u',
  date: at,
);

VendorModel _supplier(String id, {bool active = true}) => VendorModel(
  id: id,
  name: '$id ji',
  isActive: active,
  createdAt: _ago(300),
  updatedAt: _ago(300),
);

PurchaseOrderModel _order(
  Map<String, int> goods, {
  String id = 'o1',
  String supplier = 'gupta',
  POStatus status = POStatus.draft,
  Map<String, int> came = const {},
  Map<String, int> asked = const {},
  DateTime? on,
  String bill = '',
}) => PurchaseOrderModel(
  id: id,
  vendorId: supplier,
  vendorName: supplier,
  status: status,
  items: [
    for (final MapEntry(key: product, value: n) in goods.entries)
      POItem(
        productId: product,
        productName: product,
        quantity: n,
        receivedQuantity: came[product] ?? 0,
        askedQuantity: asked[product],
      ),
  ],
  originInvoiceId: bill,
  expectedDate: (on ?? _ago(1)).add(const Duration(days: 5)),
  createdAt: on ?? _ago(1),
  updatedAt: on ?? _ago(1),
);

BuyLists _lists(
  List<ProductModel> products, {
  List<PurchaseOrderModel> orders = const [],
  List<StockTransactionModel> history = const [],
  List<VendorModel>? suppliers,
}) {
  final vendors = suppliers ?? [_supplier('gupta'), _supplier('verma')];
  final newestFirst = [...history]..sort((a, b) => b.date.compareTo(a.date));
  return BuyLists.of(
    plan: StockPlan.of(
      products,
      newestFirst,
      vendors: vendors,
      purchaseOrders: orders,
      now: _now,
    ),
    orders: orders,
    vendors: vendors,
    history: newestFirst,
    now: _now,
  );
}

/// `gupta: oil 24, salt 3`, one for each slip.
List<String> _slips(BuyLists lists) => [
  for (final list in lists.toBuy)
    '${list.supplierId.isEmpty ? 'nobody' : list.supplierId}: '
        '${list.lines.map((l) => '${l.product.id} ${l.quantity}').join(', ')}',
];

void main() {
  /// Sells two a day and is nearly finished.
  final low = _sells('oil', 2);

  group('a slip', () {
    test('fills itself from the plan, for the supplier of each thing', () {
      final lists = _lists(
        [
          _thing('oil', left: 4),
          _thing('salt', left: 500),
          _thing('tea', from: 'verma', left: 2),
        ],
        history: [...low, ..._sells('tea', 1)],
      );
      expect(lists.toBuy.map((l) => l.supplierId), ['gupta', 'verma']);
      final oil = lists.of('gupta')!.lines.single;
      expect(oil.reason, BuyReason.low);
      expect(oil.byHand, isFalse);
      expect(oil.quantity, oil.plan.demand.quantity);
      expect(oil.why, contains('4 left'));
      expect(lists.of('gupta')!.supplierName, 'gupta ji');
    });

    test('knows who brought it last when nobody was chosen', () {
      final things = [_thing('oil', left: 4, from: '', last: 'verma')];
      expect(_lists(things, history: low).toBuy.single.supplierId, 'verma');
    });

    test('of nobody holds what has no supplier, or one that stopped', () {
      final things = [
        _thing('oil', left: 4, from: ''),
        _thing('salt', left: 1, from: 'old'),
        _thing('tea', left: 1, from: 'gone'),
        _thing('soap', left: 1),
      ];
      final lists = _lists(
        things,
        history: [for (final t in things) ..._sells(t.id, 2)],
        suppliers: [_supplier('gupta'), _supplier('old', active: false)],
      );
      // Last, whatever is in it: nobody can be asked yet.
      expect(lists.toBuy.map((l) => l.supplierId), ['gupta', '']);
      expect(
        lists.toBuy.last.lines.map((l) => l.product.id),
        unorderedEquals(['oil', 'salt', 'tea']),
      );
    });

    test('is empty when there is enough', () {
      expect(_lists([_thing('oil', left: 900)], history: low).toBuy, isEmpty);
      expect(_lists(const []).toBuy, isEmpty);
    });

    test('says about what it costs, with the price of that supplier', () {
      double about(int pieces) => _lists(
        [
          _thing('oil', left: 4, cost: 142, prices: {'gupta': 149, 'verma': 1}),
        ],
        history: low,
        orders: [
          _order({'oil': pieces}),
        ],
      ).toBuy.single.about;
      // Nobody knows today's price to the rupee, so it is a round number.
      expect(about(1), 150);
      expect(about(24), 3600, reason: '24 x 149 = 3,576');
      expect(about(1000), 149000);
    });
  });

  group('what a person wrote', () {
    test('counts before the plan', () {
      final lists = _lists(
        [_thing('oil', left: 4), _thing('salt', left: 500)],
        history: low,
        orders: [
          _order({'oil': 24, 'salt': 3}),
        ],
      );
      expect(_slips(lists), ['gupta: oil 24, salt 3']);
      final [oil, salt] = lists.toBuy.single.lines;
      expect((oil.byHand, oil.reason), (true, BuyReason.low));
      expect((salt.byHand, salt.reason), (true, BuyReason.added));
      expect(salt.why, 'Added by hand. 500 left.');
    });

    test('with a 0 is not now, for a week or until the next list', () {
      BuyLists after(int days) => _lists(
        [_thing('oil', left: 4), _thing('soap', left: 1)],
        history: [...low, ..._sells('soap', 1)],
        orders: [
          _order({'oil': 0}, on: _ago(days)),
        ],
      );
      expect(after(1).toBuy.single.lines.single.product.id, 'soap');
      expect(after(1).toBuy.single.notNow.single.product.id, 'oil');
      expect(after(6).toBuy.single.notNow, hasLength(1));
      expect(after(8).toBuy.single.notNow, isEmpty);
      expect(after(8).toBuy.single.lines, hasLength(2));
    });

    test('a slip with everything crossed out stays, behind the others', () {
      final lists = _lists(
        [_thing('oil', left: 4), _thing('tea', from: 'verma', left: 1)],
        history: [...low, ..._sells('tea', 1)],
        orders: [
          _order({'oil': 0}),
        ],
      );
      expect(lists.toBuy.map((l) => l.supplierId), ['verma', 'gupta']);
      expect(lists.toBuy.last.lines, isEmpty);
    });

    test('for another supplier takes it off the usual one', () {
      final lists = _lists(
        [_thing('oil', left: 4), _thing('soap', left: 1)],
        history: [...low, ..._sells('soap', 1)],
        orders: [
          _order({'oil': 12}, supplier: 'verma'),
        ],
      );
      expect(lists.of('gupta')!.lines.map((l) => l.product.id), ['soap']);
      expect(lists.of('verma')!.lines.single.quantity, 12);
    });

    test('for both is asked from both', () {
      final lists = _lists(
        [_thing('oil', left: 4)],
        history: low,
        orders: [
          _order({'oil': 12}, supplier: 'verma'),
          _order({'oil': 6}, id: 'o2'),
        ],
      );
      expect(_slips(lists), ['gupta: oil 6', 'verma: oil 12']);
    });

    test('on two papers counts once, the newest one', () {
      final lists = _lists(
        [_thing('oil', left: 4), _thing('salt', left: 500)],
        history: low,
        orders: [
          _order({'oil': 12, 'salt': 2}, id: 'old', on: _ago(3)),
          _order({'oil': 36}, id: 'new', on: _ago(1)),
        ],
      );
      expect(_slips(lists), ['gupta: oil 36, salt 2']);
      expect(lists.papersOf('gupta').map((p) => p.id), ['new', 'old']);
    });

    test('without a supplier goes to whoever sells it', () {
      // A request that somebody approved without choosing one.
      final lists = _lists(
        [_thing('oil', left: 900), _thing('salt', left: 900, from: '')],
        orders: [
          _order({'oil': 12, 'salt': 5}, supplier: ''),
        ],
      );
      expect(_slips(lists), ['gupta: oil 12', 'nobody: salt 5']);
      expect(lists.papersOf('gupta'), hasLength(1));
    });

    test('about a product that was deleted is left out', () {
      final lists = _lists(
        [_thing('oil', left: 900)],
        orders: [
          _order({'gone': 12}),
        ],
      );
      expect(lists.toBuy, isEmpty);
    });
  });

  group('somebody said it is finished', () {
    List<String> after(
      List<StockTransactionModel> history, {
      int left = 8,
      List<PurchaseOrderModel> orders = const [],
    }) => _slips(
      _lists(
        [_thing('oil', left: left, limit: 3, finished: _ago(1, 9))],
        history: history,
        orders: orders,
      ),
    );

    test('and it is on the slip, also when the app counts some', () {
      final lists = _lists([
        _thing('oil', left: 8, limit: 3, finished: _ago(1)),
      ]);
      final line = lists.toBuy.single.lines.single;
      expect(line.reason, BuyReason.finished);
      expect(line.why, startsWith('Raju said '));
      expect(line.why, endsWith(' that it is finished, but the app counts 8.'));
      expect(line.quantity, greaterThan(0));
    });

    test('until goods come in', () {
      expect(after([_row('oil', TransactionType.stockIn, _ago(2))]), [
        'gupta: oil 1',
      ]);
      expect(after([_row('oil', TransactionType.stockIn, _ago(0))]), isEmpty);
      // Of something else.
      expect(
        after([_row('tea', TransactionType.stockIn, _ago(0))]),
        hasLength(1),
      );
    });

    test('until somebody counts and finds some', () {
      final count = [_row('oil', TransactionType.adjustment, _ago(0))];
      expect(after(count), isEmpty);
      expect(after(count, left: 0), hasLength(1));
    });

    test('and nobody asks for it twice', () {
      expect(
        after(
          const [],
          orders: [
            _order({'oil': 12}, status: POStatus.sent),
          ],
        ),
        isEmpty,
      );
    });

    test('begins with as many as last time', () {
      expect(
        after(
          const [],
          orders: [
            _order(
              {'oil': 36},
              status: POStatus.received,
              came: {'oil': 36},
              on: _ago(60),
            ),
          ],
        ),
        ['gupta: oil 36'],
      );
    });
  });

  group('what did not come last time', () {
    PurchaseOrderModel last({
      int came = 8,
      int asked = 10,
      int daysAgo = 5,
      POStatus status = POStatus.received,
    }) => _order(
      {'oil': came},
      asked: {'oil': asked},
      came: {'oil': came},
      status: status,
      on: _ago(daysAgo),
    );

    test('is back on the slip, with how many', () {
      final lists = _lists([_thing('oil', left: 900)], orders: [last()]);
      final line = lists.toBuy.single.lines.single;
      expect((line.reason, line.quantity), (BuyReason.missing, 2));
      expect(line.why, '2 did not come last time.');
    });

    test('is not when it sells and there is enough', () {
      expect(
        _lists(
          [_thing('oil', left: 900)],
          orders: [last()],
          history: low,
        ).toBuy,
        isEmpty,
      );
    });

    test('is a word beside the number of the plan', () {
      final line = _lists(
        [_thing('oil', left: 4)],
        orders: [last()],
        history: low,
      ).toBuy.single.lines.single;
      expect(line.reason, BuyReason.low);
      expect(line.quantity, line.plan.demand.quantity);
      expect(line.why, endsWith('2 did not come last time.'));
    });

    test('is forgotten after a month, or when it was asked again', () {
      final things = [_thing('oil', left: 900)];
      expect(_lists(things, orders: [last(daysAgo: 40)]).toBuy, isEmpty);
      expect(
        _lists(
          things,
          orders: [
            last(),
            _order({'oil': 2}, id: 'o2', status: POStatus.sent, on: _ago(1)),
          ],
        ).toBuy,
        isEmpty,
      );
    });

    test('is asked for again when they wrote back that they have none', () {
      PurchaseOrderModel without({String supplier = 'gupta'}) => _order(
        {'oil': 0, 'salt': 3},
        asked: {'oil': 10},
        supplier: supplier,
        status: POStatus.sent,
        on: _ago(2),
      ).copyWith(answeredAt: _ago(1));
      final things = [_thing('oil', left: 4), _thing('salt', left: 900)];
      final lists = _lists(things, orders: [without()]);
      final line = lists.toBuy.single.lines.single;
      expect((line.product.id, line.missing), ('oil', 10));
      expect(line.notThereOn, _ago(1));
      expect(line.why, startsWith('They did not have it on '));

      // Verma did not have it. That is no reason not to ask Gupta.
      expect(
        _lists(
          things,
          orders: [without(supplier: 'verma')],
        ).toBuy.single.lines.single.notThereOn,
        isNull,
      );
      // It stands on the list of somebody else now.
      expect(
        _slips(
          _lists(
            things,
            orders: [
              without(),
              _order({'oil': 10}, id: 'o2', supplier: 'verma'),
            ],
          ),
        ),
        ['verma: oil 10'],
      );
    });

    test('is not what came without being asked', () {
      expect(
        _lists(
          [_thing('oil', left: 900)],
          orders: [last(asked: 0, came: 3)],
        ).toBuy,
        isEmpty,
      );
    });
  });

  group('the lists before', () {
    test('are on the way, or came, and not those written with a bill', () {
      final lists = _lists(
        const [],
        orders: [
          _order({'a': 1}, id: 'late', status: POStatus.partial, on: _ago(9)),
          _order({'a': 1}, id: 'new', status: POStatus.sent),
          _order({'a': 1}, id: 'came', status: POStatus.received, on: _ago(20)),
          _order({'a': 1}, id: 'off', status: POStatus.cancelled, on: _ago(12)),
          _order({'a': 1}, id: 'b', status: POStatus.received, bill: 'x'),
          _order(const {}, id: 'open'),
        ],
      );
      expect(lists.onTheWay.map((o) => o.id), ['late', 'new']);
      expect(lists.earlier.map((o) => o.id), ['off', 'came']);
      // Nothing on it any more, and the next note still goes there.
      expect(lists.toBuy, isEmpty);
      expect(lists.papersOf('gupta').single.id, 'open');
    });
  });
}
