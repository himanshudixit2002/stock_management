import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import 'name_slip.dart';

/// The name slip whose person stands at the counter: what is tied up for them,
/// so that this bill may take what nobody else is sold, and at which price.
class PosSlip {
  const PosSlip({
    required this.id,
    required this.name,
    required this.goods,
    this.customerId = '',
    this.phone = '',
    this.prices = const {},
  });

  factory PosSlip.of(NameSlip slip) {
    final goods = <String, Map<String, int>>{};
    final prices = <String, double>{};
    for (final line in slip.lines) {
      final places = goods[line.productId] ??= {};
      places[line.location] =
          (places[line.location] ?? 0) + line.remainingQuantity;
      if (line.price case final price?) prices[line.productId] = price;
    }
    return PosSlip(
      id: slip.id,
      name: slip.name,
      customerId: slip.customerId,
      phone: slip.phone,
      goods: goods,
      prices: prices,
    );
  }

  final String id;

  /// Whose it is.
  final String name;
  final String customerId;
  final String phone;

  /// How many pieces are kept, by product and place. The place is empty for what
  /// is kept without one.
  final Map<String, Map<String, int>> goods;

  /// What one piece costs them: fixed on the day it was tied up. A product that is
  /// missing here goes by today's price.
  final Map<String, double> prices;

  int keptOf(String productId) =>
      (goods[productId] ?? const {}).values.fold(0, (all, n) => all + n);

  /// How many of them can leave from [place]: those that lie there, and those
  /// that are kept wherever they lie.
  int keptAt(String productId, String place) {
    final places = goods[productId] ?? const {};
    return (places[place] ?? 0) + (place.isEmpty ? 0 : places[''] ?? 0);
  }

  factory PosSlip.fromMap(Map<String, dynamic> map) => PosSlip(
    id: safeString(map['id']),
    name: safeString(map['name']),
    customerId: safeString(map['customerId']),
    phone: safeString(map['phone']),
    goods: {
      for (final MapEntry(key: id, value: places) in safeMap(
        map['goods'],
      ).entries)
        id: countsOf(places),
    },
    prices: {
      for (final MapEntry(:key, :value) in safeMap(map['prices']).entries)
        key: safeDouble(value),
    },
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'customerId': customerId,
    'phone': phone,
    'goods': goods,
    'prices': prices,
  };
}

/// Pieces that are kept for somebody, and go with this bill to somebody else.
/// Whoever may decide about kept goods said so at the counter.
///
/// It is a permission and no more: they leave their slip when the bill is saved,
/// and only if nothing else is left by then.
class PosLent {
  const PosLent({
    required this.lineId,
    required this.name,
    required this.productId,
    required this.place,
    required this.many,
  });

  /// The line of the slip they are kept on.
  final String lineId;

  /// Whose they are.
  final String name;
  final String productId;

  /// Empty when they are kept wherever they lie.
  final String place;
  final int many;

  PosLent withMany(int many) => PosLent(
    lineId: lineId,
    name: name,
    productId: productId,
    place: place,
    many: many,
  );

  factory PosLent.fromMap(Map<String, dynamic> map) => PosLent(
    lineId: safeString(map['lineId']),
    name: safeString(map['name']),
    productId: safeString(map['productId']),
    place: PlaceNames.now.of(safeString(map['place'])),
    many: safeInt(map['many']),
  );

  Map<String, dynamic> toMap() => {
    'lineId': lineId,
    'name': name,
    'productId': productId,
    'place': place,
    'many': many,
  };
}
