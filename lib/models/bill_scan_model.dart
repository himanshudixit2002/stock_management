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
    this.unitsPerPack = 1,
    this.costPrice = 0,
  });

  final String productId;
  final String name;
  final String barcode;
  final int currentStock;
  final String unit;

  /// How many this shop has in one box, or 1.
  final int unitsPerPack;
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
    this.qty,
    this.buyRate,
    this.note = '',
  });

  final String productId;
  final String name;
  final String barcode;
  final int currentStock;
  final String unit;
  final double costPrice;
  final double score;
  final String location;

  /// The row as stock of this product. The same "2 box" can be 48 pieces of one
  /// and 24 of another. Null from an older server.
  final double? qty;
  final double? buyRate;
  final String note;

  factory BillCandidate.fromJson(Map<String, dynamic> json) => BillCandidate(
    productId: '${json['product_id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    barcode: '${json['barcode'] ?? ''}',
    currentStock: (json['current_stock'] as num?)?.toInt() ?? 0,
    unit: '${json['unit'] ?? 'pcs'}',
    costPrice: (json['cost_price'] as num?)?.toDouble() ?? 0,
    score: (json['score'] as num?)?.toDouble() ?? 0,
    location: '${json['location'] ?? ''}',
    qty: (json['qty'] as num?)?.toDouble(),
    buyRate: (json['buy_rate'] as num?)?.toDouble(),
    note: '${json['note'] ?? ''}',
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
    this.saidQty,
    this.saidUnit = '',
    this.looseQty = 0,
    this.freeQty = 0,
    this.note = '',
  });

  final String lineId;
  final String rawName;

  /// What goes into stock, in [unit]: that of the product, or of the new one.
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

  /// As printed: 2 "BOX", and 12 pieces beside them, and 1 of them free.
  final double? saidQty;
  final String saidUnit;
  final double looseQty;
  final double freeQty;

  /// What the server has to say about this row, in words for the owner.
  String note;

  /// The owner wrote a number. From then on nothing changes it but the owner.
  bool touched = false;

  bool get isAmbiguousUnresolved =>
      checked && status == BillLineStatus.ambiguous;

  /// "2 BOX = 48 pcs", or "20 + 2 free = 22 strip". Empty when the bill counts
  /// the way the shop does.
  String get countedText {
    final said = saidQty;
    if (said == null || (said == qty && looseQty == 0 && freeQty == 0)) {
      return '';
    }
    final counted = [
      '${_plain(said)} $saidUnit'.trim(),
      if (looseQty > 0) '${_plain(looseQty)} loose',
      if (freeQty > 0) '${_plain(freeQty)} free',
    ].join(' + ');
    return '$counted = ${_plain(qty)} $unit';
  }

  static String _plain(double n) =>
      n == n.roundToDouble() ? '${n.round()}' : '$n';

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
      saidQty: (json['said_qty'] as num?)?.toDouble(),
      saidUnit: '${json['said_unit'] ?? ''}',
      looseQty: (json['loose_qty'] as num?)?.toDouble() ?? 0,
      freeQty: (json['free_qty'] as num?)?.toDouble() ?? 0,
      note: '${json['note'] ?? ''}',
    );
  }

  /// What a bill counts in when it does not count pieces, as the server writes
  /// it.
  static const _packs = {
    'box',
    'case',
    'crate',
    'bag',
    'bundle',
    'outer',
    'jar',
    'tray',
    'hanger',
    'ladi',
  };

  /// This row as stock of a product chosen by hand. "2 box" of something kept
  /// in pieces is as many pieces as this shop has in two boxes.
  BillCandidate asStockOf(BillCatalogItem item) {
    final said = unit.toLowerCase();
    final per = _packs.contains(said) && item.unit.toLowerCase() != said
        ? item.unitsPerPack
        : 1;
    return BillCandidate(
      productId: item.productId,
      name: item.name,
      barcode: item.barcode,
      currentStock: item.currentStock,
      unit: item.unit,
      costPrice: item.costPrice,
      qty: qty * per,
      buyRate: per == 1 ? buyRate : _roundedPrice(buyRate / per),
    );
  }

  static double _roundedPrice(double price) =>
      double.parse(price.toStringAsFixed(price >= 1 ? 2 : 4));

  void applyMatch(BillCandidate candidate) {
    if (!touched) {
      qty = candidate.qty ?? qty;
      buyRate = candidate.buyRate ?? buyRate;
      note = candidate.note;
    }
    unit = candidate.unit;
    matchedProduct = candidate;
    status = BillLineStatus.matched;
    createNew = false;
    beforeStock = candidate.currentStock;
    afterStock = candidate.currentStock + qty.round();
    newItem = null;
  }

  /// It was not that product: the question is open again, with all its answers.
  void reopen() {
    final wrong = matchedProduct;
    if (wrong == null) return;
    candidates = [
      wrong,
      for (final c in candidates)
        if (c.productId != wrong.productId) c,
    ];
    matchedProduct = null;
    status = BillLineStatus.ambiguous;
  }

  void applyNewItem() {
    final item = newItem ??= BillNewItem(
      name: rawName,
      qty: qty,
      unit: unit,
      buyRate: buyRate,
    );
    if (touched) {
      item
        ..qty = qty
        ..unit = unit
        ..buyRate = buyRate;
    } else {
      qty = item.qty;
      unit = item.unit;
      buyRate = item.buyRate;
    }
    status = BillLineStatus.unmatched;
    createNew = true;
    matchedProduct = null;
    beforeStock = 0;
    afterStock = qty.round();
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
    this.addsUp,
    this.checkNote = '',
    this.gstInPrice,
    this.alreadyAdded,
    String? idempotencyKey,
  }) : printedSupplier = supplierName,
       idempotencyKey = (idempotencyKey != null && idempotencyKey.isNotEmpty)
           ? idempotencyKey
           : generateBillIdempotencyKey();

  String supplierName;
  String billNumber;
  String billDate;
  double totalAmount;
  final List<BillScanLine> lines;
  final String mimeType;
  final String idempotencyKey;

  /// The supplier as it stands on the bill. What this one calls things is
  /// remembered under this name, whatever the owner writes instead.
  final String printedSupplier;

  /// Whether the rows come to the total. Null when nobody could tell.
  final bool? addsUp;

  /// The same in words for the owner.
  final String checkNote;

  /// Whether the buying prices have GST in them. Null when the bill has none.
  final bool? gstInPrice;

  /// The day this very bill was added before.
  final DateTime? alreadyAdded;

  int get lineCount => lines.length;

  factory BillScanResult.fromJson(Map<String, dynamic> json) => BillScanResult(
    supplierName: '${json['supplier_name'] ?? ''}',
    billNumber: '${json['bill_number'] ?? ''}',
    billDate: '${json['bill_date'] ?? ''}',
    totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0,
    mimeType: '${json['mime_type'] ?? ''}',
    addsUp: json['adds_up'] as bool?,
    checkNote: '${json['check_note'] ?? ''}',
    gstInPrice: json['gst_in_price'] as bool?,
    alreadyAdded: DateTime.tryParse('${json['already_added'] ?? ''}'),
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
