import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/date_formats.dart';
import '../utils/parse_helpers.dart';

/// Credit/debit notes are separate document types so they never land in
/// receivables/payables totals by accident. Delivery challans and proforma
/// invoices are non-tax operational documents that can convert to sales invoices.
enum InvoiceType {
  sales,
  purchase,
  creditNote,
  deliveryChallan,
  proforma,
  debitNote,
}

enum InvoiceStatus {
  draft,
  sent,
  partiallyPaid,
  paid,
  overdue,
  cancelled,
  refunded,
}

class InvoiceItem {
  final String productId;
  final String productName;
  final int quantity;
  final String unit;
  final double unitPrice;
  final double discountPercent;
  final double taxRate;
  final String location;
  final String hsnCode;

  /// Cost per unit snapshotted at sale time so historical COGS does not shift
  /// when product cost prices are edited later.
  final double costPrice;

  /// Product cost frozen when this line was written. Null on legacy invoices
  /// recorded before cost-at-sale existed — unknown, not ₹0.
  final double? unitCostAtSale;

  InvoiceItem({
    required this.productId,
    this.productName = '',
    required this.quantity,
    this.unit = 'pcs',
    this.unitPrice = 0,
    this.discountPercent = 0,
    this.taxRate = 0,
    this.location = '',
    this.hsnCode = '',
    this.costPrice = 0,
    this.unitCostAtSale,
  });

  double get lineSubtotal => quantity * unitPrice;
  double get lineDiscount => lineSubtotal * discountPercent.clamp(0, 100) / 100;
  double get lineTaxable => lineSubtotal - lineDiscount;
  double get lineTax => lineTaxable * taxRate / 100;
  double get lineTotal => lineTaxable + lineTax;

  /// `10%` or `3.33%`. A discount given in rupees is stored as its share of
  /// the line, which can run to fifteen decimals.
  String get discountLabel =>
      '${discountPercent.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}%';

  factory InvoiceItem.fromMap(Map<String, dynamic> map) {
    return InvoiceItem(
      productId: safeString(map['productId']),
      productName: safeString(map['productName']),
      quantity: safeInt(map['quantity']),
      unit: safeString(map['unit'], 'pcs'),
      unitPrice: safeDouble(map['unitPrice']),
      discountPercent: safeDouble(map['discountPercent']),
      taxRate: safeDouble(map['taxRate']),
      location: safeString(map['location']),
      hsnCode: safeString(map['hsnCode']),
      costPrice: safeDouble(map['costPrice']),
      unitCostAtSale: _unitCostAtSaleFromMap(map),
    );
  }

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'productName': productName,
    'quantity': quantity,
    'unit': unit,
    'unitPrice': unitPrice,
    'discountPercent': discountPercent,
    'taxRate': taxRate,
    'location': location,
    if (hsnCode.isNotEmpty) 'hsnCode': hsnCode,
    if (costPrice > 0) 'costPrice': costPrice,
    if (unitCostAtSale != null) 'unitCostAtSale': unitCostAtSale,
  };

  InvoiceItem copyWith({
    String? productId,
    String? productName,
    int? quantity,
    String? unit,
    double? unitPrice,
    double? discountPercent,
    double? taxRate,
    String? location,
    String? hsnCode,
    double? costPrice,
    double? unitCostAtSale,
  }) {
    return InvoiceItem(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      unitPrice: unitPrice ?? this.unitPrice,
      discountPercent: discountPercent ?? this.discountPercent,
      taxRate: taxRate ?? this.taxRate,
      location: location ?? this.location,
      hsnCode: hsnCode ?? this.hsnCode,
      costPrice: costPrice ?? this.costPrice,
      unitCostAtSale: unitCostAtSale ?? this.unitCostAtSale,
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

class PaymentRecord {
  final String id;
  final double amount;
  final DateTime date;
  final String method;
  final String referenceNumber;
  final String notes;

  /// Cash the customer handed over, when it was more than [amount]. Printed on
  /// the receipt with the change; never counted as money taken.
  final double tendered;

  PaymentRecord({
    required this.id,
    required this.amount,
    required this.date,
    this.method = 'cash',
    this.referenceNumber = '',
    this.notes = '',
    this.tendered = 0,
  });

  /// Change given back, zero when the exact amount was paid.
  double get change => tendered > amount ? tendered - amount : 0;

  factory PaymentRecord.fromMap(Map<String, dynamic> map) {
    return PaymentRecord(
      id: safeString(map['id']),
      amount: safeDouble(map['amount']),
      date: safeTimestamp(map['date']),
      method: safeString(map['method'], 'cash'),
      referenceNumber: safeString(map['referenceNumber']),
      notes: safeString(map['notes']),
      tendered: safeDouble(map['tendered']),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'amount': amount,
    'date': Timestamp.fromDate(date),
    'method': method,
    'referenceNumber': referenceNumber,
    'notes': notes,
    if (tendered > 0) 'tendered': tendered,
  };

  String get methodLabel => switch (method) {
    'cash' => 'Cash',
    'upi' => 'UPI',
    'card' => 'Card',
    'bank' => 'Bank Transfer',
    'cheque' => 'Cheque',
    _ => method,
  };
}

class InvoiceModel {
  final String id;
  final InvoiceType invoiceType;
  final String invoiceNumber;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final String customerAddress;
  final String vendorId;
  final String vendorName;
  final InvoiceStatus status;
  final List<InvoiceItem> items;
  final double discountPercent;
  final double discountAmount;
  final String taxLabel;
  final double subtotal;
  final double totalDiscount;
  final double invoiceDiscount;
  final double totalTax;
  final double roundOff;
  final double grandTotal;
  final String placeOfSupply;
  final String customerGstin;
  final String vendorGstin;
  final bool isInterState;
  final double cgstTotal;
  final double sgstTotal;
  final double igstTotal;
  final bool reverseCharge;
  final bool taxEnabled;
  final bool taxInclusive;
  // E-Invoice (IRP) and E-Way Bill fields
  final String irn;
  final String ackNumber;
  final String ackDate;
  final String signedQrCode;
  final String eWayBillNumber;
  final String eWayBillDate;
  final String vehicleNumber;
  final String transporterName;
  final String transporterId;
  final int distanceKm;
  // Multi-currency metadata (empty currencyCode means workspace default)
  final String currencyCode;
  final double exchangeRate;
  final double amountPaid;
  final double amountDue;
  final List<PaymentRecord> payments;
  final DateTime invoiceDate;
  final DateTime dueDate;
  final String notes;
  final String termsText;
  final String linkedSalesOrderId;
  final String linkedPurchaseOrderId;
  final String linkedCreditNoteId;

  /// The till shift this sale belongs to, when it was rung up at a register.
  ///
  /// Stamped by Fast POS rather than inferred from a time window: two registers
  /// open at once would otherwise both claim the same sales, and a cash-up that
  /// counts somebody else's takings is worse than no cash-up.
  final String registerSessionId;

  /// Total credited back against this invoice by credit notes.
  final double creditedAmount;

  /// True after inventory was adjusted for this document: sales stock removed or purchase stock added.
  final bool stockDeducted;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  InvoiceModel({
    required this.id,
    this.invoiceType = InvoiceType.sales,
    required this.invoiceNumber,
    required this.customerId,
    this.customerName = '',
    this.customerPhone = '',
    this.customerAddress = '',
    this.vendorId = '',
    this.vendorName = '',
    this.status = InvoiceStatus.draft,
    this.items = const [],
    this.discountPercent = 0,
    this.discountAmount = 0,
    this.taxLabel = 'GST',
    this.subtotal = 0,
    this.totalDiscount = 0,
    this.invoiceDiscount = 0,
    this.totalTax = 0,
    this.roundOff = 0,
    this.grandTotal = 0,
    this.placeOfSupply = '',
    this.customerGstin = '',
    this.vendorGstin = '',
    this.isInterState = false,
    this.cgstTotal = 0,
    this.sgstTotal = 0,
    this.igstTotal = 0,
    this.reverseCharge = false,
    this.taxEnabled = true,
    this.taxInclusive = false,
    this.irn = '',
    this.ackNumber = '',
    this.ackDate = '',
    this.signedQrCode = '',
    this.eWayBillNumber = '',
    this.eWayBillDate = '',
    this.vehicleNumber = '',
    this.transporterName = '',
    this.transporterId = '',
    this.distanceKm = 0,
    this.currencyCode = '',
    this.exchangeRate = 1.0,
    this.amountPaid = 0,
    this.amountDue = 0,
    this.payments = const [],
    required this.invoiceDate,
    required this.dueDate,
    this.notes = '',
    this.termsText = '',
    this.linkedSalesOrderId = '',
    this.linkedPurchaseOrderId = '',
    this.linkedCreditNoteId = '',
    this.registerSessionId = '',
    this.creditedAmount = 0,
    this.stockDeducted = false,
    this.createdBy = '',
    this.createdByName = '',
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isSales => invoiceType == InvoiceType.sales;
  bool get isPurchase => invoiceType == InvoiceType.purchase;
  bool get isCreditNote => invoiceType == InvoiceType.creditNote;
  bool get isDeliveryChallan => invoiceType == InvoiceType.deliveryChallan;
  bool get isProforma => invoiceType == InvoiceType.proforma;
  bool get isDebitNote => invoiceType == InvoiceType.debitNote;
  bool get isNonTaxDocument => isDeliveryChallan || isProforma;
  bool get isVendorSide => isPurchase || isDebitNote;
  double get grandTotalInBaseCurrency =>
      grandTotal * (exchangeRate <= 0 ? 1.0 : exchangeRate);

  String get typeLabel => switch (invoiceType) {
    InvoiceType.sales => 'Tax Invoice',
    InvoiceType.purchase => 'Purchase Bill',
    InvoiceType.creditNote => 'Credit Note',
    InvoiceType.deliveryChallan => 'Delivery Challan',
    InvoiceType.proforma => 'Proforma Invoice',
    InvoiceType.debitNote => 'Debit Note',
  };

  /// Credit notes are customer-side; debit notes are supplier-side.
  String get partyName => isVendorSide ? vendorName : customerName;
  String get partyId => isVendorSide ? vendorId : customerId;
  String get partyGstin => isVendorSide ? vendorGstin : customerGstin;

  /// The invoice this credit note was raised against, if any.
  String get creditedInvoiceId => linkedSalesOrderId;

  /// What is still owed on this document — the single definition of that.
  ///
  /// Derived rather than reading the stored [amountDue], and it subtracts
  /// [creditedAmount]. Four screens used to answer this question four ways for
  /// the same invoice: a 1,000 invoice with a 400 credit note showed 600 on the
  /// invoice, 1,000 on the customer statement and in totalAccountsReceivable
  /// (both of which summed `grandTotal - amountPaid` and skipped credit notes
  /// entirely), and 600 again in customerOutstanding.
  ///
  /// Cancelled and draft documents owe nothing: one is void, the other is not
  /// yet a claim. The epsilon absorbs the float residue that unrounded totals
  /// leave behind, so a fully settled invoice reads as exactly zero.
  double get outstanding {
    if (isCancelled || isDraft) return 0;
    final due = grandTotal - amountPaid - creditedAmount;
    return due <= 0.01 ? 0 : due;
  }

  /// What a line comes to on this document, tax and line discount counted.
  ///
  /// [InvoiceItem.lineTotal] always adds tax, but a line does not know whether
  /// its price already had tax in it. On a tax-inclusive bill that printed a
  /// 118 item as 139.24 above a total of 118.
  double amountOf(InvoiceItem item) =>
      taxInclusive ? item.lineTaxable : item.lineTotal;

  /// Kept on a device without a connection, and still waiting for its number.
  bool get hasTemporaryNumber => invoiceNumber.startsWith('OFF-');

  String get statusLabel => labelFor(status);

  /// The display name of [status], shared by the cards and the filter chips.
  static String labelFor(InvoiceStatus status) => switch (status) {
    InvoiceStatus.draft => 'Draft',
    InvoiceStatus.sent => 'Sent',
    InvoiceStatus.partiallyPaid => 'Part paid',
    InvoiceStatus.paid => 'Paid',
    InvoiceStatus.overdue => 'Late',
    InvoiceStatus.cancelled => 'Cancelled',
    InvoiceStatus.refunded => 'Refunded',
  };

  bool get isDraft => status == InvoiceStatus.draft;
  bool get isPaid => status == InvoiceStatus.paid;
  bool get isOverdue => status == InvoiceStatus.overdue;
  bool get isCancelled => status == InvoiceStatus.cancelled;

  /// Calendar days since it was to be paid, and 0 on that day itself. Counted in
  /// hours, a bill that was due yesterday at ten was "0 days late" until ten
  /// today, while its alert already said one.
  int get overdueDays {
    if (status == InvoiceStatus.paid || status == InvoiceStatus.cancelled) {
      return 0;
    }
    final left = AppDates.daysUntil(dueDate);
    return left < 0 ? -left : 0;
  }

  static InvoiceType _typeFromString(String s) => switch (s) {
    'purchase' => InvoiceType.purchase,
    'creditNote' => InvoiceType.creditNote,
    'deliveryChallan' => InvoiceType.deliveryChallan,
    'proforma' => InvoiceType.proforma,
    'debitNote' => InvoiceType.debitNote,
    _ => InvoiceType.sales,
  };

  static String _typeToString(InvoiceType t) => switch (t) {
    InvoiceType.sales => 'sales',
    InvoiceType.purchase => 'purchase',
    InvoiceType.creditNote => 'creditNote',
    InvoiceType.deliveryChallan => 'deliveryChallan',
    InvoiceType.proforma => 'proforma',
    InvoiceType.debitNote => 'debitNote',
  };

  static InvoiceStatus _statusFromString(String s) => switch (s) {
    'sent' => InvoiceStatus.sent,
    'partiallyPaid' => InvoiceStatus.partiallyPaid,
    'paid' => InvoiceStatus.paid,
    'overdue' => InvoiceStatus.overdue,
    'cancelled' => InvoiceStatus.cancelled,
    'refunded' => InvoiceStatus.refunded,
    _ => InvoiceStatus.draft,
  };

  static String _statusToString(InvoiceStatus s) => switch (s) {
    InvoiceStatus.draft => 'draft',
    InvoiceStatus.sent => 'sent',
    InvoiceStatus.partiallyPaid => 'partiallyPaid',
    InvoiceStatus.paid => 'paid',
    InvoiceStatus.overdue => 'overdue',
    InvoiceStatus.cancelled => 'cancelled',
    InvoiceStatus.refunded => 'refunded',
  };

  factory InvoiceModel.fromMap(Map<String, dynamic> map, String docId) {
    List<InvoiceItem> items = [];
    if (map['items'] is List) {
      items = (map['items'] as List)
          .map((e) => InvoiceItem.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    }
    List<PaymentRecord> payments = [];
    if (map['payments'] is List) {
      payments = (map['payments'] as List)
          .map((e) => PaymentRecord.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    }
    return InvoiceModel(
      id: docId,
      invoiceType: _typeFromString(safeString(map['invoiceType'], 'sales')),
      invoiceNumber: safeString(map['invoiceNumber']),
      customerId: safeString(map['customerId']),
      customerName: safeString(map['customerName']),
      customerPhone: safeString(map['customerPhone']),
      customerAddress: safeString(map['customerAddress']),
      vendorId: safeString(map['vendorId']),
      vendorName: safeString(map['vendorName']),
      status: _statusFromString(safeString(map['status'], 'draft')),
      items: items,
      discountPercent: safeDouble(map['discountPercent']),
      discountAmount: safeDouble(map['discountAmount']),
      taxLabel: safeString(map['taxLabel'], 'GST'),
      subtotal: safeDouble(map['subtotal']),
      totalDiscount: safeDouble(map['totalDiscount']),
      invoiceDiscount: safeDouble(map['invoiceDiscount']),
      totalTax: safeDouble(map['totalTax']),
      roundOff: safeDouble(map['roundOff']),
      grandTotal: safeDouble(map['grandTotal']),
      placeOfSupply: safeString(map['placeOfSupply']),
      customerGstin: safeString(map['customerGstin']),
      vendorGstin: safeString(map['vendorGstin']),
      isInterState: map['isInterState'] == true,
      cgstTotal: safeDouble(map['cgstTotal']),
      sgstTotal: safeDouble(map['sgstTotal']),
      igstTotal: safeDouble(map['igstTotal']),
      reverseCharge: map['reverseCharge'] == true,
      taxEnabled: safeBool(map['taxEnabled'], true),
      taxInclusive: safeBool(map['taxInclusive']),
      irn: safeString(map['irn']),
      ackNumber: safeString(map['ackNumber']),
      ackDate: safeString(map['ackDate']),
      signedQrCode: safeString(map['signedQrCode']),
      eWayBillNumber: safeString(map['eWayBillNumber']),
      eWayBillDate: safeString(map['eWayBillDate']),
      vehicleNumber: safeString(map['vehicleNumber']),
      transporterName: safeString(map['transporterName']),
      transporterId: safeString(map['transporterId']),
      distanceKm: safeInt(map['distanceKm']),
      currencyCode: safeString(map['currencyCode']),
      exchangeRate: safeDouble(map['exchangeRate'], 1.0) <= 0
          ? 1.0
          : safeDouble(map['exchangeRate'], 1.0),
      amountPaid: safeDouble(map['amountPaid']),
      amountDue: safeDouble(map['amountDue']),
      payments: payments,
      invoiceDate: safeTimestamp(map['invoiceDate']),
      dueDate: safeTimestamp(map['dueDate']),
      notes: safeString(map['notes']),
      termsText: safeString(map['termsText']),
      linkedSalesOrderId: safeString(map['linkedSalesOrderId']),
      linkedPurchaseOrderId: safeString(map['linkedPurchaseOrderId']),
      linkedCreditNoteId: safeString(map['linkedCreditNoteId']),
      registerSessionId: safeString(map['registerSessionId']),
      creditedAmount: safeDouble(map['creditedAmount']),
      stockDeducted: map['stockDeducted'] == true,
      createdBy: safeString(map['createdBy']),
      createdByName: safeString(map['createdByName']),
      createdAt: safeTimestamp(map['createdAt']),
      updatedAt: safeTimestamp(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
    'invoiceType': _typeToString(invoiceType),
    'invoiceNumber': invoiceNumber,
    'customerId': customerId,
    'customerName': customerName,
    'customerPhone': customerPhone,
    'customerAddress': customerAddress,
    'vendorId': vendorId,
    'vendorName': vendorName,
    'status': _statusToString(status),
    'items': items.map((e) => e.toMap()).toList(),
    'discountPercent': discountPercent,
    'discountAmount': discountAmount,
    'taxLabel': taxLabel,
    'subtotal': subtotal,
    'totalDiscount': totalDiscount,
    'invoiceDiscount': invoiceDiscount,
    'totalTax': totalTax,
    if (roundOff != 0) 'roundOff': roundOff,
    'grandTotal': grandTotal,
    if (placeOfSupply.isNotEmpty) 'placeOfSupply': placeOfSupply,
    if (customerGstin.isNotEmpty) 'customerGstin': customerGstin,
    if (vendorGstin.isNotEmpty) 'vendorGstin': vendorGstin,
    if (isInterState) 'isInterState': isInterState,
    if (cgstTotal > 0) 'cgstTotal': cgstTotal,
    if (sgstTotal > 0) 'sgstTotal': sgstTotal,
    if (igstTotal > 0) 'igstTotal': igstTotal,
    if (reverseCharge) 'reverseCharge': reverseCharge,
    'taxEnabled': taxEnabled,
    'taxInclusive': taxInclusive,
    if (irn.isNotEmpty) 'irn': irn,
    if (ackNumber.isNotEmpty) 'ackNumber': ackNumber,
    if (ackDate.isNotEmpty) 'ackDate': ackDate,
    if (signedQrCode.isNotEmpty) 'signedQrCode': signedQrCode,
    if (eWayBillNumber.isNotEmpty) 'eWayBillNumber': eWayBillNumber,
    if (eWayBillDate.isNotEmpty) 'eWayBillDate': eWayBillDate,
    if (vehicleNumber.isNotEmpty) 'vehicleNumber': vehicleNumber,
    if (transporterName.isNotEmpty) 'transporterName': transporterName,
    if (transporterId.isNotEmpty) 'transporterId': transporterId,
    if (distanceKm > 0) 'distanceKm': distanceKm,
    if (currencyCode.isNotEmpty) 'currencyCode': currencyCode,
    if (exchangeRate != 1.0) 'exchangeRate': exchangeRate,
    'amountPaid': amountPaid,
    'amountDue': amountDue,
    'payments': payments.map((e) => e.toMap()).toList(),
    'invoiceDate': Timestamp.fromDate(invoiceDate),
    'dueDate': Timestamp.fromDate(dueDate),
    'notes': notes,
    'termsText': termsText,
    'linkedSalesOrderId': linkedSalesOrderId,
    'linkedPurchaseOrderId': linkedPurchaseOrderId,
    'linkedCreditNoteId': linkedCreditNoteId,
    'registerSessionId': registerSessionId,
    'creditedAmount': creditedAmount,
    'stockDeducted': stockDeducted,
    'createdBy': createdBy,
    'createdByName': createdByName,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
  };

  InvoiceModel copyWith({
    String? id,
    InvoiceType? invoiceType,
    String? invoiceNumber,
    String? customerId,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    String? vendorId,
    String? vendorName,
    InvoiceStatus? status,
    List<InvoiceItem>? items,
    double? discountPercent,
    double? discountAmount,
    String? taxLabel,
    double? subtotal,
    double? totalDiscount,
    double? invoiceDiscount,
    double? totalTax,
    double? roundOff,
    double? grandTotal,
    String? placeOfSupply,
    String? customerGstin,
    String? vendorGstin,
    bool? isInterState,
    double? cgstTotal,
    double? sgstTotal,
    double? igstTotal,
    bool? reverseCharge,
    bool? taxEnabled,
    bool? taxInclusive,
    String? irn,
    String? ackNumber,
    String? ackDate,
    String? signedQrCode,
    String? eWayBillNumber,
    String? eWayBillDate,
    String? vehicleNumber,
    String? transporterName,
    String? transporterId,
    int? distanceKm,
    String? currencyCode,
    double? exchangeRate,
    double? amountPaid,
    double? amountDue,
    List<PaymentRecord>? payments,
    DateTime? invoiceDate,
    DateTime? dueDate,
    String? notes,
    String? termsText,
    String? linkedSalesOrderId,
    String? linkedPurchaseOrderId,
    String? linkedCreditNoteId,
    String? registerSessionId,
    double? creditedAmount,
    bool? stockDeducted,
    String? createdBy,
    String? createdByName,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return InvoiceModel(
      id: id ?? this.id,
      invoiceType: invoiceType ?? this.invoiceType,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      customerAddress: customerAddress ?? this.customerAddress,
      vendorId: vendorId ?? this.vendorId,
      vendorName: vendorName ?? this.vendorName,
      status: status ?? this.status,
      items: items ?? this.items,
      discountPercent: discountPercent ?? this.discountPercent,
      discountAmount: discountAmount ?? this.discountAmount,
      taxLabel: taxLabel ?? this.taxLabel,
      subtotal: subtotal ?? this.subtotal,
      totalDiscount: totalDiscount ?? this.totalDiscount,
      invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount,
      totalTax: totalTax ?? this.totalTax,
      roundOff: roundOff ?? this.roundOff,
      grandTotal: grandTotal ?? this.grandTotal,
      placeOfSupply: placeOfSupply ?? this.placeOfSupply,
      customerGstin: customerGstin ?? this.customerGstin,
      vendorGstin: vendorGstin ?? this.vendorGstin,
      isInterState: isInterState ?? this.isInterState,
      cgstTotal: cgstTotal ?? this.cgstTotal,
      sgstTotal: sgstTotal ?? this.sgstTotal,
      igstTotal: igstTotal ?? this.igstTotal,
      reverseCharge: reverseCharge ?? this.reverseCharge,
      taxEnabled: taxEnabled ?? this.taxEnabled,
      taxInclusive: taxInclusive ?? this.taxInclusive,
      irn: irn ?? this.irn,
      ackNumber: ackNumber ?? this.ackNumber,
      ackDate: ackDate ?? this.ackDate,
      signedQrCode: signedQrCode ?? this.signedQrCode,
      eWayBillNumber: eWayBillNumber ?? this.eWayBillNumber,
      eWayBillDate: eWayBillDate ?? this.eWayBillDate,
      vehicleNumber: vehicleNumber ?? this.vehicleNumber,
      transporterName: transporterName ?? this.transporterName,
      transporterId: transporterId ?? this.transporterId,
      distanceKm: distanceKm ?? this.distanceKm,
      currencyCode: currencyCode ?? this.currencyCode,
      exchangeRate: exchangeRate ?? this.exchangeRate,
      amountPaid: amountPaid ?? this.amountPaid,
      amountDue: amountDue ?? this.amountDue,
      payments: payments ?? this.payments,
      invoiceDate: invoiceDate ?? this.invoiceDate,
      dueDate: dueDate ?? this.dueDate,
      notes: notes ?? this.notes,
      termsText: termsText ?? this.termsText,
      linkedSalesOrderId: linkedSalesOrderId ?? this.linkedSalesOrderId,
      linkedPurchaseOrderId:
          linkedPurchaseOrderId ?? this.linkedPurchaseOrderId,
      linkedCreditNoteId: linkedCreditNoteId ?? this.linkedCreditNoteId,
      registerSessionId: registerSessionId ?? this.registerSessionId,
      creditedAmount: creditedAmount ?? this.creditedAmount,
      stockDeducted: stockDeducted ?? this.stockDeducted,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
