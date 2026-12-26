import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/paper_code.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';

enum ReturnType { customerReturn, vendorReturn }

enum ReturnStatus { pending, approved, processed, rejected }

/// What a supplier gave for goods that went back to them.
enum Gave {
  /// Nobody has said. They have the goods, and still owe for them.
  open,

  /// It comes off what the shop owes them.
  less,
  money,

  /// New ones for them.
  goods,
  nothing;

  static Gave of(Object? stored) =>
      values.where((g) => g.name == stored).firstOrNull ?? open;
}

class ReturnItem {
  final String productId;
  final String productName;
  final int quantity;
  final String reason;

  /// `broken`, `expired`, `wrong`, `missing` (it stands on their bill and never
  /// came), or empty. See [isUnsellable] for what older returns say.
  final String condition;

  // What follows is only there for goods on the pile of a supplier.

  /// Which line of the pile it is, and with that where it came from:
  /// `g:goods_…:p1` with a delivery, `s:…` off a shelf, `c:…` from a customer.
  final String lineId;

  /// What one piece cost, when that was known on the day it was laid there.
  final double? price;

  /// The shelf it was taken off, to put it back there. Empty for what never stood
  /// on one.
  final String place;

  /// What one piece was called when it was counted.
  final String unit;
  final DateTime? since;
  final String byName;

  ReturnItem({
    required this.productId,
    this.productName = '',
    required this.quantity,
    this.reason = '',
    this.condition = '',
    this.lineId = '',
    this.price,
    this.place = '',
    this.unit = '',
    this.since,
    this.byName = '',
  });

  /// It must not go back among the goods for sale. No word about it means that it
  /// can.
  bool get isUnsellable => const {
    'damaged',
    'defective',
    'expired',
    'broken',
  }.contains(condition.trim().toLowerCase());

  factory ReturnItem.fromMap(Map<String, dynamic> map) {
    return ReturnItem(
      productId: safeString(map['productId']),
      productName: safeString(map['productName']),
      quantity: safeInt(map['quantity']),
      reason: safeString(map['reason']),
      condition: safeString(map['condition']),
      lineId: safeString(map['lineId']),
      price: safeNullableDouble(map['price']),
      place: PlaceNames.now.of(safeString(map['place'])),
      unit: safeString(map['unit']),
      since: map['since'] == null ? null : safeTimestamp(map['since']),
      byName: safeString(map['byName']),
    );
  }

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'productName': productName,
    'quantity': quantity,
    'reason': reason,
    'condition': condition,
    if (lineId.isNotEmpty) 'lineId': lineId,
    if (price != null) 'price': price,
    if (place.isNotEmpty) 'place': place,
    if (unit.isNotEmpty) 'unit': unit,
    if (since != null) 'since': Timestamp.fromDate(since!),
    if (byName.isNotEmpty) 'byName': byName,
  };

  ReturnItem copyWith({
    String? productId,
    String? productName,
    int? quantity,
    String? reason,
    String? condition,
    double? price,
  }) {
    return ReturnItem(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      reason: reason ?? this.reason,
      condition: condition ?? this.condition,
      lineId: lineId,
      price: price ?? this.price,
      place: place,
      unit: unit,
      since: since,
      byName: byName,
    );
  }
}

class ReturnModel {
  final String id;

  /// Which one it is, counted by the shop: 8 is `SO-0008`. 0 for a paper from
  /// before they were counted. See `paperCode`.
  final int number;
  final ReturnType type;
  final String relatedOrderId;

  /// Human-readable snapshot when the user picked an order (party, status, date, etc.).
  final String relatedOrderSummary;
  final String customerId;
  final String customerName;
  final String vendorId;
  final String vendorName;
  final List<ReturnItem> items;
  final ReturnStatus status;
  final double refundAmount;
  final String notes;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Indexes into [items] whose stock movement has been applied. Processing
  /// records each line as it goes, so a retry after a failure part-way
  /// resumes instead of moving the earlier lines' stock a second time.
  ///
  /// Goods on the pile of a supplier have left the stock already, so for those all
  /// lines stand here. An app from before then moves nothing either.
  final List<int> stockAppliedLines;

  /// It is the pile of a supplier (`pile_…`): broken, old and wrong goods that wait
  /// for their van. Or what they took off it in one visit (`took_…`): then it is
  /// approved until somebody says what they gave for it, and processed after that.
  final bool isPile;
  final Gave gave;

  /// How they paid, when they gave money.
  final String method;

  /// Where the new ones were put, when they gave new ones.
  final String place;
  final DateTime? takenAt;
  final String takenByName;

  ReturnModel({
    required this.id,
    this.number = 0,
    required this.type,
    this.relatedOrderId = '',
    this.relatedOrderSummary = '',
    this.customerId = '',
    this.customerName = '',
    this.vendorId = '',
    this.vendorName = '',
    this.items = const [],
    this.status = ReturnStatus.pending,
    this.refundAmount = 0,
    this.notes = '',
    this.createdBy = '',
    this.createdByName = '',
    required this.createdAt,
    required this.updatedAt,
    this.stockAppliedLines = const [],
    this.isPile = false,
    this.gave = Gave.open,
    this.method = '',
    this.place = '',
    this.takenAt,
    this.takenByName = '',
  });

  int get pieces => items.fold(0, (all, item) => all + item.quantity);

  String get typeLabel => switch (type) {
    ReturnType.customerReturn => 'Customer Return',
    ReturnType.vendorReturn => 'Supplier Return',
  };

  String get statusLabel => switch (status) {
    ReturnStatus.pending when isPile => 'Waits here',
    ReturnStatus.approved when isPile => 'They owe you',
    ReturnStatus.pending => 'Waiting',
    ReturnStatus.approved => 'Approved',
    ReturnStatus.processed => 'Done',
    ReturnStatus.rejected => 'Rejected',
  };

  static ReturnType _typeFromString(String s) => switch (s) {
    'vendorReturn' => ReturnType.vendorReturn,
    _ => ReturnType.customerReturn,
  };

  static String _typeToString(ReturnType t) => switch (t) {
    ReturnType.customerReturn => 'customerReturn',
    ReturnType.vendorReturn => 'vendorReturn',
  };

  static ReturnStatus _statusFromString(String s) => switch (s) {
    'approved' => ReturnStatus.approved,
    'processed' => ReturnStatus.processed,
    'rejected' => ReturnStatus.rejected,
    _ => ReturnStatus.pending,
  };

  static String _statusToString(ReturnStatus s) => switch (s) {
    ReturnStatus.pending => 'pending',
    ReturnStatus.approved => 'approved',
    ReturnStatus.processed => 'processed',
    ReturnStatus.rejected => 'rejected',
  };

  factory ReturnModel.fromMap(Map<String, dynamic> map, String docId) {
    final items = safeMaps(map['items']).map(ReturnItem.fromMap).toList();
    return ReturnModel(
      id: docId,
      number: PaperNumbers.see(docId, map['number']),
      type: _typeFromString(safeString(map['type'], 'customerReturn')),
      relatedOrderId: safeString(map['relatedOrderId']),
      relatedOrderSummary: safeString(map['relatedOrderSummary']),
      customerId: safeString(map['customerId']),
      customerName: safeString(map['customerName']),
      vendorId: safeString(map['vendorId']),
      vendorName: safeString(map['vendorName']),
      items: items,
      status: _statusFromString(safeString(map['status'], 'pending')),
      refundAmount: safeDouble(map['refundAmount']),
      notes: safeString(map['notes']),
      createdBy: safeString(map['createdBy']),
      createdByName: safeString(map['createdByName']),
      createdAt: safeTimestamp(map['createdAt']),
      updatedAt: safeTimestamp(map['updatedAt']),
      stockAppliedLines: [
        if (map['stockAppliedLines'] case final List<dynamic> lines)
          for (final v in lines)
            if (v is num) v.toInt(),
      ],
      isPile: safeBool(map['pile']),
      gave: Gave.of(map['gave']),
      method: safeString(map['method']),
      place: PlaceNames.now.of(safeString(map['place'])),
      takenAt: map['takenAt'] == null ? null : safeTimestamp(map['takenAt']),
      takenByName: safeString(map['takenByName']),
    );
  }

  Map<String, dynamic> toMap() => {
    if (number > 0) 'number': number,
    'type': _typeToString(type),
    'relatedOrderId': relatedOrderId,
    'relatedOrderSummary': relatedOrderSummary,
    'customerId': customerId,
    'customerName': customerName,
    'vendorId': vendorId,
    'vendorName': vendorName,
    'items': items.map((e) => e.toMap()).toList(),
    'status': _statusToString(status),
    'refundAmount': refundAmount,
    'notes': notes,
    'createdBy': createdBy,
    'createdByName': createdByName,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
    if (stockAppliedLines.isNotEmpty) 'stockAppliedLines': stockAppliedLines,
    if (isPile) 'pile': true,
    if (gave != Gave.open) 'gave': gave.name,
    if (method.isNotEmpty) 'method': method,
    if (place.isNotEmpty) 'place': place,
    if (takenAt != null) 'takenAt': Timestamp.fromDate(takenAt!),
    if (takenByName.isNotEmpty) 'takenByName': takenByName,
  };

  ReturnModel copyWith({
    String? id,
    int? number,
    ReturnType? type,
    String? relatedOrderId,
    String? relatedOrderSummary,
    String? customerId,
    String? customerName,
    String? vendorId,
    String? vendorName,
    List<ReturnItem>? items,
    ReturnStatus? status,
    double? refundAmount,
    String? notes,
    String? createdBy,
    String? createdByName,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<int>? stockAppliedLines,
    Gave? gave,
    String? method,
    String? place,
  }) {
    return ReturnModel(
      id: id ?? this.id,
      number: number ?? this.number,
      type: type ?? this.type,
      relatedOrderId: relatedOrderId ?? this.relatedOrderId,
      relatedOrderSummary: relatedOrderSummary ?? this.relatedOrderSummary,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      vendorId: vendorId ?? this.vendorId,
      vendorName: vendorName ?? this.vendorName,
      items: items ?? this.items,
      status: status ?? this.status,
      refundAmount: refundAmount ?? this.refundAmount,
      notes: notes ?? this.notes,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      stockAppliedLines: stockAppliedLines ?? this.stockAppliedLines,
      isPile: isPile,
      gave: gave ?? this.gave,
      method: method ?? this.method,
      place: place ?? this.place,
      takenAt: takenAt,
      takenByName: takenByName,
    );
  }
}
