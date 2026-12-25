import '../config/shop_type_presets.dart';
import '../models/product_model.dart';
import '../providers/settings_provider.dart';

/// The place a page starts with: where this phone stands, else the shop's main
/// place, else its only one. In a shop that has named none, where its goods lie
/// already, or the usual one for its kind.
///
/// Every page asks here. Each used to take the first name of the list, which the
/// alphabet had put there, and "Main" when the list was empty.
String defaultStockLocation(SettingsProvider settings) =>
    _known(settings.startPlace, settings);

/// The shop's main place, wherever this phone stands: for goods that have no
/// place yet, and for those that come back and nobody knows where from.
String mainStockLocation(SettingsProvider settings) =>
    _known(settings.likelyMainPlace, settings);

String _known(String place, SettingsProvider settings) => place.isNotEmpty
    ? place
    : shopTypePresetById(settings.shopType)?.defaultLocation ?? 'Shop';

/// The one place this shop has, or the one this phone was said to stand in.
/// Null when there is a choice to make.
///
/// Most small shops have a single place, and every stock form still made them
/// open a list of one and pick it.
String? onlyPlace(SettingsProvider settings, [ProductModel? product]) {
  final places = {...settings.locations, ...?product?.shelves.keys};
  if (places.length == 1) return places.first;
  final here = settings.phonePlace;
  return here.isEmpty ? null : here;
}
