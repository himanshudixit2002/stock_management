import 'dart:math' as math;

import '../services/goods_sums.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/unit_conversion.dart';
import 'goods_in.dart';
import 'product_model.dart';

/// Boxes and loose pieces, as they were typed.
///
/// "2 boxes" stay two boxes, also when the line turns out to be another product
/// with other boxes. The old page kept the pieces, so two boxes of 24 became
/// "4 boxes" of 12.
class Count {
  const Count({this.boxes = 0, this.loose = 0});

  /// [pieces] in whole boxes and what is left.
  factory Count.of(int pieces, {int inBox = 1}) {
    final split = splitBaseQuantity(baseQuantity: pieces, unitsPerPack: inBox);
    return Count(boxes: split.packs, loose: split.pieces);
  }

  final int boxes;
  final int loose;

  int pieces(int inBox) => boxes * math.max<int>(1, inBox) + loose;
  bool get isZero => boxes == 0 && loose == 0;

  factory Count.fromMap(dynamic map) => map is Map
      ? Count(boxes: safeInt(map['b']), loose: safeInt(map['l']))
      : const Count();
  Map<String, dynamic> toMap() => {
    if (boxes != 0) 'b': boxes,
    if (loose != 0) 'l': loose,
  };

  @override
  bool operator ==(Object other) =>
      other is Count && other.boxes == boxes && other.loose == loose;
  @override
  int get hashCode => Object.hash(boxes, loose);
}

/// Words for what goods come in. "2 box" of something is as many pieces as this
/// shop has in two boxes, and nobody knows how many when it has none.
const packWords = {
  'box',
  'boxes',
  'peti',
  'carton',
  'ctn',
  'case',
  'crate',
  'cb',
  'bag',
  'bori',
  'sack',
  'bundle',
  'tray',
  'outer',
  'jar',
  'hanger',
  'ladi',
  'पेटी',
  'डिब्बा',
  'बोरी',
};

/// The numbers a line read off a bill has when it is a certain product. "2 BOX" are
/// 48 pieces of one thing and 24 of another.
class Meant {
  const Meant({
    this.productId = '',
    required this.pieces,
    this.free = 0,
    this.amount,
    this.unit = '',
  });

  /// Empty for the numbers as they are printed, in [unit].
  final String productId;

  /// On the paper and to be paid.
  final int pieces;
  final int free;
  final double? amount;
  final String unit;

  factory Meant.fromMap(Map<String, dynamic> map) => Meant(
    productId: safeString(map['productId']),
    pieces: safeInt(map['pieces']),
    free: safeInt(map['free']),
    amount: safeNullableDouble(map['amount']),
    unit: safeString(map['unit']),
  );
  Map<String, dynamic> toMap() => {
    if (productId.isNotEmpty) 'productId': productId,
    'pieces': pieces,
    if (free > 0) 'free': free,
    if (amount != null) 'amount': amount,
    if (unit.isNotEmpty) 'unit': unit,
  };
}

/// One line of the list, the way it was typed.
class DraftLine {
  const DraftLine({
    required this.id,
    required this.name,
    this.productId = '',
    this.unit = 'pcs',
    this.boxUnit = 'box',
    this.inBox = 1,
    this.paid = const Count(),
    this.free = const Count(),
    this.missing = const Count(),
    this.broken = const Count(),
    this.price,
    this.per = PriceFor.piece,
    this.taxRate,
    this.hsnCode = '',
    this.place = '',
    this.asked,
    this.came = true,
    this.newProduct,
    this.said = '',
    this.couldBe = const [],
    this.look = '',
    this.isTyped = false,
  });

  factory DraftLine.of(ProductModel product, {required String id}) =>
      DraftLine(id: id, name: product.name).onto(product);

  final String id;

  /// Empty for something new that this person may not add to the list. It is
  /// written down by its name, for the owner.
  final String productId;
  final String name;
  final String unit;
  final String boxUnit;
  final int inBox;

  /// On the paper, and to be paid.
  final Count paid;
  final Count free;

  /// On the paper, and not in the cart.
  final Count missing;
  final Count broken;
  final double? price;
  final PriceFor per;
  final double? taxRate;
  final String hsnCode;
  final String place;

  /// Pieces that were asked for, on an order.
  final int? asked;

  /// It was in the van. Something on the order that did not come stays on the
  /// list, without a tick.
  final bool came;

  /// The product as it is to be made, when it is new.
  final Map<String, dynamic>? newProduct;

  /// What stood on the list or on the bill it was read from. To look at, as long
  /// as something about the line is open.
  final String said;

  /// What it could be, the likeliest first, and how it is printed.
  final List<Meant> couldBe;

  /// Somebody wrote its numbers. From then on nothing changes them but a person.
  final bool isTyped;

  /// How many are printed on the bill, and of what.
  Meant? get printed => couldBe.where((m) => m.productId.isEmpty).firstOrNull;

  /// Something about its numbers to compare with the paper, in words. Gone as
  /// soon as somebody has touched the line.
  final String look;

  /// It was read somewhere, and something about it is a question.
  bool get isOpen =>
      said.isNotEmpty &&
      (isNote || !counts && asked == null || look.isNotEmpty);

  bool get hasBox => inBox > 1;
  bool get isNew => newProduct != null;
  bool get isNote => productId.isEmpty;
  int get pieces => came ? paid.pieces(inBox) : 0;

  /// There is something of it to put in or to write down.
  bool get counts => came && paid.pieces(inBox) + free.pieces(inBox) > 0;

  /// What all of it comes to, as on the paper. Null without a price.
  double? get amount => price == null || pieces == 0
      ? null
      : GoodsSums.amountOf(
          price: price!,
          per: per,
          pieces: pieces,
          unitsPerBox: inBox,
        );

  /// What one piece costs by the typed price.
  double? get each {
    final all = amount;
    return all == null ? null : GoodsSums.each(all, pieces);
  }

  GoodsLine toLine({bool withPrice = true}) => GoodsLine(
    productId: productId,
    name: name,
    unit: unit,
    paid: pieces,
    free: came ? free.pieces(inBox) : 0,
    missing: came ? missing.pieces(inBox) : 0,
    broken: came ? broken.pieces(inBox) : 0,
    amount: withPrice ? amount : null,
    taxRate: taxRate,
    hsnCode: hsnCode,
    place: place,
  );

  /// The same line with a price that makes it come to [amount], written the way a
  /// paper would: for a piece, or for a box when only that is a round number.
  DraftLine comingTo(double amount) {
    bool fits(double price) =>
        (price * 100 - (price * 100).roundToDouble()).abs() < 0.001;
    if (pieces <= 0) return this;
    final each = amount / pieces;
    if (fits(each)) {
      return copyWith(price: GoodsSums.paise(each), per: PriceFor.piece);
    }
    if (hasBox && fits(each * inBox)) {
      return copyWith(price: GoodsSums.paise(each * inBox), per: PriceFor.box);
    }
    return copyWith(price: GoodsSums.paise(amount), per: PriceFor.all);
  }

  /// The line as [product], which somebody has said it is.
  ///
  /// What the bill reads as for this very product counts first, then how it is
  /// printed. A number that somebody typed stays.
  DraftLine meaning(ProductModel product) {
    final next = onto(product).copyWith(look: '');
    if (isTyped) return next;
    final own = couldBe.where((m) => m.productId == product.id).firstOrNull;
    final said =
        own ??
        printed ??
        Meant(
          pieces: paid.pieces(inBox),
          free: free.pieces(inBox),
          amount: amount,
          unit: paid.boxes > 0 ? '' : unit,
        );
    final word = said.unit.toLowerCase();
    final inBoxes =
        own == null &&
        packWords.contains(word) &&
        word != product.baseUnit.toLowerCase();
    // Two boxes of something that has none here: a person has to count.
    if (inBoxes && !next.hasBox) {
      return next.copyWith(
        paid: const Count(),
        free: const Count(),
        withoutPrice: true,
      );
    }
    Count count(int n) =>
        inBoxes ? Count(boxes: n) : Count.of(n, inBox: next.inBox);
    final counted = next.copyWith(
      paid: count(said.pieces),
      free: count(said.free),
      withoutPrice: true,
    );
    return switch (said.amount) {
      final amount? when amount > 0 => counted.comingTo(amount),
      _ => counted,
    };
  }

  /// The same line, for [product]. The numbers stay as they were typed.
  DraftLine onto(ProductModel product) => copyWith(
    productId: product.id,
    name: product.name,
    unit: product.baseUnit,
    boxUnit: product.packUnit,
    inBox: product.hasPackUnit ? product.unitsPerPack : 1,
    hsnCode: product.hsnCode,
    taxRate: product.taxRate,
    // Two boxes of something without boxes are two of it.
    paid: _fit(paid, product),
    free: _fit(free, product),
    missing: _fit(missing, product),
    broken: _fit(broken, product),
    per: per == PriceFor.box && !product.hasPackUnit ? PriceFor.piece : per,
  );

  static Count _fit(Count count, ProductModel product) =>
      product.hasPackUnit || count.boxes == 0
      ? count
      : Count(loose: count.boxes + count.loose);

  DraftLine copyWith({
    String? productId,
    String? name,
    String? unit,
    String? boxUnit,
    int? inBox,
    Count? paid,
    Count? free,
    Count? missing,
    Count? broken,
    double? price,
    bool withoutPrice = false,
    PriceFor? per,
    double? taxRate,
    String? hsnCode,
    String? place,
    int? asked,
    bool? came,
    Map<String, dynamic>? newProduct,
    String? said,
    List<Meant>? couldBe,
    String? look,
    bool? isTyped,
  }) => DraftLine(
    id: id,
    productId: productId ?? this.productId,
    name: name ?? this.name,
    unit: unit ?? this.unit,
    boxUnit: boxUnit ?? this.boxUnit,
    inBox: inBox ?? this.inBox,
    paid: paid ?? this.paid,
    free: free ?? this.free,
    missing: missing ?? this.missing,
    broken: broken ?? this.broken,
    price: withoutPrice ? null : price ?? this.price,
    per: per ?? this.per,
    taxRate: taxRate ?? this.taxRate,
    hsnCode: hsnCode ?? this.hsnCode,
    place: place ?? this.place,
    asked: asked ?? this.asked,
    came: came ?? this.came,
    newProduct: newProduct ?? this.newProduct,
    said: said ?? this.said,
    couldBe: couldBe ?? this.couldBe,
    look: look ?? this.look,
    isTyped: isTyped ?? this.isTyped,
  );

  factory DraftLine.fromMap(Map<String, dynamic> map) => DraftLine(
    id: safeString(map['id']),
    productId: safeString(map['productId']),
    name: safeString(map['name']),
    unit: safeString(map['unit'], 'pcs'),
    boxUnit: safeString(map['boxUnit'], 'box'),
    inBox: math.max(1, safeInt(map['inBox'], 1)),
    paid: Count.fromMap(map['paid']),
    free: Count.fromMap(map['free']),
    missing: Count.fromMap(map['missing']),
    broken: Count.fromMap(map['broken']),
    price: safeNullableDouble(map['price']),
    per: PriceFor.values.asNameMap()[map['per']] ?? PriceFor.piece,
    taxRate: safeNullableDouble(map['taxRate']),
    hsnCode: safeString(map['hsnCode']),
    place: PlaceNames.now.of(safeString(map['place'])),
    asked: map['asked'] == null ? null : safeInt(map['asked']),
    came: safeBool(map['came'], true),
    newProduct: map['newProduct'] is Map ? safeMap(map['newProduct']) : null,
    said: safeString(map['said']),
    couldBe: [
      if (map['couldBe'] is List)
        for (final one in map['couldBe'] as List)
          if (one is Map) Meant.fromMap(safeMap(one)),
    ],
    look: safeString(map['look']),
    isTyped: safeBool(map['isTyped']),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'productId': productId,
    'name': name,
    'unit': unit,
    'boxUnit': boxUnit,
    'inBox': inBox,
    'paid': paid.toMap(),
    if (!free.isZero) 'free': free.toMap(),
    if (!missing.isZero) 'missing': missing.toMap(),
    if (!broken.isZero) 'broken': broken.toMap(),
    if (price != null) 'price': price,
    'per': per.name,
    if (taxRate != null) 'taxRate': taxRate,
    if (hsnCode.isNotEmpty) 'hsnCode': hsnCode,
    if (place.isNotEmpty) 'place': place,
    if (asked != null) 'asked': asked,
    if (!came) 'came': false,
    if (newProduct != null) 'newProduct': newProduct,
    if (said.isNotEmpty) 'said': said,
    if (couldBe.isNotEmpty) 'couldBe': [for (final one in couldBe) one.toMap()],
    if (look.isNotEmpty) 'look': look,
    if (isTyped) 'isTyped': true,
  };
}

/// A delivery that is being counted. It is kept on the device all the time, so
/// nothing is asked when somebody leaves for a customer.
class GoodsDraft {
  const GoodsDraft({
    required this.id,
    required this.startedAt,
    this.vendorId = '',
    this.vendorName = '',
    this.orderId = '',
    this.orderSeen,
    this.restIsComing = false,
    this.place = '',
    this.lines = const [],
    this.total,
    this.billNumber = '',
    this.billDate,
    this.paid,
    this.method = 'cash',
    this.gstInside,
    this.footRate,
    this.acceptedGap,
    this.finishes = false,
    this.printedSupplier = '',
    DateTime? touchedAt,
  }) : touchedAt = touchedAt ?? startedAt;

  /// The id the delivery gets, so that saving it twice puts it in once.
  final String id;
  final DateTime startedAt;

  /// The last time somebody did something with it.
  final DateTime touchedAt;
  final String vendorId;
  final String vendorName;
  final String orderId;
  final int? orderSeen;
  final bool restIsComing;
  final String place;
  final List<DraftLine> lines;

  /// What their bill says. Null when nobody has typed it.
  final double? total;
  final String billNumber;
  final DateTime? billDate;

  /// What they were given. Null when nobody has said.
  final double? paid;
  final String method;

  /// Whether GST is in the prices of this paper, where somebody has said so.
  final bool? gstInside;

  /// One rate of GST for all of it, added at the foot, in a shop whose products
  /// have none.
  final double? footRate;

  /// The difference to their bill that somebody has explained: a discount, or
  /// something for the van.
  final double? acceptedGap;

  /// The goods are in already. Only what was left open is written: the prices.
  final bool finishes;

  /// The supplier as it stands on a bill that was photographed. What this one
  /// calls things is learned under that name.
  final String printedSupplier;

  /// The list was read off a photo.
  bool get isRead => printedSupplier.isNotEmpty;

  /// Lines somebody has to look at: what they are, or a number in doubt.
  Iterable<DraftLine> get open => lines.where((line) => line.isOpen);

  /// Nothing in it that would be missed. Who came is chosen again in a second,
  /// and tomorrow it is somebody else.
  bool get isEmpty =>
      total == null && !lines.any((line) => line.counts || line.asked != null);

  /// Lines with something in them.
  Iterable<DraftLine> get counted => lines.where((line) => line.counts);
  int get things => {
    for (final line in counted)
      line.isNote ? line.name.trim().toLowerCase() : line.productId,
  }.length;
  int get pieces => counted.fold(0, (n, line) => n + line.toLine().good);

  /// The same list as another delivery, begun [now].
  GoodsDraft asNew(String id, DateTime now) => GoodsDraft(
    id: id,
    startedAt: now,
    vendorId: vendorId,
    vendorName: vendorName,
    orderId: orderId,
    orderSeen: orderSeen,
    restIsComing: restIsComing,
    place: place,
    lines: lines,
    total: total,
    billNumber: billNumber,
    billDate: billDate,
    paid: paid,
    method: method,
    gstInside: gstInside,
    footRate: footRate,
    acceptedGap: acceptedGap,
    printedSupplier: printedSupplier,
  );

  GoodsDraft copyWith({
    String? vendorId,
    String? vendorName,
    String? orderId,
    int? orderSeen,
    bool? restIsComing,
    String? place,
    List<DraftLine>? lines,
    double? total,
    bool withoutTotal = false,
    String? billNumber,
    DateTime? billDate,
    double? paid,
    bool withoutPaid = false,
    String? method,
    bool? gstInside,
    double? footRate,
    bool withoutFootRate = false,
    double? acceptedGap,
    bool withoutAcceptedGap = false,
    DateTime? touchedAt,
  }) => GoodsDraft(
    id: id,
    startedAt: startedAt,
    touchedAt: touchedAt ?? this.touchedAt,
    vendorId: vendorId ?? this.vendorId,
    vendorName: vendorName ?? this.vendorName,
    orderId: orderId ?? this.orderId,
    orderSeen: orderSeen ?? this.orderSeen,
    restIsComing: restIsComing ?? this.restIsComing,
    place: place ?? this.place,
    lines: lines ?? this.lines,
    total: withoutTotal ? null : total ?? this.total,
    billNumber: billNumber ?? this.billNumber,
    billDate: billDate ?? this.billDate,
    paid: withoutPaid ? null : paid ?? this.paid,
    method: method ?? this.method,
    gstInside: gstInside ?? this.gstInside,
    footRate: withoutFootRate ? null : footRate ?? this.footRate,
    acceptedGap: withoutAcceptedGap ? null : acceptedGap ?? this.acceptedGap,
    finishes: finishes,
    printedSupplier: printedSupplier,
  );

  factory GoodsDraft.fromMap(Map<String, dynamic> map) => GoodsDraft(
    id: safeString(map['id']),
    startedAt: safeTimestamp(map['startedAt']),
    touchedAt: map['touchedAt'] == null
        ? null
        : safeTimestamp(map['touchedAt']),
    vendorId: safeString(map['vendorId']),
    vendorName: safeString(map['vendorName']),
    orderId: safeString(map['orderId']),
    orderSeen: map['orderSeen'] == null ? null : safeInt(map['orderSeen']),
    restIsComing: safeBool(map['restIsComing']),
    place: PlaceNames.now.of(safeString(map['place'])),
    lines: [
      if (map['lines'] is List)
        for (final line in map['lines'] as List)
          if (line is Map) DraftLine.fromMap(safeMap(line)),
    ],
    total: safeNullableDouble(map['total']),
    billNumber: safeString(map['billNumber']),
    billDate: map['billDate'] == null ? null : safeTimestamp(map['billDate']),
    paid: safeNullableDouble(map['paid']),
    method: safeString(map['method'], 'cash'),
    gstInside: map['gstInside'] == null ? null : safeBool(map['gstInside']),
    footRate: safeNullableDouble(map['footRate']),
    acceptedGap: safeNullableDouble(map['acceptedGap']),
    finishes: safeBool(map['finishes']),
    printedSupplier: safeString(map['printedSupplier']),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'startedAt': startedAt,
    'touchedAt': touchedAt,
    'vendorId': vendorId,
    'vendorName': vendorName,
    if (orderId.isNotEmpty) 'orderId': orderId,
    if (orderSeen != null) 'orderSeen': orderSeen,
    if (restIsComing) 'restIsComing': restIsComing,
    'place': place,
    'lines': [for (final line in lines) line.toMap()],
    if (total != null) 'total': total,
    if (billNumber.isNotEmpty) 'billNumber': billNumber,
    if (billDate != null) 'billDate': billDate,
    if (paid != null) 'paid': paid,
    'method': method,
    if (gstInside != null) 'gstInside': gstInside,
    if (footRate != null) 'footRate': footRate,
    if (acceptedGap != null) 'acceptedGap': acceptedGap,
    if (finishes) 'finishes': true,
    if (printedSupplier.isNotEmpty) 'printedSupplier': printedSupplier,
  };
}
