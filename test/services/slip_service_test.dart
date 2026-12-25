import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/services/slip_service.dart';
import 'package:stock_management/utils/slip_words.dart';
import 'package:stock_management/utils/stock_places.dart';

import '../helpers/exact_firestore.dart';

void main() {
  late ExactFirestore firestore;
  late DocumentReference<Map<String, dynamic>> company;
  late SlipService slips;

  CollectionReference<Map<String, dynamic>> col(String name) =>
      company.collection(name);

  Future<void> stock(
    String id,
    Map<String, int> places, {
    Map<String, int> kept = const {},
    int? quantity,
  }) => col('products').doc(id).set({
    'name': id[0].toUpperCase() + id.substring(1),
    'unit': 'pcs',
    'baseUnit': 'pcs',
    'costPrice': 400,
    'quantity': quantity ?? places.values.fold<int>(0, (a, b) => a + b),
    'locationQuantities': places,
    'heldQuantity': kept.values.fold<int>(0, (a, b) => a + b),
    'heldLocationQuantities': kept,
  });

  Future<(Object?, Object?, Object?)> product(String id) async {
    final data = (await col('products').doc(id).get()).data()!;
    return (
      data['quantity'],
      data['locationQuantities'],
      data['heldLocationQuantities'],
    );
  }

  Future<List<String>> history() async => [
    for (final row in (await col('transactions').get()).docs)
      '${row['type']} ${row['quantity']} ${row['productName']} '
          '${row['location']}: ${row['reason']}',
  ]..sort();

  Future<List<StockHoldModel>> lines() async => [
    for (final doc in (await col('stockHolds').get()).docs)
      StockHoldModel.fromMap(doc.data(), doc.id),
  ];
  Future<NameSlip> slip() async => NameSlip.of(await lines()).single;

  SlipDraft draft(
    Map<String, int> goods, {
    String id = 's1',
    String who = 'Sharma ji',
    String place = 'Shop',
    DateTime? until,
    String unit = 'pcs',
    NameSlip? onto,
  }) => SlipDraft(
    id: id,
    onto: onto,
    customerId: 'c-sharma',
    customerName: who,
    customerPhone: '98110 00001',
    place: place,
    until: until,
    goods: [
      for (final MapEntry(:key, :value) in goods.entries)
        SlipGoods(
          productId: key,
          name: key,
          quantity: value,
          unit: unit,
          price: 920,
        ),
    ],
  );

  Future<void> tie(SlipDraft draft) =>
      slips.tie(draft, userId: 'u1', userName: 'Ravi');
  Future<Map<String, int>> putBack(NameSlip slip, {Map<String, int>? only}) =>
      slips.putBack(slip, only: only, userId: 'u1', userName: 'Ravi');

  Matcher says(String words) => throwsA(
    isA<SlipException>().having((e) => e.message, 'words', contains(words)),
  );

  setUp(() async {
    firestore = ExactFirestore();
    company = firestore.collection('companies').doc('c1');
    slips = SlipService(companyId: 'c1', firestore: firestore);
    await stock('saree', {'Shop': 3, 'Godown': 2});
    await stock('shirt', {'Shop': 5});
  });

  group('tying up', () {
    test(
      'keeps the goods in the stock, for one person, at that price',
      () async {
        final sunday = DateTime(2026, 12, 27);
        await tie(draft({'saree': 2, 'shirt': 1}, until: sunday));
        final (all, where, kept) = await product('saree');
        expect(all, 5);
        expect(where, {'Shop': 3, 'Godown': 2});
        expect(kept, {'Shop': 2});
        final tied = await slip();
        expect(
          (tied.name, tied.phone, tied.customerId),
          ('Sharma ji', '98110 00001', 'c-sharma'),
        );
        expect((tied.until, tied.pieces, tied.worth), (sunday, 3, 3 * 920.0));
        expect(tied.code, matches(r'^\d{4}$'));
        expect(await history(), [
          'hold 1 Shirt Shop: Kept aside for Sharma ji',
          'hold 2 Saree Shop: Kept aside for Sharma ji',
        ]);
      },
    );

    test(
      'an app from before can read it, and its bills leave it alone',
      () async {
        await tie(draft({'saree': 1}));
        final data = (await col('stockHolds').get()).docs.single.data();
        // Only what says "manual" was eaten by any bill of the same place.
        expect(data['sourceType'], 'slip');
        expect(data['challanNumber'], NameSlip.codeOf('s1'));
        expect((data['reason'], data['status']), ('Sharma ji', 'active'));
      },
    );

    test('what the shop lacks is kept in the godown', () async {
      await tie(draft({'saree': 5}));
      expect((await product('saree')).$3, {'Shop': 3, 'Godown': 2});
      final tied = await slip();
      expect(tied.lines.length, 2);
      expect(tied.productIds, ['saree']);
      expect(tied.remainingOf('saree'), 5);
    });

    test('never more than are free, and nothing of the others then', () async {
      await stock('saree', {'Shop': 3, roadPlace: 9}, kept: {'Shop': 2});
      await expectLater(
        tie(draft({'shirt': 1, 'saree': 2})),
        says('Saree: only 1 pcs are free, 2 are kept for others.'),
      );
      expect(await lines(), isEmpty);
      expect((await product('shirt')).$3, isEmpty);
    });

    test('kept without a place counts for every place', () async {
      await stock('saree', {'Shop': 3}, kept: {kUnassignedHoldLocation: 2});
      await expectLater(tie(draft({'saree': 2})), says('only 1 pcs are free'));
      await tie(draft({'saree': 1}));
      expect((await product('saree')).$3, {
        kUnassignedHoldLocation: 2,
        'Shop': 1,
      });
    });

    test('stock that has no place yet is kept without one', () async {
      await stock('sari', {}, quantity: 4);
      await tie(draft({'sari': 3}));
      expect((await product('sari')).$3, {kUnassignedHoldLocation: 3});
      await expectLater(tie(draft({'sari': 2}, id: 's2')), says('only 1 pcs'));
    });

    test('twice the same press, and two phones for the last one', () async {
      firestore.losesAnswer = true;
      await expectLater(tie(draft({'saree': 2})), throwsException);
      await tie(draft({'saree': 2}));
      expect((await product('saree')).$3, {'Shop': 2});
      expect((await lines()).length, 1);

      await stock('shirt', {'Shop': 1});
      firestore.meanwhile = () =>
          SlipService(companyId: 'c1', firestore: firestore).tie(
            draft({'shirt': 1}, id: 'other'),
            userId: 'u2',
            userName: 'Meena',
          );
      await expectLater(
        tie(draft({'shirt': 1}, id: 's3')),
        says('Shirt: none is free, 1 are kept for others.'),
      );
    });

    test('says what is missing', () async {
      await expectLater(tie(draft({'saree': 1}, who: ' ')), says('Whose'));
      await expectLater(tie(draft({'saree': 0})), says('Put something'));
      await expectLater(tie(draft({'gone': 1})), says('not in your products'));
      await expectLater(
        tie(draft({'saree': 1}, unit: 'box')),
        says('now counted in pcs, not box'),
      );
      await expectLater(
        tie(draft({'saree': 1}, place: roadPlace)),
        says('Open the parcel first'),
      );
    });
  });

  group('putting back', () {
    setUp(() => tie(draft({'saree': 5, 'shirt': 1})));

    test('all of it, once, and it can be kept again', () async {
      final tied = await slip();
      final went = await putBack(tied);
      expect(went.values.fold(0, (a, b) => a + b), 6);
      expect((await product('saree')).$2, {'Shop': 3, 'Godown': 2});
      expect((await product('saree')).$3, isEmpty);
      expect(NameSlip.of(await lines()), isEmpty);
      expect(
        (await lines()).map((l) => l.status),
        everyElement(StockHoldStatus.released),
      );
      // A second press, or another phone.
      expect(await putBack(tied), isEmpty);

      await slips.keepAgain(tied, went, userId: 'u1', userName: 'Ravi');
      expect((await product('saree')).$3, {'Shop': 3, 'Godown': 2});
      expect((await slip()).pieces, 6);
    });

    test('only one of them', () async {
      final tied = await slip();
      final godown = tied.lines.singleWhere((l) => l.location == 'Godown');
      await putBack(tied, only: {godown.id: 1});
      expect((await product('saree')).$3, {'Shop': 3, 'Godown': 1});
      expect((await slip()).pieces, 5);
    });

    test('undo says when somebody has bought it', () async {
      final tied = await slip();
      final went = await putBack(tied);
      await stock('shirt', {});
      await expectLater(
        slips.keepAgain(tied, went, userId: 'u1', userName: 'Ravi'),
        says('Some of Shirt is sold already'),
      );
      expect((await product('saree')).$3, isEmpty);
    });

    test('of a deleted product: the slip is let go', () async {
      // "Product not found", for ever.
      await col('products').doc('saree').delete();
      await putBack(await slip());
      expect(NameSlip.of(await lines()), isEmpty);
      expect((await product('shirt')).$3, isEmpty);
    });
  });

  group('handing over without a bill', () {
    Future<void> give(NameSlip slip, {String place = ''}) =>
        slips.handOver(slip, place: place, userId: 'u1', userName: 'Ravi');

    test('takes it out of the stock with what it cost', () async {
      await tie(draft({'saree': 4}));
      final tied = await slip();
      await give(tied);
      expect((await product('saree')).$1, 1);
      expect((await product('saree')).$2, {'Godown': 1});
      expect((await product('saree')).$3, isEmpty);
      final rows = [
        for (final row in (await col('transactions').get()).docs)
          if (row['type'] == 'stock_out')
            (row['quantity'], row['location'], row['unitCostAtSale']),
      ];
      expect(rows, unorderedEquals([(3, 'Shop', 400.0), (1, 'Godown', 400.0)]));
      expect(
        (await lines()).map((l) => l.status),
        everyElement(StockHoldStatus.consumed),
      );
      await expectLater(give(tied), says('Nothing is kept on this slip'));
    });

    test('never what lies there for somebody else', () async {
      // Two for them without a place, three in the shop for an order.
      await stock(
        'saree',
        {'Shop': 3, 'Godown': 2},
        kept: {kUnassignedHoldLocation: 2, 'Shop': 3},
      );
      await col('stockHolds').doc('old').set({
        'productId': 'saree',
        'productName': 'Saree',
        'quantity': 2,
        'status': 'active',
        'sourceType': 'manual',
        'challanNumber': '12',
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 20)),
      });
      final old = await slip();
      await expectLater(give(old), says('Choose the place'));
      await expectLater(give(old, place: 'Shop'), says('nothing in Shop'));
      await give(old, place: 'Godown');
      final (all, where, kept) = await product('saree');
      expect(all, 3);
      expect(where, {'Shop': 3});
      expect(kept, {'Shop': 3});
    });
  });

  group('something more for somebody who has a slip already', () {
    final sunday = DateTime(2026, 12, 27);
    final friday = DateTime(2027, 1, 1);

    test('goes on the same slip, and all of it waits till one day', () async {
      await tie(draft({'saree': 1}, until: sunday));
      final before = await slip();
      await tie(draft({'shirt': 2}, id: 's2', onto: before));
      var now = await slip();
      expect((now.id, now.pieces, now.code), ('s1', 3, before.code));
      expect({for (final l in now.lines) l.expiresAt}, {sunday});

      await tie(draft({'saree': 1}, id: 's3', onto: now, until: friday));
      now = await slip();
      expect((now.pieces, now.until), (4, friday));
      expect({for (final l in now.lines) l.expiresAt}, {friday});
      expect((await product('saree')).$3, {'Shop': 2});
    });

    test('pressed twice, it is on it once', () async {
      await tie(draft({'saree': 1}));
      final before = await slip();
      firestore.losesAnswer = true;
      await expectLater(
        tie(draft({'shirt': 2}, id: 's2', onto: before)),
        throwsException,
      );
      await tie(draft({'shirt': 2}, id: 's2', onto: before));
      expect((await slip()).pieces, 3);
      expect((await product('shirt')).$3, {'Shop': 2});
    });

    test(
      'the bundle was handed out meanwhile: nothing is tied to it',
      () async {
        await tie(draft({'saree': 1}));
        final before = await slip();
        firestore.meanwhile = () => putBack(before);
        await expectLater(
          tie(draft({'shirt': 2}, id: 's2', onto: before)),
          says('handed out or put back meanwhile'),
        );
        expect((await product('shirt')).$3, isEmpty);
      },
    );
  });

  test('who told them that it waits, and when', () async {
    await tie(draft({'saree': 2, 'shirt': 1}));
    expect((await slip()).remindedAt, isNull);
    await slips.change(await slip(), remindedBy: 'Meena');
    final now = await slip();
    expect(now.remindedBy, 'Meena');
    expect(now.wasRemindedToday, isTrue);
    expect(now.until, isNull);
  });

  test(
    'what was kept before there were slips gets an id for its bill',
    () async {
      await stock('tea', {'Shop': 2}, kept: {'Shop': 2});
      final day = DateTime(2026, 12, 20);
      await col('stockHolds')
          .doc('old')
          .set(
            StockHoldModel(
              id: 'old',
              productId: 'tea',
              productName: 'Tea',
              location: 'Shop',
              quantity: 2,
              challanNumber: '12',
              reason: 'For Patel ji',
              createdAt: day,
              updatedAt: day,
            ).toMap(),
          );
      final before = await slip();
      expect(before.isSlip, isFalse);
      final id = await slips.asSlip(before);
      final now = await slip();
      expect((now.id, now.isSlip, now.name), (id, true, 'For Patel ji'));
      expect((now.code, now.pieces, now.since), (NameSlip.codeOf(id), 2, day));
      // A slip stays the one it is.
      expect(await slips.asSlip(now), id);
    },
  );

  test('another day, and no day', () async {
    await tie(draft({'saree': 2, 'shirt': 1}));
    final sunday = DateTime(2026, 12, 27);
    await slips.change(await slip(), until: sunday, note: 'Blue border');
    expect(
      ((await slip()).until, (await slip()).note),
      (sunday, 'Blue border'),
    );
    await slips.change(await slip(), noDay: true);
    expect((await slip()).until, isNull);
    expect((await slip()).note, 'Blue border');
  });

  group('the list', () {
    final now = DateTime(2026, 12, 25, 12);
    StockHoldModel line(
      String id, {
      String slip = '',
      DateTime? until,
      DateTime? since,
      int left = 1,
      String challan = '',
      String reason = '',
      StockHoldSourceType type = StockHoldSourceType.slip,
    }) => StockHoldModel(
      id: id,
      productId: 'p$id',
      productName: 'Thing $id',
      quantity: 3,
      releasedQuantity: 3 - left,
      sourceType: type,
      sourceId: slip,
      challanNumber: challan,
      reason: reason,
      expiresAt: until,
      createdAt: since ?? DateTime(2026, 12, 20),
      updatedAt: DateTime(2026, 12, 20),
    );

    test('has what is over on top, then the soonest day', () {
      final slips = NameSlip.of([
        line('1', slip: 'no day'),
        line('2', slip: 'sunday', until: DateTime(2026, 12, 27)),
        line('3', slip: 'over', until: DateTime(2026, 12, 24)),
        line('4', slip: 'today', until: DateTime(2026, 12, 25)),
        line('5', slip: 'older', since: DateTime(2026, 11)),
        line('6', slip: 'gone', left: 0),
      ]);
      expect(slips.map((s) => s.id), [
        'over',
        'today',
        'sunday',
        'older',
        'no day',
      ]);
      expect(slips.map((s) => s.isOver(now: now)), [
        true,
        false,
        false,
        false,
        false,
      ]);
      expect(slips.map((s) => s.daysLeft(now: now)), [-1, 0, 2, null, null]);
    });

    test('two people with a "1" on the paper stay two', () {
      final slips = NameSlip.of([
        for (final (id, since) in [
          ('1', DateTime(2026, 12, 20, 10)),
          ('2', DateTime(2026, 12, 20, 10)),
          ('3', DateTime(2026, 12, 21, 11)),
        ])
          line(
            id,
            challan: '1',
            since: since,
            type: StockHoldSourceType.manual,
            reason: id == '3' ? 'For Gupta ji' : '',
          ),
      ]);
      expect(slips.map((s) => (s.name, s.lines.length)), [
        ('Challan 1', 2),
        ('For Gupta ji', 1),
      ]);
      expect(slips.map((s) => s.worth), [null, null]);
    });

    test('goods of an order have the name of its customer', () {
      final slips = NameSlip.of([
        line('1', slip: 'so1', type: StockHoldSourceType.salesOrder),
        line('2', slip: 'so2', type: StockHoldSourceType.salesOrder),
      ], nameOfOrder: (id) => id == 'so1' ? 'Asha Tea Stall' : '');
      expect(slips.map((s) => s.name), ['Asha Tea Stall', 'For an order']);
      expect(slips.map((s) => s.orderId), ['so1', 'so2']);
    });
  });

  test('where it is tied: here first, then where the most are', () {
    Map<String, int>? where(int many, {Map<String, int> kept = const {}}) =>
        SlipService.placesFor(
          {'Shop': 2, 'Godown': 3, 'Home': 4, roadPlace: 50},
          kept,
          'Shop',
          many,
        );
    expect(where(2), {'Shop': 2});
    expect(where(5), {'Shop': 2, 'Home': 3});
    expect(where(9), {'Shop': 2, 'Home': 4, 'Godown': 3});
    expect(where(10), isNull);
    expect(where(3, kept: {'Shop': 2}), {'Home': 3});
    // Four are promised to somebody, wherever they lie.
    expect(where(6, kept: {kUnassignedHoldLocation: 4}), isNull);
    expect(where(5, kept: {kUnassignedHoldLocation: 4}), {
      'Shop': 2,
      'Home': 3,
    });
  });
}
