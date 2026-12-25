import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/services/bring_list.dart';
import 'package:stock_management/utils/place_names.dart';
import 'package:stock_management/utils/stock_places.dart';

/// What to bring from the godown in the morning.
void main() {
  final now = DateTime(2026, 12, 25, 9);
  DateTime ago(int days, [int hour = 11]) =>
      DateTime(2026, 12, 25 - days, hour);

  ProductModel product(
    String id,
    Map<String, int> at, {
    Map<String, int> kept = const {},
    int box = 1,
    double price = 10,
    DateTime? finishedAt,
  }) => ProductModel(
    id: id,
    name: id,
    categoryId: '',
    quantity: at.values.fold(0, (a, n) => a + n),
    heldQuantity: kept.values.fold(0, (a, n) => a + n),
    locationQuantities: at,
    heldLocationQuantities: kept,
    unitsPerPack: box,
    sellingPrice: price,
    finishedAt: finishedAt,
    createdAt: ago(200),
    updatedAt: now,
  );

  StockTransactionModel row(
    String id,
    int many,
    int days, {
    String place = 'Shop',
    TransactionType type = TransactionType.stockOut,
    int? factor,
  }) => StockTransactionModel(
    id: '',
    productId: id,
    type: type,
    quantity: many,
    location: place,
    userId: 'u',
    date: ago(days, days == 0 ? 8 : 11),
    factor: factor,
  );

  /// [many] sold on each of the last [days] days, newest first.
  List<StockTransactionModel> sells(
    String id,
    int many, {
    int days = 30,
    String place = 'Shop',
  }) => [for (var d = 1; d <= days; d++) row(id, many, d, place: place)];

  List<BringList> lists(
    List<ProductModel> products,
    List<StockTransactionModel> history, {
    String place = 'Shop',
    List<String> places = const ['Shop', 'Godown'],
    List<TransferOrderModel> parcels = const [],
  }) => BringList.into(
    place,
    places: places,
    products: products,
    history: [...history]..sort((a, b) => b.date.compareTo(a.date)),
    parcels: parcels,
    now: now,
  );

  /// How many of the one product to bring. Null when it is on no list.
  int? bring(
    ProductModel p,
    List<StockTransactionModel> history, {
    List<TransferOrderModel> parcels = const [],
  }) =>
      lists([p], history, parcels: parcels).firstOrNull?.lines.single.quantity;

  TransferOrderModel parcel(
    String id,
    int many,
    TransferOrderStatus status, {
    String to = 'Shop',
    int came = 0,
  }) => TransferOrderModel(
    id: 'p',
    fromLocation: 'Godown',
    toLocation: to,
    status: status,
    lines: [
      TransferOrderLine(
        productId: id,
        productName: id,
        quantity: many,
        dispatchedQuantity: status == TransferOrderStatus.draft ? 0 : many,
        receivedQuantity: came,
      ),
    ],
    createdAt: ago(1),
    updatedAt: ago(1),
  );

  group('what is on it', () {
    test('a shop with one place, or one that is not its own, has none', () {
      final tea = product('tea', {'Shop': 0, 'Godown': 90});
      expect(lists([tea], sells('tea', 4), places: ['Shop']), isEmpty);
      expect(lists([tea], sells('tea', 4), place: 'Attic'), isEmpty);
    });

    test('a godown sells nothing, so nothing is brought there', () {
      final tea = product('tea', {'Shop': 90});
      expect(lists([tea], sells('tea', 4), place: 'Godown'), isEmpty);
    });

    test('goods for less than three days, and not those for more', () {
      for (final (left, on) in [
        (0, true),
        (1, true),
        (11, true),
        (12, false),
      ]) {
        final tea = product('tea', {'Shop': left, 'Godown': 200});
        expect(
          lists([tea], sells('tea', 4)).isNotEmpty,
          on,
          reason: '$left left, 4 a day',
        );
      }
    });

    test('what the shop never sold is not, however empty the shelf', () {
      final rope = product('rope', {'Godown': 200});
      expect(lists([rope], const []), isEmpty);
      // It came in and went to the godown. Nobody bought it here.
      expect(
        lists([rope], [row('rope', 200, 3, type: TransactionType.stockIn)]),
        isEmpty,
      );
    });

    test('not when the other place has no more than this one', () {
      expect(
        lists([
          product('tea', {'Shop': 2, 'Godown': 3}),
        ], sells('tea', 4)),
        isEmpty,
      );
      expect(
        lists([
          product('tea', {'Shop': 2}),
        ], sells('tea', 4)),
        isEmpty,
      );
    });

    test('goods on the lorry or with a worker lie nowhere', () {
      expect(
        lists([
          product('tea', {roadPlace: 50, workerPlace: 90}),
        ], sells('tea', 4)),
        isEmpty,
      );
    });

    test('what somebody said is finished counts as finished', () {
      final tea = product('tea', {
        'Shop': 30,
        'Godown': 200,
      }, finishedAt: ago(0, 8));
      final line = lists([tea], sells('tea', 4)).single.lines.single;
      expect((line.left, line.quantity), (0, 40));
    });

    test('finished first, then what goes next', () {
      final found = lists(
        [
          product('soon', {'Shop': 4, 'Godown': 200}),
          product('cheap', {'Godown': 200}),
          product('dear', {'Godown': 200}, price: 90),
          product('sooner', {'Shop': 2, 'Godown': 200}),
        ],
        [
          for (final id in ['soon', 'cheap', 'dear', 'sooner']) ...sells(id, 4),
        ],
      ).single;
      expect(
        [for (final line in found.lines) line.product.id],
        ['dear', 'cheap', 'sooner', 'soon'],
      );
      expect((found.from, found.to), ('Godown', 'Shop'));
    });

    test('each from the place that has most of it, the longest list first', () {
      final found = lists(
        [
          product('a', {'Shop 2': 30, 'Godown': 10}),
          product('b', {'Shop 2': 5, 'Godown': 70}),
          product('c', {'Godown': 70}),
        ],
        [
          for (final id in ['a', 'b', 'c']) ...sells(id, 4),
        ],
        places: ['Shop', 'Godown', 'Shop 2'],
      );
      expect(
        [for (final l in found) (l.from, l.lines.length)],
        [('Godown', 2), ('Shop 2', 1)],
      );
    });

    test('a place with another name since', () {
      PlaceNames.now = PlaceNames(
        const {'Shop': 'Counter', 'Godown': 'Shed'},
        const ['Counter', 'Shed'],
      );
      addTearDown(() => PlaceNames.now = PlaceNames(const {}, const []));
      final found = lists(
        [
          product('tea', {'Shop': 1, 'Godown': 200}),
        ],
        sells('tea', 4),
        place: 'Counter',
        places: ['Counter', 'Shed'],
      ).single;
      expect((found.from, found.lines.single.quantity), ('Shed', 39));
    });
  });

  group('how many', () {
    test('what the shop sells in ten days, less what it has', () {
      expect(bring(product('tea', {'Godown': 200}), sells('tea', 4)), 40);
      expect(
        bring(product('tea', {'Shop': 3, 'Godown': 200}), sells('tea', 4)),
        37,
      );
    });

    test('never more than half of the difference', () {
      expect(bring(product('tea', {'Godown': 20}), sells('tea', 4)), 10);
      expect(
        bring(product('tea', {'Shop': 5, 'Godown': 20}), sells('tea', 4)),
        7,
      );
      expect(bring(product('tea', {'Godown': 1}), sells('tea', 4)), isNull);
      expect(bring(product('tea', {'Godown': 2}), sells('tea', 4)), 1);
    });

    test('in whole boxes', () {
      // 40 are four boxes of 12.
      expect(
        bring(product('tea', {'Godown': 200}, box: 12), sells('tea', 4)),
        48,
      );
      // Half of the difference is 25: two boxes.
      expect(
        bring(product('tea', {'Godown': 50}, box: 12), sells('tea', 4)),
        24,
      );
      // Not one whole box: then loose ones.
      expect(
        bring(product('tea', {'Godown': 20}, box: 12), sells('tea', 4)),
        10,
      );
    });

    test('a box that would last for months is opened', () {
      // One in ten days, and 100 in a box.
      final nails = product('nails', {'Godown': 900}, box: 100);
      expect(
        bring(nails, [row('nails', 1, 10), row('nails', 1, 20)]),
        inInclusiveRange(1, 2),
      );
      // One a day: two boxes would be too many too, but one is fine.
      expect(
        bring(product('nails', {'Godown': 900}, box: 50), sells('nails', 1)),
        50,
      );
    });

    test('what is on its way already is not brought twice', () {
      final tea = product('tea', {'Shop': 1, 'Godown': 200, roadPlace: 9});
      final sold = sells('tea', 4);
      const way = TransferOrderStatus.dispatched;
      expect(bring(tea, sold), 39);
      expect(bring(tea, sold, parcels: [parcel('tea', 9, way)]), 30);
      // Four of nine were taken in.
      expect(bring(tea, sold, parcels: [parcel('tea', 9, way, came: 4)]), 34);
      expect(bring(tea, sold, parcels: [parcel('tea', 20, way)]), isNull);
      // Packed, and it goes in an hour.
      expect(
        bring(
          tea,
          sold,
          parcels: [parcel('tea', 20, TransferOrderStatus.draft)],
        ),
        isNull,
      );
      // To another place, or here since.
      expect(
        bring(tea, sold, parcels: [parcel('tea', 20, way, to: 'Shop 2')]),
        39,
      );
      expect(
        bring(
          tea,
          sold,
          parcels: [parcel('tea', 20, TransferOrderStatus.received)],
        ),
        39,
      );
    });

    test('what is kept for somebody is neither here nor there', () {
      final sold = sells('tea', 4);
      expect(bring(product('tea', {'Shop': 30, 'Godown': 200}), sold), isNull);
      expect(
        bring(
          product('tea', {'Shop': 30, 'Godown': 200}, kept: {'Shop': 29}),
          sold,
        ),
        39,
      );
      expect(
        bring(product('tea', {'Godown': 200}, kept: {'Godown': 180}), sold),
        10,
      );
      expect(
        bring(product('tea', {'Godown': 200}, kept: {'Godown': 200}), sold),
        isNull,
      );
    });

    test('days with an empty shelf say nothing about how much goes', () {
      // Sold for ten days, then finished for ten.
      final sold = [for (var d = 11; d <= 20; d++) row('tea', 4, d)];
      final many = bring(product('tea', {'Godown': 200}), [
        ...sold,
        // 40 were put on the shelf before.
        row(
          'tea',
          40,
          21,
          place: 'Godown → Shop',
          type: TransactionType.transfer,
        ),
        row('tea', 1, 90, place: 'Godown', type: TransactionType.stockIn),
      ]);
      expect(many, inInclusiveRange(34, 40));
    });

    test('what began to go only this morning counts too', () {
      final cake = product('cake', {'Godown': 200});
      expect(bring(cake, [row('cake', 12, 0)]), 100);
    });

    test('sales of the other place are not those of this one', () {
      final tea = product('tea', {'Shop': 5, 'Shop 2': 200});
      final found = lists(
        [tea],
        [...sells('tea', 1), ...sells('tea', 30, place: 'Shop 2')],
        places: ['Shop', 'Shop 2'],
      );
      // Five are enough for five days.
      expect(found, isEmpty);
    });

    test('counted in boxes before, and in pieces now', () {
      final many = bring(product('tea', {'Godown': 400}), [
        row('tea', 0, 1, type: TransactionType.unitConversion, factor: 10),
        for (var d = 2; d <= 20; d++) row('tea', 1, d),
      ]);
      // One box a day is ten pieces.
      expect(many, inInclusiveRange(90, 100));
    });
  });

  test('a big shop is quick', () {
    final products = [
      for (var i = 0; i < 2000; i++)
        product('p$i', {'Shop': i % 9, 'Godown': 50 + i % 90}, box: 6),
    ];
    final history = [
      for (var i = 0; i < 6000; i++) row('p${i * 7 % 2000}', 2, i ~/ 60),
    ];
    final watch = Stopwatch()..start();
    final found = lists(products, history);
    expect(found.single.lines, isNotEmpty);
    expect(watch.elapsedMilliseconds, lessThan(700));
  });
}
