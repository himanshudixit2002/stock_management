import 'dart:async';

import '../../config/shop_type_presets.dart';
import '../../models/product_model.dart';
import '../../models/shop_scan_item.dart';
import '../../models/user_model.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../unit_conversion_planner.dart';

/// How a save ended.
class ShopScanSaveResult {
  const ShopScanSaveResult({this.error, this.offline = false});

  /// In words for the owner, or null when everything was saved.
  final String? error;

  /// It stopped for want of a connection.
  final bool offline;

  bool get isComplete => error == null && !offline;
}

/// Puts the products the owner confirmed into the catalogue.
///
/// One at a time, telling the caller after each, so that a save cut short by a
/// dropped connection can carry on later without listing anything twice.
class ShopScanSaver {
  ShopScanSaver({
    required this.products,
    required this.categories,
    required this.settings,
    required this.stock,
    required this.user,
  });

  final ProductProvider products;
  final CategoryProvider categories;
  final SettingsProvider settings;
  final StockProvider stock;
  final UserModel? user;

  /// Offline, a write waits for a connection instead of failing.
  static const Duration patience = Duration(seconds: 20);

  static const _otherCategory = 'General';

  /// Where the stock goes when the shop has not named its places.
  String get defaultLocation =>
      settings.locations.firstOrNull ??
      shopTypePresetById(settings.shopType)?.defaultLocation ??
      'Shop';

  Future<ShopScanSaveResult> save(
    List<ShopScanItem> items, {
    required String location,
    bool useGst = false,
    required void Function(ShopScanItem saved) onSaved,
  }) async {
    final place = location.trim().isEmpty ? defaultLocation : location.trim();
    final fresh = items.where((i) => !i.isExisting).toList();

    final Map<String, String> ids;
    try {
      ids = await _categoryIds(fresh).timeout(patience);
    } on TimeoutException {
      return const ShopScanSaveResult(offline: true);
    }
    // So they can be picked from a list next time. The products carry their
    // own brand and size either way, so this failing loses nothing.
    unawaited(
      settings.addCompaniesFromImport([
        for (final i in fresh)
          if (i.brand.isNotEmpty) i.brand,
      ]),
    );
    unawaited(
      settings.addSizesFromImport([
        for (final i in fresh)
          if (i.size.isNotEmpty) i.size,
      ]),
    );

    for (final item in items) {
      final bool saved;
      try {
        saved =
            await (item.isExisting
                    ? _addStock(item, place)
                    : _add(item, place, ids, useGst))
                .timeout(patience);
      } on TimeoutException {
        // This one is queued on the device and will go through by itself once
        // there is a connection. Asking for it again would list it twice.
        onSaved(item);
        return const ShopScanSaveResult(offline: true);
      }
      if (!saved) {
        return ShopScanSaveResult(
          error:
              (item.isExisting ? stock.errorMessage : products.errorMessage) ??
              categories.errorMessage ??
              '',
        );
      }
      onSaved(item);
    }
    return const ShopScanSaveResult();
  }

  static String _categoryOf(ShopScanItem item) =>
      item.category.trim().isEmpty ? _otherCategory : item.category.trim();

  /// Ids by lower-case name, creating the categories that are missing.
  Future<Map<String, String>> _categoryIds(List<ShopScanItem> items) async {
    final ids = {
      for (final c in categories.categories) c.name.trim().toLowerCase(): c.id,
    };
    for (final item in items) {
      final name = _categoryOf(item);
      if (ids.containsKey(name.toLowerCase())) continue;
      final made = await categories.addCategory(
        name,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
      );
      if (made != null) ids[name.toLowerCase()] = made.id;
    }
    return ids;
  }

  Future<bool> _add(
    ShopScanItem item,
    String location,
    Map<String, String> categoryIds,
    bool useGst,
  ) async {
    final category = _categoryOf(item);
    final categoryId = categoryIds[category.toLowerCase()];
    if (categoryId == null) return false;
    final now = DateTime.now();
    final count = item.stock?.value ?? 0;
    return products.addProduct(
      withRulePack(
        ProductModel(
          id: '',
          name: item.title,
          categoryId: categoryId,
          categoryName: category,
          company: item.brand,
          size: item.size,
          quantity: count,
          unit: item.unit,
          baseUnit: item.unit,
          locationQuantities: count > 0 ? {location: count} : const {},
          costPrice: item.cost?.value ?? 0,
          sellingPrice: item.price?.value ?? 0,
          barcode: item.barcode,
          hsnCode: useGst ? item.gst?.hsn ?? '' : '',
          taxRate: useGst ? item.gst?.rate : null,
          createdAt: now,
          updatedAt: now,
          createdBy: user?.uid ?? '',
          createdByName: user?.name ?? '',
          updatedBy: user?.uid ?? '',
          updatedByName: user?.name ?? '',
        ),
        settings.unitConversions,
      ),
    );
  }

  Future<bool> _addStock(ShopScanItem item, String location) async {
    final count = item.stock?.value ?? 0;
    if (count <= 0) return true;
    return stock.addStock(
      productId: item.existingId,
      productName: item.title,
      quantity: count,
      location: location,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      reason: 'Shop scan',
    );
  }
}
