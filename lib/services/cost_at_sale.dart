import '../models/invoice_model.dart';
import '../models/product_model.dart';
import '../models/sales_order_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/invoice_tax_split.dart';
import '../utils/parse_helpers.dart';

/// Historical unit cost frozen onto a sale, invoice line, or outbound ledger row.
///
/// Live [ProductModel.costPrice] moves whenever purchasing or landed cost
/// updates a SKU. Margin on a sale made last March must not move with it, so
/// the cost at the moment of sale is copied onto the document and never
/// rewritten. A missing value is unknown (legacy rows written before this
/// field existed), not ₹0.
class CostAtSale {
  CostAtSale._();

  /// Reads [unitCostAtSale] from a Firestore map. Absent or null stays null.
  static double? parse(Map<String, dynamic> map) {
    if (!map.containsKey('unitCostAtSale')) return null;
    final parsed = safeNullableDouble(map['unitCostAtSale']);
    if (parsed == null) return null;
    return parsed < 0 ? 0 : parsed;
  }

  /// Cost to freeze from a live product. Null when the product is missing so
  /// a deleted SKU is not recorded as a genuine ₹0 cost.
  static double? snapshotFromProduct(ProductModel? product) {
    if (product == null) return null;
    return product.costPrice < 0 ? 0 : product.costPrice;
  }

  static double? snapshotFromCostPrice(double? costPrice) {
    if (costPrice == null) return null;
    return costPrice < 0 ? 0 : costPrice;
  }

  /// Gross margin for one line. Null when historical cost is unknown.
  ///
  /// [unitPrice] is before tax. On a bill whose prices include tax, take it out
  /// first with [InvoiceTaxSplit.beforeTax].
  static double? lineMargin({
    required double unitPrice,
    required double? unitCostAtSale,
    required num quantity,
    double discountPercent = 0,
  }) {
    if (unitCostAtSale == null) return null;
    final sell = unitPrice * (1 - (discountPercent.clamp(0, 100) / 100));
    return (sell - unitCostAtSale) * quantity;
  }

  /// Prefer an already-frozen cost; otherwise copy [liveCost] on a new write.
  /// Updates of existing lines pass [allowSnapshot] false so a legacy null is
  /// not backfilled from today's product cost.
  static double? resolve({
    required double? existing,
    required double? liveCost,
    required bool allowSnapshot,
  }) {
    if (existing != null) return existing;
    if (!allowSnapshot) return null;
    return snapshotFromCostPrice(liveCost);
  }

  static SOItem snapshotSOItem(
    SOItem item,
    Map<String, ProductModel> products, {
    bool allowSnapshot = true,
  }) {
    final cost = resolve(
      existing: item.unitCostAtSale,
      liveCost: products[item.productId]?.costPrice,
      allowSnapshot: allowSnapshot,
    );
    if (cost == item.unitCostAtSale) return item;
    return item.copyWith(unitCostAtSale: cost);
  }

  static InvoiceItem snapshotInvoiceItem(
    InvoiceItem item,
    Map<String, ProductModel> products, {
    bool allowSnapshot = true,
  }) {
    final cost = resolve(
      existing: item.unitCostAtSale,
      liveCost: products[item.productId]?.costPrice,
      allowSnapshot: allowSnapshot,
    );
    if (cost == item.unitCostAtSale) return item;
    return item.copyWith(
      unitCostAtSale: cost,
      costPrice: cost ?? item.costPrice,
    );
  }

  static List<SOItem> snapshotSOItems(
    List<SOItem> items,
    Map<String, ProductModel> products, {
    bool allowSnapshot = true,
  }) => [
    for (final item in items)
      snapshotSOItem(item, products, allowSnapshot: allowSnapshot),
  ];

  static List<InvoiceItem> snapshotInvoiceItems(
    List<InvoiceItem> items,
    Map<String, ProductModel> products, {
    bool allowSnapshot = true,
  }) => [
    for (final item in items)
      snapshotInvoiceItem(item, products, allowSnapshot: allowSnapshot),
  ];

  /// Carry a frozen cost from a matching source line, falling back to the
  /// incoming value. Used when an invoice is raised from a sales order (and
  /// the reverse) so the original snapshot is not dropped or re-read.
  static double? carryOver({
    required double? incoming,
    required double? source,
  }) => source ?? incoming;

  static List<InvoiceItem> carrySOCostsOntoInvoice({
    required List<InvoiceItem> invoiceItems,
    required List<SOItem> orderItems,
  }) {
    return [
      for (var i = 0; i < invoiceItems.length; i++)
        _invoiceWithCost(
          invoiceItems[i],
          carryOver(
            incoming: invoiceItems[i].unitCostAtSale,
            source: _soCostFor(orderItems, invoiceItems[i].productId, i),
          ),
        ),
    ];
  }

  static List<SOItem> carryInvoiceCostsOntoSO({
    required List<SOItem> orderItems,
    required List<InvoiceItem> invoiceItems,
  }) {
    return [
      for (var i = 0; i < orderItems.length; i++)
        orderItems[i].copyWith(
          unitCostAtSale: carryOver(
            incoming: orderItems[i].unitCostAtSale,
            source: _invoiceCostFor(invoiceItems, orderItems[i].productId, i),
          ),
        ),
    ];
  }

  /// Keep frozen costs already stored on [existing] when an edit rebuilds
  /// lines. A matched line always keeps the stored snapshot, even if the
  /// caller sent today's live cost. New lines (no match) may snapshot
  /// [products] when [allowSnapshot] is true.
  static List<SOItem> preserveSOItems({
    required List<SOItem> incoming,
    required List<SOItem> existing,
    Map<String, ProductModel> products = const {},
    bool allowSnapshot = true,
  }) {
    final used = <int>{};
    return [
      for (var i = 0; i < incoming.length; i++)
        _preserveSOItem(
          incoming[i],
          existing,
          used,
          i,
          products,
          allowSnapshot: allowSnapshot,
        ),
    ];
  }

  static List<InvoiceItem> preserveInvoiceItems({
    required List<InvoiceItem> incoming,
    required List<InvoiceItem> existing,
    Map<String, ProductModel> products = const {},
    bool allowSnapshot = true,
  }) {
    final used = <int>{};
    return [
      for (var i = 0; i < incoming.length; i++)
        _preserveInvoiceItem(
          incoming[i],
          existing,
          used,
          i,
          products,
          allowSnapshot: allowSnapshot,
        ),
    ];
  }

  static SOItem _preserveSOItem(
    SOItem incoming,
    List<SOItem> existing,
    Set<int> used,
    int index,
    Map<String, ProductModel> products, {
    required bool allowSnapshot,
  }) {
    final match = _matchIndex(
      existingLength: existing.length,
      index: index,
      used: used,
      sameProduct: (j) => existing[j].productId == incoming.productId,
    );
    if (match != null) {
      used.add(match);
      return _soWithCost(incoming, existing[match].unitCostAtSale);
    }
    return snapshotSOItem(incoming, products, allowSnapshot: allowSnapshot);
  }

  static InvoiceItem _preserveInvoiceItem(
    InvoiceItem incoming,
    List<InvoiceItem> existing,
    Set<int> used,
    int index,
    Map<String, ProductModel> products, {
    required bool allowSnapshot,
  }) {
    final match = _matchIndex(
      existingLength: existing.length,
      index: index,
      used: used,
      sameProduct: (j) => existing[j].productId == incoming.productId,
    );
    if (match != null) {
      used.add(match);
      return _invoiceWithCost(
        incoming,
        existing[match].unitCostAtSale,
        costPrice: existing[match].costPrice,
      );
    }
    return snapshotInvoiceItem(
      incoming,
      products,
      allowSnapshot: allowSnapshot,
    );
  }

  /// Rebuild a line with an explicit historical cost, including null.
  /// [SOItem.copyWith] cannot clear a cost back to unknown.
  static SOItem _soWithCost(SOItem item, double? cost) => SOItem(
    productId: item.productId,
    productName: item.productName,
    quantity: item.quantity,
    dispatchedQuantity: item.dispatchedQuantity,
    returnedQuantity: item.returnedQuantity,
    unitPrice: item.unitPrice,
    unitCostAtSale: cost,
    sentFrom: item.sentFrom,
    billedQuantity: item.billedQuantity,
  );

  static InvoiceItem _invoiceWithCost(
    InvoiceItem item,
    double? cost, {
    double? costPrice,
  }) => InvoiceItem(
    productId: item.productId,
    productName: item.productName,
    quantity: item.quantity,
    unit: item.unit,
    unitPrice: item.unitPrice,
    discountPercent: item.discountPercent,
    taxRate: item.taxRate,
    location: item.location,
    hsnCode: item.hsnCode,
    costPrice: costPrice ?? (cost ?? item.costPrice),
    unitCostAtSale: cost,
    sentBefore: item.sentBefore,
    listPrice: item.listPrice,
  );

  static int? _matchIndex({
    required int existingLength,
    required int index,
    required Set<int> used,
    required bool Function(int) sameProduct,
  }) {
    if (index < existingLength && !used.contains(index) && sameProduct(index)) {
      return index;
    }
    for (var j = 0; j < existingLength; j++) {
      if (!used.contains(j) && sameProduct(j)) return j;
    }
    return null;
  }

  static double? _soCostFor(List<SOItem> items, String productId, int index) {
    if (index < items.length && items[index].productId == productId) {
      return items[index].unitCostAtSale;
    }
    for (final item in items) {
      if (item.productId == productId) return item.unitCostAtSale;
    }
    return null;
  }

  static double? _invoiceCostFor(
    List<InvoiceItem> items,
    String productId,
    int index,
  ) {
    if (index < items.length && items[index].productId == productId) {
      return items[index].unitCostAtSale;
    }
    for (final item in items) {
      if (item.productId == productId) return item.unitCostAtSale;
    }
    return null;
  }

  static double? costForProductOnInvoice(
    InvoiceModel invoice,
    String productId,
  ) {
    for (final item in invoice.items) {
      if (item.productId == productId) return item.unitCostAtSale;
    }
    return null;
  }

  static double? costForProductOnOrder(
    SalesOrderModel order,
    String productId,
  ) {
    for (final item in order.items) {
      if (item.productId == productId) return item.unitCostAtSale;
    }
    return null;
  }

  /// Totals invoice-line margin, skipping cancelled/draft docs and lines whose
  /// historical cost is unknown. Genuine ₹0 cost is included.
  static MarginTotals invoiceMargins(Iterable<InvoiceModel> invoices) {
    var revenue = 0.0;
    var cost = 0.0;
    var included = 0;
    var excluded = 0;
    for (final invoice in invoices) {
      if (!invoice.isSales || invoice.isDraft || invoice.isCancelled) continue;
      for (final item in invoice.items) {
        if (item.quantity <= 0) continue;
        final unitPrice = invoice.beforeTax(item, item.unitPrice);
        final margin = lineMargin(
          unitPrice: unitPrice,
          unitCostAtSale: item.unitCostAtSale,
          quantity: item.quantity,
          discountPercent: item.discountPercent,
        );
        if (margin == null) {
          excluded++;
          continue;
        }
        final sell =
            unitPrice *
            (1 - (item.discountPercent.clamp(0, 100) / 100)) *
            item.quantity;
        revenue += sell;
        cost += item.unitCostAtSale! * item.quantity;
        included++;
      }
    }
    return MarginTotals(
      revenue: revenue,
      cost: cost,
      includedLines: included,
      excludedLegacyLines: excluded,
    );
  }

  /// Stock-out margin using frozen cost. Revenue still uses [unitPriceOf]
  /// because ledger rows do not store the selling price.
  static MarginTotals stockOutMargins({
    required Iterable<StockTransactionModel> transactions,
    required double Function(StockTransactionModel tx) unitPriceOf,
  }) {
    var revenue = 0.0;
    var cost = 0.0;
    var included = 0;
    var excluded = 0;
    for (final tx in transactions) {
      if (tx.type != TransactionType.stockOut) continue;
      if (tx.unitCostAtSale == null) {
        excluded++;
        continue;
      }
      revenue += unitPriceOf(tx) * tx.quantity;
      cost += tx.unitCostAtSale! * tx.quantity;
      included++;
    }
    return MarginTotals(
      revenue: revenue,
      cost: cost,
      includedLines: included,
      excludedLegacyLines: excluded,
    );
  }
}

class MarginTotals {
  const MarginTotals({
    required this.revenue,
    required this.cost,
    required this.includedLines,
    required this.excludedLegacyLines,
  });

  final double revenue;
  final double cost;
  final int includedLines;
  final int excludedLegacyLines;

  double get profit => revenue - cost;

  double get marginPct => revenue > 0 ? (profit / revenue) * 100 : 0.0;

  bool get hasLegacyExclusions => excludedLegacyLines > 0;
}
