import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/services/parcel_service.dart';
import 'package:stock_management/utils/stock_places.dart';

import '../helpers/exact_firestore.dart';

void main() {
  late ExactFirestore firestore;
  late DocumentReference<Map<String, dynamic>> company;
  late ParcelService parcels;

  CollectionReference<Map<String, dynamic>> col(String name) =>
      company.collection(name);

  Future<void> stock(
    String id,
    Map<String, int> places, {
    Map<String, int> kept = const {},
    String unit = 'pcs',
    double cost = 60,
  }) => col('products').doc(id).set({
    'name': id[0].toUpperCase() + id.substring(1),
    'unit': unit,
    'baseUnit': unit,
    'costPrice': cost,
    'quantity': places.values.fold<int>(0, (a, b) => a + b),
    'locationQuantities': places,
    'heldQuantity': kept.values.fold<int>(0, (a, b) => a + b),
    'heldLocationQuantities': kept,
  });

  Future<Map<String, dynamic>> product(String id) async =>
      (await col('products').doc(id).get()).data()!;
  Future<Object?> places(String id) async =>
      (await product(id))['locationQuantities'];

  /// "transfer 10 Godown → In transit", the way the history has them.
  Future<List<String>> history() async => [
    for (final row in (await col('transactions').get()).docs)
      '${row['type']} ${row['quantity']} ${row['productName']} '
          '${row['location']}: ${row['reason']}',
  ]..sort();

  Future<TransferOrderModel> stored(String id) async =>
      TransferOrderModel.fromMap(
        (await col('transferOrders').doc(id).get()).data()!,
        id,
      );

  TransferOrderModel parcel(
    Map<String, int> goods, {
    String id = 'p1',
    String from = 'Godown',
    String to = 'Shop',
    bool direct = false,
    String unit = 'pcs',
    DateTime? expected,
  }) => TransferOrderModel(
    id: id,
    fromLocation: from,
    toLocation: to,
    direct: direct,
    carrier: 'Raju',
    expectedAt: expected,
    lines: [
      for (final MapEntry(:key, :value) in goods.entries)
        TransferOrderLine(
          productId: key,
          productName: key,
          unit: unit,
          quantity: value,
        ),
    ],
    createdAt: DateTime(2026, 12, 25),
    updatedAt: DateTime(2026, 12, 25),
  );

  Future<ParcelResult> send(TransferOrderModel parcel, {bool gone = false}) =>
      parcels.send(
        parcel,
        userId: 'u1',
        userName: 'Ravi',
        goodsAlreadyGone: gone,
      );

  Future<ParcelResult> open(
    TransferOrderModel seen,
    Map<int, ParcelAnswer> answers, {
    String opening = 'o1',
    String by = 'Meena',
  }) => parcels.open(
    seen,
    openingId: opening,
    answers: answers,
    userId: 'u2',
    userName: by,
  );

  Matcher says(String words) => throwsA(
    isA<ParcelException>().having((e) => e.message, 'words', contains(words)),
  );

  setUp(() async {
    firestore = ExactFirestore();
    company = firestore.collection('companies').doc('c1');
    parcels = ParcelService(companyId: 'c1', firestore: firestore);
    await stock('tea', {'Godown': 12});
    await stock('soap', {'Godown': 5, 'Shop': 1}, cost: 20);
  });

  /// Everything that belongs to the shop, wherever it is.
  Future<int> all(String id) async => (await product(id))['quantity'] as int;

  group('sending', () {
    test('puts it on the road, and the shop still has all of it', () async {
      final result = await send(parcel({'tea': 10, 'soap': 2}));

      expect(await places('tea'), {'Godown': 2, roadPlace: 10});
      expect(await places('soap'), {'Godown': 3, 'Shop': 1, roadPlace: 2});
      expect((await all('tea'), await all('soap')), (12, 6));
      expect(result.stock['tea'], {'Godown': 2, roadPlace: 10});
      final code = result.parcel.code;
      expect(await history(), [
        'transfer 10 Tea Godown → In transit: Parcel $code',
        'transfer 2 Soap Godown → In transit: Parcel $code',
      ]);
      final saved = await stored('p1');
      expect(saved.status, TransferOrderStatus.dispatched);
      expect((saved.dispatchedByName, saved.carrier), ('Ravi', 'Raju'));
      expect(saved.lines.first.inTransitQuantity, 10);
      expect((await col('auditLogs').get()).docs.single['userId'], 'u1');
    });

    test('next door it is there at once, in one line of the history', () async {
      await send(parcel({'tea': 10, 'soap': 5}, direct: true));
      expect(await places('tea'), {'Godown': 2, 'Shop': 10});
      // An emptied shelf is not kept as a place with nothing.
      expect(await places('soap'), {'Shop': 6});
      expect(await history(), [
        'transfer 10 Tea Godown → Shop: Moved to Shop',
        'transfer 5 Soap Godown → Shop: Moved to Shop',
      ]);
      final saved = await stored('p1');
      expect(saved.status, TransferOrderStatus.received);
      expect((saved.totalInTransit, saved.hasShortage), (0, false));
    });

    test(
      'a second press, a second phone and a lost answer send it once',
      () async {
        firestore.losesAnswer = true;
        await expectLater(send(parcel({'tea': 10})), throwsException);
        expect((await send(parcel({'tea': 10}))).alreadySaved, isTrue);
        expect((await send(parcel({'tea': 4}))).parcel.totalDispatched, 10);
        expect(await places('tea'), {'Godown': 2, roadPlace: 10});
        expect((await history()).length, 1);
      },
    );

    test('both phones press Send at the same moment', () async {
      await parcels.pack(parcel({'tea': 6}), userId: 'u1', userName: 'Ravi');
      firestore.meanwhile = () async {
        await ParcelService(
          companyId: 'c1',
          firestore: firestore,
        ).send(parcel({'tea': 6}), userId: 'u2', userName: 'Meena');
      };
      final result = await send(parcel({'tea': 6}));
      expect(result.alreadySaved, isTrue);
      expect(result.parcel.dispatchedByName, 'Meena');
      expect(await places('tea'), {'Godown': 6, roadPlace: 6});
    });

    test('nothing leaves when one of the goods is short', () async {
      await stock('tea', {'Godown': 12}, kept: {kUnassignedHoldLocation: 8});
      await expectLater(
        send(parcel({'soap': 5, 'tea': 10})),
        throwsA(
          isA<ParcelShortException>()
              .having((e) => e.short.single.free, 'free', 4)
              .having(
                (e) => e.message,
                'words',
                'Tea: only 4 pcs can leave Godown, 8 are kept aside.',
              ),
        ),
      );
      expect(await places('soap'), {'Godown': 5, 'Shop': 1});
      expect(await history(), isEmpty);
      expect((await col('transferOrders').get()).docs, isEmpty);
    });

    test('the same thing on two lines is counted together', () async {
      final twice = parcel({'tea': 7});
      final doubled = twice.copyWith(lines: [...twice.lines, ...twice.lines]);
      await expectLater(send(doubled), says('Tea: only 5 pcs'));
      expect(await places('tea'), {'Godown': 12});
    });

    test('stock that has no place yet leaves from where it is sent', () async {
      await col(
        'products',
      ).doc('rice').set({'name': 'Rice', 'unit': 'pcs', 'quantity': 20});
      await send(parcel({'rice': 5}));
      expect(await places('rice'), {'Godown': 15, roadPlace: 5});
      expect(await all('rice'), 20);
    });

    test('says what is wrong before anything is written', () async {
      await expectLater(send(parcel({'tea': 0})), says('Put something'));
      await expectLater(send(parcel({})), says('Put something'));
      await expectLater(
        send(parcel({'tea': 1}, to: 'Godown')),
        says('two different places'),
      );
      await expectLater(send(parcel({'tea': 1}, to: ' ')), says('both places'));
      await expectLater(
        send(parcel({'tea': 1}, to: roadPlace)),
        says('Open the parcel first'),
      );
      await expectLater(
        send(parcel({'gone': 1})),
        says('not in your products'),
      );
      await expectLater(
        send(parcel({'tea': 1}, unit: 'box')),
        says('now counted in pcs, not box'),
      );
      expect(await history(), isEmpty);
      expect(firestore.tries, 2);
    });

    test('goods that left without internet are booked as they are', () async {
      // Twelve in the books, fifteen on the cart.
      final result = await send(parcel({'tea': 15, 'gone': 2}), gone: true);
      expect(await places('tea'), {roadPlace: 15});
      expect(await history(), [
        'adjustment 3 Tea Godown: Count corrected with a parcel',
        'transfer 15 Tea Godown → In transit: Parcel ${result.parcel.code}',
      ]);
      expect(result.parcel.totalInTransit, 15);
    });
  });

  group('packing for later', () {
    test('moves nothing, and is sent under the same number', () async {
      final day = DateTime(2026, 12, 28);
      await parcels.pack(
        parcel({'tea': 3}, expected: day),
        userId: 'u1',
        userName: 'Ravi',
      );
      expect(await places('tea'), {'Godown': 12});
      expect((await stored('p1')).expectedAt, day);

      // The day is taken off again. It used to come back.
      await parcels.pack(parcel({'tea': 4}), userId: 'u2', userName: 'Meena');
      final packed = await stored('p1');
      expect(packed.expectedAt, isNull);
      expect((packed.totalQuantity, packed.createdByName), (4, 'Ravi'));

      await send(packed);
      expect(await places('tea'), {'Godown': 8, roadPlace: 4});
      expect((await stored('p1')).createdByName, 'Ravi');
    });

    test('an old form cannot unpack what has left', () async {
      await parcels.pack(parcel({'tea': 3}), userId: 'u1', userName: 'Ravi');
      await send(parcel({'tea': 3}));
      await expectLater(
        parcels.pack(parcel({'tea': 9}), userId: 'u2', userName: 'Meena'),
        says('Ravi sent this parcel already'),
      );
      expect((await stored('p1')).status, TransferOrderStatus.dispatched);
      expect((await stored('p1')).totalInTransit, 3);
    });
  });

  group('opening', () {
    late TransferOrderModel sent;
    setUp(() async {
      sent = (await send(parcel({'tea': 10, 'soap': 2}))).parcel;
    });

    test('all of it is there', () async {
      final result = await open(sent, {
        for (final (i, line) in sent.lines.indexed) i: ParcelAnswer.all(line),
      });
      expect(await places('tea'), {'Godown': 2, 'Shop': 10});
      expect(await places('soap'), {'Godown': 3, 'Shop': 3});
      expect(result.stock['tea'], {'Godown': 2, 'Shop': 10});
      final saved = await stored('p1');
      expect(saved.status, TransferOrderStatus.received);
      expect((saved.receivedByName, saved.hasShortage), ('Meena', false));
      expect(saved.openings.single.came, {0: 10, 1: 2});
      expect(saved.openings.single.settled, isFalse);
    });

    test('every missing piece gets an answer, and the books add up', () async {
      // Ten teas: five came, one broken, one lost, one was never packed, two will
      // come with the next cart.
      await open(sent, {
        0: const ParcelAnswer(came: 5, broken: 1, lost: 1, back: 1),
        1: ParcelAnswer.all(sent.lines[1]),
      });
      expect(await places('tea'), {'Godown': 3, 'Shop': 5, roadPlace: 2});
      // Two are gone, and the loss is written down with what they cost.
      expect(await all('tea'), 10);
      final losses = [
        for (final row in (await col('transactions').get()).docs)
          if (row['type'] == 'damage')
            (row['reason'], row['quantity'], row['unitCostAtSale']),
      ];
      expect(
        losses,
        unorderedEquals([
          (ParcelService.brokenReason, 1, 60.0),
          (ParcelService.lostReason, 1, 60.0),
        ]),
      );

      final half = await stored('p1');
      expect(half.status, TransferOrderStatus.dispatched);
      final tea = half.lines.first;
      expect(
        (tea.inTransitQuantity, tea.sentQuantity, tea.receivedQuantity),
        (2, 10, 5),
      );

      // The next cart brings one, and the other is lost.
      await open(half, {
        0: const ParcelAnswer(came: 1, lost: 1),
      }, opening: 'o2');
      expect(await places('tea'), {'Godown': 3, 'Shop': 6});
      expect(await all('tea'), 9);
      final closed = await stored('p1');
      expect(closed.status, TransferOrderStatus.received);
      expect(
        (closed.totalLost, closed.totalBroken, closed.totalBack),
        (2, 1, 1),
      );
      expect(closed.openings.map((o) => o.id), ['o1', 'o2']);
    });

    test('nothing is left on the road, whatever is said', () async {
      await open(sent, {
        0: const ParcelAnswer(lost: 10),
        1: const ParcelAnswer(back: 2),
      });
      expect(await places('tea'), {'Godown': 2});
      expect(await places('soap'), {'Godown': 5, 'Shop': 1});
      final closed = await stored('p1');
      expect(closed.status, TransferOrderStatus.received);
      // An app from before reads "10 missing" of what left, and that is so.
      expect(closed.totalDispatched - closed.totalReceived, 10);
    });

    test('it arrives although some of it is kept aside', () async {
      await stock('tea', {roadPlace: 10}, kept: {kUnassignedHoldLocation: 3});
      await open(sent, {0: ParcelAnswer.all(sent.lines[0])});
      expect(await places('tea'), {'Shop': 10});
      expect((await product('tea'))['heldQuantity'], 3);

      // And what an order was promised while it was on the way stays promised.
      await stock('soap', {roadPlace: 2}, kept: {roadPlace: 2});
      await open(await stored('p1'), {
        1: ParcelAnswer.all(sent.lines[1]),
      }, opening: 'o2');
      final soap = ProductModel.fromMap(await product('soap'), 'soap');
      expect(soap.locationQuantities, {'Shop': 2});
      expect(soap.sellableQuantity, 0);
    });

    test('more came than was written: from the sender, or found', () async {
      // Two are still in Godown, so of three extra ones the third was found.
      final result = await open(sent, {0: const ParcelAnswer(came: 13)});
      expect(await places('tea'), {'Shop': 13});
      expect(await all('tea'), 13);
      final tea = result.parcel.lines.first;
      expect((tea.dispatchedQuantity, tea.receivedQuantity), (13, 13));
      expect(result.parcel.openings.single.settled, isTrue);
      expect(
        await history(),
        contains('adjustment 1 Tea Shop: Count corrected with a parcel'),
      );
    });

    test(
      'two phones: the second is told, and nothing is written over',
      () async {
        await open(sent, {0: const ParcelAnswer(came: 6)});
        await expectLater(
          open(
            sent,
            {0: const ParcelAnswer(came: 4)},
            opening: 'o2',
            by: 'Asha',
          ),
          says('Meena took in a part of this parcel'),
        );
        final half = await stored('p1');
        expect(half.lines.first.receivedQuantity, 6);
        expect(await places('tea'), {'Godown': 2, 'Shop': 6, roadPlace: 4});
        await open(half, {
          0: const ParcelAnswer(came: 4),
          1: const ParcelAnswer(came: 2),
        }, opening: 'o2');
        await expectLater(
          open(half, {0: const ParcelAnswer(came: 4)}, opening: 'o3'),
          says('Meena opened this parcel already'),
        );
      },
    );

    test('at the same moment, with another parcel of the same thing', () async {
      final other = (await send(parcel({'tea': 2}, id: 'p2'))).parcel;
      final all = {
        for (final (i, line) in sent.lines.indexed) i: ParcelAnswer.all(line),
      };
      firestore.meanwhile = () async => open(sent, all, opening: 'phone two');
      await expectLater(
        open(sent, all, opening: 'phone one'),
        throwsA(isA<ParcelChangedException>()),
      );
      // It took the goods of the other parcel, and that one could never be opened.
      expect(await places('tea'), {'Shop': 10, roadPlace: 2});
      await open(other, {0: ParcelAnswer.all(other.lines.single)});
      expect(await places('tea'), {'Shop': 12});
    });

    test('an answer that was lost opens it once', () async {
      firestore.losesAnswer = true;
      final all = {0: ParcelAnswer.all(sent.lines[0])};
      await expectLater(open(sent, all), throwsException);
      expect((await open(sent, all)).alreadySaved, isTrue);
      expect(await places('tea'), {'Godown': 2, 'Shop': 10});
    });

    test('a product that was deleted does not hold the parcel shut', () async {
      await col('products').doc('tea').delete();
      await open(sent, {
        0: ParcelAnswer.all(sent.lines[0]),
        1: ParcelAnswer.all(sent.lines[1]),
      });
      expect((await stored('p1')).status, TransferOrderStatus.received);
      expect(await places('soap'), {'Godown': 3, 'Shop': 3});
    });

    test(
      'pieces an older app sold out of the parcel are not lost twice',
      () async {
        // It sold three. Seven are in the parcel when somebody opens it.
        await stock('tea', {'Godown': 2, roadPlace: 7});
        await open(sent, {0: const ParcelAnswer(came: 7, lost: 3)});
        expect(await places('tea'), {'Godown': 2, 'Shop': 7});
        expect((await history()).where((h) => h.startsWith('damage')), isEmpty);
      },
    );

    test('what cannot be is refused', () async {
      await expectLater(open(sent, {}), says('Write how many came'));
      await expectLater(
        open(sent, {0: const ParcelAnswer()}),
        says('Write how many came'),
      );
      await expectLater(
        open(sent, {0: const ParcelAnswer(came: 8, lost: 3)}),
        says('only 10 were on the way'),
      );
      await expectLater(
        open(sent.copyWith(id: 'nothing'), {0: const ParcelAnswer(came: 1)}),
        says('not there any more'),
      );
      expect(await places('tea'), {'Godown': 2, roadPlace: 10});
    });
  });

  group('taking it back', () {
    Future<ParcelResult> back(String id) =>
        parcels.takeBack(id, userId: 'u1', userName: 'Ravi');

    test('from the road, once', () async {
      await send(parcel({'tea': 10, 'soap': 2}));
      await back('p1');
      expect(await places('tea'), {'Godown': 12});
      expect(await places('soap'), {'Godown': 5, 'Shop': 1});
      expect((await stored('p1')).status, TransferOrderStatus.cancelled);
      expect((await back('p1')).alreadySaved, isTrue);
      expect(await places('tea'), {'Godown': 12});
      await expectLater(
        send(parcel({'tea': 1})),
        says('was taken back to Godown'),
      );
    });

    test('not when a part is taken in already', () async {
      final sent = (await send(parcel({'tea': 10}))).parcel;
      await open(sent, {0: const ParcelAnswer(came: 1)});
      await expectLater(back('p1'), says('taken in already'));

      final other = (await send(parcel({'soap': 2}, id: 'p2'))).parcel;
      await open(other, {0: const ParcelAnswer(lost: 1)}, opening: 'o2');
      await expectLater(back('p2'), says('taken in already'));
    });

    test('with a deleted product, and a packed one', () async {
      await send(parcel({'tea': 10, 'soap': 2}));
      await col('products').doc('tea').delete();
      await back('p1');
      expect(await places('soap'), {'Godown': 5, 'Shop': 1});

      await parcels.pack(
        parcel({'soap': 1}, id: 'p2'),
        userId: 'u1',
        userName: 'Ravi',
      );
      await back('p2');
      expect((await stored('p2')).status, TransferOrderStatus.cancelled);
      expect(await places('soap'), {'Godown': 5, 'Shop': 1});
    });

    test('next door, while the goods are still there', () async {
      await send(parcel({'tea': 10}, direct: true));
      await back('p1');
      expect(await places('tea'), {'Godown': 12});

      await send(parcel({'tea': 10}, id: 'p2', direct: true));
      await stock('tea', {'Godown': 2, 'Shop': 9});
      await expectLater(back('p2'), says('Some of Tea has left Shop already'));
      expect(await places('tea'), {'Godown': 2, 'Shop': 9});
    });
  });

  group('undoing an opening', () {
    late TransferOrderModel sent;
    setUp(() async => sent = (await send(parcel({'tea': 10}))).parcel);
    Future<ParcelResult> undo(String opening) =>
        parcels.closeAgain('p1', opening, userId: 'u2', userName: 'Meena');

    test('puts the goods on the way again', () async {
      await open(sent, {0: const ParcelAnswer(came: 10)});
      await undo('o1');
      expect(await places('tea'), {'Godown': 2, roadPlace: 10});
      final saved = await stored('p1');
      expect(saved.status, TransferOrderStatus.dispatched);
      expect((saved.receivedAt, saved.receivedByName), (null, ''));
      expect(saved.openings, isEmpty);
      expect(saved.totalInTransit, 10);
      expect((await undo('o1')).alreadySaved, isTrue);
      // And it can be opened after that as if nothing had been.
      await open(saved, {0: const ParcelAnswer(came: 10)}, opening: 'o2');
      expect(await places('tea'), {'Godown': 2, 'Shop': 10});
    });

    test('not after a loss was written, and not when some are sold', () async {
      await open(sent, {0: const ParcelAnswer(came: 8, lost: 1)});
      await expectLater(undo('o1'), says('cannot be undone any more'));
      await open(await stored('p1'), {
        0: const ParcelAnswer(came: 1),
      }, opening: 'o2');
      await stock('tea', {'Godown': 2});
      await expectLater(undo('o2'), says('has left Shop already'));
      await expectLater(undo('o1'), says('cannot be undone any more'));
    });
  });

  group('pieces on no parcel', () {
    /// Closed by an app from before: ten sent, eight came, "no more will come".
    Future<void> oldFault() async {
      await stock('tea', {'Godown': 2, 'Shop': 8, roadPlace: 2});
      await col('transferOrders').doc('old').set({
        'fromLocation': 'Godown',
        'toLocation': 'Shop',
        'status': 'received',
        'lines': [
          {
            'productId': 'tea',
            'quantity': 10,
            'dispatchedQuantity': 10,
            'receivedQuantity': 8,
          },
        ],
        'createdAt': Timestamp.fromDate(DateTime(2026, 12)),
      });
    }

    Future<void> settle(int many, {String? place}) => parcels.settleStrays(
      productId: 'tea',
      quantity: many,
      place: place,
      userId: 'u1',
      userName: 'Ravi',
    );

    test('are what the open parcels do not account for', () async {
      final sent = (await send(parcel({'tea': 10}))).parcel;
      expect(ParcelService.strays({'tea': 13, 'soap': 1}, [sent]), {
        'tea': 3,
        'soap': 1,
      });
      expect(ParcelService.strays({'tea': 10}, [sent]), isEmpty);
      // Closed ones account for nothing.
      expect(
        ParcelService.strays(
          {'tea': 2},
          [sent.copyWith(status: TransferOrderStatus.received)],
        ),
        {'tea': 2},
      );
    });

    test(
      'go back to a shelf, or are lost, but never those of a parcel',
      () async {
        await oldFault();
        await send(parcel({'tea': 1}));
        await expectLater(settle(3, place: 'Godown'), says('Only 2 of them'));
        await settle(1, place: 'Godown');
        await settle(1);
        expect(await places('tea'), {'Godown': 2, 'Shop': 8, roadPlace: 1});
        await expectLater(settle(1), says('settled already'));
        await expectLater(settle(1, place: roadPlace), says('Choose a place'));
        expect(
          await history(),
          contains(startsWith('damage 1 Tea In transit')),
        );
      },
    );

    test('a parcel that leaves meanwhile keeps its pieces', () async {
      await oldFault();
      firestore.meanwhile = () async => send(parcel({'tea': 2}));
      await settle(2);
      expect(await places('tea'), {'Shop': 8, roadPlace: 2});
      expect((await stored('p1')).totalInTransit, 2);
    });
  });

  test('its number needs no counter and stays the same', () {
    expect(TransferOrderModel.codeOf('p1'), TransferOrderModel.codeOf('p1'));
    for (final id in ['', 'p1', 'Zk3JH2kjh3KJH2kj4hKJ', 'नमस्ते']) {
      expect(
        int.parse(TransferOrderModel.codeOf(id)),
        inInclusiveRange(1000, 9999),
      );
    }
  });
}
