import 'package:flutter/material.dart';
import '../models/product_model.dart';
import '../utils/product_search.dart';
import 'product_visuals.dart';
import 'searchable_picker.dart';

/// Centralized product picker that opens a [showSearchablePicker] sheet.
/// Returns the selected [ProductModel], or null if dismissed.
///
/// [note] may say something about a product in front of its other words.
Future<ProductModel?> showProductPicker({
  required BuildContext context,
  required List<ProductModel> products,
  String? selectedProductId,
  String title = 'Choose a product',
  String Function(ProductModel product)? note,
}) async {
  PickerItem line(ProductModel p) => PickerItem(
    value: p.id,
    label: p.name,
    subtitle: [
      if (note?.call(p) case final words? when words.isNotEmpty) words,
      if (p.categoryName.isNotEmpty) p.categoryName,
      p.formatQuantity(p.quantity),
      if (p.company.isNotEmpty) p.company,
    ].join(' · '),
    leading: ProductAvatar.of(p, size: 40),
  );
  final selectedId = await showSearchablePicker(
    context: context,
    title: title,
    selectedValue: selectedProductId,
    searchHint: 'Name, brand or barcode',
    items: [for (final p in products) line(p)],
    // As everywhere else in the app. It looked for the letters in one piece, so
    // "maggi 70" did not find Maggi Noodles 70g, and a barcode found nothing.
    find: (words) => [
      for (final p in rankedProductsByBarcodeOrName(products, words)) line(p),
    ],
  );
  if (selectedId == null) return null;
  return products.where((p) => p.id == selectedId).firstOrNull;
}
