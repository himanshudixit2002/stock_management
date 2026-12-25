import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';

/// One thing that came from a supplier: what their paper says of it, and what
/// was really in the cart.
class GoodsLine {
  const GoodsLine({
    required this.productId,
    required this.name,
    this.unit = 'pcs',
    this.paid = 0,
    this.free = 0,
    this.missing = 0,
    this.broken = 0,
    this.amount,
    this.taxRate,
    this.hsnCode = '',
    this.place = '',
    this.inStock = false,
  });

  /// Empty for something that is not in the list of products yet, written down
  /// by somebody who may not add it.
  final String productId;
  final String name;

  /// What one piece was called when it was counted. If the product is counted in
  /// another unit by now, the number means something else.
  final String unit;

  /// Pieces on the paper that cost money.
  final int paid;

  /// Pieces on the paper that cost nothing: 10 + 1.
  final int free;

  /// Of [paid] and [free], how many were not in the cart.
  final int missing;

  /// Came, and cannot be sold. They never enter the stock.
  final int broken;

  /// What the [paid] pieces cost together, as it stands on the paper. Null when
  /// nobody wrote a price.
  final double? amount;

  /// GST of this product in percent. Null means the usual rate of the shop.
  final double? taxRate;
  final String hsnCode;

  /// Where it was put, when that is not the place of the whole delivery.
  final String place;

  /// It stands in the stock already, and only its price is written now.
  final bool inStock;

  int get onPaper => paid + free;
  int get came => _atLeast0(onPaper - missing);

  /// What goes on the shelf.
  int get good => _atLeast0(came - broken);

  /// How much of what was asked for this fills. A free piece fills nothing: the
  /// supplier gave it on top.
  int get filled => _atLeast0(paid - missing);
  bool get isEmpty => onPaper <= 0;
  bool get hasPrice => amount != null;

  static int _atLeast0(int n) => n < 0 ? 0 : n;

  GoodsLine copyWith({
    String? productId,
    String? name,
    String? unit,
    int? paid,
    int? free,
    int? missing,
    int? broken,
    double? amount,
    bool withoutAmount = false,
    double? taxRate,
    String? hsnCode,
    String? place,
    bool? inStock,
  }) => GoodsLine(
    productId: productId ?? this.productId,
    name: name ?? this.name,
    unit: unit ?? this.unit,
    paid: paid ?? this.paid,
    free: free ?? this.free,
    missing: missing ?? this.missing,
    broken: broken ?? this.broken,
    amount: withoutAmount ? null : amount ?? this.amount,
    taxRate: taxRate ?? this.taxRate,
    hsnCode: hsnCode ?? this.hsnCode,
    place: place ?? this.place,
    inStock: inStock ?? this.inStock,
  );

  factory GoodsLine.fromMap(Map<String, dynamic> map) => GoodsLine(
    productId: safeString(map['productId']),
    name: safeString(map['name']),
    unit: safeString(map['unit'], 'pcs'),
    paid: safeInt(map['paid']),
    free: safeInt(map['free']),
    missing: safeInt(map['missing']),
    broken: safeInt(map['broken']),
    amount: safeNullableDouble(map['amount']),
    taxRate: safeNullableDouble(map['taxRate']),
    hsnCode: safeString(map['hsnCode']),
    place: PlaceNames.now.of(safeString(map['place'])),
    inStock: safeBool(map['inStock']),
  );

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'name': name,
    'unit': unit,
    'paid': paid,
    if (free > 0) 'free': free,
    if (missing > 0) 'missing': missing,
    if (broken > 0) 'broken': broken,
    if (amount != null) 'amount': amount,
    if (taxRate != null) 'taxRate': taxRate,
    if (hsnCode.isNotEmpty) 'hsnCode': hsnCode,
    if (place.isNotEmpty) 'place': place,
    if (inStock) 'inStock': inStock,
  };
}

/// Whether GST is inside a price: on this paper, and in what the shop writes
/// down as its buying price.
class GoodsTax {
  const GoodsTax({
    this.onBills = false,
    this.usualRate = 0,
    this.onPaper = false,
    this.inCosts,
  });

  /// The shop shows GST on its bills. Without it a price is a price, and the GST
  /// a supplier adds is simply part of what the goods cost.
  final bool onBills;

  /// For things without a rate of their own, in percent.
  final double usualRate;

  /// The prices on this paper have GST inside. If not, it is added at the foot.
  final bool onPaper;

  /// The shop's buying prices have GST inside. Null when nobody has said, and
  /// then a price is kept as it was typed.
  final bool? inCosts;

  double rateOf(GoodsLine line) => line.taxRate ?? usualRate;

  GoodsTax copyWith({
    bool? onBills,
    double? usualRate,
    bool? onPaper,
    bool? inCosts,
  }) => GoodsTax(
    onBills: onBills ?? this.onBills,
    usualRate: usualRate ?? this.usualRate,
    onPaper: onPaper ?? this.onPaper,
    inCosts: inCosts ?? this.inCosts,
  );

  factory GoodsTax.fromMap(Map<String, dynamic> map) => GoodsTax(
    onBills: safeBool(map['onBills']),
    usualRate: safeDouble(map['usualRate']),
    onPaper: safeBool(map['onPaper']),
    inCosts: map['inCosts'] == null ? null : safeBool(map['inCosts']),
  );

  Map<String, dynamic> toMap() => {
    'onBills': onBills,
    'usualRate': usualRate,
    'onPaper': onPaper,
    if (inCosts != null) 'inCosts': inCosts,
  };
}

/// The foot of the supplier's paper, and what they were given for it.
class GoodsBill {
  const GoodsBill({
    required this.total,
    this.number = '',
    this.date,
    this.paid = 0,
    this.method = 'cash',
    this.vendorGstin = '',
    this.placeOfSupply = '',
    this.otherState = false,
    this.prefix = 'BILL',
    this.taxLabel = 'GST',
    this.currencyCode = '',
  });

  /// What the paper says is to pay. It is what the shop owes, also where the
  /// prices on the lines say something else.
  final double total;

  /// The number the supplier gave it.
  final String number;

  /// The day on the paper. Null means the day the goods came.
  final DateTime? date;
  final double paid;
  final String method;
  final String vendorGstin;
  final String placeOfSupply;

  /// The supplier is in another state, so it is IGST.
  final bool otherState;

  /// How the shop numbers the bills of its suppliers.
  final String prefix;
  final String taxLabel;
  final String currencyCode;

  factory GoodsBill.fromMap(Map<String, dynamic> map) => GoodsBill(
    total: safeDouble(map['total']),
    number: safeString(map['number']),
    date: map['date'] == null ? null : safeTimestamp(map['date']),
    paid: safeDouble(map['paid']),
    method: safeString(map['method'], 'cash'),
    vendorGstin: safeString(map['vendorGstin']),
    placeOfSupply: safeString(map['placeOfSupply']),
    otherState: safeBool(map['otherState']),
    prefix: safeString(map['prefix'], 'BILL'),
    taxLabel: safeString(map['taxLabel'], 'GST'),
    currencyCode: safeString(map['currencyCode']),
  );

  Map<String, dynamic> toMap() => {
    'total': total,
    'number': number,
    if (date != null) 'date': date,
    'paid': paid,
    'method': method,
    if (vendorGstin.isNotEmpty) 'vendorGstin': vendorGstin,
    if (placeOfSupply.isNotEmpty) 'placeOfSupply': placeOfSupply,
    if (otherState) 'otherState': otherState,
    'prefix': prefix,
    'taxLabel': taxLabel,
    if (currencyCode.isNotEmpty) 'currencyCode': currencyCode,
  };
}

/// What the page "Goods came in" opens with. All of it can be left out.
class GoodsInStart {
  const GoodsInStart({
    this.vendorId = '',
    this.vendorName = '',
    this.orderId = '',
    this.productIds = const [],
    this.deliveryId = '',
    this.isAgain = false,
    this.draftId = '',
  });

  final String vendorId;
  final String vendorName;

  /// Everything on this order stands there ticked, as it was asked for.
  final String orderId;

  /// One product opens its number at once: how many, done.
  final List<String> productIds;

  /// A delivery that is in already, to write what was left open: its prices.
  final String deliveryId;

  /// [deliveryId] was taken back, and goes in once more with what was wrong put
  /// right.
  final bool isAgain;

  /// A list that was begun on this device, to go on with it.
  final String draftId;
}

/// Everything that came with one van, whole, so that it can also wait on the
/// device until there is internet.
class GoodsIn {
  const GoodsIn({
    required this.id,
    required this.place,
    required this.lines,
    required this.at,
    this.vendorId = '',
    this.vendorName = '',
    this.orderId = '',
    this.orderSeen,
    this.restIsComing = false,
    this.newThings = const {},
    this.bill,
    this.tax = const GoodsTax(),
    this.byId = '',
    this.byName = '',
    this.pricesLeft = false,
  });

  /// Made on the device before anything is saved. Saving the same id twice puts
  /// the goods in once.
  final String id;

  /// Where it all went, unless a line says otherwise.
  final String place;
  final List<GoodsLine> lines;
  final DateTime at;
  final String vendorId;
  final String vendorName;

  /// The order these goods were asked for with, or empty.
  final String orderId;

  /// How many pieces had come on that order when this was begun. If it is more
  /// by now, somebody else has put a van in, and it may be the same one.
  final int? orderSeen;

  /// What was asked and is not here comes another day. Otherwise the order is
  /// done with what came.
  final bool restIsComing;

  /// Products that do not exist yet, as they are to be saved, by the id they get.
  final Map<String, Map<String, dynamic>> newThings;
  final GoodsBill? bill;
  final GoodsTax tax;

  /// Who counted. It can be somebody else than who is signed in when a delivery
  /// that waited is sent.
  final String byId;
  final String byName;

  /// Counted by somebody who does not see buying prices. The owner writes them
  /// later.
  final bool pricesLeft;

  GoodsIn copyWith({
    String? place,
    List<GoodsLine>? lines,
    DateTime? at,
    String? vendorId,
    String? vendorName,
    Map<String, Map<String, dynamic>>? newThings,
    GoodsBill? bill,
    GoodsTax? tax,
    bool? pricesLeft,
  }) => GoodsIn(
    id: id,
    place: place ?? this.place,
    lines: lines ?? this.lines,
    at: at ?? this.at,
    vendorId: vendorId ?? this.vendorId,
    vendorName: vendorName ?? this.vendorName,
    orderId: orderId,
    orderSeen: orderSeen,
    restIsComing: restIsComing,
    newThings: newThings ?? this.newThings,
    bill: bill ?? this.bill,
    tax: tax ?? this.tax,
    byId: byId,
    byName: byName,
    pricesLeft: pricesLeft ?? this.pricesLeft,
  );

  int get things => {
    for (final line in lines)
      line.productId.isEmpty ? line.name : line.productId,
  }.length;
  int get pieces => lines.fold(0, (sum, line) => sum + line.good);
  int get broken => lines.fold(0, (sum, line) => sum + line.broken);
  int get missing => lines.fold(0, (sum, line) => sum + line.missing);

  factory GoodsIn.fromMap(Map<String, dynamic> map) => GoodsIn(
    id: safeString(map['id']),
    place: PlaceNames.now.of(safeString(map['place'])),
    lines: [
      if (map['lines'] is List)
        for (final line in map['lines'] as List)
          if (line is Map) GoodsLine.fromMap(safeMap(line)),
    ],
    at: safeTimestamp(map['at']),
    vendorId: safeString(map['vendorId']),
    vendorName: safeString(map['vendorName']),
    orderId: safeString(map['orderId']),
    orderSeen: map['orderSeen'] == null ? null : safeInt(map['orderSeen']),
    restIsComing: safeBool(map['restIsComing']),
    newThings: {
      for (final MapEntry(:key, :value) in safeMap(map['newThings']).entries)
        key: safeMap(value),
    },
    bill: map['bill'] is Map ? GoodsBill.fromMap(safeMap(map['bill'])) : null,
    tax: GoodsTax.fromMap(safeMap(map['tax'])),
    byId: safeString(map['byId']),
    byName: safeString(map['byName']),
    pricesLeft: safeBool(map['pricesLeft']),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'place': place,
    'lines': [for (final line in lines) line.toMap()],
    'at': at,
    'vendorId': vendorId,
    'vendorName': vendorName,
    'orderId': orderId,
    if (orderSeen != null) 'orderSeen': orderSeen,
    'restIsComing': restIsComing,
    if (newThings.isNotEmpty) 'newThings': newThings,
    if (bill != null) 'bill': bill!.toMap(),
    'tax': tax.toMap(),
    'byId': byId,
    'byName': byName,
    'pricesLeft': pricesLeft,
  };
}
