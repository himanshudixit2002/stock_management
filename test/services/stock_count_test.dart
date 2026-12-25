import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/count_sheet.dart';
import 'package:stock_management/services/stock_count_service.dart';

import '../helpers/exact_firestore.dart';

void main() {
  late ExactFirestore db;
  late DocumentReference<Map<String, dynamic>> company;
  late StockCountService service;
  final noon = DateTime(2026, 12, 25, 12);

  CollectionReference<Map<String, dynamic>> col(String name) =>
      company.collection(name);
  Future<Map<String, dynamic>> product(String id) async =>
      (await col('products').doc(id).get()).data()!;
  Future<void> put(
    String id,
    Map<String, int> places, [
    Map<String, dynamic> more = const {},
  ]) => col('products').doc(id).set({
    'name': 'Product $id',
    'quantity': places.values.fold(0, (a, b) => a + b),
    'locationQuantities': places,
    'baseUnit': 'pcs',
    ...more,
  });

  /// As the counter does it: the stock goes down, and the history says so.
  Future<void> move(String id, String place, int by, {DateTime? at}) async {
    final now = await product(id);
    final places = Map<String, dynamic>.from(now['locationQuantities']);
    places[place] = (places[place] ?? 0) + by;
    await col('products').doc(id).update({
      'locationQuantities': places,
      'quantity': places.values.fold<int>(0, (a, b) => a + (b as int)),
    });
    await col('transactions').add(
      StockTransactionModel(
        id: '',
        productId: id,
        type: by < 0 ? TransactionType.stockOut : TransactionType.stockIn,
        quantity: by.abs(),
        location: place,
        userId: 'u1',
        date: at ?? DateTime.now(),
      ).toMap(),
    );
  }

  Future<List<StockTransactionModel>> corrections(String id) async => [
    for (final doc in (await col(
      'transactions',
    ).where('productId', isEqualTo: id).get()).docs)
      if (StockTransactionModel.fromMap(doc.data(), doc.id) case final row
          when row.type == TransactionType.adjustment)
        row,
  ];

  Future<StockTakeModel> stored(String id) async => StockTakeModel.fromMap(
    (await col('stockTakes').doc(id).get()).data()!,
    id,
  );

  /// A count of [ids] in the Shop, in the database.
  Future<StockTakeModel> begin(
    List<String> ids, {
    String place = 'Shop',
    String id = 'count',
  }) async {
    final take = StockTakeModel(
      id: id,
      name: 'Front shelf',
      status: StockTakeStatus.inProgress,
      locationFilter: place,
      startedAt: noon.subtract(const Duration(hours: 1)),
      items: [
        for (final p in ids)
          if (await product(p) case final data)
            StockTakeItem(
              productId: p,
              productName: data['name'],
              expectedQty: place.isEmpty
                  ? data['quantity']
                  : data['locationQuantities'][place] ?? 0,
            ),
      ],
    );
    await col('stockTakes').doc(id).set(take.toMap());
    return take;
  }

  /// Somebody counting, with the shelf as it is now.
  Future<CountSheet> counting(
    StockTakeModel take, {
    bool live = true,
    DateTime? at,
    String by = 'Raju',
  }) async {
    final sheet = CountSheet(
      take,
      by: by,
      usualPlace: 'Shop',
      clock: () => at ?? DateTime.now(),
    );
    await shelf(sheet, live: live);
    return sheet;
  }

  Future<CountOutcome> save(
    StockTakeModel take, {
    Iterable<StockTakeItem> mine = const [],
  }) => service.finish(
    take,
    mine: mine,
    usualPlace: 'Shop',
    userId: 'u1',
    userName: 'Asha',
  );

  setUp(() {
    db = ExactFirestore();
    company = db.collection('companies').doc('c1');
    service = StockCountService(companyId: 'c1', firestore: db);
    readShelf = (ids) async => {
      for (final id in ids)
        if ((await col('products').doc(id).get()).data() case final data?)
          id: ProductModel.fromMap(data, id),
    };
  });

  group('What is written', () {
    test(
      'goods nobody counted stay as they are, and zero is a number',
      () async {
        await put('chai', {'Shop': 12});
        await put('soap', {'Shop': 5});
        await put('rice', {'Shop': 40});
        final sheet = await counting(await begin(['chai', 'soap', 'rice']));
        sheet
          ..write('chai', 10)
          ..write('soap', 0);
        final done = await save(sheet.take, mine: sheet.unsent);
        expect(done.isDone, isTrue);
        expect(done.corrected, 2);
        expect((await product('chai'))['quantity'], 10);
        expect((await product('soap'))['quantity'], 0);
        expect((await product('rice'))['quantity'], 40);

        final kept = await stored('count');
        expect(kept.isDone, isTrue);
        expect(kept.completedByName, 'Asha');
        expect([for (final i in kept.items) i.counted], [true, true, false]);
        expect([for (final i in kept.items) i.difference], [-2, -5, 0]);
        expect(kept.wrongItems, 2);
        // An app from before reads these.
        expect(kept.items.last.variance, 0);
        expect(done.stock['chai'], {'Shop': 10});
        expect(done.stock['soap'], isEmpty);
      },
    );

    test('what was sold after counting does not come back', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 10);
      await move('chai', 'Shop', -3);
      await save(sheet.take, mine: sheet.unsent);
      expect((await product('chai'))['quantity'], 7);
      final row = (await corrections('chai')).single;
      expect(row.quantityDelta, -2);
      expect(row.quantity, 2);
      expect(row.location, 'Shop');
      expect(row.reason, 'Count: Front shelf');
    });

    test(
      'what came in after counting stays, and a match writes nothing',
      () async {
        await put('chai', {'Shop': 12});
        final sheet = await counting(await begin(['chai']));
        sheet.write('chai', 12);
        await move('chai', 'Shop', 24);
        final done = await save(sheet.take, mine: sheet.unsent);
        expect(done.corrected, 0);
        expect((await product('chai'))['quantity'], 36);
        expect(await corrections('chai'), isEmpty);
      },
    );

    test('sold before counting is no mistake either', () async {
      await put('chai', {'Shop': 12});
      final take = await begin(['chai']);
      // The list says 12, but two were sold since it was made.
      await move('chai', 'Shop', -2);
      final sheet = await counting(take);
      expect(sheet.shouldBe(sheet.items.single), 10);
      sheet.write('chai', 10);
      expect(sheet.wrong, 0);
      await save(sheet.take, mine: sheet.unsent);
      expect((await product('chai'))['quantity'], 10);
    });

    test('never below nothing', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 2);
      await move('chai', 'Shop', -11);
      await save(sheet.take, mine: sheet.unsent);
      expect((await product('chai'))['quantity'], 0);
      expect((await corrections('chai')).single.quantityDelta, -1);
    });

    test('only the place that was counted changes', () async {
      await put('chai', {'Shop': 12, 'Godown': 30});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 15);
      await save(sheet.take, mine: sheet.unsent);
      final now = await product('chai');
      expect(now['locationQuantities'], {'Shop': 15, 'Godown': 30});
      expect(now['quantity'], 45);
    });

    test('of the whole shop: in the place where the goods stand', () async {
      await put('chai', {'Godown': 30});
      await put('soap', {});
      final sheet = await counting(await begin(['chai', 'soap'], place: ''));
      sheet
        ..write('chai', 28)
        ..write('soap', 3);
      await save(sheet.take, mine: sheet.unsent);
      expect((await product('chai'))['locationQuantities'], {'Godown': 28});
      // It stood nowhere, so it goes where goods usually go.
      expect((await product('soap'))['locationQuantities'], {'Shop': 3});
    });

    test('goods on the way are on no shelf, and stay on the way', () async {
      await put('chai', {'Godown': 30, 'In transit': 12, 'At vendor': 4});
      final sheet = await counting(await begin(['chai'], place: ''));
      expect(sheet.shouldBe(sheet.items.single), 30);
      sheet.write('chai', 28);
      await save(sheet.take, mine: sheet.unsent);
      expect((await product('chai'))['locationQuantities'], {
        'Godown': 28,
        'In transit': 12,
        'At vendor': 4,
      });
      expect((await product('chai'))['quantity'], 44);
    });

    test('goods that came from a list and have no place', () async {
      await put('chai', {}, {'quantity': 20});
      final sheet = await counting(await begin(['chai'], place: ''));
      expect(sheet.shouldBe(sheet.items.single), 20);
      sheet.write('chai', 18);
      await save(sheet.take, mine: sheet.unsent);
      final now = await product('chai');
      expect(now['quantity'], 18);
      expect(now['locationQuantities'], {'Shop': 18});
    });
  });

  group('What goes wrong', () {
    test('a second try after a lost answer counts once', () async {
      await put('chai', {'Shop': 12});
      final take = await begin(['chai']);
      final sheet = await counting(take);
      sheet.write('chai', 10);
      final mine = sheet.unsent;
      await save(sheet.take, mine: mine);
      // The phone never heard that it went through.
      await col('stockTakes').doc('count').update({
        'status': 'inProgress',
        'items': [for (final i in take.items) i.toMap()],
      });
      final again = await save(sheet.take, mine: mine);
      expect(again.isDone, isTrue);
      expect((await product('chai'))['quantity'], 10);
      expect(await corrections('chai'), hasLength(1));
      // And it still knows what it changed.
      expect((await stored('count')).items.single.written, -2);
    });

    test('the counter sells one while it is saved', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 10);
      await service.keep('count', sheet.unsent);
      // After the count was read, and before its number is written.
      var done = 0;
      Future<void> sell() async {
        if (++done == 1) {
          db.meanwhile = sell;
          return;
        }
        await move('chai', 'Shop', -1);
      }

      db.meanwhile = sell;
      await save(sheet.take);
      expect((await product('chai'))['quantity'], 9);
      expect(await corrections('chai'), hasLength(1));
    });

    test('the answer is lost right after a number was written', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 10);
      await service.keep('count', sheet.unsent);
      // Reading the count is fine, writing the number loses its answer.
      db.meanwhile = () async {
        db.meanwhile = () async => db.losesAnswer = true;
      };
      final first = await save(sheet.take);
      expect(first.interrupted, isNotNull);
      expect(first.take.isDone, isFalse);
      expect((await product('chai'))['quantity'], 10);
      final second = await save(first.take);
      expect(second.isDone, isTrue);
      expect(second.corrected, 1);
      expect((await product('chai'))['quantity'], 10);
      expect(await corrections('chai'), hasLength(1));
    });

    test('pressed on two phones, it is written once', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 10);
      await service.keep('count', sheet.unsent);
      await Future.wait([save(sheet.take), save(sheet.take)]);
      expect((await product('chai'))['quantity'], 10);
      expect((await stored('count')).isDone, isTrue);
    });

    test(
      'less than what is kept aside: that one waits, the rest is saved',
      () async {
        await put(
          'chai',
          {'Shop': 12},
          {
            'heldQuantity': 5,
            'heldLocationQuantities': {'Shop': 5},
          },
        );
        await put('soap', {'Shop': 5});
        final sheet = await counting(await begin(['chai', 'soap']));
        expect(sheet.keptAside(sheet.items.first), 5);
        sheet
          ..write('chai', 4)
          ..write('soap', 6);
        final done = await save(sheet.take, mine: sheet.unsent);
        expect(done.isDone, isFalse);
        expect(done.stuck.single.$1.productId, 'chai');
        expect(done.stuck.single.$2, contains('5 pcs are kept aside'));
        expect((await product('chai'))['quantity'], 12);
        expect((await product('soap'))['quantity'], 6);
        final open = await stored('count');
        expect(open.isDone, isFalse);
        expect(open.items.last.applied, isTrue);

        // Counted again, it goes through, and the soap is not written twice.
        final again = await counting(open);
        again.write('chai', 7);
        final second = await save(again.take, mine: again.unsent);
        expect(second.isDone, isTrue);
        expect((await product('chai'))['quantity'], 7);
        expect((await product('soap'))['quantity'], 6);
        expect(await corrections('soap'), hasLength(1));
      },
    );

    test('goods kept aside without a place count too', () async {
      await put(
        'chai',
        {'Shop': 12},
        {
          'heldQuantity': 5,
          'heldLocationQuantities': {kUnassignedHoldLocation: 5},
        },
      );
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 4);
      expect((await save(sheet.take, mine: sheet.unsent)).stuck, hasLength(1));
      expect((await product('chai'))['quantity'], 12);
    });

    test('counted in boxes, and in pieces since', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']), at: noon);
      sheet.write('chai', 10);
      await put(
        'chai',
        {'Shop': 120},
        {'unitsConvertedAt': Timestamp.fromDate(noon.add(_minute))},
      );
      final done = await save(sheet.take, mine: sheet.unsent);
      expect(done.stuck.single.$2, contains('Count it again'));
      expect((await product('chai'))['quantity'], 120);
    });

    test('a product that was deleted does not stop the others', () async {
      await put('chai', {'Shop': 12});
      await put('soap', {'Shop': 5});
      final sheet = await counting(await begin(['chai', 'soap']));
      sheet
        ..write('chai', 10)
        ..write('soap', 4);
      await col('products').doc('chai').delete();
      final done = await save(sheet.take, mine: sheet.unsent);
      expect(done.isDone, isTrue);
      expect((await product('soap'))['quantity'], 4);
    });

    test('counted without internet: the history says what was there', () async {
      await put('chai', {'Shop': 12, 'Godown': 9});
      final take = await begin(['chai']);
      // This phone still remembers 12. Three were sold before the count and one
      // after it, two went to the godown, and the godown sold some as well.
      final sheet = await counting(take, live: false, at: noon);
      await move('chai', 'Shop', -3, at: noon.subtract(_minute));
      await move('chai', 'Shop', -1, at: noon.add(_minute));
      await move('chai', 'Godown', -4, at: noon.add(_minute));
      await col('products').doc('chai').update({
        'locationQuantities': {'Shop': 6, 'Godown': 7},
        'quantity': 13,
      });
      await col('transactions').add(
        StockTransactionModel(
          id: '',
          productId: 'chai',
          type: TransactionType.transfer,
          quantity: 2,
          location: 'Shop → Godown',
          userId: 'u1',
          date: noon.add(_minute),
        ).toMap(),
      );
      // Nine were there, and nine were counted. The phone thought three missing.
      sheet.write('chai', 9);
      expect(sheet.items.single.difference, -3);
      expect(sheet.items.single.offline, isTrue);
      final done = await save(sheet.take, mine: sheet.unsent);
      expect(done.corrected, 0);
      expect((await product('chai'))['locationQuantities'], {
        'Shop': 6,
        'Godown': 7,
      });
      final kept = (await stored('count')).items.single;
      expect(kept.shouldBe, 9);
      expect(kept.isWrong, isFalse);
    });

    test('somebody else has saved it already', () async {
      await put('chai', {'Shop': 12});
      await put('soap', {'Shop': 5});
      final take = await begin(['chai', 'soap']);
      final raju = await counting(take);
      raju.write('chai', 10);
      await save(raju.take, mine: raju.unsent);

      final meena = await counting(take, by: 'Meena');
      meena.write('soap', 1);
      meena.merge(await stored('count'));
      expect(meena.take.isDone, isTrue);
      expect(meena.tooLate.single.productId, 'soap');
      expect(raju.tooLate, isEmpty);
      await save(meena.take);
      expect((await product('soap'))['quantity'], 5);
    });
  });

  group('Taken back', () {
    test('the stock is as before, and the numbers are still there', () async {
      await put('chai', {'Shop': 12});
      await put('soap', {'Shop': 5});
      final sheet = await counting(await begin(['chai', 'soap']));
      sheet
        ..write('chai', 1)
        ..write('soap', 6);
      final done = await save(sheet.take, mine: sheet.unsent);
      await move('soap', 'Shop', -2);
      final back = await service.takeBack(
        done.take,
        usualPlace: 'Shop',
        userId: 'u2',
        userName: 'Asha',
      );
      expect(back.corrected, 2);
      expect((await product('chai'))['quantity'], 12);
      expect((await product('soap'))['quantity'], 3);
      final open = await stored('count');
      expect(open.isDone, isFalse);
      expect(open.completedAt, isNull);
      expect([for (final i in open.items) i.countedQty], [1, 6]);
      final undone = (await corrections('chai')).last;
      expect(undone.quantityDelta, 11);
      expect(undone.isUndo, isTrue);

      // It was 11, not 1. Saved anew, the soap is put right once more.
      final again = await counting(open);
      again.write('chai', 11);
      final second = await save(again.take, mine: again.unsent);
      expect(second.isDone, isTrue);
      expect((await product('chai'))['quantity'], 11);
      expect((await product('soap'))['quantity'], 4);
    });

    test('twice gives back once', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 10);
      final done = await save(sheet.take, mine: sheet.unsent);
      Future<CountOutcome> back() => service.takeBack(
        done.take,
        usualPlace: 'Shop',
        userId: 'u1',
        userName: 'Asha',
      );
      await Future.wait([back(), back()]);
      await back();
      expect((await product('chai'))['quantity'], 12);
    });

    test('also what was written before it stopped halfway', () async {
      await put('chai', {'Shop': 12});
      await put(
        'soap',
        {'Shop': 5},
        {
          'heldQuantity': 5,
          'heldLocationQuantities': {'Shop': 5},
        },
      );
      final sheet = await counting(await begin(['chai', 'soap']));
      sheet
        ..write('chai', 10)
        ..write('soap', 1);
      await save(sheet.take, mine: sheet.unsent);
      final again = await counting(await stored('count'));
      again
        ..write('chai', 9)
        ..write('soap', 5);
      final done = await save(again.take, mine: again.unsent);
      expect((await product('chai'))['quantity'], 9);
      await service.takeBack(
        done.take,
        usualPlace: 'Shop',
        userId: 'u1',
        userName: 'Asha',
      );
      expect((await product('chai'))['quantity'], 12);
    });
  });

  group('Counts of older apps', () {
    Map<String, dynamic> old(String status, List<(String, int, int)> lines) => {
      'name': 'Front shelf',
      'status': status,
      'locationFilter': 'Shop',
      'startedAt': Timestamp.fromDate(noon),
      'items': [
        for (final (id, expected, counted) in lines)
          {
            'productId': id,
            'productName': id,
            'expectedQty': expected,
            'countedQty': counted,
            'variance': counted - expected,
            'applied': false,
          },
      ],
    };

    test(
      '0 means not counted while it goes on, and nothing once it is done',
      () {
        final open = StockTakeModel.fromMap(
          old('inProgress', [('chai', 12, 10), ('soap', 5, 0)]),
          'c',
        );
        expect([for (final i in open.items) i.counted], [true, false]);
        expect(open.wrongItems, 1);
        final done = StockTakeModel.fromMap(
          old('completed', [('chai', 12, 12), ('soap', 5, 0)]),
          'c',
        );
        expect([for (final i in done.items) i.difference], [0, -5]);
      },
    );

    test('can be finished, without the ones left out', () async {
      await put('chai', {'Shop': 11});
      await put('soap', {'Shop': 5});
      await col(
        'stockTakes',
      ).doc('count').set(old('inProgress', [('chai', 12, 10), ('soap', 5, 0)]));
      await save(await stored('count'));
      // Two were missing when it was counted, and one was sold since.
      expect((await product('chai'))['quantity'], 9);
      expect((await product('soap'))['quantity'], 5);
    });

    test('see what was counted once the page is left', () async {
      await put('chai', {'Shop': 12});
      await put('soap', {'Shop': 5});
      final sheet = await counting(await begin(['chai', 'soap']));
      sheet.write('chai', 10);
      await service.keep('count', sheet.unsent);
      List<dynamic> items(Map<String, dynamic> data) => [
        for (final item in data['items'] as List) item['countedQty'],
      ];
      expect(items((await col('stockTakes').doc('count').get()).data()!), [
        0,
        0,
      ]);
      await service.fold('count');
      expect(items((await col('stockTakes').doc('count').get()).data()!), [
        10,
        0,
      ]);
    });
  });

  group('While counting', () {
    test('two people write into one count', () async {
      await put('chai', {'Shop': 12});
      await put('soap', {'Shop': 5});
      final take = await begin(['chai', 'soap']);
      final raju = await counting(take);
      final meena = await counting(take, by: 'Meena');
      raju.write('chai', 10);
      meena.write('soap', 4);
      await service.keep('count', raju.unsent);
      await service.keep('count', meena.unsent);
      final both = await stored('count');
      expect([for (final i in both.items) i.countedQty], [10, 4]);
      expect([for (final i in both.items) i.countedBy], ['Raju', 'Meena']);

      // What somebody else wrote comes in, and does not touch what is typed here.
      raju
        ..write('chai', 11)
        ..merge(both);
      expect([for (final i in raju.items) i.countedQty], [11, 4]);
    });

    test('a number goes away again, and stays away', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet
        ..write('chai', 0)
        ..write('chai', null);
      expect(sheet.counted, 0);
      await service.keep('count', sheet.unsent);
      final kept = await stored('count');
      expect(kept.items.single.counted, isFalse);
      expect((await save(kept)).corrected, 0);
      expect((await product('chai'))['quantity'], 12);
    });

    test('the shop goes on selling', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 12);
      await move('chai', 'Shop', -3);
      await shelf(sheet);
      final line = sheet.items.single;
      expect(sheet.shouldBe(line), 12);
      expect(sheet.movedSince(line), -3);
      expect(sheet.wrong, 0);
      // Counted once more, it goes by what is there now.
      sheet.write('chai', 9);
      expect(sheet.shouldBe(sheet.items.single), 9);
      expect(sheet.wrong, 0);
    });

    test('something on the shelf that is not on the list', () async {
      await put('chai', {'Shop': 12});
      await put('soap', {'Shop': 5, 'Godown': 8});
      final sheet = await counting(await begin(['chai']));
      sheet
        ..add(ProductModel.fromMap(await product('soap'), 'soap'))
        ..add(ProductModel.fromMap(await product('soap'), 'soap'));
      expect(sheet.items, hasLength(2));
      expect(sheet.items.last.expectedQty, 5);
      await shelf(sheet);
      sheet.write('soap', 7);
      await save(sheet.take, mine: sheet.unsent);
      expect((await product('soap'))['locationQuantities'], {
        'Shop': 7,
        'Godown': 8,
      });
      expect((await stored('count')).items, hasLength(2));
    });

    test('what is kept is not sent again', () async {
      await put('chai', {'Shop': 12});
      final sheet = await counting(await begin(['chai']));
      sheet.write('chai', 1);
      final first = sheet.unsent;
      sheet
        ..write('chai', 10)
        ..kept(first);
      expect(sheet.unsent.single.countedQty, 10);
      sheet.kept(sheet.unsent);
      expect(sheet.unsent, isEmpty);
    });
  });

  test('the products on a count are followed, however many', () async {
    final ids = [for (var i = 0; i < 65; i++) 'p$i'];
    for (final id in ids) {
      await put(id, {'Shop': 1});
    }
    await put('other', {'Shop': 1});
    final seen = <ShelfNow>[];
    final following = service.watch(ids).listen(seen.add);
    await pumpEventQueue();
    expect(seen.last.products.keys.toSet(), ids.toSet());
    expect(seen.last.live, isTrue);
    await move('p64', 'Shop', -1);
    await pumpEventQueue();
    expect(seen.last.products['p64']!.quantity, 0);
    await following.cancel();
  });

  test('the count that waits to be gone on with', () {
    StockTakeModel begun(
      String name,
      int daysAgo,
      int counted, {
      bool done = false,
    }) => StockTakeModel(
      id: name,
      name: name,
      status: done ? StockTakeStatus.completed : StockTakeStatus.inProgress,
      startedAt: noon.subtract(Duration(days: daysAgo)),
      items: [
        for (var i = 0; i < 5; i++)
          StockTakeItem(productId: '$i', counted: i < counted),
      ],
    );
    final counts = [
      begun('Untouched', 0, 0),
      begun('Done', 0, 5, done: true),
      begun('Back shelf', 3, 1),
      begun('Front shelf', 1, 2),
      begun('Last year', 200, 2),
    ];
    final waiting = StockTakeModel.waiting(counts, now: noon)!;
    expect(waiting.words, 'Front shelf, 2 of 5 counted');
    expect(waiting.count.id, 'Front shelf');
    expect(StockTakeModel.waiting(counts.take(2), now: noon), isNull);
    expect(StockTakeModel.waiting([counts.last], now: noon), isNull);
  });

  test('where a difference goes', () {
    ({Map<String, int> next, Map<String, int> moves}) go(
      Map<String, int> places,
      int change, {
      String at = 'Shop',
      bool only = false,
    }) => StockCountService.settle(places, at, change, only: only);

    for (final (places, change, only, next)
        in <(Map<String, int>, int, bool, Map<String, int>)>[
          ({'Shop': 5}, 0, false, {'Shop': 5}),
          ({'Shop': 5}, 3, false, {'Shop': 8}),
          ({}, 3, false, {'Shop': 3}),
          ({'Shop': 5}, -5, false, {}),
          ({'Shop': 5}, -9, false, {}),
          ({'Shop': 5, 'Godown': 9}, -6, true, {'Godown': 9}),
          ({'Shop': 5, 'Godown': 9}, -6, false, {'Godown': 8}),
          ({'Shelf': 2, 'Godown': 9}, -3, false, {'Shelf': 2, 'Godown': 6}),
          ({'Shelf': 2, 'Godown': 9}, -99, false, {}),
        ]) {
      final done = go(places, change, only: only);
      expect(done.next, next, reason: '$places $change');
      expect(
        done.moves.values.fold(0, (a, b) => a + b),
        next.values.fold(0, (a, b) => a + b) -
            places.values.fold(0, (a, b) => a + b),
        reason: '$places $change: the history adds up',
      );
    }
  });
}

const _minute = Duration(minutes: 1);

/// The products of a sheet as they are in the database now. Set by each test.
late Future<Map<String, ProductModel>> Function(Iterable<String> ids) readShelf;

Future<void> shelf(CountSheet sheet, {bool live = true}) async => sheet.shelfIs(
  ShelfNow(await readShelf(sheet.items.map((i) => i.productId)), live: live),
);
