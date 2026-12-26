import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/paper_code.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';

enum POStatus { draft, sent, partial, received, cancelled }

class POItem {
  final String productId;
  final String productName;

  /// What went into the stock and what is still to come.
  ///
  /// It follows what was settled: 8 of 10 came and the rest is not coming makes
  /// it 8, and 12 that came makes it 12. So "all came" and "on the way" are the
  /// same sums as ever, here, on the server and in an app from last month. What
  /// was asked stays in [askedQuantity].
  final int quantity;

  /// Pieces that went into the stock for this line, free ones too.
  final int receivedQuantity;
  final double unitPrice;

  /// What one piece cost before the supplier wrote back another price, which is
  /// [unitPrice] since. Null when they named none.
  final double? priceBefore;

  /// Where the received units were actually put.
  ///
  /// Recorded at receipt so a later cancellation can take the stock back out of
  /// the place it went in. Without it, cancelling reversed against the
  /// workspace's *first configured* location — which either threw ("Not enough
  /// available stock at Main", leaving the order uncancellable with phantom
  /// units on the books) or, if that location happened to hold enough, deleted
  /// somebody else's stock from it.
  ///
  /// Empty on orders received before this was recorded; callers fall back to
  /// the old behaviour and say so.
  final String receivedLocation;

  /// What was asked for, once [quantity] no longer says so. 0 for something
  /// that came without having been asked. Null until goods have come.
  final int? askedQuantity;

  /// How many of [receivedQuantity] cost nothing: 10 paid, 1 free.
  final int freeQuantity;

  /// Pieces that came and could not be sold. Never in the stock, so not in
  /// [receivedQuantity] either.
  final int brokenQuantity;

  /// How many of the received ones went back to the supplier later.
  final int returnedQuantity;

  POItem({
    required this.productId,
    this.productName = '',
    required this.quantity,
    this.receivedQuantity = 0,
    this.unitPrice = 0,
    this.priceBefore,
    this.receivedLocation = '',
    this.askedQuantity,
    this.freeQuantity = 0,
    this.brokenQuantity = 0,
    this.returnedQuantity = 0,
  });

  /// How many were asked for, on every order there is.
  int get asked => askedQuantity ?? quantity;

  /// Still on its way.
  int get stillToCome =>
      quantity > receivedQuantity ? quantity - receivedQuantity : 0;

  /// What of it is in the shop, or was sold since.
  int get kept => receivedQuantity > returnedQuantity
      ? receivedQuantity - returnedQuantity
      : 0;

  /// They were asked for it and wrote back that they have none.
  bool get isNotThere => asked > 0 && quantity <= 0 && receivedQuantity <= 0;

  factory POItem.fromMap(Map<String, dynamic> map) {
    return POItem(
      productId: safeString(map['productId']),
      productName: safeString(map['productName']),
      quantity: safeInt(map['quantity']),
      receivedQuantity: safeInt(map['receivedQuantity']),
      unitPrice: safeDouble(map['unitPrice']),
      priceBefore: safeNullableDouble(map['priceBefore']),
      receivedLocation: PlaceNames.now.of(safeString(map['receivedLocation'])),
      askedQuantity: map['askedQuantity'] == null
          ? null
          : safeInt(map['askedQuantity']),
      freeQuantity: safeInt(map['freeQuantity']),
      brokenQuantity: safeInt(map['brokenQuantity']),
      returnedQuantity: safeInt(map['returnedQuantity']),
    );
  }

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'productName': productName,
    'quantity': quantity,
    'receivedQuantity': receivedQuantity,
    'unitPrice': unitPrice,
    if (priceBefore != null) 'priceBefore': priceBefore,
    'receivedLocation': receivedLocation,
    if (askedQuantity != null) 'askedQuantity': askedQuantity,
    if (freeQuantity > 0) 'freeQuantity': freeQuantity,
    if (brokenQuantity > 0) 'brokenQuantity': brokenQuantity,
    if (returnedQuantity > 0) 'returnedQuantity': returnedQuantity,
  };

  POItem copyWith({
    String? productId,
    String? productName,
    int? quantity,
    int? receivedQuantity,
    double? unitPrice,
    double? priceBefore,
    String? receivedLocation,
    int? askedQuantity,
    int? freeQuantity,
    int? brokenQuantity,
    int? returnedQuantity,
  }) {
    return POItem(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      receivedQuantity: receivedQuantity ?? this.receivedQuantity,
      unitPrice: unitPrice ?? this.unitPrice,
      priceBefore: priceBefore ?? this.priceBefore,
      receivedLocation: receivedLocation ?? this.receivedLocation,
      askedQuantity: askedQuantity ?? this.askedQuantity,
      freeQuantity: freeQuantity ?? this.freeQuantity,
      brokenQuantity: brokenQuantity ?? this.brokenQuantity,
      returnedQuantity: returnedQuantity ?? this.returnedQuantity,
    );
  }
}

class PurchaseOrderModel {
  final String id;

  /// Which one it is, counted by the shop: 8 is `SO-0008`. 0 for a paper from
  /// before they were counted. See `paperCode`.
  final int number;
  final String vendorId;
  final String vendorName;
  final POStatus status;
  final List<POItem> items;
  final double totalAmount;
  final DateTime expectedDate;
  final DateTime? receivedDate;
  final String notes;
  final String invoiceId;

  /// Set when this PO was auto-created from a purchase bill (standalone bill).
  final String originInvoiceId;

  /// When the supplier was asked. Null on orders from before this was kept.
  final DateTime? sentAt;

  /// When what they wrote back was written down, see `BuyListService.answer`.
  final DateTime? answeredAt;

  /// What the list was written in, by the name of a `ListLanguage`. The next
  /// list for the same supplier starts with it.
  final String language;

  /// The last delivery that put goods in on it, see GoodsInService, which writes
  /// it. Goods that came that way go back that way too. Never written from here.
  final String deliveryId;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  PurchaseOrderModel({
    required this.id,
    this.number = 0,
    required this.vendorId,
    this.vendorName = '',
    this.status = POStatus.draft,
    this.items = const [],
    this.totalAmount = 0,
    required this.expectedDate,
    this.receivedDate,
    this.notes = '',
    this.invoiceId = '',
    this.originInvoiceId = '',
    this.sentAt,
    this.answeredAt,
    this.language = '',
    this.deliveryId = '',
    this.createdBy = '',
    this.createdByName = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// The day the supplier was asked, as far as it is known.
  DateTime get askedOn => sentAt ?? createdAt;

  /// The lines with the numbers they had in the message. What came without being
  /// asked stood in no message and has none.
  List<(int?, POItem)> get numbered {
    var number = 0;
    return [for (final line in items) (line.asked > 0 ? ++number : null, line)];
  }

  String get statusLabel => labelFor(status);

  /// What people say of a list for a supplier. Never "draft" or "received".
  static String labelFor(POStatus status) => switch (status) {
    POStatus.draft => 'Not sent',
    POStatus.sent => 'Asked',
    POStatus.partial => 'Some came',
    POStatus.received => 'Came',
    POStatus.cancelled => 'Called off',
  };

  static POStatus _statusFromString(String s) => switch (s) {
    'sent' => POStatus.sent,
    'partial' => POStatus.partial,
    'received' => POStatus.received,
    'cancelled' => POStatus.cancelled,
    _ => POStatus.draft,
  };

  static String _statusToString(POStatus s) => switch (s) {
    POStatus.draft => 'draft',
    POStatus.sent => 'sent',
    POStatus.partial => 'partial',
    POStatus.received => 'received',
    POStatus.cancelled => 'cancelled',
  };

  factory PurchaseOrderModel.fromMap(Map<String, dynamic> map, String docId) {
    final items = safeMaps(map['items']).map(POItem.fromMap).toList();
    return PurchaseOrderModel(
      id: docId,
      number: PaperNumbers.see(docId, map['number']),
      vendorId: safeString(map['vendorId']),
      vendorName: safeString(map['vendorName']),
      status: _statusFromString(safeString(map['status'], 'draft')),
      items: items,
      totalAmount: safeDouble(map['totalAmount']),
      expectedDate: safeTimestamp(map['expectedDate']),
      receivedDate: map['receivedDate'] != null
          ? safeTimestamp(map['receivedDate'])
          : null,
      notes: safeString(map['notes']),
      invoiceId: safeString(map['invoiceId']),
      originInvoiceId: safeString(map['originInvoiceId']),
      sentAt: map['sentAt'] == null ? null : safeTimestamp(map['sentAt']),
      answeredAt: map['answeredAt'] == null
          ? null
          : safeTimestamp(map['answeredAt']),
      language: safeString(map['language']),
      deliveryId: safeString(safeMap(map['lastGoodsIn'])['id']),
      createdBy: safeString(map['createdBy']),
      createdByName: safeString(map['createdByName']),
      createdAt: safeTimestamp(map['createdAt']),
      updatedAt: safeTimestamp(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
    if (number > 0) 'number': number,
    'vendorId': vendorId,
    'vendorName': vendorName,
    'status': _statusToString(status),
    'items': items.map((e) => e.toMap()).toList(),
    'totalAmount': totalAmount,
    'expectedDate': Timestamp.fromDate(expectedDate),
    if (receivedDate != null) 'receivedDate': Timestamp.fromDate(receivedDate!),
    'notes': notes,
    'invoiceId': invoiceId,
    'originInvoiceId': originInvoiceId,
    if (sentAt != null) 'sentAt': Timestamp.fromDate(sentAt!),
    if (answeredAt != null) 'answeredAt': Timestamp.fromDate(answeredAt!),
    if (language.isNotEmpty) 'language': language,
    'createdBy': createdBy,
    'createdByName': createdByName,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
  };

  PurchaseOrderModel copyWith({
    String? id,
    int? number,
    String? vendorId,
    String? vendorName,
    POStatus? status,
    List<POItem>? items,
    double? totalAmount,
    DateTime? expectedDate,
    DateTime? receivedDate,
    String? notes,
    String? invoiceId,
    String? originInvoiceId,
    DateTime? sentAt,
    DateTime? answeredAt,
    String? language,
    String? createdBy,
    String? createdByName,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearReceivedDate = false,
  }) {
    return PurchaseOrderModel(
      id: id ?? this.id,
      number: number ?? this.number,
      vendorId: vendorId ?? this.vendorId,
      vendorName: vendorName ?? this.vendorName,
      status: status ?? this.status,
      items: items ?? this.items,
      totalAmount: totalAmount ?? this.totalAmount,
      expectedDate: expectedDate ?? this.expectedDate,
      receivedDate: clearReceivedDate
          ? null
          : (receivedDate ?? this.receivedDate),
      notes: notes ?? this.notes,
      invoiceId: invoiceId ?? this.invoiceId,
      originInvoiceId: originInvoiceId ?? this.originInvoiceId,
      sentAt: sentAt ?? this.sentAt,
      answeredAt: answeredAt ?? this.answeredAt,
      language: language ?? this.language,
      deliveryId: deliveryId,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
