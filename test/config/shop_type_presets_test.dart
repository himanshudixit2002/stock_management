import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/shop_type_presets.dart';

void main() {
  test('keeps the ids older workspaces have saved', () {
    // Stored as settings.shopType, so renaming one loses it.
    final ids = kShopTypePresets.map((p) => p.id);
    expect(
      ids,
      containsAll(['kirana', 'pharmacy', 'hardware', 'general_retail']),
    );
    expect(ids.toSet(), hasLength(kShopTypePresets.length));
  });

  test('every need a preset names is real, and none is asked twice', () {
    for (final preset in kShopTypePresets) {
      for (final id in [...preset.needs, ...preset.ask]) {
        expect(BusinessNeeds.byId(id), isNotNull, reason: '${preset.id}: $id');
      }
      expect(
        preset.needs.toSet().intersection(preset.ask.toSet()),
        isEmpty,
        reason: preset.id,
      );
    }
  });

  test('each preset seeds categories, units, and a default location', () {
    for (final preset in kShopTypePresets) {
      expect(preset.categories, isNotEmpty, reason: preset.id);
      expect(preset.units, isNotEmpty, reason: preset.id);
      expect(preset.defaultLocation, isNotEmpty, reason: preset.id);
    }
  });

  test('unknown or missing shopType ids stay compatible with older docs', () {
    expect(shopTypePresetById(null), isNull);
    expect(shopTypePresetById(''), isNull);
    expect(shopTypePresetById('legacy-wholesale'), isNull);
    expect(shopTypePresetById('kirana')?.label, 'Kirana / Grocery');
  });
}
