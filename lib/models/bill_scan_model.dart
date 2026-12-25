/// What the server read off a photo of a supplier's bill.
///
/// Parsed by hand from `/api/bills/scan` so a transport failure stays distinct
/// from an unreadable photo. Field names match the OpenAPI contract. Nothing here
/// is sure: `goodsFromPhoto` makes a list out of it that a person looks at.
library;

/// A product that a row could be, with the row's numbers for this product.
class BillCandidate {
  const BillCandidate({
    required this.productId,
    this.name = '',
    this.qty,
    this.buyRate,
  });

  final String productId;
  final String name;

  /// The row as stock of this product. The same "2 box" can be 48 pieces of one
  /// and 24 of another. Null from an older server.
  final double? qty;
  final double? buyRate;

  factory BillCandidate.fromJson(Map<String, dynamic> json) => BillCandidate(
    productId: '${json['product_id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    qty: (json['qty'] as num?)?.toDouble(),
    buyRate: (json['buy_rate'] as num?)?.toDouble(),
  );
}

/// The row as a product the shop does not have yet.
class BillNewItem {
  const BillNewItem({
    required this.name,
    required this.qty,
    required this.unit,
    required this.buyRate,
  });

  final String name;
  final double qty;
  final String unit;
  final double buyRate;

  factory BillNewItem.fromJson(Map<String, dynamic> json) => BillNewItem(
    name: '${json['name'] ?? ''}',
    qty: (json['qty'] as num?)?.toDouble() ?? 0,
    unit: '${json['unit'] ?? 'pcs'}',
    buyRate: (json['buy_rate'] as num?)?.toDouble() ?? 0,
  );
}

enum BillLineStatus { matched, ambiguous, unmatched }

BillLineStatus billLineStatusFrom(String raw) =>
    BillLineStatus.values.asNameMap()[raw] ?? BillLineStatus.unmatched;

class BillScanLine {
  const BillScanLine({
    required this.rawName,
    required this.qty,
    required this.unit,
    required this.buyRate,
    required this.status,
    this.lowConfidenceQty = false,
    this.lowConfidenceRate = false,
    this.matchedProduct,
    this.candidates = const [],
    this.newItem,
    this.saidQty,
    this.saidUnit = '',
    this.looseQty = 0,
    this.freeQty = 0,
    this.printedAmount,
    this.mrp,
    this.gstPercent,
    this.note = '',
  });

  final String rawName;

  /// What goes into stock, in [unit], with the free ones in it.
  final double qty;
  final String unit;

  /// What each of those costs, free ones too. Rounded to the paisa.
  final double buyRate;

  /// The sums on the bill could not confirm this number.
  final bool lowConfidenceQty;
  final bool lowConfidenceRate;
  final BillLineStatus status;
  final BillCandidate? matchedProduct;
  final List<BillCandidate> candidates;
  final BillNewItem? newItem;

  /// As printed: 2 "BOX", and 12 pieces beside them, and 1 of them free.
  final double? saidQty;
  final String saidUnit;
  final double looseQty;
  final double freeQty;

  /// What the row comes to, as printed. With GST or without it, as this supplier
  /// writes it.
  final double? printedAmount;
  final double? mrp;
  final double? gstPercent;

  /// What the server has to say about this row, in words for the owner.
  final String note;

  factory BillScanLine.fromJson(Map<String, dynamic> json) {
    double number(String key) => (json[key] as num?)?.toDouble() ?? 0;
    return BillScanLine(
      rawName: '${json['raw_name'] ?? ''}',
      qty: number('qty'),
      unit: '${json['unit'] ?? 'pcs'}',
      buyRate: number('buy_rate'),
      lowConfidenceQty: json['low_confidence_qty'] == true,
      lowConfidenceRate: json['low_confidence_rate'] == true,
      status: billLineStatusFrom('${json['status']}'),
      matchedProduct: switch (json['matched_product']) {
        final Map<dynamic, dynamic> found => BillCandidate.fromJson(
          Map<String, dynamic>.from(found),
        ),
        _ => null,
      },
      candidates: [
        for (final one in (json['candidates'] as List? ?? []).whereType<Map>())
          BillCandidate.fromJson(Map<String, dynamic>.from(one)),
      ],
      newItem: switch (json['new_item']) {
        final Map<dynamic, dynamic> item => BillNewItem.fromJson(
          Map<String, dynamic>.from(item),
        ),
        _ => null,
      },
      saidQty: (json['said_qty'] as num?)?.toDouble(),
      saidUnit: '${json['said_unit'] ?? ''}',
      looseQty: number('loose_qty'),
      freeQty: number('free_qty'),
      printedAmount: (json['amount'] as num?)?.toDouble(),
      mrp: (json['mrp'] as num?)?.toDouble(),
      gstPercent: (json['gst_percent'] as num?)?.toDouble(),
      note: '${json['note'] ?? ''}',
    );
  }
}

class BillScanResult {
  const BillScanResult({
    required this.supplierName,
    required this.billNumber,
    required this.billDate,
    required this.totalAmount,
    required this.lines,
    this.gstInPrice,
    this.alreadyAdded,
  });

  /// As it stands on the bill. What this one calls things is remembered under
  /// this name, whatever the shop calls it.
  final String supplierName;
  final String billNumber;
  final String billDate;
  final double totalAmount;
  final List<BillScanLine> lines;

  /// Whether the buying prices have GST in them. Null when the bill has none.
  final bool? gstInPrice;

  /// The day this very bill was added before.
  final DateTime? alreadyAdded;

  factory BillScanResult.fromJson(Map<String, dynamic> json) => BillScanResult(
    supplierName: '${json['supplier_name'] ?? ''}',
    billNumber: '${json['bill_number'] ?? ''}',
    billDate: '${json['bill_date'] ?? ''}',
    totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0,
    gstInPrice: json['gst_in_price'] as bool?,
    alreadyAdded: DateTime.tryParse('${json['already_added'] ?? ''}'),
    lines: [
      for (final line in (json['lines'] as List? ?? []).whereType<Map>())
        BillScanLine.fromJson(Map<String, dynamic>.from(line)),
    ],
  );
}
