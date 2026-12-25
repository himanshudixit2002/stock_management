import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/utils/category_tree.dart';
import 'package:stock_management/utils/racks.dart';

final _day = DateTime(2026);

ProductModel _good({String on = '', Map<String, String> racks = const {}}) =>
    ProductModel(
      id: 'p',
      name: 'p',
      categoryId: on,
      quantity: 1,
      racks: racks,
      createdAt: _day,
      updatedAt: _day,
    );

void main() {
  tearDown(() => CategoryTree.now = CategoryTree(const []));

  test('said once for a shelf, it holds for all that stands on it', () {
    CategoryTree.now = CategoryTree([
      CategoryModel(
        id: 'biscuits',
        name: 'Biscuits',
        racks: const {'Shop': 'A3', 'Godown': 'B1'},
        createdAt: _day,
      ),
      CategoryModel(
        id: 'cream',
        name: 'Cream',
        parentId: 'biscuits',
        racks: const {'Shop': 'A4'},
        createdAt: _day,
      ),
    ]);
    expect(_good(on: 'biscuits').rackAt('Shop'), 'A3');
    expect(_good(on: 'cream').rackAt('Shop'), 'A4');
    expect(_good(on: 'cream').rackAt('Godown'), 'B1');
    expect(_good(on: 'biscuits').rackAt('Home'), '');
    expect(
      _good(
        on: 'biscuits',
        racks: const {'Shop': 'Behind the counter'},
      ).rackAt('Shop'),
      'Behind the counter',
    );
    expect(_good().rackAt('Shop'), '');
  });

  test('an edit of the product leaves its rack alone', () {
    final p = _good(racks: const {'Shop. No 2': 'A3'});
    expect(p.toMap()['racks'], {'Shop. No 2': 'A3'});
    expect(p.toEditableMap().containsKey('racks'), isFalse);
    expect(ProductModel.fromMap(p.toMap(), 'p').racks, p.racks);
    expect(_good().toMap().containsKey('racks'), isFalse);
    expect(racksFrom({'Shop': ' A3 ', 'Godown': '', 'x': null}), {
      'Shop': 'A3',
    });
    expect(racksFrom('A3'), isEmpty);
  });

  test('what is typed is written as on the drawing', () {
    for (final (said, kept) in const [
      ('a3', 'A3'),
      ('A 3', 'A3'),
      ('a-12', 'A12'),
      ('  behind   the counter ', 'behind the counter'),
      ('3', '3'),
    ]) {
      expect(rackAsWritten(said), kept, reason: said);
    }
    expect(rackSaid('A3'), 'Rack A3');
    expect(rackSaid('Behind the counter'), 'Behind the counter');
    expect(rackSaid(''), '');
    expect(placeAndRack('Shop', 'A3'), 'Shop, rack A3');
    expect(placeAndRack('Shop', 'Cold room'), 'Shop, cold room');
    expect(placeAndRack('Shop', ''), 'Shop');
  });

  test('a list is walked once', () {
    expect(
      inWalkingOrder([
        ('no rack', ''),
        ('b', 'B1'),
        ('words', 'Cold room'),
        ('a high', 'A10'),
        ('a low', 'A2'),
        ('also low', 'A2'),
        ('far', 'AA1'),
      ], (t) => t.$2).map((t) => t.$1),
      ['a low', 'also low', 'a high', 'b', 'far', 'words', 'no rack'],
    );
  });
}
