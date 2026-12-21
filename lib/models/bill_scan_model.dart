/// Wire models for supplier-bill scan and commit.
///
/// Parsed by hand from `/api/bills/scan` so a transport failure stays distinct
/// from an unreadable photo. Field names match the OpenAPI contract.
library;

import 'dart:math';

String generateBillIdempotencyKey() {
  final rng = Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  return 'bill_${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}

class BillCatalogItem {
  const BillCatalogItem({
    required this.productId,
    required this.name,
    this.barcode = '',
    this.currentStock = 0,
    this.unit = 'pcs',
    this.costPrice = 0,
  });

  final String productId;
  final String name;
  final String barcode;
  final int currentStock;
  final String unit;
  final double costPrice;
}

class BillCandidate {
  const BillCandidate({
    required this.productId,
    required this.name,
    this.barcode = '',
    this.currentStock = 0,
    this.unit = 'pcs',
    this.costPrice = 0,
    this.score = 0,
    this.location = '',
  });

  final String productId;
  final String name;
  final String barcode;
  final int currentStock;
  final String unit;
  final double costPrice;
  final double score;
  final String location;

  factory BillCandidate.fromJson(Map<String, dynamic> json) => BillCandidate(
    productId: '${json['product_id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    barcode: '${json['barcode'] ?? ''}',
    currentStock: (json['current_stock'] as num?)?.toInt() ?? 0,
    unit: '${json['unit'] ?? 'pcs'}',
    costPrice: (json['cost_price'] as num?)?.toDouble() ?? 0,
    score: (json['score'] as num?)?.toDouble() ?? 0,
    location: '${json['location'] ?? ''}',
  );

  BillCatalogItem toCatalogItem() => BillCatalogItem(
    productId: productId,
    name: name,
    barcode: barcode,
    currentStock: currentStock,
    unit: unit,
    costPrice: costPrice,
  );
}

class BillNewItem {
  BillNewItem({
    required this.name,
    required this.qty,
    this.unit = 'pcs',
    this.buyRate = 0,
  });

  String name;
  double qty;
  String unit;
  double buyRate;

  factory BillNewItem.fromJson(Map<String, dynamic> json) => BillNewItem(
    name: '${json['name'] ?? ''}',
    qty: (json['qty'] as num?)?.toDouble() ?? 0,
    unit: '${json['unit'] ?? 'pcs'}',
    buyRate: (json['buy_rate'] as num?)?.toDouble() ?? 0,
  );
}

enum BillLineStatus { matched, ambiguous, unmatched }

BillLineStatus billLineStatusFrom(String raw) {
  switch (raw) {
    case 'matched':
      return BillLineStatus.matched;
    case 'ambiguous':
      return BillLineStatus.ambiguous;
    default:
      return BillLineStatus.unmatched;
  }
}

class BillScanLine {
  BillScanLine({
    required this.lineId,
    required this.rawName,
    required this.qty,
    required this.unit,
    required this.buyRate,
    required this.status,
    this.confidence = 0,
    this.qtyConfidence = 0,
    this.rateConfidence = 0,
    this.lowConfidenceQty = false,
    this.lowConfidenceRate = false,
    this.matchedProduct,
    this.candidates = const [],
    this.newItem,
    this.beforeStock,
    this.afterStock,
    this.checked = true,
    this.createNew = false,
  });

  final String lineId;
  final String rawName;
  double qty;
  String unit;
  double buyRate;
  final double confidence;
  final double qtyConfidence;
  final double rateConfidence;
  final bool lowConfidenceQty;
  final bool lowConfidenceRate;
  BillLineStatus status;
  BillCandidate? matchedProduct;
  List<BillCandidate> candidates;
  BillNewItem? newItem;
  int? beforeStock;
  int? afterStock;
  bool checked;
  bool createNew;

  bool get isAmbiguousUnresolved =>
      checked && status == BillLineStatus.ambiguous;

  factory BillScanLine.fromJson(Map<String, dynamic> json) {
    final status = billLineStatusFrom('${json['status'] ?? 'unmatched'}');
    return BillScanLine(
      lineId: '${json['line_id'] ?? ''}',
      rawName: '${json['raw_name'] ?? ''}',
      qty: (json['qty'] as num?)?.toDouble() ?? 0,
      unit: '${json['unit'] ?? 'pcs'}',
      buyRate: (json['buy_rate'] as num?)?.toDouble() ?? 0,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      qtyConfidence: (json['qty_confidence'] as num?)?.toDouble() ?? 0,
      rateConfidence: (json['rate_confidence'] as num?)?.toDouble() ?? 0,
      lowConfidenceQty: json['low_confidence_qty'] == true,
      lowConfidenceRate: json['low_confidence_rate'] == true,
      status: status,
      matchedProduct: json['matched_product'] is Map
          ? BillCandidate.fromJson(
              Map<String, dynamic>.from(json['matched_product'] as Map),
            )
          : null,
      candidates: (json['candidates'] as List? ?? [])
          .whereType<Map>()
          .map((e) => BillCandidate.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      newItem: json['new_item'] is Map
          ? BillNewItem.fromJson(
              Map<String, dynamic>.from(json['new_item'] as Map),
            )
          : (status == BillLineStatus.unmatched
                ? BillNewItem(
                    name: '${json['raw_name'] ?? ''}',
                    qty: (json['qty'] as num?)?.toDouble() ?? 0,
                    unit: '${json['unit'] ?? 'pcs'}',
                    buyRate: (json['buy_rate'] as num?)?.toDouble() ?? 0,
                  )
                : null),
      beforeStock: (json['before_stock'] as num?)?.toInt(),
      afterStock: (json['after_stock'] as num?)?.toInt(),
      checked: json['checked'] != false,
      createNew: status == BillLineStatus.unmatched,
    );
  }

  void applyMatch(BillCandidate candidate) {
    matchedProduct = candidate;
    status = BillLineStatus.matched;
    createNew = false;
    beforeStock = candidate.currentStock;
    afterStock = candidate.currentStock + qty.round();
    newItem = null;
  }

  void applyNewItem() {
    status = BillLineStatus.unmatched;
    createNew = true;
    matchedProduct = null;
    beforeStock = 0;
    afterStock = qty.round();
    newItem ??= BillNewItem(
      name: rawName,
      qty: qty,
      unit: unit,
      buyRate: buyRate,
    );
  }

  Map<String, dynamic> toCommitJson() => {
    'line_id': lineId,
    'checked': checked,
    'status': status == BillLineStatus.matched
        ? 'matched'
        : status == BillLineStatus.ambiguous
        ? 'ambiguous'
        : 'unmatched',
    'product_id': matchedProduct?.productId,
    'barcode': matchedProduct?.barcode,
    'create_new': createNew || status == BillLineStatus.unmatched,
    'name': newItem?.name ?? matchedProduct?.name ?? rawName,
    'raw_name': rawName,
    'qty': qty,
    'unit': newItem?.unit ?? unit,
    'buy_rate': buyRate,
  };
}

class BillScanResult {
  BillScanResult({
    required this.supplierName,
    required this.billNumber,
    required this.billDate,
    required this.totalAmount,
    required this.lines,
    this.mimeType = '',
    String? idempotencyKey,
  }) : idempotencyKey = (idempotencyKey != null && idempotencyKey.isNotEmpty)
           ? idempotencyKey
           : generateBillIdempotencyKey();

  String supplierName;
  String billNumber;
  String billDate;
  double totalAmount;
  final List<BillScanLine> lines;
  final String mimeType;
  final String idempotencyKey;

  int get lineCount => lines.length;

  factory BillScanResult.fromJson(Map<String, dynamic> json) => BillScanResult(
    supplierName: '${json['supplier_name'] ?? ''}',
    billNumber: '${json['bill_number'] ?? ''}',
    billDate: '${json['bill_date'] ?? ''}',
    totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0,
    mimeType: '${json['mime_type'] ?? ''}',
    idempotencyKey: json['idempotency_key'] as String?,
    lines: (json['lines'] as List? ?? [])
        .whereType<Map>()
        .map((e) => BillScanLine.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );
}

class BillCommitResult {
  const BillCommitResult({
    required this.success,
    required this.added,
    this.message = '',
    this.error,
    this.results = const [],
  });

  final bool success;
  final int added;
  final String message;
  final String? error;
  final List<Map<String, dynamic>> results;
}
