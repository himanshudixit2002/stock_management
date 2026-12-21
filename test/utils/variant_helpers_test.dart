import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/utils/variant_helpers.dart';

void main() {
  group('VariantHelpers', () {
    test('generates deduplicated cartesian combinations', () {
      final combos = VariantHelpers.generateCombinations({
        'Size': ['S', 'M', 'S', ' '],
        'Color': ['Red', 'Blue'],
      });
      expect(combos, hasLength(4));
      expect(combos.first, {'Size': 'S', 'Color': 'Red'});
      expect(combos.last, {'Size': 'M', 'Color': 'Blue'});
    });

    test('formats variant SKU name and label', () {
      expect(
        VariantHelpers.variantSkuName('T-Shirt', {'Size': 'L', 'Color': 'Black'}),
        'T-Shirt - L / Black',
      );
      expect(
        VariantHelpers.variantLabel({'Size': 'L', 'Color': 'Black'}),
        'Size: L · Color: Black',
      );
    });

    test('groups products by itemGroupId and skips ungrouped items', () {
      final now = DateTime(2026, 4, 1);
      ProductModel mk(String id, String group) => ProductModel(
        id: id,
        name: id,
        categoryId: 'cat1',
        quantity: 0,
        itemGroupId: group,
        createdAt: now,
        updatedAt: now,
      );
      final grouped = VariantHelpers.groupByItemGroup([
        mk('p1', 'g1'),
        mk('p2', 'g1'),
        mk('p3', ''),
      ]);
      expect(grouped.keys.toList(), ['g1']);
      expect(grouped['g1'], hasLength(2));
    });
  });
}
