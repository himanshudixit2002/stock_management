import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/stock_places.dart';

enum TransactionType {
  stockIn,
  stockOut,
  damage,
  transfer,
  adjustment,
  hold,
  holdRelease,

  /// The product's stock was re-counted in a smaller unit ("50 box" became
  /// "500 pcs"). Carries [StockTransactionModel.quantityDelta] so a ledger
  /// rebuilt from today's balance stays continuous across the change.
  unitConversion,
}

class StockTransactionModel {
  final String id;
  final String productId;
  final String productName;
  final TransactionType type;
  final int quantity;
  final String _location;

  /// Under the name the place has today. "Godown → Shop" when goods were carried.
  String get location => PlaceNames.now.said(_location);
  final String reason;
  final String userId;
  final String userName;
  final DateTime date;
  final String vendorId;
  final String vendorName;

  /// Signed effect on stock, where the sign cannot be inferred from [type].
  /// Adjustments store [quantity] as an absolute value, so without this an
  /// adjustment row cannot say whether stock went up or down — which makes a
  /// running-balance ledger impossible to reconcile.
  ///
  /// Null on rows written before this field existed; treat that as unknown
  /// rather than as zero.
  final int? quantityDelta;

  /// For [TransactionType.unitConversion] rows: the unit stock was counted in
  /// before, the unit it is counted in after, and how many of the new one make
  /// one of the old. Empty / null on every other row.
  final String fromUnit;
  final String toUnit;
  final int? factor;

  /// Product cost frozen on an outbound / sale (or a reversing return) row.
  /// Null on inbound rows and on legacy ledger entries written before this
  /// field existed — unknown, not ₹0.
  final double? unitCostAtSale;

  /// The delivery this came in with, or was taken back with. See
  /// `GoodsInService`. Empty for everything else.
  final String deliveryId;

  StockTransactionModel({
    required this.id,
    required this.productId,
    this.productName = '',
    required this.type,
    required this.quantity,
    String location = '',
    this.reason = '',
    required this.userId,
    this.userName = '',
    required this.date,
    this.vendorId = '',
    this.vendorName = '',
    this.quantityDelta,
    this.fromUnit = '',
    this.toUnit = '',
    this.factor,
    this.unitCostAtSale,
    this.deliveryId = '',
  }) : _location = location;

  /// [location] as a person reads it: "Godown → On the way".
  String get place => placeWords(location);

  /// How a change that takes back the one before it is written. History keeps
  /// both, because it is never rewritten.
  static const undoReason = 'Undo';

  /// Takes back a slip of the finger. Nothing was sold or bought by it. The
  /// Stock In screen writes "Undo stock-in".
  bool get isUndo => reason.startsWith(undoReason);

  /// How much this row says went to customers: less than nothing when it takes
  /// back a stock out, and nothing when it takes back a stock in.
  /// What it adds to a sum of its kind. A parcel is one move, and not one when it
  /// leaves and a second one when somebody opens it.
  int get counted =>
      type == TransactionType.transfer && location.startsWith('$roadPlace → ')
      ? 0
      : quantity;

  int get wentOut => switch (type) {
    TransactionType.stockOut => isUndo ? 0 : quantity,
    TransactionType.stockIn => isUndo ? -quantity : 0,
    _ => 0,
  };

  /// [rows], newest first, without the changes that were taken back and the
  /// rows that took them back.
  static List<StockTransactionModel> withoutUndone(
    List<StockTransactionModel> rows,
  ) {
    if (!rows.any((t) => t.isUndo)) return rows;
    final gone = <int>{};
    for (final (i, undo) in rows.indexed) {
      if (!undo.isUndo) continue;
      final opposite = switch (undo.type) {
        TransactionType.stockIn => TransactionType.stockOut,
        TransactionType.stockOut => TransactionType.stockIn,
        _ => null,
      };
      if (undo.deliveryId.isNotEmpty) {
        // A delivery taken back names the row it takes back, whenever that was.
        // What was sold of it already stays: those pieces did come in.
        final came = rows.indexWhere(
          (t) =>
              t.type == TransactionType.stockIn &&
              t.deliveryId == undo.deliveryId &&
              t.productId == undo.productId &&
              t.quantity == undo.quantity &&
              t.location == undo.location,
        );
        if (came > i && gone.add(came)) gone.add(i);
        continue;
      }
      // Undoing a count is one more correction, and no report sells those.
      if (opposite == null) continue;
      gone.add(i);
      for (var j = i + 1; j < rows.length; j++) {
        final t = rows[j];
        if (undo.date.difference(t.date) > const Duration(hours: 1)) break;
        if (!gone.contains(j) &&
            !t.isUndo &&
            t.type == opposite &&
            t.productId == undo.productId &&
            t.quantity == undo.quantity &&
            t.location == undo.location) {
          gone.add(j);
          break;
        }
      }
    }
    return [
      for (final (i, t) in rows.indexed)
        if (!gone.contains(i)) t,
    ];
  }

  /// Signed effect of this row on stock, or null when it cannot be determined
  /// (a legacy adjustment with no [quantityDelta] recorded).
  int? get signedEffect => switch (type) {
    TransactionType.stockIn => quantity,
    TransactionType.stockOut || TransactionType.damage => -quantity,
    TransactionType.adjustment ||
    TransactionType.unitConversion => quantityDelta,
    // Transfers move stock between locations; net product stock is unchanged.
    // Holds only reserve, they do not move anything.
    TransactionType.transfer ||
    TransactionType.hold ||
    TransactionType.holdRelease => 0,
  };

  /// What it did to the stock of [place], or to all shelves when that is empty: a
  /// parcel that leaves is on none.
  int effectOn(String place) {
    bool here(String at) => place.isEmpty ? isShelf(at) : at.trim() == place;
    final named = location;
    if (type != TransactionType.transfer) {
      return here(named) ? signedEffect ?? 0 : 0;
    }
    final ends = named.split('→');
    if (ends.length != 2) return 0;
    return (here(ends[1]) ? quantity : 0) - (here(ends[0]) ? quantity : 0);
  }

  /// "50 box → 500 pcs" for a [TransactionType.unitConversion] row, empty for
  /// any other. Stock goes from n to n × factor, so the delta is n × (factor −
  /// 1) and n falls out of it without storing a third number.
  String get conversionSummary {
    final f = factor ?? 0;
    if (type != TransactionType.unitConversion || f < 2) return '';
    final before = (quantityDelta ?? 0) ~/ (f - 1);
    return '$before $fromUnit = ${before * f} $toUnit';
  }

  String get typeLabel {
    return switch (type) {
      TransactionType.stockIn => 'Came in',
      TransactionType.stockOut => 'Went out',
      TransactionType.damage => 'Damage',
      TransactionType.transfer => 'Moved',
      TransactionType.adjustment => 'Correction',
      TransactionType.hold => 'Kept aside',
      TransactionType.holdRelease => 'Put back',
      TransactionType.unitConversion => 'New unit',
    };
  }

  String get typeIcon {
    return switch (type) {
      TransactionType.stockIn => '📦',
      TransactionType.stockOut => '📤',
      TransactionType.damage => '⚠️',
      TransactionType.transfer => '🔄',
      TransactionType.adjustment => '📋',
      TransactionType.hold => '⏸️',
      TransactionType.holdRelease => '▶️',
      TransactionType.unitConversion => '🔁',
    };
  }

  static TransactionType _typeFromString(String type) {
    return switch (type) {
      'stock_in' => TransactionType.stockIn,
      'stock_out' => TransactionType.stockOut,
      'damage' => TransactionType.damage,
      'transfer' => TransactionType.transfer,
      'adjustment' => TransactionType.adjustment,
      'hold' => TransactionType.hold,
      'hold_release' => TransactionType.holdRelease,
      'unit_conversion' => TransactionType.unitConversion,
      _ => TransactionType.adjustment,
    };
  }

  static String _typeToString(TransactionType type) {
    return switch (type) {
      TransactionType.stockIn => 'stock_in',
      TransactionType.stockOut => 'stock_out',
      TransactionType.damage => 'damage',
      TransactionType.transfer => 'transfer',
      TransactionType.adjustment => 'adjustment',
      TransactionType.hold => 'hold',
      TransactionType.holdRelease => 'hold_release',
      TransactionType.unitConversion => 'unit_conversion',
    };
  }

  factory StockTransactionModel.fromMap(
    Map<String, dynamic> map,
    String docId,
  ) {
    final rawQty = safeInt(map['quantity']);
    return StockTransactionModel(
      id: docId,
      productId: safeString(map['productId']),
      productName: safeString(map['productName']),
      type: _typeFromString(safeString(map['type'], 'stock_in')),
      quantity: rawQty < 0 ? 0 : rawQty,
      location: safeString(map['location']),
      reason: safeString(map['reason']),
      userId: safeString(map['userId']),
      userName: safeString(map['userName']),
      date: safeTimestamp(map['date']),
      vendorId: safeString(map['vendorId']),
      vendorName: safeString(map['vendorName']),
      quantityDelta: map['quantityDelta'] == null
          ? null
          : safeInt(map['quantityDelta']),
      fromUnit: safeString(map['fromUnit']),
      toUnit: safeString(map['toUnit']),
      factor: map['factor'] == null ? null : safeInt(map['factor']),
      unitCostAtSale: _unitCostAtSaleFromMap(map),
      deliveryId: safeString(map['deliveryId']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'productId': productId,
      'productName': productName,
      'type': _typeToString(type),
      'quantity': quantity,
      'location': location,
      'reason': reason,
      'userId': userId,
      'userName': userName,
      'date': Timestamp.fromDate(date),
      'vendorId': vendorId,
      'vendorName': vendorName,
      if (quantityDelta != null) 'quantityDelta': quantityDelta,
      if (fromUnit.isNotEmpty) 'fromUnit': fromUnit,
      if (toUnit.isNotEmpty) 'toUnit': toUnit,
      if (factor != null) 'factor': factor,
      if (unitCostAtSale != null) 'unitCostAtSale': unitCostAtSale,
      if (deliveryId.isNotEmpty) 'deliveryId': deliveryId,
    };
  }

  StockTransactionModel copyWith({
    String? id,
    String? productId,
    String? productName,
    TransactionType? type,
    int? quantity,
    String? location,
    String? reason,
    String? userId,
    String? userName,
    DateTime? date,
    String? vendorId,
    String? vendorName,
    int? quantityDelta,
    String? fromUnit,
    String? toUnit,
    int? factor,
    double? unitCostAtSale,
    String? deliveryId,
  }) {
    return StockTransactionModel(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      type: type ?? this.type,
      quantity: quantity ?? this.quantity,
      location: location ?? this.location,
      reason: reason ?? this.reason,
      userId: userId ?? this.userId,
      userName: userName ?? this.userName,
      date: date ?? this.date,
      vendorId: vendorId ?? this.vendorId,
      vendorName: vendorName ?? this.vendorName,
      quantityDelta: quantityDelta ?? this.quantityDelta,
      fromUnit: fromUnit ?? this.fromUnit,
      toUnit: toUnit ?? this.toUnit,
      factor: factor ?? this.factor,
      unitCostAtSale: unitCostAtSale ?? this.unitCostAtSale,
      deliveryId: deliveryId ?? this.deliveryId,
    );
  }
}

double? _unitCostAtSaleFromMap(Map<String, dynamic> map) {
  if (!map.containsKey('unitCostAtSale') || map['unitCostAtSale'] == null) {
    return null;
  }
  final parsed = safeNullableDouble(map['unitCostAtSale']);
  if (parsed == null) return null;
  return parsed < 0 ? 0 : parsed;
}
