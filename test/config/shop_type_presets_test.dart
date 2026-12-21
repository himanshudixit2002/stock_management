import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_type_presets.dart';

void main() {
  test('offers the four Day-1 shop types', () {
    expect(
      kShopTypePresets.map((p) => p.label).toList(),
      [
        'Kirana / Grocery',
        'Pharmacy / Medical',
        'Hardware / Spare Parts',
        'General Retail',
      ],
    );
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
