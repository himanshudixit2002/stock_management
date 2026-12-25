import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/date_formats.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';

/// Where a parcel is: packed, on the way, there, or taken back.
///
/// The one that matters is [dispatched]: the goods have left one place and have
/// not arrived at the other, so they stand on no shelf. See `ParcelService`.
enum TransferOrderStatus { draft, dispatched, received, cancelled }

/// One product in a parcel.
class TransferOrderLine {
  final String productId;
  final String productName;
  final String unit;

  /// What the order asks to move.
  final int quantity;

  /// What left the place it was packed in. Zero while it is only packed. What
  /// turns out to be [backQuantity] never left, and is taken off here.
  final int dispatchedQuantity;

  /// What was there when the parcel was opened.
  final int receivedQuantity;

  /// Not in the parcel after all: it still stood where it was packed.
  final int backQuantity;
  final int brokenQuantity;
  final int lostQuantity;

  const TransferOrderLine({
    required this.productId,
    this.productName = '',
    this.unit = '',
    required this.quantity,
    this.dispatchedQuantity = 0,
    this.receivedQuantity = 0,
    this.backQuantity = 0,
    this.brokenQuantity = 0,
    this.lostQuantity = 0,
  });

  /// How many are still on the way: they have left, and nobody has said yet what
  /// became of them.
  int get inTransitQuantity {
    final diff =
        dispatchedQuantity - receivedQuantity - brokenQuantity - lostQuantity;
    return diff > 0 ? diff : 0;
  }

  /// How many were written on the parcel when it left.
  int get sentQuantity => dispatchedQuantity + backQuantity;

  factory TransferOrderLine.fromMap(Map<String, dynamic> map) =>
      TransferOrderLine(
        productId: safeString(map['productId']),
        productName: safeString(map['productName']),
        unit: safeString(map['unit']),
        quantity: safeInt(map['quantity']),
        dispatchedQuantity: safeInt(map['dispatchedQuantity']),
        receivedQuantity: safeInt(map['receivedQuantity']),
        backQuantity: safeInt(map['backQuantity']),
        brokenQuantity: safeInt(map['brokenQuantity']),
        lostQuantity: safeInt(map['lostQuantity']),
      );

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'productName': productName,
    'unit': unit,
    'quantity': quantity,
    'dispatchedQuantity': dispatchedQuantity,
    'receivedQuantity': receivedQuantity,
    if (backQuantity > 0) 'backQuantity': backQuantity,
    if (brokenQuantity > 0) 'brokenQuantity': brokenQuantity,
    if (lostQuantity > 0) 'lostQuantity': lostQuantity,
  };

  TransferOrderLine copyWith({
    String? productId,
    String? productName,
    String? unit,
    int? quantity,
    int? dispatchedQuantity,
    int? receivedQuantity,
    int? backQuantity,
    int? brokenQuantity,
    int? lostQuantity,
  }) => TransferOrderLine(
    productId: productId ?? this.productId,
    productName: productName ?? this.productName,
    unit: unit ?? this.unit,
    quantity: quantity ?? this.quantity,
    dispatchedQuantity: dispatchedQuantity ?? this.dispatchedQuantity,
    receivedQuantity: receivedQuantity ?? this.receivedQuantity,
    backQuantity: backQuantity ?? this.backQuantity,
    brokenQuantity: brokenQuantity ?? this.brokenQuantity,
    lostQuantity: lostQuantity ?? this.lostQuantity,
  );
}

/// One time that a parcel was opened: by whom, and how many of each came.
class ParcelOpening {
  const ParcelOpening({
    required this.id,
    required this.at,
    this.by = '',
    this.byName = '',
    this.came = const {},
    this.settled = false,
  });

  /// Made on the device, so that sending it twice opens it once.
  final String id;
  final DateTime at;
  final String by;
  final String byName;

  /// How many came, by the number of the line.
  final Map<int, int> came;

  /// Somebody said of a piece that it is broken, lost or never left. That was
  /// written down as a loss or put back, and cannot be undone with one tap.
  final bool settled;

  factory ParcelOpening.fromMap(Map<String, dynamic> map) => ParcelOpening(
    id: safeString(map['id']),
    at: safeTimestamp(map['at']),
    by: safeString(map['by']),
    byName: safeString(map['byName']),
    came: {
      for (final MapEntry(:key, :value) in safeMap(map['came']).entries)
        ?int.tryParse(key): safeInt(value),
    },
    settled: safeBool(map['settled']),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'at': Timestamp.fromDate(at),
    'by': by,
    'byName': byName,
    'came': {for (final MapEntry(:key, :value) in came.entries) '$key': value},
    if (settled) 'settled': true,
  };
}

/// Goods that go from one place of the shop to another, in one parcel.
class TransferOrderModel {
  final String id;
  final String referenceNumber;
  final String _from;
  final String _to;

  /// Under the names the places have today. What is not there yet arrives where
  /// the goods of a closed place went; how it was before is told as it was.
  String get fromLocation => status == TransferOrderStatus.draft
      ? PlaceNames.now.of(_from)
      : PlaceNames.now.said(_from);
  String get toLocation => switch (status) {
    TransferOrderStatus.draft ||
    TransferOrderStatus.dispatched => PlaceNames.now.of(_to),
    _ => PlaceNames.now.said(_to),
  };
  final TransferOrderStatus status;
  final List<TransferOrderLine> lines;
  final String notes;

  /// Who takes it: "Raju", "own tempo", "Porter".
  final String carrier;

  /// The number of the vehicle, or the one to look it up with.
  final String trackingReference;

  /// It was there at once, carried next door: it was never on the way.
  final bool direct;

  /// Every time it was opened, the first one first. Empty for one that was taken
  /// in by an app from before.
  final List<ParcelOpening> openings;

  final DateTime? expectedAt;
  final DateTime? dispatchedAt;
  final DateTime? receivedAt;
  final String dispatchedBy;
  final String dispatchedByName;
  final String receivedBy;
  final String receivedByName;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  TransferOrderModel({
    required this.id,
    this.referenceNumber = '',
    required String fromLocation,
    required String toLocation,
    this.status = TransferOrderStatus.draft,
    this.lines = const [],
    this.notes = '',
    this.carrier = '',
    this.trackingReference = '',
    this.direct = false,
    this.openings = const [],
    this.expectedAt,
    this.dispatchedAt,
    this.receivedAt,
    this.dispatchedBy = '',
    this.dispatchedByName = '',
    this.receivedBy = '',
    this.receivedByName = '',
    this.createdBy = '',
    this.createdByName = '',
    required this.createdAt,
    required this.updatedAt,
  }) : _from = fromLocation,
       _to = toLocation;

  /// The number to write on the parcel and to say on the phone. It comes from
  /// [id], so it needs no counter, and is there without internet.
  String get code => codeOf(id);

  static String codeOf(String id) =>
      '${id.codeUnits.fold(7, (code, unit) => (code * 31 + unit) % 9000) + 1000}';

  /// This one as it is once it has left, or stands at the other place already.
  TransferOrderModel asSent({
    required DateTime at,
    required String userId,
    required String userName,
  }) => copyWith(
    status: direct
        ? TransferOrderStatus.received
        : TransferOrderStatus.dispatched,
    lines: [
      for (final line in lines)
        line.copyWith(
          dispatchedQuantity: line.quantity,
          receivedQuantity: direct ? line.quantity : 0,
        ),
    ],
    dispatchedAt: at,
    dispatchedBy: userId,
    dispatchedByName: userName,
    receivedAt: direct ? at : null,
    receivedBy: direct ? userId : null,
    receivedByName: direct ? userName : null,
    updatedAt: at,
  );

  int get totalQuantity =>
      lines.fold(0, (acc, l) => acc + (l.quantity > 0 ? l.quantity : 0));

  int get totalDispatched =>
      lines.fold(0, (acc, l) => acc + l.dispatchedQuantity);

  int get totalReceived => lines.fold(0, (acc, l) => acc + l.receivedQuantity);

  int get totalInTransit =>
      lines.fold(0, (acc, l) => acc + l.inTransitQuantity);

  int get totalBroken => lines.fold(0, (acc, l) => acc + l.brokenQuantity);
  int get totalLost => lines.fold(0, (acc, l) => acc + l.lostQuantity);
  int get totalBack => lines.fold(0, (acc, l) => acc + l.backQuantity);

  bool get canDispatch =>
      status == TransferOrderStatus.draft &&
      lines.isNotEmpty &&
      totalQuantity > 0;

  bool get canReceive =>
      status == TransferOrderStatus.dispatched && totalInTransit > 0;

  /// Whether all of it can still go back where it was packed.
  bool get canCancel =>
      status == TransferOrderStatus.draft ||
      (status == TransferOrderStatus.dispatched &&
          totalReceived + totalBack + totalBroken + totalLost == 0);

  bool get canEdit => status == TransferOrderStatus.draft;

  /// True when it is closed and fewer came than left. In one that was closed by an
  /// app from before nobody was asked what became of them, and they are still
  /// counted as stock on the way.
  bool get hasShortage =>
      status == TransferOrderStatus.received && totalReceived < totalDispatched;

  /// How many days this shipment has been in transit, or null when it is not.
  int? get daysInTransit {
    if (status != TransferOrderStatus.dispatched || dispatchedAt == null) {
      return null;
    }
    return DateTime.now().difference(dispatchedAt!).inDays;
  }

  bool get isOverdue =>
      status == TransferOrderStatus.dispatched &&
      expectedAt != null &&
      AppDates.isOver(expectedAt!);

  String get statusLabel => statusLabelOf(status);

  static String statusLabelOf(TransferOrderStatus s) => switch (s) {
    TransferOrderStatus.draft => 'Packed',
    TransferOrderStatus.dispatched => 'On the way',
    TransferOrderStatus.received => 'Arrived',
    TransferOrderStatus.cancelled => 'Taken back',
  };

  static TransferOrderStatus statusFromString(String s) => switch (s) {
    'dispatched' => TransferOrderStatus.dispatched,
    'received' => TransferOrderStatus.received,
    'cancelled' => TransferOrderStatus.cancelled,
    _ => TransferOrderStatus.draft,
  };

  static String statusToString(TransferOrderStatus s) => switch (s) {
    TransferOrderStatus.draft => 'draft',
    TransferOrderStatus.dispatched => 'dispatched',
    TransferOrderStatus.received => 'received',
    TransferOrderStatus.cancelled => 'cancelled',
  };

  factory TransferOrderModel.fromMap(Map<String, dynamic> map, String docId) {
    final rawLines = map['lines'];
    return TransferOrderModel(
      id: docId,
      referenceNumber: safeString(map['referenceNumber']),
      fromLocation: safeString(map['fromLocation']),
      toLocation: safeString(map['toLocation']),
      status: statusFromString(safeString(map['status'], 'draft')),
      lines: rawLines is List
          ? rawLines
                .whereType<Map>()
                .map(
                  (e) =>
                      TransferOrderLine.fromMap(Map<String, dynamic>.from(e)),
                )
                .toList()
          : const [],
      notes: safeString(map['notes']),
      carrier: safeString(map['carrier']),
      trackingReference: safeString(map['trackingReference']),
      direct: safeBool(map['direct']),
      openings: [
        for (final opening in safeMaps(map['openings']))
          ParcelOpening.fromMap(opening),
      ],
      expectedAt: map['expectedAt'] == null
          ? null
          : safeTimestamp(map['expectedAt']),
      dispatchedAt: map['dispatchedAt'] == null
          ? null
          : safeTimestamp(map['dispatchedAt']),
      receivedAt: map['receivedAt'] == null
          ? null
          : safeTimestamp(map['receivedAt']),
      dispatchedBy: safeString(map['dispatchedBy']),
      dispatchedByName: safeString(map['dispatchedByName']),
      receivedBy: safeString(map['receivedBy']),
      receivedByName: safeString(map['receivedByName']),
      createdBy: safeString(map['createdBy']),
      createdByName: safeString(map['createdByName']),
      createdAt: safeTimestamp(map['createdAt']),
      updatedAt: safeTimestamp(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
    'referenceNumber': referenceNumber,
    'fromLocation': fromLocation,
    'toLocation': toLocation,
    'status': statusToString(status),
    'lines': lines.map((l) => l.toMap()).toList(),
    'notes': notes,
    'carrier': carrier,
    'trackingReference': trackingReference,
    if (direct) 'direct': true,
    if (openings.isNotEmpty) 'openings': [for (final o in openings) o.toMap()],
    if (expectedAt != null) 'expectedAt': Timestamp.fromDate(expectedAt!),
    if (dispatchedAt != null) 'dispatchedAt': Timestamp.fromDate(dispatchedAt!),
    if (receivedAt != null) 'receivedAt': Timestamp.fromDate(receivedAt!),
    'dispatchedBy': dispatchedBy,
    'dispatchedByName': dispatchedByName,
    'receivedBy': receivedBy,
    'receivedByName': receivedByName,
    'createdBy': createdBy,
    'createdByName': createdByName,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
  };

  TransferOrderModel copyWith({
    String? id,
    String? referenceNumber,
    String? fromLocation,
    String? toLocation,
    TransferOrderStatus? status,
    List<TransferOrderLine>? lines,
    String? notes,
    String? carrier,
    String? trackingReference,
    bool? direct,
    List<ParcelOpening>? openings,
    DateTime? expectedAt,
    DateTime? dispatchedAt,
    DateTime? receivedAt,
    String? dispatchedBy,
    String? dispatchedByName,
    String? receivedBy,
    String? receivedByName,
    String? createdBy,
    String? createdByName,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TransferOrderModel(
    id: id ?? this.id,
    referenceNumber: referenceNumber ?? this.referenceNumber,
    fromLocation: fromLocation ?? _from,
    toLocation: toLocation ?? _to,
    status: status ?? this.status,
    lines: lines ?? this.lines,
    notes: notes ?? this.notes,
    carrier: carrier ?? this.carrier,
    trackingReference: trackingReference ?? this.trackingReference,
    direct: direct ?? this.direct,
    openings: openings ?? this.openings,
    expectedAt: expectedAt ?? this.expectedAt,
    dispatchedAt: dispatchedAt ?? this.dispatchedAt,
    receivedAt: receivedAt ?? this.receivedAt,
    dispatchedBy: dispatchedBy ?? this.dispatchedBy,
    dispatchedByName: dispatchedByName ?? this.dispatchedByName,
    receivedBy: receivedBy ?? this.receivedBy,
    receivedByName: receivedByName ?? this.receivedByName,
    createdBy: createdBy ?? this.createdBy,
    createdByName: createdByName ?? this.createdByName,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
