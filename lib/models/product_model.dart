import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/category_tree.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/racks.dart';
import '../utils/stock_places.dart';
import '../utils/unit_conversion.dart';
import 'next_price.dart';

/// Sentinel key used inside [ProductModel.heldLocationQuantities] to track
/// reservations from location-less (manual, product-level) stock holds. Keeping
/// the reservation in the same map means `heldQuantity` stays consistent and the
/// units are blocked from being sold elsewhere until despatched or unheld.
///
/// NOTE: This must NOT match Firestore's reserved field-name pattern `__.*__`
/// (names beginning and ending with double underscores are rejected as map
/// keys). The parentheses also guarantee it can never collide with a real
/// user-entered location name.
const String kUnassignedHoldLocation = '(unassigned)';

/// How much of a product is left to sell.
enum StockLevel { good, low, out }

class ProductModel {
  final String id;
  final String name;
  final String categoryId;
  final String categoryName;
  final String company;
  final String size;
  final int quantity;
  final int heldQuantity;
  final String unit;
  final String baseUnit;
  final String packUnit;
  final int unitsPerPack;
  final Map<String, int> _places;
  final Map<String, int> _kept;

  /// How many pieces stand where, and how many of them are kept aside. Under the
  /// names the places have today: a product that was not written anew since still
  /// has the old ones.
  Map<String, int> get locationQuantities => PlaceNames.now.join(_places);
  Map<String, int> get heldLocationQuantities => PlaceNames.now.join(_kept);

  /// It still names a place by what that was called before.
  bool get hasOldPlace => [
    _places,
    _kept,
    _racks,
  ].any((byPlace) => byPlace.keys.any(PlaceNames.now.isOld));
  final String description;
  final int lowStockThreshold;
  final double costPrice;
  final double sellingPrice;

  /// The price printed on the pack, or 0 when the pack has none. Selling above
  /// it is not allowed in India, so the forms warn.
  final double mrp;

  /// The price from the day the old packs are sold, or null.
  final NextPrice? nextPrice;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String createdBy;
  final String createdByName;
  final String updatedBy;
  final String updatedByName;
  final String preferredVendorId;
  final String preferredVendorName;
  final String lastVendorId;
  final String lastVendorName;

  /// What each supplier charged for one, the last time, by supplier id. As on
  /// their paper: free pieces lower [costPrice] and not this.
  final Map<String, double> vendorPrices;

  /// The day of each price in [vendorPrices]. An old price is not a price.
  final Map<String, DateTime> vendorPriceDays;

  /// What each supplier charged before the price in [vendorPrices], where that was
  /// another one.
  final Map<String, double> vendorPricesBefore;
  final String barcode;

  /// GST HSN/SAC classification code (4, 6, or 8 digits for Indian GST).
  final String hsnCode;

  /// GST rate of this product in percent. Null means "use the workspace's
  /// default rate", which is what every product did before this field.
  final double? taxRate;

  /// Optional parent item-group id linking product variants (e.g. Size x Color).
  final String itemGroupId;

  /// Attribute map for this variant SKU, e.g. `{'Size': 'M', 'Color': 'Blue'}`.
  final Map<String, String> variantAttributes;

  /// The pack conversion was set by hand for this product, so the rules in
  /// Settings › Unit conversions leave it alone.
  final bool customConversion;

  /// When this product's stock was last re-counted from its pack unit into a
  /// smaller base unit ("50 box" became "500 pcs").
  ///
  /// Documents written before then hold quantities in the old unit, so paths
  /// that put a document's quantities back into stock — cancelling an invoice,
  /// processing a return — check this first. See [unitsConvertedAfter].
  final DateTime? unitsConvertedAt;

  /// On which rack it stands, by place, where that is another one than its shelf
  /// has. Ask [ProductRack.rackAt], which knows both.
  Map<String, String> get racks => PlaceNames.now.racks(_racks);
  final Map<String, String> _racks;

  /// When somebody in the shop said that it is finished, whatever the app
  /// counts, and who. Ask `isSaidFinished` whether that is still so.
  final DateTime? finishedAt;
  final String finishedBy;
  final String finishedByName;

  ProductModel({
    required this.id,
    required this.name,
    required this.categoryId,
    this.categoryName = '',
    this.company = '',
    this.size = '',
    required this.quantity,
    this.heldQuantity = 0,
    this.unit = 'pcs',
    this.baseUnit = 'pcs',
    this.packUnit = 'box',
    this.unitsPerPack = 1,
    Map<String, int> locationQuantities = const {},
    Map<String, int> heldLocationQuantities = const {},
    this.description = '',
    this.lowStockThreshold = 10,
    this.costPrice = 0,
    this.sellingPrice = 0,
    this.mrp = 0,
    this.nextPrice,
    required this.createdAt,
    required this.updatedAt,
    this.createdBy = '',
    this.createdByName = '',
    this.updatedBy = '',
    this.updatedByName = '',
    this.preferredVendorId = '',
    this.preferredVendorName = '',
    this.lastVendorId = '',
    this.lastVendorName = '',
    this.vendorPrices = const {},
    this.vendorPriceDays = const {},
    this.vendorPricesBefore = const {},
    this.barcode = '',
    this.hsnCode = '',
    this.taxRate,
    this.itemGroupId = '',
    this.variantAttributes = const {},
    this.customConversion = false,
    this.unitsConvertedAt,
    Map<String, String> racks = const {},
    this.finishedAt,
    this.finishedBy = '',
    this.finishedByName = '',
  }) : _places = locationQuantities,
       _kept = heldLocationQuantities,
       _racks = racks;

  /// Whether a document dated [documentDate] predates this product's last
  /// stock conversion, and so counts it in a unit it no longer uses.
  bool unitsConvertedAfter(DateTime documentDate) =>
      unitsConvertedAt != null && documentDate.isBefore(unitsConvertedAt!);

  /// What the shop has for nobody in particular, wherever it is.
  ///
  /// It counts what is on its way too, so that nobody orders again what is about
  /// to arrive. What can be sold this minute is [sellableQuantity].
  int get availableQuantity =>
      quantity - heldQuantity < 0 ? 0 : quantity - heldQuantity;

  /// How many can be sold now: on a shelf, and kept aside for nobody.
  int get sellableQuantity => locationQuantities.isEmpty
      ? availableQuantity
      : math.min(
          availableQuantity,
          freeOnShelves(locationQuantities, heldLocationQuantities),
        );

  /// How many stand in the shop, kept aside or not: what a count would find.
  int get shelfQuantity =>
      locationQuantities.isEmpty ? quantity : onShelves(locationQuantities);

  /// How many have left one place and are not taken in at the next.
  int get onTheRoad => math.max(0, locationQuantities[roadPlace] ?? 0);

  /// Where it stands in the shop, without what is on the way or with a worker.
  Map<String, int> get shelves => {
    for (final MapEntry(key: place, value: count) in locationQuantities.entries)
      if (count > 0 && isShelf(place)) place: count,
  };

  /// Whether there is enough, little or none left to sell.
  ///
  /// The one meaning of these words in the app. It goes by what is free, not by
  /// what stands in the shop: goods kept aside for somebody cannot be sold.
  /// Cards used to go by the total and filters by what was free, so a product
  /// could be green on its card and "out" in the filter.
  StockLevel get stockLevel => availableQuantity <= 0
      ? StockLevel.out
      : availableQuantity <= lowStockThreshold
      ? StockLevel.low
      : StockLevel.good;

  bool get isOutOfStock => availableQuantity <= 0;

  /// Little left, but some. Never true together with [isOutOfStock].
  bool get isLowStock => stockLevel == StockLevel.low;
  bool get isInStock => availableQuantity > 0;
  bool get needsReorder => availableQuantity <= lowStockThreshold;
  bool get hasPackUnit => unitsPerPack > 1;

  List<String> get locations => locationQuantities.keys.toList();
  List<String> get holdLocations => heldLocationQuantities.keys
      .where((loc) => loc != kUnassignedHoldLocation)
      .toList();

  /// Quantity reserved by location-less (product-level) holds.
  int get unassignedHeldQuantity =>
      heldLocationQuantities[kUnassignedHoldLocation] ?? 0;

  /// How many can be taken from [location]: what stands there and is kept aside
  /// for nobody, neither there nor without a place. Forms promised what was kept
  /// aside without a place, and saving them then failed.
  int availableAtLocation(String location) => math.min(
    availableQuantity,
    freeAtPlace(locationQuantities, heldLocationQuantities, location),
  );

  String formatQuantity(int baseQuantity) => formatQuantityWithUnits(
    baseQuantity: baseQuantity,
    baseUnit: baseUnit,
    packUnit: packUnit,
    unitsPerPack: unitsPerPack,
  );

  double get profit => sellingPrice - costPrice;

  /// What to call its category where a name is needed, and to add up by. It may
  /// have none. What stands on a small shelf counts for the big one.
  String get kindLabel {
    final name = CategoryTree.now.bigNameOf(categoryId, categoryName);
    return name.trim().isEmpty ? 'No category' : name;
  }

  bool get hasPrice => sellingPrice > 0;
  bool get hasCost => costPrice > 0;

  /// Sold for less than was paid. Only when both are known.
  bool get sellsBelowCost =>
      hasPrice && hasCost && sellingPrice < costPrice - 0.005;

  /// Sold for more than the pack says.
  bool get sellsAboveMrp => hasPrice && mrp > 0 && sellingPrice > mrp + 0.005;
  double get totalStockValue => sellingPrice * quantity;
  double get totalCostValue => costPrice * quantity;

  String get stockStatus {
    if (isOutOfStock) return 'Out of stock';
    if (isLowStock) return 'Low stock';
    return 'In stock';
  }

  factory ProductModel.fromMap(Map<String, dynamic> map, String docId) {
    Map<String, int> locQty = {};
    if (map['locationQuantities'] != null && map['locationQuantities'] is Map) {
      final raw = map['locationQuantities'] as Map;
      locQty = raw.map((k, v) => MapEntry(safeString(k), safeInt(v)));
    } else {
      final loc = safeString(map['location']);
      if (loc.isNotEmpty) {
        locQty = {loc: safeInt(map['quantity'])};
      }
    }

    Map<String, double> vPrices = {};
    if (map['vendorPrices'] != null && map['vendorPrices'] is Map) {
      final raw = map['vendorPrices'] as Map;
      vPrices = raw.map((k, v) => MapEntry(safeString(k), safeDouble(v)));
    }

    Map<String, int> heldLocQty = {};
    if (map['heldLocationQuantities'] != null &&
        map['heldLocationQuantities'] is Map) {
      final raw = map['heldLocationQuantities'] as Map;
      heldLocQty = raw.map((k, v) => MapEntry(safeString(k), safeInt(v)));
    }

    final rawQty = safeInt(map['quantity']);
    final rawHeldQty = safeInt(map['heldQuantity']);
    final rawThreshold = safeInt(map['lowStockThreshold'], 10);
    final rawCost = safeDouble(map['costPrice']);
    final rawSelling = safeDouble(map['sellingPrice']);
    final rawMrp = safeDouble(map['mrp']);

    return ProductModel(
      id: docId,
      name: safeString(map['name']),
      categoryId: safeString(map['categoryId']),
      categoryName: safeString(map['categoryName']),
      company: safeString(map['company']),
      size: safeString(map['size']),
      quantity: rawQty < 0 ? 0 : rawQty,
      heldQuantity: rawHeldQty < 0 ? 0 : rawHeldQty,
      unit: safeString(map['unit'], 'pcs'),
      baseUnit: safeString(map['baseUnit'], safeString(map['unit'], 'pcs')),
      packUnit: safeString(map['packUnit'], 'box'),
      unitsPerPack: normalizeUnitsPerPack(safeInt(map['unitsPerPack'], 1)),
      locationQuantities: locQty,
      heldLocationQuantities: heldLocQty,
      description: safeString(map['description']),
      lowStockThreshold: rawThreshold < 0 ? 0 : rawThreshold,
      costPrice: rawCost < 0 ? 0 : rawCost,
      sellingPrice: rawSelling < 0 ? 0 : rawSelling,
      mrp: rawMrp < 0 ? 0 : rawMrp,
      nextPrice: NextPrice.from(map[NextPrice.field]),
      createdAt: safeTimestamp(map['createdAt']),
      updatedAt: safeTimestamp(map['updatedAt']),
      createdBy: safeString(map['createdBy']),
      createdByName: safeString(map['createdByName']),
      updatedBy: safeString(map['updatedBy']),
      updatedByName: safeString(map['updatedByName']),
      preferredVendorId: safeString(map['preferredVendorId']),
      preferredVendorName: safeString(map['preferredVendorName']),
      lastVendorId: safeString(map['lastVendorId']),
      lastVendorName: safeString(map['lastVendorName']),
      vendorPrices: vPrices,
      vendorPriceDays: {
        for (final MapEntry(:key, :value) in safeMap(
          map['vendorPriceDays'],
        ).entries)
          if (value != null) key: safeTimestamp(value),
      },
      vendorPricesBefore: {
        for (final MapEntry(:key, :value) in safeMap(
          map['vendorPricesBefore'],
        ).entries)
          key: safeDouble(value),
      },
      barcode: safeString(map['barcode']),
      hsnCode: safeString(map['hsnCode']),
      taxRate: _taxRateFrom(map['taxRate']),
      itemGroupId: safeString(map['itemGroupId']),
      variantAttributes: map['variantAttributes'] is Map
          ? (map['variantAttributes'] as Map).map(
              (k, v) => MapEntry(safeString(k), safeString(v)),
            )
          : const {},
      customConversion: safeBool(map['customConversion']),
      unitsConvertedAt: map['unitsConvertedAt'] == null
          ? null
          : safeTimestamp(map['unitsConvertedAt']),
      racks: racksFrom(map['racks']),
      finishedAt: map['finishedAt'] == null
          ? null
          : safeTimestamp(map['finishedAt']),
      finishedBy: safeString(map['finishedBy']),
      finishedByName: safeString(map['finishedByName']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'categoryId': categoryId,
      'categoryName': categoryName,
      'company': company,
      'size': size,
      'quantity': quantity,
      'heldQuantity': heldQuantity,
      'unit': unit,
      'baseUnit': baseUnit,
      'packUnit': packUnit,
      'unitsPerPack': normalizeUnitsPerPack(unitsPerPack),
      'locationQuantities': locationQuantities,
      'heldLocationQuantities': heldLocationQuantities,
      'description': description,
      'lowStockThreshold': lowStockThreshold,
      'costPrice': costPrice,
      'sellingPrice': sellingPrice,
      'mrp': mrp,
      if (nextPrice case final next?) NextPrice.field: next.toMap(),
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'createdBy': createdBy,
      'createdByName': createdByName,
      'updatedBy': updatedBy,
      'updatedByName': updatedByName,
      'preferredVendorId': preferredVendorId,
      'preferredVendorName': preferredVendorName,
      'lastVendorId': lastVendorId,
      'lastVendorName': lastVendorName,
      'vendorPrices': vendorPrices,
      if (vendorPriceDays.isNotEmpty)
        'vendorPriceDays': {
          for (final MapEntry(:key, :value) in vendorPriceDays.entries)
            key: Timestamp.fromDate(value),
        },
      if (vendorPricesBefore.isNotEmpty)
        'vendorPricesBefore': vendorPricesBefore,
      'barcode': barcode,
      'hsnCode': hsnCode,
      'taxRate': taxRate,
      'itemGroupId': itemGroupId,
      'variantAttributes': variantAttributes,
      'customConversion': customConversion,
      'unitsConvertedAt': unitsConvertedAt == null
          ? null
          : Timestamp.fromDate(unitsConvertedAt!),
      if (racks.isNotEmpty) 'racks': racks,
      if (finishedAt != null) ...{
        'finishedAt': Timestamp.fromDate(finishedAt!),
        'finishedBy': finishedBy,
        'finishedByName': finishedByName,
      },
    };
  }

  /// Fields that only the stock engine may write.
  ///
  /// `quantity` and `locationQuantities` are moved by the transactional stock
  /// paths; `heldQuantity` and `heldLocationQuantities` are moved by the
  /// reservation paths. `createdAt`/`createdBy` are set once. A product *edit*
  /// owns none of these, and rewriting them from a form's in-memory model is
  /// how reservations got silently zeroed: the edit screen never populated the
  /// held fields, so they serialised as 0 and `{}` and overwrote live holds.
  ///
  /// `unitsConvertedAt` is moved only by a stock conversion: a form holding a
  /// copy from before one would otherwise erase the date the reversal guards
  /// rely on.
  ///
  /// `vendorPrices` and their days are written when goods come in. A form left
  /// open meanwhile would put the price from before back. `racks` are said while
  /// people put things away, in the same way, and `nextPrice` is asked for and
  /// answered on its own.
  ///
  /// `finishedAt` is moved only by the button that says so.
  static const Set<String> stockOwnedFields = {
    'quantity',
    'locationQuantities',
    'heldQuantity',
    'heldLocationQuantities',
    'createdAt',
    'createdBy',
    'createdByName',
    'unitsConvertedAt',
    'vendorPrices',
    'vendorPriceDays',
    'vendorPricesBefore',
    'racks',
    NextPrice.field,
    'finishedAt',
    'finishedBy',
    'finishedByName',
  };

  /// [toMap] without the fields an edit must never touch.
  ///
  /// Use for updates of an existing product; [toMap] remains correct for
  /// creating one, where these fields are genuinely being set for the first
  /// time.
  Map<String, dynamic> toEditableMap() {
    final map = toMap();
    map.removeWhere((key, _) => stockOwnedFields.contains(key));
    return map;
  }

  ProductModel copyWith({
    String? id,
    String? name,
    String? categoryId,
    String? categoryName,
    String? company,
    String? size,
    int? quantity,
    int? heldQuantity,
    String? unit,
    String? baseUnit,
    String? packUnit,
    int? unitsPerPack,
    Map<String, int>? locationQuantities,
    Map<String, int>? heldLocationQuantities,
    String? description,
    int? lowStockThreshold,
    double? costPrice,
    double? sellingPrice,
    double? mrp,
    NextPrice? nextPrice,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdBy,
    String? createdByName,
    String? updatedBy,
    String? updatedByName,
    String? preferredVendorId,
    String? preferredVendorName,
    String? lastVendorId,
    String? lastVendorName,
    Map<String, double>? vendorPrices,
    Map<String, DateTime>? vendorPriceDays,
    Map<String, double>? vendorPricesBefore,
    String? barcode,
    String? hsnCode,
    double? taxRate,
    String? itemGroupId,
    Map<String, String>? variantAttributes,
    bool? customConversion,
    DateTime? unitsConvertedAt,
    Map<String, String>? racks,
    DateTime? finishedAt,
    String? finishedBy,
    String? finishedByName,
  }) {
    return ProductModel(
      id: id ?? this.id,
      name: name ?? this.name,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      company: company ?? this.company,
      size: size ?? this.size,
      quantity: quantity ?? this.quantity,
      heldQuantity: heldQuantity ?? this.heldQuantity,
      unit: unit ?? this.unit,
      baseUnit: baseUnit ?? this.baseUnit,
      packUnit: packUnit ?? this.packUnit,
      unitsPerPack: normalizeUnitsPerPack(unitsPerPack ?? this.unitsPerPack),
      locationQuantities: locationQuantities ?? this.locationQuantities,
      heldLocationQuantities:
          heldLocationQuantities ?? this.heldLocationQuantities,
      description: description ?? this.description,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      costPrice: costPrice ?? this.costPrice,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      mrp: mrp ?? this.mrp,
      nextPrice: nextPrice ?? this.nextPrice,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedByName: updatedByName ?? this.updatedByName,
      preferredVendorId: preferredVendorId ?? this.preferredVendorId,
      preferredVendorName: preferredVendorName ?? this.preferredVendorName,
      lastVendorId: lastVendorId ?? this.lastVendorId,
      lastVendorName: lastVendorName ?? this.lastVendorName,
      vendorPrices: vendorPrices ?? this.vendorPrices,
      vendorPriceDays: vendorPriceDays ?? this.vendorPriceDays,
      vendorPricesBefore: vendorPricesBefore ?? this.vendorPricesBefore,
      barcode: barcode ?? this.barcode,
      hsnCode: hsnCode ?? this.hsnCode,
      taxRate: taxRate ?? this.taxRate,
      itemGroupId: itemGroupId ?? this.itemGroupId,
      variantAttributes: variantAttributes ?? this.variantAttributes,
      customConversion: customConversion ?? this.customConversion,
      unitsConvertedAt: unitsConvertedAt ?? this.unitsConvertedAt,
      racks: racks ?? this.racks,
      finishedAt: finishedAt ?? this.finishedAt,
      finishedBy: finishedBy ?? this.finishedBy,
      finishedByName: finishedByName ?? this.finishedByName,
    );
  }
}

double? _taxRateFrom(dynamic raw) {
  final rate = safeNullableDouble(raw);
  return rate == null || rate < 0 || rate > 100 ? null : rate;
}
