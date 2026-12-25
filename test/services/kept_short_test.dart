import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart'
    show kUnassignedHoldLocation;
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/services/count_sheet.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/stock_count_service.dart';
import 'package:stock_management/utils/kept_words.dart';
import 'package:stock_management/utils/stock_places.dart';

import '../helpers/exact_firestore.dart';

/// A count that is lower than what is kept aside there. It said "Only 0 pcs are
/// free there", which has nothing to do with counting.
void main() {
  final day = DateTime(2026, 12, 25, 10);
  StockHoldModel kept(
    String id,
    String name,
    int many, {
    String place = 'Shop',
    StockHoldSourceType type = StockHoldSourceType.slip,
    DateTime? until,
  }) => StockHoldModel(
    id: '$id-0',
    productId: 'tea',
    productName: 'Tea',
    location: place,
    quantity: many,
    sourceType: type,
    sourceId: id,
    customerName: name,
    createdAt: day,
    updatedAt: day,
    expiresAt: until,
  );

  group('what is said', () {
    KeptShortException? after(
      Map<String, int> before,
      Map<String, int> next,
      Map<String, int> kept,
    ) => KeptShortException.after(before, next, kept, unit: 'pcs');

    test('only when fewer would be left than are kept', () {
      expect(after({'Shop': 5}, {'Shop': 3}, {'Shop': 3}), isNull);
      expect(after({'Shop': 5}, {'Shop': 9}, {'Shop': 7}), isNull);
      expect(after({'Shop': 2}, {'Shop': 2}, {'Shop': 3}), isNull);
      final short = after({'Shop': 5}, {'Shop': 2}, {'Shop': 3})!;
      expect((short.place, short.kept, short.left), ('Shop', 3, 2));
    });

    test('what is kept without a place counts wherever it lies', () {
      final kept = {kUnassignedHoldLocation: 4};
      expect(
        after({'Shop': 3, 'Back': 3}, {'Shop': 1, 'Back': 3}, kept),
        isNull,
      );
      final short = after({'Shop': 3, 'Back': 3}, {'Back': 3}, kept)!;
      expect((short.place, short.kept, short.left), ('', 4, 3));
    });

    test('what was promised on the road and came in is kept too', () {
      final short = after(
        {'Shop': 5, roadPlace: 1},
        {'Shop': 2, roadPlace: 1},
        {roadPlace: 4},
      )!;
      expect((short.kept, short.left), (3, 2));
    });

    test('names who it is for, and what to do', () {
      const short = KeptShortException(
        place: 'Shop',
        kept: 3,
        left: 2,
        unit: 'pcs',
      );
      expect(
        short.message,
        '3 pcs are kept aside for somebody in Shop. If only 2 are there, take 1 off '
        'the slip first.',
      );
      String of(List<StockHoldModel> holds) =>
          short.wordsFor(keptForOf(holds, 'tea', place: 'Shop'));
      expect(
        of([kept('a', 'Sharma ji', 3)]),
        '3 pcs are kept aside for Sharma ji in Shop. If only 2 are there, take 1 off '
        'the slip first.',
      );
      expect(
        of([
          kept('a', 'Gupta ji', 1),
          kept('b', 'Sharma ji', 2, until: day),
          // Kept somewhere else, so it is not about these.
          kept('c', 'Meena', 9, place: 'Back'),
        ]),
        '3 pcs are kept aside in Shop: 2 for Sharma ji, 1 for Gupta ji. If only 2 are '
        'there, take 1 off a slip first.',
      );
      expect(
        of([kept('so1', '', 3, type: StockHoldSourceType.salesOrder)]),
        '3 pcs are kept aside for an order in Shop. If only 2 are there, take 1 off '
        'the order first.',
      );
    });

    test('when nothing is there at all', () {
      const one = KeptShortException(place: '', kept: 1, left: 0, unit: 'pcs');
      expect(
        one.wordsFor([(name: 'Sharma ji', many: 1, isOrder: false)]),
        '1 pcs is kept aside for Sharma ji. If none is there, take it off the slip '
        'first.',
      );
      const two = KeptShortException(place: '', kept: 4, left: 1, unit: 'pcs');
      expect(two.message, contains('If only 1 is there, take 3 off the slip'));
    });
  });

  group('saving a count', () {
    late ExactFirestore db;
    late DocumentReference<Map<String, dynamic>> company;
    Future<Map<String, dynamic>> tea() async =>
        (await company.collection('products').doc('tea').get()).data()!;

    setUp(() async {
      db = ExactFirestore();
      company = db.collection('companies').doc('c1');
      await company.collection('products').doc('tea').set({
        'name': 'Tea',
        'baseUnit': 'pcs',
        'quantity': 5,
        'locationQuantities': {'Shop': 5},
        'heldQuantity': 3,
        'heldLocationQuantities': {'Shop': 3},
      });
    });

    Future<void> count(int many) =>
        DatabaseService.on(db, companyId: 'c1').recordAdjustment(
          productId: 'tea',
          productName: 'Tea',
          countedQuantity: many,
          location: 'Shop',
          userId: 'u1',
          userName: 'Ravi',
        );

    test('one product: down to what is kept, and not below it', () async {
      await expectLater(
        count(2),
        throwsA(
          isA<KeptShortException>()
              .having((e) => e.kept, 'kept', 3)
              .having((e) => e.left, 'left', 2),
        ),
      );
      expect((await tea())['quantity'], 5);
      expect((await company.collection('transactions').get()).docs, isEmpty);
      await count(3);
      expect((await tea())['locationQuantities'], {'Shop': 3});
    });

    test('a whole shelf: the line that stops says for whom', () async {
      final service = StockCountService(companyId: 'c1', firestore: db);
      final take = StockTakeModel(
        id: 'count',
        name: 'Front shelf',
        status: StockTakeStatus.inProgress,
        locationFilter: 'Shop',
        startedAt: DateTime.now(),
        items: [
          StockTakeItem(productId: 'tea', productName: 'Tea', expectedQty: 5),
        ],
      );
      await company.collection('stockTakes').doc('count').set(take.toMap());
      final sheet = CountSheet(take, by: 'Ravi', usualPlace: 'Shop')
        ..write('tea', 2);
      final outcome = await service.finish(
        sheet.take,
        mine: sheet.unsent,
        usualPlace: 'Shop',
        userId: 'u1',
        userName: 'Ravi',
        keptFor: (id, place) =>
            keptForOf([kept('a', 'Sharma ji', 3)], id, place: place),
      );
      expect(
        outcome.stuck.single.$2,
        '3 pcs are kept aside for Sharma ji in Shop. If only 2 are there, take 1 off '
        'the slip first.',
      );
      expect((await tea())['quantity'], 5);
    });
  });
}
