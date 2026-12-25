import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import 'goods_in.dart';

/// Pieces of one product that a delivery put in one place.
typedef PutIn = ({String productId, String name, String place, int pieces});

int piecesOf(Iterable<PutIn> rows) => rows.fold(0, (n, row) => n + row.pieces);

/// Goods that came in, as they stand in the book.
class Delivery {
  const Delivery({
    required this.id,
    required this.at,
    required this.savedAt,
    this.place = '',
    this.vendorId = '',
    this.vendorName = '',
    this.orderId = '',
    this.byId = '',
    this.byName = '',
    this.things = 0,
    this.pieces = 0,
    this.broken = 0,
    this.missing = 0,
    this.parts = 1,
    this.bill,
    this.tax = const GoodsTax(),
    this.billId = '',
    this.billIsLeft = false,
    this.pricesLeft = false,
    this.notes = 0,
    this.takenBack = false,
    this.stayed = 0,
    this.finished = false,
    this.lines = const [],
    this.putIn = const [],
  });

  final String id;

  /// When the goods came.
  final DateTime at;

  /// When it was written. Later than [at] for one that waited for the internet.
  final DateTime savedAt;
  final String place;
  final String vendorId;
  final String vendorName;
  final String orderId;
  final String byId;
  final String byName;
  final int things;
  final int pieces;
  final int broken;
  final int missing;

  /// How many steps it was written in. See `GoodsInService.perPart`.
  final int parts;

  /// The foot of the paper, as typed.
  final GoodsBill? bill;
  final GoodsTax tax;

  /// The supplier's bill in this app, or empty when none was written.
  final String billId;

  /// An amount was typed and no bill was written: the plan was full, or the
  /// person may not make bills. Not so for an order that had its bill already.
  final bool billIsLeft;

  /// Counted by somebody who does not see buying prices.
  final bool pricesLeft;

  /// Things that came and are in no list of products yet.
  final int notes;
  final bool takenBack;

  /// Pieces that were sold already when the rest was taken back.
  final int stayed;

  /// Somebody has written the prices, and what was only noted.
  final bool finished;

  /// Only after it was opened. A list of deliveries does not need them.
  final List<GoodsLine> lines;
  final List<PutIn> putIn;

  /// Something is left to do on it.
  bool get isOpen =>
      !takenBack && !finished && (pricesLeft || notes > 0 || billIsLeft);

  /// Nobody has written down their bill, and it can still be done. It often comes a
  /// day after the goods. Typed under Billing it would bring them in once more.
  bool get waitsForBill =>
      !takenBack && !finished && bill == null && billId.isEmpty;

  /// No bill for these goods stands in the app. They are in the stock, so a bill
  /// that is written now must not bring them once more.
  bool get hasNoBill =>
      !takenBack &&
      billId.isEmpty &&
      (bill == null || (billIsLeft && !finished));

  factory Delivery.fromMap(
    String id,
    Map<String, dynamic> data, {
    bool takenBack = false,
    bool finished = false,
  }) {
    final map = safeMap(data['delivery']);
    return Delivery(
      id: id,
      at: safeTimestamp(map['at'], safeTimestamp(data['timestamp'])),
      savedAt: safeTimestamp(data['timestamp']),
      place: PlaceNames.now.said(safeString(map['place'])),
      vendorId: safeString(map['vendorId']),
      vendorName: safeString(map['vendorName']),
      orderId: safeString(map['orderId']),
      byId: safeString(map['byId']),
      byName: safeString(map['byName']),
      things: safeInt(map['things']),
      pieces: safeInt(map['pieces']),
      broken: safeInt(map['broken']),
      missing: safeInt(map['missing']),
      parts: safeInt(map['parts'], 1),
      bill: map['bill'] is Map ? GoodsBill.fromMap(safeMap(map['bill'])) : null,
      tax: GoodsTax.fromMap(safeMap(map['tax'])),
      billId: safeString(map['billId']),
      billIsLeft: safeBool(map['billLeft']),
      pricesLeft: safeBool(map['pricesLeft']),
      notes: safeInt(map['notes']),
      takenBack: takenBack,
      finished: finished,
    );
  }

  Delivery copyWith({
    bool? takenBack,
    int? stayed,
    bool? finished,
    String? billId,
    GoodsBill? bill,
    GoodsTax? tax,
    List<GoodsLine>? lines,
    List<PutIn>? putIn,
  }) => Delivery(
    id: id,
    at: at,
    savedAt: savedAt,
    place: place,
    vendorId: vendorId,
    vendorName: vendorName,
    orderId: orderId,
    byId: byId,
    byName: byName,
    things: things,
    pieces: pieces,
    broken: broken,
    missing: missing,
    parts: parts,
    bill: bill ?? this.bill,
    tax: tax ?? this.tax,
    billId: billId ?? this.billId,
    billIsLeft: billIsLeft,
    pricesLeft: pricesLeft,
    notes: notes,
    takenBack: takenBack ?? this.takenBack,
    stayed: stayed ?? this.stayed,
    finished: finished ?? this.finished,
    lines: lines ?? this.lines,
    putIn: putIn ?? this.putIn,
  );

  /// It once more, to write the prices into.
  GoodsIn toGoods() {
    final inside = {for (final row in putIn) row.productId};
    return GoodsIn(
      id: id,
      place: place,
      lines: [
        for (final line in lines)
          line.copyWith(inStock: inside.contains(line.productId)),
      ],
      at: at,
      vendorId: vendorId,
      vendorName: vendorName,
      orderId: orderId,
      bill: bill,
      tax: tax,
      byId: byId,
      byName: byName,
      pricesLeft: pricesLeft,
    );
  }
}
