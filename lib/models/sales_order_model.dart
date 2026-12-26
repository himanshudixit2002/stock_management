import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/paper_code.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';

enum SOStatus { draft, confirmed, dispatched, delivered, cancelled }

class SOItem {
  final String productId;
  final String productName;
  final int quantity;
  final int dispatchedQuantity;

  /// Qty recorded back on this line when a customer return is processed (capped vs dispatched).
  final int returnedQuantity;
  final double unitPrice;

  /// Product cost frozen when this line was written. Null on legacy orders
  /// recorded before cost-at-sale existed — unknown, not ₹0.
  final double? unitCostAtSale;

  /// How many of the sent ones left from which place, so that they go back
  /// there. Empty on orders from before this was kept.
  final Map<String, int> sentFrom;

  /// How many of them stand on a bill. Null on orders from before this was kept:
  /// one with a bill was billed as a whole then. See `order_billing.dart`.
  final int? billedQuantity;

  SOItem({
    required this.productId,
    this.productName = '',
    required this.quantity,
    this.dispatchedQuantity = 0,
    this.returnedQuantity = 0,
    this.unitPrice = 0,
    this.unitCostAtSale,
    this.sentFrom = const {},
    this.billedQuantity,
  });

  factory SOItem.fromMap(Map<String, dynamic> map) {
    return SOItem(
      productId: safeString(map['productId']),
      productName: safeString(map['productName']),
      quantity: safeInt(map['quantity']),
      dispatchedQuantity: safeInt(map['dispatchedQuantity']),
      returnedQuantity: safeInt(map['returnedQuantity']),
      unitPrice: safeDouble(map['unitPrice']),
      unitCostAtSale: _unitCostAtSaleFromMap(map),
      sentFrom: countsOf(map['sentFrom']),
      billedQuantity: map['billedQuantity'] == null
          ? null
          : safeInt(map['billedQuantity']),
    );
  }

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'productName': productName,
    'quantity': quantity,
    'dispatchedQuantity': dispatchedQuantity,
    'returnedQuantity': returnedQuantity,
    'unitPrice': unitPrice,
    if (unitCostAtSale != null) 'unitCostAtSale': unitCostAtSale,
    if (sentFrom.isNotEmpty) 'sentFrom': sentFrom,
    'billedQuantity': ?billedQuantity,
  };

  /// Units of this line still awaiting dispatch (never negative).
  int get remainingToDispatch {
    final r = quantity - dispatchedQuantity;
    return r < 0 ? 0 : r;
  }

  SOItem copyWith({
    String? productId,
    String? productName,
    int? quantity,
    int? dispatchedQuantity,
    int? returnedQuantity,
    double? unitPrice,
    double? unitCostAtSale,
    Map<String, int>? sentFrom,
    int? billedQuantity,
  }) {
    return SOItem(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      dispatchedQuantity: dispatchedQuantity ?? this.dispatchedQuantity,
      returnedQuantity: returnedQuantity ?? this.returnedQuantity,
      unitPrice: unitPrice ?? this.unitPrice,
      unitCostAtSale: unitCostAtSale ?? this.unitCostAtSale,
      sentFrom: sentFrom ?? this.sentFrom,
      billedQuantity: billedQuantity ?? this.billedQuantity,
    );
  }

  /// Where [count] sent pieces go back to: where they came from, and what is
  /// known of none to [otherwise].
  Map<String, int> placesToReturn(int count, {required String otherwise}) {
    final back = <String, int>{};
    var left = count;
    for (final MapEntry(key: place, value: sent) in sentFrom.entries) {
      if (left <= 0) break;
      final here = sent < left ? sent : left;
      back[place] = here;
      left -= here;
    }
    if (left > 0) back[otherwise] = (back[otherwise] ?? 0) + left;
    return back;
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

class SalesOrderModel {
  final String id;

  /// Which one it is, counted by the shop: 8 is `SO-0008`. 0 for a paper from
  /// before they were counted. See `paperCode`.
  final int number;
  final String customerId;
  final String customerName;
  final SOStatus status;
  final List<SOItem> items;
  final double totalAmount;
  final String notes;
  final String invoiceId;

  /// When set, this order was auto-created from a standalone sales invoice ([originInvoiceId]).
  final String originInvoiceId;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  SalesOrderModel({
    required this.id,
    this.number = 0,
    required this.customerId,
    this.customerName = '',
    this.status = SOStatus.draft,
    this.items = const [],
    this.totalAmount = 0,
    this.notes = '',
    this.invoiceId = '',
    this.originInvoiceId = '',
    this.createdBy = '',
    this.createdByName = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// Total ordered units across all lines.
  int get totalUnits => items.fold<int>(0, (s, i) => s + i.quantity);

  /// Total units already dispatched across all lines.
  int get dispatchedUnits =>
      items.fold<int>(0, (s, i) => s + i.dispatchedQuantity);

  /// Units still awaiting dispatch across all lines.
  int get remainingUnits =>
      items.fold<int>(0, (s, i) => s + i.remainingToDispatch);

  /// True when every line has been fully dispatched.
  bool get isFullyDispatched =>
      items.isNotEmpty && items.every((i) => i.remainingToDispatch <= 0);

  /// True when some but not all units have been dispatched.
  bool get isPartiallyDispatched => dispatchedUnits > 0 && !isFullyDispatched;

  String get statusLabel => switch (status) {
    SOStatus.draft => 'Draft',
    SOStatus.confirmed => 'Confirmed',
    SOStatus.dispatched => 'Sent',
    SOStatus.delivered => 'Delivered',
    SOStatus.cancelled => 'Cancelled',
  };

  static SOStatus _statusFromString(String s) => switch (s) {
    'confirmed' => SOStatus.confirmed,
    'dispatched' => SOStatus.dispatched,
    'delivered' => SOStatus.delivered,
    'cancelled' => SOStatus.cancelled,
    _ => SOStatus.draft,
  };

  static String _statusToString(SOStatus s) => switch (s) {
    SOStatus.draft => 'draft',
    SOStatus.confirmed => 'confirmed',
    SOStatus.dispatched => 'dispatched',
    SOStatus.delivered => 'delivered',
    SOStatus.cancelled => 'cancelled',
  };

  factory SalesOrderModel.fromMap(Map<String, dynamic> map, String docId) {
    final items = safeMaps(map['items']).map(SOItem.fromMap).toList();
    return SalesOrderModel(
      id: docId,
      number: PaperNumbers.see(docId, map['number']),
      customerId: safeString(map['customerId']),
      customerName: safeString(map['customerName']),
      status: _statusFromString(safeString(map['status'], 'draft')),
      items: items,
      totalAmount: safeDouble(map['totalAmount']),
      notes: safeString(map['notes']),
      invoiceId: safeString(map['invoiceId']),
      originInvoiceId: safeString(map['originInvoiceId']),
      createdBy: safeString(map['createdBy']),
      createdByName: safeString(map['createdByName']),
      createdAt: safeTimestamp(map['createdAt']),
      updatedAt: safeTimestamp(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
    if (number > 0) 'number': number,
    'customerId': customerId,
    'customerName': customerName,
    'status': _statusToString(status),
    'items': items.map((e) => e.toMap()).toList(),
    'totalAmount': totalAmount,
    'notes': notes,
    'invoiceId': invoiceId,
    'originInvoiceId': originInvoiceId,
    'createdBy': createdBy,
    'createdByName': createdByName,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
  };

  SalesOrderModel copyWith({
    String? id,
    int? number,
    String? customerId,
    String? customerName,
    SOStatus? status,
    List<SOItem>? items,
    double? totalAmount,
    String? notes,
    String? invoiceId,
    String? originInvoiceId,
    String? createdBy,
    String? createdByName,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SalesOrderModel(
      id: id ?? this.id,
      number: number ?? this.number,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      status: status ?? this.status,
      items: items ?? this.items,
      totalAmount: totalAmount ?? this.totalAmount,
      notes: notes ?? this.notes,
      invoiceId: invoiceId ?? this.invoiceId,
      originInvoiceId: originInvoiceId ?? this.originInvoiceId,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
