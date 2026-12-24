import '../models/invoice_model.dart';
import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/date_formats.dart';
import '../utils/invoice_search.dart';
import '../utils/invoice_tax_split.dart';
import 'cost_at_sale.dart';

class PnLEntry {
  final String name;
  double revenue = 0;
  double cost = 0;
  PnLEntry(this.name);
}

/// One thing sold or taken back, as the figures count it. Less than nothing when
/// it came back.
class SaleLine {
  const SaleLine({
    required this.productId,
    required this.productName,
    required this.date,
    required this.quantity,
    required this.paid,
    required this.revenue,
    required this.cost,
    this.document,
  });

  final String productId;
  final String productName;
  final DateTime date;
  final int quantity;

  /// What the customer paid for it, tax included.
  final double paid;

  /// The same without tax.
  final double revenue;

  /// What the shop paid for it, or null on an old bill that did not record it.
  /// Such a line is left out of every profit.
  final double? cost;

  /// The bill or credit note. Null for goods that went out without one.
  final InvoiceModel? document;

  double get profit => cost == null ? 0 : revenue - cost!;
}

class ProfitLossSummary {
  const ProfitLossSummary({
    required this.revenue,
    required this.cost,
    required this.excludedLegacyLines,
    this.salesWithoutCost = 0,
    required this.byCategory,
    required this.byProduct,
    required this.byDay,
    required this.hasActivity,
  });

  final double revenue;
  final double cost;
  final int excludedLegacyLines;

  /// How much of [revenue] came from things with no buying price saved. They
  /// count as if they had cost nothing, so the real profit is lower.
  final double salesWithoutCost;
  final Map<String, PnLEntry> byCategory;
  final Map<String, PnLEntry> byProduct;
  final Map<String, PnLEntry> byDay;
  final bool hasActivity;

  double get grossProfit => revenue - cost;
}

/// Computes P&L from sales invoices, unlinked outbound stock rows, and refund
/// credit notes in range. Pro-rates `invoiceDiscount` across each invoice's
/// lines so gross revenue and margin match what was actually billed.
///
/// Revenue never includes tax. [salesInvoicesById] lets a credit note that
/// does not record its own tax take that from the bill it credits.
///
/// [costsIncludeTax] says the shop writes down what it paid with GST inside. The
/// GST comes back as input credit, so it is no cost, and taking it out of one
/// price but not the other turned a biscuit sold above cost into a loss.
///
/// [onLine] is told every line that was counted, so a report by item, customer
/// or helper adds up to exactly these totals.
ProfitLossSummary computeProfitLossSummary({
  required Iterable<InvoiceModel> invoicesInRange,
  required Iterable<InvoiceModel> creditNotesInRange,
  required Iterable<StockTransactionModel> stockOutsInRange,
  required Set<String> knownSalesInvoiceNumbers,
  required Map<String, ProductModel> productsById,
  Map<String, InvoiceModel> salesInvoicesById = const {},
  bool costsIncludeTax = false,
  void Function(SaleLine line)? onLine,
}) {
  double totalRevenue = 0;
  double totalCost = 0;
  var excludedLegacy = 0;
  var withoutCost = 0.0;
  var hasActivity = false;
  final byCategory = <String, PnLEntry>{};
  final byProduct = <String, PnLEntry>{};
  final byDay = <String, PnLEntry>{};
  final dayFmt = AppDates.isoDay;

  void addSale({
    required String productId,
    required String productName,
    required DateTime date,
    required double revenue,
    required double cost,
  }) {
    totalRevenue += revenue;
    totalCost += cost;
    if (cost == 0 && productId.isNotEmpty) withoutCost += revenue;
    final product = productsById[productId];
    final cat = product?.kindLabel ?? 'No category';
    byCategory.putIfAbsent(cat, () => PnLEntry(cat));
    byCategory[cat]!.revenue += revenue;
    byCategory[cat]!.cost += cost;

    final pName = productName.isNotEmpty
        ? productName
        : (productId.isNotEmpty ? productId : 'Credit Note');
    byProduct.putIfAbsent(pName, () => PnLEntry(pName));
    byProduct[pName]!.revenue += revenue;
    byProduct[pName]!.cost += cost;

    final dayKey = dayFmt.format(date);
    byDay.putIfAbsent(dayKey, () => PnLEntry(dayKey));
    byDay[dayKey]!.revenue += revenue;
    byDay[dayKey]!.cost += cost;
  }

  double discountFactorFor(InvoiceModel doc) {
    if (doc.invoiceDiscount <= 0) return 1.0;
    final taxableTotal = doc.items
        .where((i) => i.quantity > 0)
        .fold<double>(0.0, (s, i) => s + i.lineTaxable);
    if (taxableTotal <= 0) return 1.0;
    return ((taxableTotal - doc.invoiceDiscount) / taxableTotal).clamp(
      0.0,
      1.0,
    );
  }

  bool recordsTax(InvoiceModel note) =>
      note.taxInclusive ||
      note.totalTax > 0 ||
      note.items.any((i) => i.taxRate > 0);

  // How much of a credit note's price was value rather than tax. Notes raised
  // from a return, or by hand for an amount, copy the bill's price but not that
  // tax is inside it, and would take back more than the bill brought in.
  double valueShareOf(InvoiceModel note, {String? productId}) {
    final bill = salesInvoicesById[note.creditedInvoiceId];
    if (recordsTax(note) || bill == null || !bill.taxInclusive) return 1;
    var price = 0.0;
    var value = 0.0;
    for (final line in bill.items) {
      if (line.quantity <= 0) continue;
      if (productId != null && line.productId != productId) continue;
      price += line.lineTaxable;
      value += bill.beforeTax(line, line.lineTaxable);
    }
    return price > 0 ? value / price : 1;
  }

  // The rate a line was sold at. A credit note that does not record tax takes
  // that from the bill it credits.
  double rateOf(InvoiceModel document, InvoiceItem item) {
    if (!document.isCreditNote || recordsTax(document)) {
      return document.taxRateOf(item);
    }
    final bill = salesInvoicesById[document.creditedInvoiceId];
    final sold = bill?.items
        .where((i) => i.productId == item.productId)
        .firstOrNull;
    return sold == null ? 0 : bill!.taxRateOf(sold);
  }

  // A bill that charged no tax gives no credit for the tax that was paid.
  double costOf(InvoiceModel document, InvoiceItem item) {
    final paid = item.unitCostAtSale! * item.quantity;
    final rate = costsIncludeTax ? rateOf(document, item) : 0;
    return rate > 0 ? paid / (1 + rate / 100) : paid;
  }

  for (final invoice in invoicesInRange) {
    hasActivity = true;
    final factor = discountFactorFor(invoice);
    for (final item in invoice.items) {
      if (item.quantity <= 0) continue;
      final value = invoice.beforeTax(item, item.lineTaxable) * factor;
      final cost = item.unitCostAtSale == null ? null : costOf(invoice, item);
      onLine?.call(
        SaleLine(
          productId: item.productId,
          productName: item.productName,
          date: invoice.invoiceDate,
          quantity: item.quantity,
          paid: value * (1 + rateOf(invoice, item) / 100),
          revenue: value,
          cost: cost,
          document: invoice,
        ),
      );
      final marginLine = CostAtSale.lineMargin(
        unitPrice: invoice.beforeTax(item, item.unitPrice),
        unitCostAtSale: item.unitCostAtSale,
        quantity: item.quantity,
        discountPercent: item.discountPercent,
      );
      if (marginLine == null) {
        excludedLegacy++;
        continue;
      }
      addSale(
        productId: item.productId,
        productName: item.productName,
        date: invoice.invoiceDate,
        revenue: value,
        cost: cost!,
      );
    }
  }

  for (final t in stockOutsInRange) {
    final linkedInvoiceNo = invoiceNumberFromStockReason(t.reason);
    if (linkedInvoiceNo != null &&
        knownSalesInvoiceNumbers.contains(
          linkedInvoiceNo.trim().toLowerCase(),
        )) {
      continue;
    }
    hasActivity = true;
    final product = productsById[t.productId];
    final sp = product?.sellingPrice ?? 0;
    onLine?.call(
      SaleLine(
        productId: t.productId,
        productName: t.productName,
        date: t.date,
        quantity: t.quantity,
        paid: sp * t.quantity,
        revenue: sp * t.quantity,
        cost: t.unitCostAtSale == null ? null : t.unitCostAtSale! * t.quantity,
      ),
    );
    if (t.unitCostAtSale == null) {
      excludedLegacy++;
      continue;
    }
    addSale(
      productId: t.productId,
      productName: t.productName,
      date: t.date,
      revenue: sp * t.quantity,
      cost: t.unitCostAtSale! * t.quantity,
    );
  }

  for (final cn in creditNotesInRange) {
    hasActivity = true;
    if (cn.items.isEmpty) {
      final credited = cn.subtotal > 0 ? cn.subtotal : cn.grandTotal;
      final refund = cn.taxInclusive
          ? credited - cn.totalTax
          : credited * valueShareOf(cn);
      if (refund > 0) {
        onLine?.call(
          SaleLine(
            productId: '',
            productName: 'Money given back',
            date: cn.invoiceDate,
            quantity: 0,
            paid: -cn.grandTotal,
            revenue: -refund,
            cost: 0,
            document: cn,
          ),
        );
        addSale(
          productId: '',
          productName: 'Credit Notes',
          date: cn.invoiceDate,
          revenue: -refund,
          cost: 0,
        );
      }
      continue;
    }
    final factor = discountFactorFor(cn);
    for (final item in cn.items) {
      if (item.quantity <= 0) continue;
      final value =
          cn.beforeTax(item, item.lineTaxable) *
          valueShareOf(cn, productId: item.productId) *
          factor;
      final cost = item.unitCostAtSale == null ? null : costOf(cn, item);
      onLine?.call(
        SaleLine(
          productId: item.productId,
          productName: item.productName,
          date: cn.invoiceDate,
          quantity: -item.quantity,
          paid: recordsTax(cn)
              ? -value * (1 + rateOf(cn, item) / 100)
              : -item.lineTaxable * factor,
          revenue: -value,
          cost: cost == null ? null : -cost,
          document: cn,
        ),
      );
      if (cost == null) {
        excludedLegacy++;
        continue;
      }
      addSale(
        productId: item.productId,
        productName: item.productName,
        date: cn.invoiceDate,
        revenue: -value,
        cost: -cost,
      );
    }
  }

  return ProfitLossSummary(
    revenue: totalRevenue,
    cost: totalCost,
    excludedLegacyLines: excludedLegacy,
    salesWithoutCost: withoutCost < 0 ? 0 : withoutCost,
    byCategory: byCategory,
    byProduct: byProduct,
    byDay: byDay,
    hasActivity: hasActivity,
  );
}
