import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/size_kinds.dart';

final _day = DateTime(2026);
var _made = 0;

List<ProductModel> _goods(int many, String size, {String on = 'snacks'}) => [
  for (var i = 0; i < many; i++)
    ProductModel(
      id: 'p${_made++}',
      name: 'Thing ${_made}',
      categoryId: on,
      categoryName: on,
      size: size,
      quantity: 1,
      createdAt: _day,
      updatedAt: _day,
      createdBy: '',
      createdByName: '',
      updatedBy: '',
      updatedByName: '',
    ),
];

void main() {
  final categories = [
    for (final name in ['Snacks', 'Drinks'])
      CategoryModel(id: name.toLowerCase(), name: name, createdAt: _day),
  ];

  test('kinds that were written down as sizes are found', () {
    final found = SizeKinds.of(categories, [
      ..._goods(4, 'Namkeen'),
      ..._goods(3, 'Biscuits'),
      ..._goods(5, 'Tea & coffee', on: 'drinks'),
      ..._goods(1, '500 g'),
      ..._goods(20, ''),
    ])!;
    expect(
      [for (final k in found.kinds) (k.name, k.on, k.goods.length)],
      [
        ('Biscuits', 'snacks', 3),
        ('Namkeen', 'snacks', 4),
        ('Tea & coffee', 'drinks', 5),
      ],
    );
    expect(found.goods, 12);
  });

  test('a shop with real sizes is not asked', () {
    for (final sizes in [
      ['S', 'M', 'L', 'XL', 'Free size'],
      ['500 g', '1 kg', '250ml', 'Small', 'Family pack'],
      ['Red', 'Blue', 'Dark green', 'Black'],
      ['Cotton', 'Silk', 'Men', 'Women'],
    ]) {
      final products = [for (final size in sizes) ..._goods(3, size)];
      expect(SizeKinds.of(categories, products), isNull, reason: '$sizes');
    }
  });

  test('a few kinds among many sizes are left alone', () {
    expect(
      SizeKinds.of(categories, [
        ..._goods(3, 'Namkeen'),
        ..._goods(2, 'Biscuits'),
        ..._goods(9, '500 g'),
      ]),
      isNull,
    );
  });

  test('a kind that stands on two shelves stays as it is', () {
    final found = SizeKinds.of(categories, [
      ..._goods(4, 'Namkeen'),
      ..._goods(4, 'Biscuits'),
      ..._goods(3, 'Imported'),
      ..._goods(3, 'Imported', on: 'drinks'),
    ])!;
    expect([for (final k in found.kinds) k.name], ['Biscuits', 'Namkeen']);
  });

  test('a shelf that is there already is not made twice', () {
    final found = SizeKinds.of(
      [
        ...categories,
        CategoryModel(id: 'b', name: 'BISCUITS', createdAt: _day),
      ],
      [
        ..._goods(4, 'Namkeen'),
        ..._goods(4, 'Biscuits'),
        ..._goods(4, 'Chocolate'),
      ],
    )!;
    expect([for (final k in found.kinds) k.name], ['Chocolate', 'Namkeen']);
  });

  test('goods without a category make shelves of their own', () {
    final found = SizeKinds.of(categories, [
      ..._goods(4, 'Namkeen', on: ''),
      ..._goods(4, 'Chocolate', on: 'deleted'),
    ])!;
    expect({for (final k in found.kinds) k.on}, {''});
  });
}
