/// What a person calls the fields of a product that can be edited, in the order
/// they matter. Fields that only the app knows are not in it.
const Map<String, String> _names = {
  'name': 'Name',
  'sellingPrice': 'Selling price',
  'mrp': 'MRP',
  'nextPrice': 'New packs',
  'costPrice': costWords,
  'categoryName': 'Category',
  'company': 'Company',
  'size': 'Size or type',
  'lowStockThreshold': 'Low stock limit',
  'preferredVendorName': 'Supplier',
  'barcode': 'Barcode',
  'hsnCode': 'HSN code',
  'taxRate': 'GST',
  'baseUnit': 'Counted in',
  'packUnit': 'Box',
  'unitsPerPack': 'In one box',
  'description': 'Note',
};

/// The words for a buying price in the audit log. Not everybody may see it.
const costWords = 'Buying price';

String fieldWords(String field) => _names[field] ?? '';

/// Whether [words] is one of these names already, and not a field of the
/// database: "MRP" is not to become "Mrp".
bool isFieldWords(String words) => _names.containsValue(words);

/// A stored value as a person reads it: "12", "Snacks", or "none".
String valueWords(Object? value) => switch (value) {
  null || '' => 'none',
  // The price that waits until the old packs are sold.
  {'sellingPrice': final num price} => valueWords(price),
  final num n when n == n.roundToDouble() => '${n.round()}',
  final num n => n.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), ''),
  _ => '$value',
};

/// What an edit did, for the audit log: "Selling price: 10 → 12".
Map<String, String> productChangeWords(
  Map<String, Object?> before,
  Map<String, Object?> after,
) => {
  for (final MapEntry(key: field, value: words) in _names.entries)
    if (after.containsKey(field) &&
        valueWords(before[field]) != valueWords(after[field]))
      words: '${valueWords(before[field])} → ${valueWords(after[field])}',
};
