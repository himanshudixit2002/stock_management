import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/commission_plan_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/unit_conversion_rule.dart';
import 'package:stock_management/screens/dashboard/widgets/shelf_scene.dart';
import 'package:stock_management/screens/pos/pos_catalog.dart';
import 'package:stock_management/services/unit_conversion_planner.dart';
import 'package:stock_management/utils/category_tree.dart';
import 'package:stock_management/utils/product_search.dart';

final _day = DateTime(2026);

CategoryModel _shelf(String id, {String on = ''}) =>
    CategoryModel(id: id, name: id, parentId: on, createdAt: _day);

ProductModel _good(String name, String on, {int left = 1}) => ProductModel(
  id: name,
  name: name,
  categoryId: on,
  categoryName: on,
  quantity: left,
  createdAt: _day,
  updatedAt: _day,
  createdBy: '',
  createdByName: '',
  updatedBy: '',
  updatedByName: '',
);

void main() {
  final shelves = [
    _shelf('Soap'),
    _shelf('Biscuits'),
    _shelf('Salty', on: 'Biscuits'),
    _shelf('Cream', on: 'Biscuits'),
  ];
  setUp(() => CategoryTree.now = CategoryTree(shelves));
  tearDown(() => CategoryTree.now = CategoryTree(const []));

  group('the tree', () {
    test('small ones stand behind their big one', () {
      expect(
        [for (final c in CategoryTree.now.inOrder) c.name],
        ['Biscuits', 'Cream', 'Salty', 'Soap'],
      );
      expect(CategoryTree.now.within('Biscuits'), {
        'Biscuits',
        'Cream',
        'Salty',
      });
      expect(CategoryTree.now.within('Cream'), {'Cream'});
      expect(CategoryTree.now.bigIdOf('Salty'), 'Biscuits');
      expect(CategoryTree.now.bigIdOf('unknown'), 'unknown');
    });

    test('a small one whose big one was deleted is big again', () {
      final tree = CategoryTree([_shelf('Cream', on: 'gone')]);
      expect(tree.isSmall('Cream'), isFalse);
      expect(tree.inOrder, hasLength(1));
    });

    test('never three levels, and no circle', () {
      final three = CategoryTree([
        _shelf('Food'),
        _shelf('Biscuits', on: 'Food'),
        _shelf('Cream', on: 'Biscuits'),
      ]);
      expect(three.bigIdOf('Cream'), 'Food');
      expect(three.inOrder, hasLength(3));
      final circle = CategoryTree([
        _shelf('a', on: 'b'),
        _shelf('b', on: 'a'),
        _shelf('self', on: 'self'),
      ]);
      expect(circle.isSmall('self'), isFalse);
      expect(circle.within('a'), contains('a'));
    });

    test('an app from before keeps the field it does not know', () {
      final map = _shelf('Cream', on: 'Biscuits').toMap();
      expect(map['parentId'], 'Biscuits');
      expect(_shelf('Soap').toMap().containsKey('parentId'), isFalse);
      expect(CategoryModel.fromMap(map, 'x').parentId, 'Biscuits');
      expect(CategoryModel.fromMap({'name': 'Old'}, 'x').parentId, '');
    });
  });

  group('counts into the big one', () {
    final goods = [
      _good('Oreo', 'Cream', left: 10),
      _good('Monaco', 'Salty', left: 5),
      _good('Marie', 'Biscuits', left: 3),
      _good('Lux', 'Soap', left: 4),
    ];

    test('on the piles of the dashboard', () {
      final piles = ShelfPile.sorted(goods);
      expect(
        [for (final p in piles) (p.name, p.pieces, p.categoryId)],
        [('Biscuits', 18, 'Biscuits'), ('Soap', 4, 'Soap')],
      );
    });

    test('in every report that adds up by category', () {
      expect({for (final p in goods) p.kindLabel}, {'Biscuits', 'Soap'});
    });

    test('at the counter, and in what is typed there', () {
      final catalog = PosCatalog(products: goods);
      final biscuits = catalog.sections.firstWhere(
        (s) => s.label == 'Biscuits',
      );
      expect(catalog.inSection(biscuits.id), hasLength(3));
      expect(catalog.sections.where((s) => s.label == 'Cream'), isEmpty);
      expect(
        [for (final p in catalog.search('biscuits')) p.name],
        ['Marie', 'Monaco', 'Oreo'],
      );
    });

    test('in the search of the products', () {
      expect({
        for (final p in rankedProductsByBarcodeOrName(goods, 'biscuits'))
          p.name,
      }, containsAll(['Oreo', 'Monaco', 'Marie']));
    });

    test('a count of one shelf holds its small ones', () {
      expect([
        for (final p in goods)
          if (p.isInCategory('Biscuits')) p.name,
      ], hasLength(3));
      expect(
        [
          for (final p in goods)
            if (p.isInCategory('Cream')) p.name,
        ],
        ['Oreo'],
      );
    });
  });

  group('what holds for the big one', () {
    test('a unit rule, unless the small one has its own', () {
      const rule = UnitConversionRule(
        id: '1',
        categoryId: 'Biscuits',
        packUnit: 'box',
        unitsPerPack: 24,
        baseUnit: 'pcs',
      );
      const own = UnitConversionRule(
        id: '2',
        categoryId: 'Cream',
        packUnit: 'box',
        unitsPerPack: 12,
        baseUnit: 'pcs',
      );
      String? forGood(ProductModel p, List<UnitConversionRule> rules) =>
          resolveUnitConversionFor(rules, p)?.id;
      expect(forGood(_good('Oreo', 'Cream'), [rule]), '1');
      expect(forGood(_good('Oreo', 'Cream'), [rule, own]), '2');
      expect(forGood(_good('Marie', 'Biscuits'), [rule, own]), '1');
      expect(forGood(_good('Lux', 'Soap'), [rule, own]), isNull);
      // Says more about the product than the category alone.
      const maker = UnitConversionRule(
        id: '3',
        categoryId: 'Biscuits',
        company: 'Parle',
        packUnit: 'box',
        unitsPerPack: 6,
        baseUnit: 'pcs',
      );
      expect(
        resolveUnitConversion(
          [rule, own, maker],
          categoryId: 'Cream',
          company: 'Parle',
          size: '',
        )?.id,
        '3',
      );
    });

    test('a commission, unless the small one has its own', () {
      final plan = CommissionPlanModel(
        id: 'p',
        name: 'Raju',
        defaultPercent: 1,
        createdAt: _day,
        updatedAt: _day,
        categoryRates: const [
          CommissionRate(categoryId: 'Biscuits', percent: 3),
          CommissionRate(categoryId: 'Salty', percent: 5),
        ],
      );
      expect(plan.percentFor('Cream'), 3);
      expect(plan.percentFor('Salty'), 5);
      expect(plan.percentFor('Soap'), 1);
    });
  });
}
