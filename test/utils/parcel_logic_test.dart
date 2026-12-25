import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/screens/transfers/widgets/parcel_road.dart';
import 'package:stock_management/utils/parcel_count.dart';
import 'package:stock_management/utils/parcel_way.dart';
import 'package:stock_management/utils/parcel_words.dart';
import 'package:stock_management/utils/whatsapp_share.dart';

final _day = DateTime(2026, 12, 25, 11, 20);

TransferOrderModel _parcel({
  String id = 'p1',
  String from = 'Godown',
  String to = 'Shop',
  TransferOrderStatus status = TransferOrderStatus.dispatched,
  Map<String, int> goods = const {'Tea': 10},
  Map<String, TransferOrderLine> lines = const {},
  String carrier = '',
  DateTime? due,
  bool direct = false,
}) => TransferOrderModel(
  id: id,
  fromLocation: from,
  toLocation: to,
  status: status,
  carrier: carrier,
  expectedAt: due,
  direct: direct,
  dispatchedAt: status == TransferOrderStatus.draft ? null : _day,
  receivedAt: status == TransferOrderStatus.received ? _day : null,
  lines: [
    ...lines.values,
    for (final MapEntry(key: name, value: many) in goods.entries)
      TransferOrderLine(
        productId: name.toLowerCase(),
        productName: name,
        unit: 'pcs',
        quantity: many,
        dispatchedQuantity: status == TransferOrderStatus.draft ? 0 : many,
      ),
  ],
  createdAt: _day,
  updatedAt: _day,
);

ProductModel _product(
  String name,
  Map<String, int> places, {
  Map<String, int> kept = const {},
  int box = 1,
}) => ProductModel(
  id: name.toLowerCase(),
  name: name,
  categoryId: '',
  categoryName: '',
  packUnit: box > 1 ? 'box' : '',
  unitsPerPack: box,
  quantity: places.values.fold(0, (a, b) => a + b),
  locationQuantities: places,
  heldQuantity: kept.values.fold(0, (a, b) => a + b),
  heldLocationQuantities: kept,
  createdAt: _day,
  updatedAt: _day,
);

StockTransactionModel _sold(String product, String place) =>
    StockTransactionModel(
      id: '$product$place',
      productId: product,
      type: TransactionType.stockOut,
      quantity: 1,
      location: place,
      userId: 'u',
      date: _day,
    );

void main() {
  group('the usual way', () {
    const places = ['Shop', 'Godown', 'Second shop'];

    test('goes like the last one', () {
      final past = [_parcel(from: 'Shop', to: 'Second shop'), _parcel()];
      expect(usualWay(places, past: past, main: 'Shop'), (
        from: 'Shop',
        to: 'Second shop',
      ));
      // One that was taken back, or whose place is gone, says nothing.
      expect(
        usualWay(
          places,
          past: [
            _parcel(from: 'Shop', status: TransferOrderStatus.cancelled),
            _parcel(from: 'Old godown'),
            _parcel(),
          ],
          main: 'Shop',
        ),
        (from: 'Godown', to: 'Shop'),
      );
    });

    test('leaves where this phone stands, and where the product lies', () {
      expect(
        usualWay(places, past: [_parcel()], here: 'Second shop', main: 'Shop'),
        (from: 'Second shop', to: 'Shop'),
      );
      final tea = _product('Tea', {'Shop': 2, 'Second shop': 9});
      expect(
        usualWay(places, past: [_parcel()], main: 'Shop', product: tea).from,
        'Second shop',
      );
      // Two are here. Nobody walks to the other one for them.
      expect(usualWay(places, here: 'Shop', main: 'Shop', product: tea), (
        from: 'Shop',
        to: '',
      ));
      // All that lies there is kept aside for somebody.
      expect(
        usualWay(
          places,
          main: 'Shop',
          product: _product(
            'Tea',
            {'Shop': 2, 'Second shop': 9},
            kept: {'Second shop': 9},
          ),
        ).from,
        'Shop',
      );
    });

    test('a new shop sends from the godown to the shop', () {
      expect(usualWay(places, main: 'Shop'), (from: 'Godown', to: 'Shop'));
      expect(usualWay(['Shop', 'Annex'], main: 'Shop'), (
        from: 'Shop',
        to: 'Annex',
      ));
      // Three, and nothing that says which: that is asked.
      expect(usualWay(['Shop', 'A', 'B'], main: 'Shop').to, '');
      expect(usualWay(const []), (from: '', to: ''));
    });
  });

  test('what has run out there comes first, then what goes there often', () {
    final products = [
      _product('Tea', {'Godown': 9}),
      _product('Soap', {'Godown': 9, 'Shop': 3}),
      _product('Salt', {'Godown': 9, 'Shop': 0}),
      // Never sold in the shop: that it is not there means nothing.
      _product('Spare part', {'Godown': 9}),
      // Out in both.
      _product('Oil', {}),
      _product('Rice', {'Godown': 5}, kept: {'Godown': 5}),
    ];
    const received = TransferOrderStatus.received;
    final past = [
      _parcel(goods: {'Soap': 5, 'Tea': 1}, status: received),
      _parcel(goods: {'Soap': 5}, status: TransferOrderStatus.cancelled),
      _parcel(
        from: 'Shop',
        to: 'Godown',
        goods: {'Spare part': 1},
        status: received,
      ),
    ];
    final history = [
      _sold('salt', 'Shop'),
      _sold('salt', 'Shop'),
      _sold('oil', 'Shop'),
      _sold('rice', 'Shop'),
      _sold('spare part', 'Godown'),
    ];
    ({List<ProductModel> runOut, List<ProductModel> often}) likely({
      Set<String> packed = const {},
      List<TransferOrderModel> open = const [],
      int most = 8,
    }) => likelyGoods(
      products,
      from: 'Godown',
      to: 'Shop',
      past: [...open, ...past],
      history: history,
      packed: packed,
      most: most,
    );
    List<String> names(List<ProductModel> found) => [
      for (final p in found) p.name,
    ];
    expect(names(likely().runOut), ['Tea', 'Salt']);
    expect(names(likely().often), ['Soap']);
    expect(names(likely(packed: {'tea'}).runOut), ['Salt']);
    expect(names(likely(most: 2).often), isEmpty);
    // Packed for the shop, or on its way there: nobody has to think of it.
    for (final status in [
      TransferOrderStatus.draft,
      TransferOrderStatus.dispatched,
    ]) {
      for (final from in ['Godown', 'Old godown']) {
        final open = [
          _parcel(from: from, goods: {'Salt': 4}, status: status),
        ];
        expect(names(likely(open: open).runOut), ['Tea']);
        expect(names(likely(open: open).often), ['Soap']);
      }
    }
    // What goes the other way is no help to the shop.
    final away = _parcel(from: 'Shop', to: 'Godown', goods: {'Salt': 4});
    expect(names(likely(open: [away]).runOut), ['Tea', 'Salt']);
  });

  test('a tap is a box, as long as there is a whole one', () {
    final tea = _product('Tea', {'Godown': 30}, box: 12);
    expect(stepFor(tea, 0, 30), 12);
    expect(stepFor(tea, 24, 6), 1);
    expect(stepFor(tea, 7, 23), 1);
    expect(stepFor(_product('Soap', {'Godown': 9}), 0, 9), 1);
    expect(stepFor(null, 0, 0), 1);
  });

  test('who took the last ones is one tap', () {
    expect(
      usualCarriers([
        _parcel(carrier: 'Raju'),
        _parcel(carrier: ' raju '),
        _parcel(),
        _parcel(carrier: 'Porter'),
      ]),
      ['Raju', 'Porter'],
    );
  });

  group('the count of a line', () {
    (int, int, int, int) answer(LineCount c) =>
        (c.answer.came, c.answer.back, c.answer.broken, c.answer.lost);

    test('is all there until somebody says otherwise', () {
      const all = LineCount.all(10);
      expect((all.isAll, all.missing, all.only), (true, 0, null));
      expect(answer(all), (10, 0, 0, 0));
    });

    test('what is missing comes later, and is never written off by itself', () {
      final eight = const LineCount.all(10).withCame(8);
      expect((eight.missing, eight.only), (2, Missing.later));
      expect(answer(eight), (8, 0, 0, 0));
      expect(answer(eight.withAll(Missing.broken)), (8, 0, 2, 0));
      // And back again.
      expect(answer(eight.withAll(Missing.broken).withAll(Missing.later)), (
        8,
        0,
        0,
        0,
      ));
    });

    test('an answer follows the number', () {
      final broken = const LineCount.all(
        10,
      ).withCame(8).withAll(Missing.broken);
      expect(answer(broken.withCame(7)), (7, 0, 3, 0));
      expect(answer(broken.withCame(9)), (9, 0, 1, 0));
      expect(answer(broken.withCame(10)), (10, 0, 0, 0));
      // Typed too far and back: nothing is remembered from before.
      expect(answer(broken.withCame(10).withCame(8)), (8, 0, 0, 0));
    });

    test('some of each', () {
      final mixed = const LineCount.all(
        10,
      ).withCame(5).withPart(Missing.broken, 2).withPart(Missing.lost, 1);
      expect((mixed.only, mixed.of(Missing.later)), (null, 2));
      expect(answer(mixed), (5, 0, 2, 1));
      // More than are missing cannot be: the others give some up.
      expect(answer(mixed.withPart(Missing.back, 4)), (5, 4, 1, 0));
      expect(answer(mixed.withPart(Missing.back, 99)), (5, 5, 0, 0));
      expect(answer(mixed.withPart(Missing.broken, -3)), (5, 0, 0, 1));
      // Two more were found under the seat.
      expect(answer(mixed.withCame(8)), (8, 0, 2, 0));
      expect(mixed.withPart(Missing.later, 3), same(mixed));
    });

    test('more than there should be, and none', () {
      final more = const LineCount.all(3).withCame(5);
      expect((more.extra, more.missing, more.only), (2, 0, null));
      expect(answer(more), (5, 0, 0, 0));
      expect(const LineCount.all(3).withCame(-1).came, 0);
    });
  });

  group('words', () {
    test('of a parcel', () {
      final parcel = _parcel(goods: {'Tea': 10, 'Soap': 2, 'Oil': 1});
      expect(parcel.goods, 'Tea and 2 more');
      expect(parcel.size, '13 pcs of 3 things');
      expect(_parcel().size, '10 pcs');
      expect(_parcel(goods: {}).goods, 'Nothing in it');
      // Pieces and kilos cannot be added up.
      expect(
        _parcel(
          lines: {
            'rice': const TransferOrderLine(
              productId: 'rice',
              productName: 'Rice',
              unit: 'kg',
              quantity: 5,
            ),
          },
        ).size,
        '2 things',
      );
    });

    test('say when', () {
      String when(int days, [TransferOrderStatus? status]) => _parcel(
        status: status ?? TransferOrderStatus.dispatched,
      ).whenOf(now: _day.add(Duration(days: days)));
      expect(when(0), 'Sent today, 11:20 AM');
      expect(when(1), 'Sent yesterday');
      expect(when(3), 'Sent 3 days ago');
      expect(when(9), 'Sent on 25 Dec');
      expect(when(0, TransferOrderStatus.received), 'Came today, 11:20 AM');
      expect(when(0, TransferOrderStatus.draft), 'Packed by you');
    });

    test('say what became of the missing ones', () {
      final closed = _parcel(
        status: TransferOrderStatus.received,
        goods: {},
        lines: {
          'tea': const TransferOrderLine(
            productId: 'tea',
            quantity: 10,
            dispatchedQuantity: 9,
            receivedQuantity: 6,
            backQuantity: 1,
            brokenQuantity: 2,
            lostQuantity: 1,
          ),
        },
      );
      expect(closed.missing, '2 broken, 1 lost, 1 stayed in Godown');
      // One that an app from before closed: nobody was asked.
      expect(
        _parcel(status: TransferOrderStatus.received).missing,
        '10 did not come',
      );
      expect(_parcel().missing, '');
    });

    test('for WhatsApp, in English and in Hinglish', () {
      final parcel = _parcel(carrier: 'Raju', due: DateTime(2026, 12, 26));
      String amount(TransferOrderLine l) => '${l.quantity} pcs';
      final english = parcel.message(amountOf: amount);
      expect(
        english,
        '*Parcel ${parcel.code}* has left Godown for Shop.\n\n1. Tea: 10 pcs\n\n'
        'With: Raju\nIt should be there on 26 Dec.\n\n'
        'Count it when it comes, and open it in the app: On the way.',
      );
      final hinglish = parcel.message(
        amountOf: amount,
        language: WhatsAppShareLanguage.hinglish,
      );
      expect(hinglish, contains('Godown se Shop ke liye nikal gaya'));
      expect(hinglish, contains('1. Tea: 10 pcs'));
    });
  });

  test('what waits, for Home and for the evening', () {
    final now = DateTime(2026, 12, 27);
    List<String> words(
      List<TransferOrderModel> parcels, {
      String here = '',
    }) => [
      for (final w in waitingParcels(parcels, here: here, now: now)) w.words,
    ];
    expect(words([]), isEmpty);
    expect(words([_parcel()]), ['A parcel from Godown is not opened yet.']);
    expect(words([_parcel(due: DateTime(2026, 12, 26)), _parcel()]), [
      'The parcel from Godown is late.',
      'A parcel from Godown is not opened yet.',
    ]);
    // Due today is not late.
    expect(words([_parcel(due: DateTime(2026, 12, 27))]), [
      'A parcel from Godown is not opened yet.',
    ]);
    expect(
      words([
        for (final status in TransferOrderStatus.values)
          for (var i = 0; i < 2; i++) _parcel(status: status),
      ]),
      ['2 parcels are not opened yet.', '2 parcels are packed and not sent.'],
    );
    // In the godown nobody opens what goes to the shop, but they pack.
    expect(
      words([
        _parcel(),
        _parcel(status: TransferOrderStatus.draft),
      ], here: 'Godown'),
      ['A parcel for Shop is packed and not sent.'],
    );
  });

  test('it is drawn where it can be, and never at the door by itself', () {
    final sent = _parcel(due: DateTime(2026, 12, 27));
    double at(DateTime now) => placeOnRoad(sent, now: now);
    expect(at(_day), .18);
    expect(at(DateTime(2026, 12, 26, 12)), inExclusiveRange(.3, .7));
    expect(at(DateTime(2027)), .82);
    expect(placeOnRoad(_parcel()), .5);
    expect(placeOnRoad(_parcel(status: TransferOrderStatus.draft)), 0);
    expect(placeOnRoad(_parcel(status: TransferOrderStatus.received)), 1);
  });

  test('their keeper is made before the database is open', () {
    // It is made with the app, to send what waited from any page. Nothing here
    // has started Firebase.
    expect(TransferOrderProvider.new, returnsNormally);
  });

  test('a parcel is one move in the sums, not two', () {
    int counted(TransactionType type, String way) => StockTransactionModel(
      id: '',
      productId: 'tea',
      type: type,
      quantity: 10,
      location: way,
      userId: 'u',
      date: _day,
    ).counted;
    expect(counted(TransactionType.transfer, 'Godown → In transit'), 10);
    expect(counted(TransactionType.transfer, 'In transit → Shop'), 0);
    expect(counted(TransactionType.transfer, 'Godown → Shop'), 10);
    // Goods that come from a supplier while a place is called like that.
    expect(counted(TransactionType.stockIn, 'In transit → Shop'), 10);
  });
}
