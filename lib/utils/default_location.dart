import '../config/shop_type_presets.dart';
import '../models/product_model.dart';
import '../providers/settings_provider.dart';

/// Where stock goes when nobody has said where: the first place in Settings,
/// then the usual one for this kind of shop.
String defaultStockLocation(SettingsProvider settings) =>
    settings.locations.firstOrNull ??
    shopTypePresetById(settings.shopType)?.defaultLocation ??
    'Shop';

/// The one place this shop has, or null when there is a choice to make.
///
/// Most small shops have a single place, and every stock form still made them
/// open a list of one and pick it.
String? onlyPlace(SettingsProvider settings, [ProductModel? product]) {
  final places = {
    ...settings.locations,
    for (final e in (product?.locationQuantities ?? const {}).entries)
      if (e.value > 0) e.key,
  };
  return places.length == 1 ? places.first : null;
}
