/// Pure mapping helpers for competitor Excel/CSV catalog and party exports.
///
/// Shopkeepers moving off Vyapar, myBillBook, TallyPrime, or Khatabook can
/// upload those apps' item and party lists. Headers are normalized so
/// required-field asterisks, extra spaces, and punctuation still match, then
/// columns are mapped onto SmartShelfKart's product and party fields.
library;

/// Spreadsheet formats the import screen can apply in one click.
enum CompetitorImportPreset {
  smartShelfKart,
  vyapar,
  myBillBook,
  tallyPrime,
  khatabook,
}

/// Whether a sheet is an item catalog or a party / ledger list.
enum ImportSheetKind { products, parties }

/// Result of [autoDetectCompetitorPreset].
class CompetitorPresetMatch {
  final CompetitorImportPreset preset;
  final int matchCount;
  final double confidence;
  final ImportSheetKind sheetKind;
  final Map<CompetitorImportPreset, int> scores;

  const CompetitorPresetMatch({
    required this.preset,
    required this.matchCount,
    required this.confidence,
    required this.sheetKind,
    this.scores = const {},
  });

  bool get isCompetitor => preset != CompetitorImportPreset.smartShelfKart;
}

/// Canonical product fields used by the import preview and parser.
const List<String> kProductImportFields = [
  'name',
  'category',
  'company',
  'size',
  'barcode',
  'locations',
  'quantity',
  'unit',
  'baseUnit',
  'packUnit',
  'unitsPerPack',
  'costPrice',
  'sellingPrice',
  'lowStockThreshold',
  'description',
  'preferredVendor',
  'hsnCode',
  'taxRate',
];

/// Canonical party fields used when a competitor party / ledger list is imported.
const List<String> kPartyImportFields = [
  'name',
  'phone',
  'email',
  'gstin',
  'address',
  'openingBalance',
  'partyType',
  'group',
];

const Map<String, String> kProductImportFieldLabels = {
  'name': 'Product Name',
  'category': 'Category',
  'company': 'Company',
  'size': 'Size',
  'barcode': 'Barcode / Item Code',
  'locations': 'Locations',
  'quantity': 'Quantity',
  'unit': 'Unit',
  'baseUnit': 'Base Unit',
  'packUnit': 'Pack Unit',
  'unitsPerPack': 'Units Per Pack',
  'costPrice': 'Cost Price',
  'sellingPrice': 'Selling Price',
  'lowStockThreshold': 'Low Stock Threshold',
  'description': 'Description',
  'preferredVendor': 'Preferred Vendor',
  'hsnCode': 'HSN / SAC',
  'taxRate': 'GST / Tax Rate',
};

const Map<String, String> kPartyImportFieldLabels = {
  'name': 'Party Name',
  'phone': 'Phone',
  'email': 'Email',
  'gstin': 'GSTIN',
  'address': 'Address',
  'openingBalance': 'Opening Balance',
  'partyType': 'Party Type',
  'group': 'Group',
};

String competitorPresetLabel(CompetitorImportPreset preset) {
  switch (preset) {
    case CompetitorImportPreset.smartShelfKart:
      return 'SmartShelfKart';
    case CompetitorImportPreset.vyapar:
      return 'Vyapar';
    case CompetitorImportPreset.myBillBook:
      return 'myBillBook';
    case CompetitorImportPreset.tallyPrime:
      return 'TallyPrime';
    case CompetitorImportPreset.khatabook:
      return 'Khatabook';
  }
}

/// Lowercases, strips required-field asterisks, and collapses punctuation.
///
/// `Item Name*`, `  GST Tax Rate(%) `, and `HSN/SAC` become `item name`,
/// `gst tax rate`, and `hsn sac`.
String normalizeImportHeader(String header) {
  var value = header.trim().toLowerCase();
  if (value.isEmpty) return '';
  value = value.replaceAll('*', '');
  value = value.replaceAll(RegExp(r'[%₹$]'), ' ');
  value = value.replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  value = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  return value;
}

/// Detects which competitor format [headers] most closely match.
///
/// Falls back to [CompetitorImportPreset.smartShelfKart] when the sheet looks
/// like a SmartShelfKart template, has no recognizable headers, or the
/// competitor scores are too weak or tied.
CompetitorPresetMatch autoDetectCompetitorPreset(List<String> headers) {
  final normalized = headers
      .map(normalizeImportHeader)
      .where((h) => h.isNotEmpty)
      .toList();

  final scores = <CompetitorImportPreset, int>{
    for (final preset in CompetitorImportPreset.values)
      preset: _signatureMatchCount(preset, normalized),
  };

  final sheetKind = detectImportSheetKind(headers);

  if (normalized.isEmpty || !_looksLikeHeaderRow(normalized)) {
    return CompetitorPresetMatch(
      preset: CompetitorImportPreset.smartShelfKart,
      matchCount: scores[CompetitorImportPreset.smartShelfKart] ?? 0,
      confidence: 0,
      sheetKind: sheetKind,
      scores: scores,
    );
  }

  final sskScore = scores[CompetitorImportPreset.smartShelfKart] ?? 0;
  var bestPreset = CompetitorImportPreset.smartShelfKart;
  var bestScore = sskScore;

  for (final preset in const [
    CompetitorImportPreset.vyapar,
    CompetitorImportPreset.myBillBook,
    CompetitorImportPreset.tallyPrime,
    CompetitorImportPreset.khatabook,
  ]) {
    final score = scores[preset] ?? 0;
    if (score > bestScore) {
      bestScore = score;
      bestPreset = preset;
    }
  }

  // A SmartShelfKart template shares generic labels such as Selling Price
  // with Khatabook. Distinctive SSK columns keep the default parser.
  if (sskScore >= 3 && sskScore >= bestScore) {
    bestPreset = CompetitorImportPreset.smartShelfKart;
    bestScore = sskScore;
  }

  // Need at least two distinctive competitor headers before leaving the
  // default importer, so a lone "Selling Price" column cannot flip formats.
  if (bestPreset != CompetitorImportPreset.smartShelfKart && bestScore < 2) {
    bestPreset = CompetitorImportPreset.smartShelfKart;
    bestScore = sskScore;
  }

  // Tied competitor scores are treated as mixed / ambiguous.
  if (bestPreset != CompetitorImportPreset.smartShelfKart) {
    final tied = scores.entries.where(
      (e) =>
          e.key != CompetitorImportPreset.smartShelfKart &&
          e.value == bestScore,
    );
    if (tied.length > 1) {
      bestPreset = CompetitorImportPreset.smartShelfKart;
      bestScore = sskScore;
    }
  }

  final signatureCount = _signaturesFor(bestPreset, sheetKind).length;
  final confidence = signatureCount == 0
      ? 0.0
      : (bestScore / signatureCount).clamp(0.0, 1.0);

  return CompetitorPresetMatch(
    preset: bestPreset,
    matchCount: bestScore,
    confidence: confidence,
    sheetKind: sheetKind,
    scores: scores,
  );
}

/// True when the header row names item columns rather than party columns.
ImportSheetKind detectImportSheetKind(
  List<String> headers, {
  CompetitorImportPreset? preset,
}) {
  final normalized = headers
      .map(normalizeImportHeader)
      .where((h) => h.isNotEmpty)
      .toSet();

  final productHits = _productNameAliases(preset).where(normalized.contains);
  final partyHits = _partyNameAliases(preset).where(normalized.contains);

  if (productHits.isNotEmpty) return ImportSheetKind.products;
  if (partyHits.isNotEmpty) return ImportSheetKind.parties;

  final hasProductPrice = normalized.any(
    (h) =>
        h.contains('sale price') ||
        h.contains('sales price') ||
        h.contains('selling price') ||
        h.contains('purchase price') ||
        h.contains('opening stock') ||
        h.contains('opening qty'),
  );
  final hasPartyBalance = normalized.any(
    (h) =>
        h.contains('opening balance') ||
        h.contains('closing balance') ||
        h.contains('receivable') ||
        h.contains('payable') ||
        h == 'balance',
  );
  if (hasPartyBalance && !hasProductPrice) return ImportSheetKind.parties;
  return ImportSheetKind.products;
}

/// Builds a field-to-column-index map for [preset] against [headers].
///
/// [overrides] lets the import screen replace individual field mappings after
/// auto-detect. A null override value unmaps that field.
Map<String, int> columnMapForPreset({
  required CompetitorImportPreset preset,
  required List<String> headers,
  ImportSheetKind? kind,
  Map<String, int?> overrides = const {},
}) {
  final sheetKind = kind ?? detectImportSheetKind(headers, preset: preset);
  final aliases = sheetKind == ImportSheetKind.parties
      ? _partyAliasesFor(preset)
      : _productAliasesFor(preset);
  final fields = sheetKind == ImportSheetKind.parties
      ? kPartyImportFields
      : kProductImportFields;

  final normalizedHeaders = [
    for (final header in headers) normalizeImportHeader(header),
  ];
  final used = <int>{};
  final columnMap = <String, int>{};

  for (final field in fields) {
    final fieldAliases = aliases[field] ?? const <String>[];
    final index = _firstMatchingColumn(normalizedHeaders, fieldAliases, used);
    if (index != null) {
      columnMap[field] = index;
      used.add(index);
    }
  }

  for (final entry in overrides.entries) {
    final index = entry.value;
    if (index == null) {
      columnMap.remove(entry.key);
      continue;
    }
    if (index < 0 || index >= headers.length) continue;
    columnMap[entry.key] = index;
  }

  return columnMap;
}

/// Maps one spreadsheet row onto SmartShelfKart product import keys.
Map<String, dynamic> mapProductRow(
  List<dynamic> row,
  Map<String, int> columnMap,
) {
  final unit = _cellString(row, columnMap['unit'], defaultValue: 'pcs');
  final baseUnit = _cellString(row, columnMap['baseUnit']);
  return {
    'name': _cellString(row, columnMap['name']),
    'category': _cellString(row, columnMap['category']),
    'company': _cellString(row, columnMap['company']),
    'size': _cellString(row, columnMap['size']),
    'barcode': _cellString(row, columnMap['barcode']),
    'locations': _cellString(row, columnMap['locations']),
    'quantity': _cellInt(row, columnMap['quantity']),
    'unit': unit.isEmpty ? 'pcs' : unit,
    'baseUnit': baseUnit.isEmpty ? (unit.isEmpty ? 'pcs' : unit) : baseUnit,
    'packUnit': _cellString(row, columnMap['packUnit'], defaultValue: 'box'),
    'unitsPerPack': _cellInt(row, columnMap['unitsPerPack']),
    'costPrice': _cellDouble(row, columnMap['costPrice']),
    'sellingPrice': _cellDouble(row, columnMap['sellingPrice']),
    'lowStockThreshold': _cellInt(row, columnMap['lowStockThreshold']),
    'description': _cellString(row, columnMap['description']),
    'preferredVendor': _cellString(row, columnMap['preferredVendor']),
    'hsnCode': _cellString(row, columnMap['hsnCode']),
    'taxRate': _cellDouble(row, columnMap['taxRate']),
  };
}

/// Maps one spreadsheet row onto party import keys.
Map<String, dynamic> mapPartyRow(
  List<dynamic> row,
  Map<String, int> columnMap,
) {
  final group = _cellString(row, columnMap['group']);
  final rawType = _cellString(row, columnMap['partyType']);
  return {
    'name': _cellString(row, columnMap['name']),
    'phone': _normalizePhone(_cellString(row, columnMap['phone'])),
    'email': _cellString(row, columnMap['email']),
    'gstin': _cellString(row, columnMap['gstin']).toUpperCase(),
    'address': _cellString(row, columnMap['address']),
    'openingBalance': _cellDouble(row, columnMap['openingBalance']),
    'partyType': classifyPartyType(rawType: rawType, group: group),
    'group': group,
  };
}

/// `customer` or `supplier`, using an explicit type column or a Tally group.
String classifyPartyType({String rawType = '', String group = ''}) {
  final haystack =
      '${normalizeImportHeader(rawType)} ${normalizeImportHeader(group)}';
  if (haystack.contains('creditor') ||
      haystack.contains('supplier') ||
      haystack.contains('vendor') ||
      haystack.contains('payable')) {
    return 'supplier';
  }
  return 'customer';
}

final _currencyOrDrCrPattern = RegExp(
  r'\b(?:rs|inr|dr|cr)\.?(?=\s|\d|$)',
  caseSensitive: false,
);
final _numericTokenPattern = RegExp(r'-?(?:\d+(?:\.\d+)?|\.\d+)');

String _extractImportNumber(dynamic value) {
  final stripped = value
      .toString()
      .trim()
      .replaceAll(',', '')
      .replaceAll(_currencyOrDrCrPattern, ' ');
  return _numericTokenPattern.firstMatch(stripped)?.group(0) ?? '';
}

int parseImportInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is num) return value.toInt();
  final token = _extractImportNumber(value);
  if (token.isEmpty) return 0;
  return double.tryParse(token)?.toInt() ?? 0;
}

double parseImportDouble(dynamic value) {
  if (value == null) return 0;
  if (value is double) return value;
  if (value is num) return value.toDouble();
  final token = _extractImportNumber(value);
  if (token.isEmpty) return 0;
  return double.tryParse(token) ?? 0;
}

bool _looksLikeHeaderRow(List<String> normalized) {
  const tokens = [
    'name',
    'item',
    'product',
    'party',
    'customer',
    'ledger',
    'price',
    'qty',
    'quantity',
    'stock',
    'gst',
    'hsn',
    'phone',
    'mobile',
    'unit',
    'category',
    'balance',
    'sku',
    'barcode',
  ];
  return normalized.any(
    (header) => tokens.any((token) => header.contains(token)),
  );
}

int _signatureMatchCount(
  CompetitorImportPreset preset,
  List<String> normalizedHeaders,
) {
  final headerSet = normalizedHeaders.toSet();
  final signatures = {
    ..._signaturesFor(preset, ImportSheetKind.products),
    ..._signaturesFor(preset, ImportSheetKind.parties),
  };
  var count = 0;
  for (final signature in signatures) {
    if (headerSet.contains(signature)) count++;
  }
  return count;
}

List<String> _signaturesFor(
  CompetitorImportPreset preset,
  ImportSheetKind kind,
) {
  switch (preset) {
    case CompetitorImportPreset.smartShelfKart:
      return kind == ImportSheetKind.parties
          ? const ['party name', 'customer name']
          : const [
              'product name',
              'category',
              'company',
              'locations',
              'cost price',
              'selling price',
              'low stock threshold',
              'preferred vendor',
              'barcode',
            ];
    case CompetitorImportPreset.vyapar:
      return kind == ImportSheetKind.parties
          ? const [
              'party name',
              'phone no',
              'gstin',
              'opening balance',
              'party type',
            ]
          : const [
              'item name',
              'item code',
              'sale price',
              'purchase price',
              'opening stock qty',
              'min stock qty',
              'tax rate',
              'hsn',
            ];
    case CompetitorImportPreset.myBillBook:
      return kind == ImportSheetKind.parties
          ? const [
              'party name',
              'mobile number',
              'gstin',
              'receivable balance',
              'payable balance',
            ]
          : const [
              'item name',
              'item code',
              'sales price',
              'purchase price',
              'opening stock',
              'gst tax rate',
              'measuring unit',
              'hsn sac',
            ];
    case CompetitorImportPreset.tallyPrime:
      return kind == ImportSheetKind.parties
          ? const [
              'ledger name',
              'gstin uin',
              'mobile',
              'closing balance',
              'opening balance',
            ]
          : const [
              'stock item name',
              'part no',
              'base units',
              'opening qty',
              'opening rate',
              'hsn sac',
              'gst rate',
              'group',
            ];
    case CompetitorImportPreset.khatabook:
      return kind == ImportSheetKind.parties
          ? const ['customer name', 'phone', 'balance']
          : const [
              'product name',
              'selling price',
              'purchase price',
              'quantity',
              'unit',
            ];
  }
}

Map<String, List<String>> _productAliasesFor(CompetitorImportPreset preset) {
  final specific = switch (preset) {
    CompetitorImportPreset.vyapar => _vyaparProductAliases,
    CompetitorImportPreset.myBillBook => _myBillBookProductAliases,
    CompetitorImportPreset.tallyPrime => _tallyProductAliases,
    CompetitorImportPreset.khatabook => _khatabookProductAliases,
    CompetitorImportPreset.smartShelfKart => _smartShelfKartProductAliases,
  };
  return _mergeAliases(specific, _genericProductAliases);
}

Map<String, List<String>> _partyAliasesFor(CompetitorImportPreset preset) {
  final specific = switch (preset) {
    CompetitorImportPreset.vyapar => _vyaparPartyAliases,
    CompetitorImportPreset.myBillBook => _myBillBookPartyAliases,
    CompetitorImportPreset.tallyPrime => _tallyPartyAliases,
    CompetitorImportPreset.khatabook => _khatabookPartyAliases,
    CompetitorImportPreset.smartShelfKart => _genericPartyAliases,
  };
  return _mergeAliases(specific, _genericPartyAliases);
}

Map<String, List<String>> _mergeAliases(
  Map<String, List<String>> primary,
  Map<String, List<String>> fallback,
) {
  final merged = <String, List<String>>{};
  final keys = {...primary.keys, ...fallback.keys};
  for (final key in keys) {
    merged[key] = [...?primary[key], ...?fallback[key]];
  }
  return merged;
}

int? _firstMatchingColumn(
  List<String> normalizedHeaders,
  List<String> aliases,
  Set<int> used,
) {
  for (final alias in aliases) {
    for (var i = 0; i < normalizedHeaders.length; i++) {
      if (used.contains(i)) continue;
      if (normalizedHeaders[i] == alias) return i;
    }
  }
  // Second pass: header contains the alias as a whole phrase, so
  // "opening stock qty nos" still maps when the export adds a unit suffix.
  for (final alias in aliases) {
    if (alias.length < 3) continue;
    for (var i = 0; i < normalizedHeaders.length; i++) {
      if (used.contains(i)) continue;
      final header = normalizedHeaders[i];
      if (header == alias) return i;
      if (header.startsWith('$alias ') || header.endsWith(' $alias')) {
        return i;
      }
    }
  }
  return null;
}

List<String> _productNameAliases(CompetitorImportPreset? preset) {
  return _productAliasesFor(
    preset ?? CompetitorImportPreset.smartShelfKart,
  )['name']!;
}

List<String> _partyNameAliases(CompetitorImportPreset? preset) {
  return _partyAliasesFor(
    preset ?? CompetitorImportPreset.smartShelfKart,
  )['name']!;
}

String _cellString(List<dynamic> row, int? index, {String defaultValue = ''}) {
  if (index == null || index < 0 || index >= row.length) return defaultValue;
  final value = row[index];
  if (value == null) return defaultValue;
  final text = value.toString().trim();
  return text.isEmpty ? defaultValue : text;
}

int _cellInt(List<dynamic> row, int? index) {
  if (index == null || index < 0 || index >= row.length) return 0;
  return parseImportInt(row[index]);
}

double _cellDouble(List<dynamic> row, int? index) {
  if (index == null || index < 0 || index >= row.length) return 0;
  return parseImportDouble(row[index]);
}

String _normalizePhone(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final parts = trimmed
      .split(RegExp(r'[/,;]+'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '';

  String chosen = parts.first;
  for (final part in parts) {
    if (part.replaceAll(RegExp(r'\D'), '').length >= 7) {
      chosen = part;
      break;
    }
  }

  final hasPlus = chosen.startsWith('+');
  var digits = chosen.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return chosen;

  // Strip international dial prefix (00...) when present.
  final hadIntlPrefix =
      hasPlus || (digits.startsWith('00') && digits.length > 4);
  if (!hasPlus && digits.startsWith('00') && digits.length > 4) {
    digits = digits.substring(2);
  }
  // Indian numbers normalize to 10 digits (+91/0091/0 + 10 digits).
  if (digits.length == 12 && digits.startsWith('91')) {
    return digits.substring(2);
  }
  if (!hadIntlPrefix && digits.length == 11 && digits.startsWith('0')) {
    return digits.substring(1);
  }
  if (digits.length > 10 && hadIntlPrefix) {
    return '+$digits';
  }
  return digits;
}

const Map<String, List<String>> _genericProductAliases = {
  'name': [
    'product name',
    'item name',
    'stock item name',
    'item',
    'product',
    'name',
  ],
  'category': ['category', 'item category', 'group', 'stock group'],
  'company': ['company', 'brand', 'manufacturer'],
  'size': ['size'],
  'barcode': ['barcode', 'item code', 'sku', 'part no', 'part number', 'code'],
  'locations': ['locations', 'location', 'godown'],
  'quantity': [
    'opening stock qty',
    'opening stock',
    'opening qty',
    'quantity',
    'qty',
    'stock qty',
    'stock',
    'closing qty',
  ],
  'unit': ['unit', 'measuring unit', 'base units', 'base unit', 'uom'],
  'baseUnit': ['base unit', 'base units'],
  'packUnit': ['pack unit'],
  'unitsPerPack': ['units per pack'],
  'costPrice': [
    'cost price',
    'purchase price',
    'opening rate',
    'purchase rate',
    'cost',
  ],
  'sellingPrice': [
    'selling price',
    'sale price',
    'sales price',
    'sale rate',
    'mrp',
  ],
  'lowStockThreshold': [
    'low stock threshold',
    'min stock qty',
    'min stock',
    'minimum stock',
    'reorder level',
  ],
  'description': ['description', 'desc', 'item description'],
  'preferredVendor': ['preferred vendor', 'vendor', 'supplier'],
  'hsnCode': ['hsn code', 'hsn sac', 'hsn', 'sac'],
  'taxRate': ['tax rate', 'gst tax rate', 'gst rate', 'gst', 'tax'],
};

const Map<String, List<String>> _smartShelfKartProductAliases = {
  'name': ['product name', 'name'],
  'category': ['category'],
  'company': ['company', 'brand'],
  'size': ['size'],
  'barcode': ['barcode', 'sku'],
  'locations': ['locations', 'location'],
  'quantity': ['quantity', 'qty', 'stock'],
  'unit': ['unit'],
  'baseUnit': ['base unit'],
  'packUnit': ['pack unit'],
  'unitsPerPack': ['units per pack'],
  'costPrice': ['cost price'],
  'sellingPrice': ['selling price'],
  'lowStockThreshold': ['low stock threshold', 'low stock'],
  'description': ['description', 'desc'],
  'preferredVendor': ['preferred vendor', 'vendor'],
  'hsnCode': ['hsn code', 'hsn'],
  'taxRate': ['tax rate', 'gst rate'],
};

const Map<String, List<String>> _vyaparProductAliases = {
  'name': ['item name'],
  'barcode': ['item code'],
  'hsnCode': ['hsn', 'hsn sac'],
  'sellingPrice': ['sale price', 'sales price'],
  'costPrice': ['purchase price'],
  'quantity': ['opening stock qty', 'opening stock'],
  'lowStockThreshold': ['min stock qty', 'min stock'],
  'taxRate': ['tax rate'],
  'unit': ['unit'],
  'category': ['category', 'item category'],
};

const Map<String, List<String>> _myBillBookProductAliases = {
  'name': ['item name'],
  'barcode': ['item code'],
  'category': ['category'],
  'hsnCode': ['hsn sac', 'hsn'],
  'sellingPrice': ['sales price', 'sale price'],
  'costPrice': ['purchase price'],
  'quantity': ['opening stock'],
  'taxRate': ['gst tax rate'],
  'unit': ['measuring unit', 'unit'],
};

const Map<String, List<String>> _tallyProductAliases = {
  'name': ['stock item name', 'item name'],
  'barcode': ['part no', 'part number'],
  'category': ['group', 'stock group'],
  'unit': ['base units', 'base unit'],
  'baseUnit': ['base units', 'base unit'],
  'quantity': ['opening qty', 'opening balance qty', 'opening stock'],
  'costPrice': ['opening rate'],
  'hsnCode': ['hsn sac', 'hsn'],
  'taxRate': ['gst rate', 'tax rate'],
};

const Map<String, List<String>> _khatabookProductAliases = {
  'name': ['product name', 'item name'],
  'sellingPrice': ['selling price', 'sale price'],
  'costPrice': ['purchase price'],
  'quantity': ['quantity', 'qty', 'stock'],
  'unit': ['unit'],
};

const Map<String, List<String>> _genericPartyAliases = {
  'name': [
    'party name',
    'customer name',
    'ledger name',
    'supplier name',
    'vendor name',
    'name',
  ],
  'phone': [
    'phone no',
    'phone',
    'mobile number',
    'mobile',
    'contact number',
    'contact',
  ],
  'email': ['email', 'email id', 'e mail'],
  'gstin': ['gstin', 'gstin uin', 'gst no', 'gst number'],
  'address': ['address', 'billing address', 'party address'],
  'openingBalance': [
    'opening balance',
    'closing balance',
    'receivable balance',
    'payable balance',
    'balance',
  ],
  'partyType': ['party type', 'type', 'customer type'],
  'group': ['group', 'under', 'ledger group'],
};

const Map<String, List<String>> _vyaparPartyAliases = {
  'name': ['party name'],
  'phone': ['phone no', 'phone'],
  'gstin': ['gstin'],
  'openingBalance': ['opening balance'],
  'partyType': ['party type'],
  'address': ['address', 'billing address'],
  'email': ['email'],
};

const Map<String, List<String>> _myBillBookPartyAliases = {
  'name': ['party name'],
  'phone': ['mobile number', 'mobile'],
  'gstin': ['gstin'],
  'openingBalance': ['receivable balance', 'payable balance', 'balance'],
  'partyType': ['party type'],
  'address': ['billing address', 'address'],
};

const Map<String, List<String>> _tallyPartyAliases = {
  'name': ['ledger name', 'party name'],
  'gstin': ['gstin uin', 'gstin'],
  'phone': ['mobile', 'phone'],
  'openingBalance': ['closing balance', 'opening balance'],
  'group': ['group', 'under', 'parent'],
  'address': ['address'],
};

const Map<String, List<String>> _khatabookPartyAliases = {
  'name': ['customer name', 'party name'],
  'phone': ['phone', 'mobile'],
  'openingBalance': ['balance'],
};
