import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/plan_limits.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/services/buy_list_service.dart';
import 'package:stock_management/services/supplier_order_service.dart';
import 'package:stock_management/utils/supplier_message.dart';

import '../helpers/exact_firestore.dart';

/// What is written when somebody changes a supplier's list, and when it is sent.
void main() {
  late ExactFirestore db;
  late BuyListService lists;

  setUp(() {
    db = ExactFirestore();
    lists = BuyListService(companyId: 'c1', firestore: db);
  });

  CollectionReference<Map<String, dynamic>> orders() =>
      db.collection('companies').doc('c1').collection('purchaseOrders');
  Future<List<PurchaseOrderModel>> all() async => [
    for (final doc in (await orders().get()).docs)
      PurchaseOrderModel.fromMap(doc.data(), doc.id),
  ];
  Future<int?> counted() async =>
      ((await db.collection('companies').doc('c1').get()).data()?['counts']
              as Map?)?['purchaseOrders']
          as int?;

  /// `gupta draft: oil 24, salt 3`.
  Future<List<String>> books() async => [
    for (final order in await all())
      '${order.vendorId} ${order.status.name}: '
          '${order.items.map((l) => '${l.productId} ${l.quantity}').join(', ')}',
  ];

  Future<void> write(
    Map<String, int?> notes, {
    String supplier = 'gupta',
    List<String>? papers,
  }) async => lists.write(
    supplierId: supplier,
    supplierName: '$supplier ji',
    notes: [
      for (final MapEntry(:key, :value) in notes.entries)
        BuyNote(productId: key, name: key, quantity: value, price: 10),
    ],
    papers: papers ?? [for (final order in await all()) order.id],
    expected: DateTime(2026, 12, 30),
    userId: 'u1',
    userName: 'Ravi',
  );

  final at = DateTime(2026, 12, 25, 11, 20);
  Future<void> send(
    String id,
    Map<String, int> goods, {
    List<String>? papers,
    BuyListService? by,
  }) async => (by ?? lists).send(
    orderId: id,
    supplierId: 'gupta',
    supplierName: 'gupta ji',
    lines: [
      for (final MapEntry(:key, :value) in goods.entries)
        POItem(
          productId: key,
          productName: key,
          quantity: value,
          unitPrice: 10,
        ),
    ],
    papers: papers ?? [for (final order in await all()) order.id],
    at: at,
    expected: DateTime(2026, 12, 30),
    language: ListLanguage.hinglish,
    note: 'Kal subah',
    userId: 'u1',
    userName: 'Ravi',
  );

  group('a note', () {
    test('begins a list, and the next ones go on the same', () async {
      await write({'oil': 24});
      await write({'salt': 3});
      await write({'oil': 36});
      expect(await books(), ['gupta draft: oil 36, salt 3']);
      expect(await counted(), 1);
      final list = (await all()).single;
      expect(list.totalAmount, 390);
      expect(list.createdByName, 'Ravi');
    });

    test('can cross a thing out, and take itself back', () async {
      await write({'oil': 0, 'salt': 3});
      expect(await books(), ['gupta draft: oil 0, salt 3']);
      await write({'oil': null, 'salt': null});
      expect(await books(), ['gupta draft: ']);
      // There is nothing to take back, so nothing is written.
      await write({'tea': null}, supplier: 'verma', papers: const []);
      expect(await all(), hasLength(1));
    });

    test('of two people at once are both on it', () async {
      await write({'oil': 24});
      final id = (await all()).single.id;
      db.meanwhile = () => write({'salt': 3}, papers: [id]);
      await write({'tea': 6}, papers: [id]);
      expect((await all()).single.items.map((l) => l.productId), [
        'oil',
        'salt',
        'tea',
      ]);
    });

    test('is kept once when there are two papers', () async {
      await write({'oil': 24}, papers: const []);
      await write({'oil': 12, 'salt': 3}, papers: const []);
      await write({'oil': 6});
      final kept = [
        for (final order in await all())
          for (final line in order.items) (line.productId, line.quantity),
      ];
      expect(kept, unorderedEquals([('oil', 6), ('salt', 3)]));
    });

    test('for a supplier leaves the paper that named none', () async {
      await write({'oil': 24, 'salt': 1}, supplier: '');
      await write({'oil': 12});
      expect(
        await books(),
        unorderedEquals([' draft: salt 1', 'gupta draft: oil 12']),
      );
    });

    test('on a list that was sent just now begins the next one', () async {
      await write({'oil': 24});
      final id = (await all()).single.id;
      await send(id, {'oil': 24});
      await write({'salt': 3}, papers: [id]);
      expect(
        await books(),
        unorderedEquals(['gupta sent: oil 24', 'gupta draft: salt 3']),
      );
    });
  });

  group('sending', () {
    test('writes the whole list down, in the order of the message', () async {
      await send('new', {'tea': 6, 'oil': 24});
      final order = (await all()).single;
      expect(order.id, 'new');
      expect(order.status, POStatus.sent);
      expect(order.items.map((l) => l.productId), ['tea', 'oil']);
      expect(order.sentAt, at);
      expect(order.askedOn, at);
      expect(order.language, 'hinglish');
      expect(order.notes, 'Kal subah');
      expect(order.totalAmount, 300);
      expect(await counted(), 1);
    });

    test('turns the list people wrote on into the order', () async {
      await write({'oil': 36, 'salt': 0});
      final id = (await all()).single.id;
      await send(id, {'oil': 36, 'tea': 6});
      expect(await books(), ['gupta sent: oil 36, tea 6']);
      expect(await counted(), 1);
    });

    test('takes what was asked off every other paper', () async {
      await write({'oil': 24, 'salt': 1}, supplier: '');
      await write({'tea': 2}, papers: const []);
      final own = (await all()).firstWhere((o) => o.vendorId == 'gupta').id;
      await send(own, {'tea': 2, 'oil': 24});
      expect(
        await books(),
        unorderedEquals([' draft: salt 1', 'gupta sent: tea 2, oil 24']),
      );
    });

    test('twice, or after a lost answer, writes it once', () async {
      db.losesAnswer = true;
      await expectLater(
        send('new', {'oil': 24}),
        throwsA(isA<FirebaseException>()),
      );
      await send('new', {'oil': 99});
      expect(await books(), ['gupta sent: oil 24']);
      expect(await counted(), 1);
    });

    test('nothing is no list', () async {
      await expectLater(
        send('new', const {}),
        throwsA(isA<SupplierOrderException>()),
      );
      expect(await all(), isEmpty);
    });

    test('stops when the plan of the shop is full', () async {
      final small = BuyListService(
        companyId: 'c1',
        firestore: db,
        plan: const CompanyPlan(
          limitOverrides: {PlanLimitKeys.purchaseOrders: 1},
        ),
      );
      await send('one', {'oil': 24}, by: small);
      await expectLater(
        send('two', {'salt': 1}, by: small),
        throwsA(isA<PlanLimitException>()),
      );
      expect(await all(), hasLength(1));
    });
  });

  group('it was not sent after all', () {
    test('and it is an open list again, as people had written it', () async {
      await write({'oil': 36});
      final before = (await all()).single;
      await send(before.id, {'oil': 36, 'tea': 6});
      await lists.notSent(before.id, lines: before.items);
      expect(await books(), ['gupta draft: oil 36']);
      final order = (await all()).single;
      expect(order.sentAt, isNull);
      await lists.notSent(before.id, lines: const []);
      expect(await books(), ['gupta draft: oil 36']);
    });

    test('unless some of it came', () async {
      await send('new', {'oil': 36});
      final order = (await all()).single;
      await orders().doc('new').update({
        'status': 'partial',
        'items': [order.items.single.copyWith(receivedQuantity: 2).toMap()],
      });
      await expectLater(
        lists.notSent('new', lines: const []),
        throwsA(isA<SupplierOrderException>()),
      );
    });
  });

  group('what they wrote back', () {
    Future<PurchaseOrderModel> order() async => (await all()).single;
    List<String> lines(PurchaseOrderModel order) => [
      for (final line in order.items)
        '${line.productId} ${line.quantity} of ${line.asked} at '
            '${line.unitPrice}'
            '${line.priceBefore == null ? '' : ', before ${line.priceBefore}'}',
    ];

    setUp(() => send('new', {'oil': 24, 'sugar': 10, 'tea': 6}));

    test('is on the lines, and what they do not have is not awaited', () async {
      final before = await lists.answer(
        'new',
        lines: const [
          ToldLine(index: 0, productId: 'oil', quantity: 12),
          ToldLine(index: 1, productId: 'sugar', quantity: 0),
          ToldLine(index: 2, productId: 'tea', price: 11),
        ],
        expected: DateTime(2026, 12, 26),
      );
      final now = await order();
      expect(lines(now), [
        'oil 12 of 24 at 10.0',
        'sugar 0 of 10 at 10.0',
        'tea 6 of 6 at 11.0, before 10.0',
      ]);
      expect(now.items[1].isNotThere, isTrue);
      expect(now.status, POStatus.sent);
      expect(now.totalAmount, 12 * 10 + 6 * 11);
      expect(now.expectedDate, DateTime(2026, 12, 26));
      expect(now.answeredAt, isNotNull);
      expect(now.sentAt, at);

      // That was wrong.
      await lists.takeAnswerBack(before);
      final again = await order();
      expect(lines(again), lines(before));
      expect(again.answeredAt, isNull);
      expect(again.expectedDate, DateTime(2026, 12, 30));
      expect(again.totalAmount, before.totalAmount);
    });

    test('a second time: the first price is still the one before', () async {
      const oil = ToldLine(index: 0, productId: 'oil', quantity: 0, price: 11);
      await lists.answer('new', lines: const [oil]);
      await lists.answer(
        'new',
        lines: const [
          ToldLine(index: 0, productId: 'oil', quantity: 24, price: 12),
        ],
      );
      expect(lines(await order()).first, 'oil 24 of 24 at 12.0, before 10.0');
    });

    test('without a price writes over none', () async {
      await lists.answer(
        'new',
        lines: const [
          ToldLine(index: 0, productId: 'oil', quantity: 12, price: 0),
          ToldLine(index: 1, productId: 'sugar', quantity: 5),
        ],
      );
      expect(lines(await order()), [
        'oil 12 of 24 at 10.0',
        'sugar 5 of 10 at 10.0',
        'tea 6 of 6 at 10.0',
      ]);
    });

    test('that they have none of it calls the list off', () async {
      final before = await lists.answer(
        'new',
        lines: const [
          ToldLine(index: 0, productId: 'oil', quantity: 0),
          ToldLine(index: 1, productId: 'sugar', quantity: 0),
          ToldLine(index: 2, productId: 'tea', quantity: 0),
        ],
      );
      expect((await order()).status, POStatus.cancelled);
      await expectLater(
        lists.answer('new', lines: const []),
        throwsA(isA<SupplierOrderException>()),
      );
      await lists.takeAnswerBack(before);
      expect((await order()).status, POStatus.sent);
    });

    test(
      'that the rest is not there finishes a list of which some came',
      () async {
        final sent = await order();
        await orders().doc('new').update({
          'status': 'partial',
          'items': [
            sent.items[0].copyWith(receivedQuantity: 24).toMap(),
            sent.items[1].copyWith(receivedQuantity: 4).toMap(),
            sent.items[2].toMap(),
          ],
        });
        final before = await lists.answer(
          'new',
          lines: const [
            ToldLine(index: 0, productId: 'oil', quantity: 0),
            ToldLine(index: 1, productId: 'sugar', quantity: 0),
            ToldLine(index: 2, productId: 'tea', quantity: 0),
          ],
        );
        final now = await order();
        // What came, came.
        expect(lines(now), [
          'oil 24 of 24 at 10.0',
          'sugar 4 of 10 at 10.0',
          'tea 0 of 6 at 10.0',
        ]);
        expect(now.status, POStatus.received);
        expect(now.receivedDate, isNotNull);
        await lists.takeAnswerBack(before);
        expect((await order()).status, POStatus.partial);
        expect((await order()).receivedDate, isNull);
      },
    );

    test('is not taken back over goods that came since', () async {
      final before = await lists.answer(
        'new',
        lines: const [ToldLine(index: 1, productId: 'sugar', quantity: 0)],
      );
      final now = await order();
      await orders().doc('new').update({
        'items': [
          now.items[0].copyWith(receivedQuantity: 24).toMap(),
          for (final line in now.items.skip(1)) line.toMap(),
        ],
      });
      await expectLater(
        lists.takeAnswerBack(before),
        throwsA(isA<SupplierOrderException>()),
      );
      expect((await order()).items[1].quantity, 0);
    });

    test('is about what stands there now, not what somebody saw', () async {
      final sent = await order();
      db.meanwhile = () => orders().doc('new').update({
        'items': [
          sent.items[0].toMap(),
          sent.items[1].copyWith(receivedQuantity: 6).toMap(),
          sent.items[2].toMap(),
        ],
        'status': 'partial',
      });
      await lists.answer(
        'new',
        lines: const [ToldLine(index: 1, productId: 'sugar', quantity: 5)],
      );
      expect(lines(await order())[1], 'sugar 6 of 10 at 10.0');
    });

    test('to a list that is gone, or was never sent, is not written', () async {
      await expectLater(
        lists.answer('other', lines: const []),
        throwsA(isA<SupplierOrderException>()),
      );
      await write({'salt': 2}, supplier: 'verma', papers: const []);
      final draft = (await all()).firstWhere((o) => o.vendorId == 'verma');
      await expectLater(
        lists.answer(draft.id, lines: const []),
        throwsA(isA<SupplierOrderException>()),
      );
    });
  });
}
