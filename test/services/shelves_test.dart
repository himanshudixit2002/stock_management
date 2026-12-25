import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/shelves.dart';

final _day = DateTime(2026);

CategoryModel _shelf(String name) =>
    CategoryModel(id: name.toLowerCase(), name: name, createdAt: _day);

ProductModel _good(String name, {String on = '', String by = ''}) =>
    ProductModel(
      id: name,
      name: name,
      categoryId: on,
      categoryName: on,
      company: by,
      quantity: 5,
      createdAt: _day,
      updatedAt: _day,
      createdBy: '',
      createdByName: '',
      updatedBy: '',
      updatedByName: '',
    );

void main() {
  List<String> names(Iterable<ProductModel> goods) => [
    for (final p in goods) p.name,
  ];

  group('by category', () {
    test('every product stands somewhere, or on no shelf', () {
      final wall = Shelves.byCategory(
        [_shelf('Soap'), _shelf('biscuits'), _shelf('Dairy')],
        [
          _good('Lux', on: 'soap'),
          _good('Oreo', on: 'biscuits'),
          _good('Parle-G', on: 'biscuits'),
          _good('Loose thing'),
          _good('Lost thing', on: 'deleted'),
        ],
        sells: (p) => p.name == 'Parle-G' ? 9 : 0,
      );
      expect(wall.all.map((s) => s.name), ['biscuits', 'Dairy', 'Soap']);
      expect(wall.full.map((s) => s.name), ['biscuits', 'Soap']);
      expect(wall.empty.map((s) => s.name), ['Dairy']);
      expect(names(wall['biscuits']!.goods), ['Parle-G', 'Oreo']);
      expect(names(wall.loose), ['Loose thing', 'Lost thing']);
    });

    test('loose goods are shown where they could go', () {
      final wall = Shelves.byCategory(
        [_shelf('Biscuits & namkeen'), _shelf('Soap')],
        [
          _good('Parle-G 70g'),
          _good('Oreo 120g'),
          _good('Lux Soap'),
          _good('PVC Pipe 1 inch'),
          _good('Brass Tap'),
          _good('Claw Hammer'),
          _good('Something nobody knows'),
        ],
      );
      expect(
        [for (final i in wall.ideas) (i.name, i.shelf == null, i.goods.length)],
        [
          ('Biscuits & namkeen', false, 2),
          // A shelf this shop does not have yet, and one hammer makes none.
          ('Pipes & taps', true, 2),
          ('Soap', false, 1),
        ],
      );
    });

    test('goods on General are looked at too', () {
      final wall = Shelves.byCategory(
        [_shelf('General'), _shelf('Soap')],
        [_good('Lux Soap', on: 'general'), _good('A thing', on: 'general')],
      );
      expect(wall.ideas.single.name, 'Soap');
      expect(names(wall.ideas.single.goods), ['Lux Soap']);
      expect(wall.loose, isEmpty);
    });

    test("the shop's own way wins over the usual one", () {
      final wall = Shelves.byCategory(
        [_shelf('Biscuits'), _shelf('Kids')],
        [
          for (var i = 0; i < 3; i++) _good('Oreo ${i}00g', on: 'kids'),
          _good('Oreo Mini'),
        ],
      );
      expect(wall.ideas.single.name, 'Kids');
    });

    test('shelves that look the same, the fuller one first', () {
      final wall = Shelves.byCategory(
        [_shelf('Biscuit'), _shelf('Biscuits'), _shelf('Chai'), _shelf('Tea')],
        [_good('Oreo', on: 'biscuits'), _good('Red Label', on: 'tea')],
      );
      expect(
        [for (final (a, b) in wall.twins) (a.name, b.name)],
        [('Biscuits', 'Biscuit'), ('Tea', 'Chai')],
      );
    });
  });

  group('by company', () {
    test('a name that only stands on products is a shelf as well', () {
      final wall = Shelves.byCompany(
        ['Tata', 'Parle'],
        [_good('Salt', by: 'Tata'), _good('Oreo', by: 'Cadbury'), _good('X')],
      );
      expect(wall.all.map((s) => s.name), ['Cadbury', 'Parle', 'Tata']);
      expect(names(wall.loose), ['X']);
    });

    test('the maker is often in the name', () {
      final wall = Shelves.byCompany(
        ['Tata', 'Tata Tea', 'Parle', 'ITC'],
        [
          _good('Tata Salt 1kg'),
          _good('Tata Tea Gold'),
          _good('Parle-G 70g'),
          _good('Switch 6A'),
        ],
      );
      expect(
        {for (final i in wall.ideas) i.name: names(i.goods)},
        {
          'Parle': ['Parle-G 70g'],
          'Tata': ['Tata Salt 1kg'],
          'Tata Tea': ['Tata Tea Gold'],
        },
      );
    });

    test('three ways to write one maker', () {
      final wall = Shelves.byCompany(
        ['Tata', 'Britannia'],
        [_good('a', by: 'TATA'), _good('b', by: 'Brittania')],
      );
      expect(wall.twins, hasLength(2));
    });
  });

  test('a shop with 700 products is seen at once', () {
    final shelves = [for (var i = 0; i < 40; i++) _shelf('Shelf number $i')];
    final watch = Stopwatch()..start();
    final wall = Shelves.byCategory(shelves, [
      for (var i = 0; i < 700; i++)
        _good('Thing ${i % 90} of kind ${i % 7}', on: 'shelf number ${i % 50}'),
    ]);
    expect(wall.ideas, isNotNull);
    expect(wall.twins, isEmpty);
    expect(watch.elapsedMilliseconds, lessThan(1500));
  });
}
