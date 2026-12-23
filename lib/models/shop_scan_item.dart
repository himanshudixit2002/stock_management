import 'dart:ui' show Rect;

/// Where a value on a scanned product came from.
///
/// Shown beside every value, because "10, printed on the pack" and "10, I
/// think you said" deserve a different amount of trust.
enum ScanSource {
  /// Read from the pack or a price tag.
  pack,

  /// Heard while filming.
  said,

  /// Put in by the owner on the checking screen.
  owner,
}

/// A value with its source.
class ScanValue<T extends num> {
  const ScanValue(this.value, this.source, {this.sure = true});

  final T value;
  final ScanSource source;

  /// False when it was heard, but not in words that can be checked. It is then
  /// offered to the owner as a question instead of an answer.
  final bool sure;

  Map<String, Object> toJson() => {
    'v': value,
    's': source.name,
    if (!sure) 'u': true,
  };

  static ScanValue<T>? fromJson<T extends num>(Object? json) {
    if (json is! Map || json['v'] is! num) return null;
    final raw = json['v'] as num;
    final value = T == int ? raw.toInt() : raw.toDouble();
    return ScanValue<T>(
      value as T,
      ScanSource.values.asNameMap()[json['s']] ?? ScanSource.said,
      sure: json['u'] != true,
    );
  }
}

/// A GST rate from the official list, offered and never applied by itself.
class ScanGst {
  const ScanGst({required this.hsn, required this.label, this.rate});

  final String hsn;
  final String label;

  /// Null when the official notice does not settle the rate for this kind.
  final double? rate;

  static ScanGst? fromJson(Object? json) {
    if (json is! Map || json['hsn'] is! String) return null;
    return ScanGst(
      hsn: json['hsn'] as String,
      label: '${json['label'] ?? ''}',
      rate: (json['rate'] as num?)?.toDouble(),
    );
  }

  Map<String, Object?> toJson() => {'hsn': hsn, 'label': label, 'rate': rate};
}

enum ScanStatus { waiting, confirmed, skipped }

/// What still has to be asked about a product before it can be listed.
enum ScanAsk { name, price, stock }

/// Something worth a second look, though the owner may know better.
enum ScanWarning { aboveMrp, belowCost }

/// One product found in the shop, on its way to being listed.
class ShopScanItem {
  const ShopScanItem({
    required this.id,
    required this.name,
    this.nameSure = true,
    this.brand = '',
    this.size = '',
    this.category = '',
    this.unit = 'pcs',
    this.price,
    this.mrp,
    this.cost,
    this.stock,
    this.priceChoices = const [],
    this.stockChoices = const [],
    this.barcode = '',
    this.visible = 0,
    this.gst,
    this.photoId = '',
    this.box,
    this.said = '',
    this.existingId = '',
    this.status = ScanStatus.waiting,
  });

  final String id;
  final String name;

  /// False while the name is only partly readable or a guess.
  final bool nameSure;
  final String brand;
  final String size;
  final String category;
  final String unit;

  /// What the shop sells it at. Starts as the MRP when that is all there is.
  final ScanValue<double>? price;
  final double? mrp;
  final ScanValue<double>? cost;
  final ScanValue<int>? stock;

  /// Different answers from different photos or sentences. The owner picks.
  final List<double> priceChoices;
  final List<int> stockChoices;

  final String barcode;

  /// Packs in view. A hint for counting, never the stock.
  final int visible;
  final ScanGst? gst;

  /// The photo that shows it best, and where in it, from 0 to 1.
  final String photoId;
  final Rect? box;

  /// The owner's own words about it.
  final String said;

  /// The product already in the catalogue that this is, if any.
  final String existingId;
  final ScanStatus status;

  bool get isExisting => existingId.isNotEmpty;

  /// Questions left, in the order they are asked.
  List<ScanAsk> get asks => [
    if (!nameSure) ScanAsk.name,
    if (price == null || !price!.sure || priceChoices.length > 1) ScanAsk.price,
    if (stock == null || !stock!.sure || stockChoices.length > 1) ScanAsk.stock,
  ];

  /// Nothing left to ask, so it can be checked along with others at a glance.
  bool get isComplete => asks.isEmpty && warnings.isEmpty && !isExisting;

  List<ScanWarning> get warnings => [
    if (price != null && mrp != null && price!.value > mrp!)
      ScanWarning.aboveMrp,
    if (price != null && cost != null && price!.value < cost!.value)
      ScanWarning.belowCost,
  ];

  /// "Parle-G 100 g": sizes are part of what a product is called at a counter.
  String get title =>
      size.isEmpty || name.toLowerCase().contains(size.toLowerCase())
      ? name
      : '$name $size';

  ShopScanItem copyWith({
    String? name,
    bool? nameSure,
    String? brand,
    String? size,
    String? category,
    String? unit,
    ScanValue<double>? price,
    double? mrp,
    ScanValue<double>? cost,
    ScanValue<int>? stock,
    List<double>? priceChoices,
    List<int>? stockChoices,
    String? barcode,
    int? visible,
    ScanGst? gst,
    String? photoId,
    Rect? box,
    String? said,
    String? existingId,
    ScanStatus? status,
  }) => ShopScanItem(
    id: id,
    name: name ?? this.name,
    nameSure: nameSure ?? this.nameSure,
    brand: brand ?? this.brand,
    size: size ?? this.size,
    category: category ?? this.category,
    unit: unit ?? this.unit,
    price: price ?? this.price,
    mrp: mrp ?? this.mrp,
    cost: cost ?? this.cost,
    stock: stock ?? this.stock,
    priceChoices: priceChoices ?? this.priceChoices,
    stockChoices: stockChoices ?? this.stockChoices,
    barcode: barcode ?? this.barcode,
    visible: visible ?? this.visible,
    gst: gst ?? this.gst,
    photoId: photoId ?? this.photoId,
    box: box ?? this.box,
    said: said ?? this.said,
    existingId: existingId ?? this.existingId,
    status: status ?? this.status,
  );

  /// Without a price, or a count, that turned out to be wrong.
  ShopScanItem without({bool price = false, bool stock = false}) =>
      ShopScanItem(
        id: id,
        name: name,
        nameSure: nameSure,
        brand: brand,
        size: size,
        category: category,
        unit: unit,
        price: price ? null : this.price,
        mrp: mrp,
        cost: cost,
        stock: stock ? null : this.stock,
        priceChoices: price ? const [] : priceChoices,
        stockChoices: stock ? const [] : stockChoices,
        barcode: barcode,
        visible: visible,
        gst: gst,
        photoId: photoId,
        box: box,
        said: said,
        existingId: existingId,
        status: status,
      );

  /// From one entry of `/api/products/scan`.
  ///
  /// [photoIds] are the photos sent, in order; an entry points at one by
  /// position.
  factory ShopScanItem.fromReading(
    Map<String, dynamic> json, {
    required String id,
    required List<String> photoIds,
  }) {
    double? money(String key) {
      final value = (json[key] as num?)?.toDouble();
      return value != null && value > 0 ? value : null;
    }

    final photo = (json['photo'] as num?)?.toInt() ?? -1;
    final mrp = money('mrp');
    final said = money('price');
    final cost = money('cost');
    final stock = (json['quantity'] as num?)?.toInt();
    return ShopScanItem(
      id: id,
      name: '${json['name'] ?? ''}'.trim(),
      nameSure: json['name_clear'] == true,
      brand: '${json['brand'] ?? ''}'.trim(),
      size: '${json['size'] ?? ''}'.trim(),
      category: '${json['category'] ?? ''}'.trim(),
      unit: '${json['unit'] ?? ''}'.trim().isEmpty
          ? 'pcs'
          : '${json['unit']}'.trim(),
      price: said != null
          ? ScanValue(said, ScanSource.said, sure: json['price_sure'] == true)
          : mrp != null
          ? ScanValue(mrp, ScanSource.pack)
          : null,
      mrp: mrp,
      cost: cost == null
          ? null
          : ScanValue(cost, ScanSource.said, sure: json['cost_sure'] == true),
      stock: stock == null || stock <= 0
          ? null
          : ScanValue(
              stock,
              ScanSource.said,
              sure: json['quantity_sure'] == true,
            ),
      barcode: '${json['barcode'] ?? ''}'.trim(),
      visible: (json['visible'] as num?)?.toInt() ?? 0,
      gst: ScanGst.fromJson(json['gst']),
      photoId: photo >= 0 && photo < photoIds.length ? photoIds[photo] : '',
      box: _box(json['box']),
      said: '${json['said'] ?? ''}'.trim(),
    );
  }

  static Rect? _box(Object? raw) {
    if (raw is! List || raw.length != 4 || raw.any((n) => n is! num)) {
      return null;
    }
    final [l, t, r, b] = [for (final n in raw) (n as num).toDouble()];
    return l < r && t < b ? Rect.fromLTRB(l, t, r, b) : null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'nameSure': nameSure,
    'brand': brand,
    'size': size,
    'category': category,
    'unit': unit,
    'price': price?.toJson(),
    'mrp': mrp,
    'cost': cost?.toJson(),
    'stock': stock?.toJson(),
    'priceChoices': priceChoices,
    'stockChoices': stockChoices,
    'barcode': barcode,
    'visible': visible,
    'gst': gst?.toJson(),
    'said': said,
    'existingId': existingId,
    'status': status.name,
  };

  /// A saved draft. Its photo is not kept, so [photoId] comes back empty.
  static ShopScanItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String || id.isEmpty || name.isEmpty) {
      return null;
    }
    List<num> numbers(Object? raw) =>
        raw is List ? raw.whereType<num>().toList() : const [];
    return ShopScanItem(
      id: id,
      name: name,
      nameSure: json['nameSure'] != false,
      brand: '${json['brand'] ?? ''}',
      size: '${json['size'] ?? ''}',
      category: '${json['category'] ?? ''}',
      unit: '${json['unit'] ?? 'pcs'}',
      price: ScanValue.fromJson<double>(json['price']),
      mrp: (json['mrp'] as num?)?.toDouble(),
      cost: ScanValue.fromJson<double>(json['cost']),
      stock: ScanValue.fromJson<int>(json['stock']),
      priceChoices: [
        for (final n in numbers(json['priceChoices'])) n.toDouble(),
      ],
      stockChoices: [for (final n in numbers(json['stockChoices'])) n.toInt()],
      barcode: '${json['barcode'] ?? ''}',
      visible: (json['visible'] as num?)?.toInt() ?? 0,
      gst: ScanGst.fromJson(json['gst']),
      said: '${json['said'] ?? ''}',
      existingId: '${json['existingId'] ?? ''}',
      status:
          ScanStatus.values.asNameMap()[json['status']] ?? ScanStatus.waiting,
    );
  }
}
