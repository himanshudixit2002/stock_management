/// Where the stock of a product stands, for whoever is about to add to it.
///
/// `quantity` is written as the sum of the places. A product from an import can
/// have a quantity and no place at all, and adding 5 to its 20 would have left
/// 5. The 20 are then taken to stand where the new ones go: [bucket].
Map<String, int> placesBeforeAdding(
  Map<String, dynamic>? product,
  String bucket,
) {
  final places = <String, int>{
    for (final MapEntry(:key, :value)
        in ((product?['locationQuantities'] as Map?) ?? const {}).entries)
      if (value is num && value > 0) '$key': value.toInt(),
  };
  final total = (product?['quantity'] as num?)?.toInt() ?? 0;
  return places.isEmpty && total > 0 ? {bucket: total} : places;
}
