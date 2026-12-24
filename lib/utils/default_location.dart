import '../config/shop_type_presets.dart';
import '../providers/settings_provider.dart';

/// Where stock goes when nobody has said where: the first place in Settings,
/// then the usual one for this kind of shop.
String defaultStockLocation(SettingsProvider settings) =>
    settings.locations.firstOrNull ??
    shopTypePresetById(settings.shopType)?.defaultLocation ??
    'Shop';
