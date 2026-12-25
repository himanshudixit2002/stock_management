import '../models/product_model.dart';

/// Pure helpers for item groups and attribute-matrix product variants.
class VariantHelpers {
  VariantHelpers._();

  /// Cartesian product of attribute axes, e.g.
  /// `{'Size': ['S', 'M'], 'Color': ['Red', 'Blue']}` -> 4 attribute maps.
  static List<Map<String, String>> generateCombinations(
    Map<String, List<String>> axes,
  ) {
    final cleaned = <String, List<String>>{};
    for (final entry in axes.entries) {
      final key = entry.key.trim();
      final vals = entry.value
          .map((v) => v.trim())
          .where((v) => v.isNotEmpty)
          .toSet()
          .toList();
      if (key.isNotEmpty && vals.isNotEmpty) {
        cleaned[key] = vals;
      }
    }
    if (cleaned.isEmpty) return const [];

    var combos = <Map<String, String>>[{}];
    for (final entry in cleaned.entries) {
      final next = <Map<String, String>>[];
      for (final existing in combos) {
        for (final val in entry.value) {
          next.add({...existing, entry.key: val});
        }
      }
      combos = next;
    }
    return combos;
  }

  static String variantLabel(Map<String, String> attributes) {
    if (attributes.isEmpty) return '';
    return attributes.entries.map((e) => '${e.key}: ${e.value}').join(' · ');
  }

  static String variantSkuName(
    String baseName,
    Map<String, String> attributes,
  ) {
    final vals = attributes.values
        .where((v) => v.trim().isNotEmpty)
        .join(' / ');
    return vals.isEmpty ? baseName.trim() : '${baseName.trim()} - $vals';
  }

  static Map<String, List<ProductModel>> groupByItemGroup(
    List<ProductModel> products,
  ) {
    final groups = <String, List<ProductModel>>{};
    for (final p in products) {
      if (p.itemGroupId.isEmpty) continue;
      groups.putIfAbsent(p.itemGroupId, () => []).add(p);
    }
    return groups;
  }
}
