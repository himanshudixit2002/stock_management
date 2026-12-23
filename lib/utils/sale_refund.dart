import 'dart:math' as math;

import '../models/invoice_model.dart';
import '../models/pos_cart.dart' show roundMoney;
import 'invoice_totals.dart';

/// A line of a sold bill and how much of it can still come back.
class RefundableLine {
  const RefundableLine({
    required this.index,
    required this.item,
    required this.returned,
  });

  final int index;
  final InvoiceItem item;
  final int returned;

  int get left => math.max(0, item.quantity - returned);
}

/// What came back so far, read from the credit notes raised on [source].
///
/// Exact matches are settled first. Notes raised elsewhere in the app list a
/// product at its net price, so what remains is matched by product alone.
List<RefundableLine> refundableLines(
  InvoiceModel source,
  Iterable<InvoiceModel> creditNotes,
) {
  final returned = List.filled(source.items.length, 0);
  final loose = <String, int>{};

  int settle(int quantity, bool Function(InvoiceItem line) matches) {
    var left = quantity;
    for (final (index, line) in source.items.indexed) {
      if (left <= 0) break;
      if (!matches(line)) continue;
      final take = math.min(left, line.quantity - returned[index]);
      returned[index] += take;
      left -= take;
    }
    return left;
  }

  String keyOf(InvoiceItem item) =>
      item.productId.isEmpty ? '#${item.productName}' : item.productId;

  for (final note in creditNotes) {
    if (note.isCancelled) continue;
    for (final item in note.items) {
      final left = settle(
        item.quantity,
        (line) =>
            keyOf(line) == keyOf(item) &&
            line.location == item.location &&
            (line.unitPrice - item.unitPrice).abs() < 0.005 &&
            (line.discountPercent - item.discountPercent).abs() < 0.0001,
      );
      if (left > 0) loose[keyOf(item)] = (loose[keyOf(item)] ?? 0) + left;
    }
  }
  loose.forEach((key, quantity) => settle(quantity, (l) => keyOf(l) == key));

  return [
    for (final (index, item) in source.items.indexed)
      RefundableLine(index: index, item: item, returned: returned[index]),
  ];
}

/// The money side of taking goods back.
class RefundQuote {
  const RefundQuote({
    required this.items,
    required this.subtotal,
    required this.totalDiscount,
    required this.invoiceDiscount,
    required this.totalTax,
    required this.total,
    required this.offBalance,
  });

  final List<InvoiceItem> items;
  final double subtotal;
  final double totalDiscount;
  final double invoiceDiscount;
  final double totalTax;

  /// Value of what came back, as charged.
  final double total;

  /// The part that only reduces what the customer owes.
  final double offBalance;

  /// The part to hand back.
  double get moneyBack => roundMoney(total - offBalance);
  bool get isEmpty => items.isEmpty || total <= 0;
}

/// Works out a refund for [quantities], keyed by line index.
///
/// Prices come from the bill, with its discounts and tax, so a customer gets
/// back what they paid and not today's price. Whatever is still owed on the
/// bill is settled first; only money really taken is handed back.
RefundQuote quoteRefund({
  required InvoiceModel source,
  required List<RefundableLine> lines,
  required Map<int, int> quantities,
}) {
  final chosen = <InvoiceItem>[];
  var everything = true;
  for (final line in lines) {
    final wanted = (quantities[line.index] ?? 0).clamp(0, line.left);
    if (wanted < line.left) everything = false;
    if (wanted > 0) chosen.add(line.item.copyWith(quantity: wanted));
  }

  final beforeBillDiscount =
      source.subtotal - (source.totalDiscount - source.invoiceDiscount);
  final totals = calculateInvoiceTotals(
    lines: [
      for (final item in chosen)
        InvoiceTotalsLineInput(
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          lineDiscountPercent: item.discountPercent,
          lineTaxRate: item.taxRate,
        ),
    ],
    invoiceDiscountPercent: beforeBillDiscount > 0
        ? source.invoiceDiscount / beforeBillDiscount * 100
        : 0,
    taxEnabled: source.taxEnabled && source.totalTax > 0,
    taxInclusive: source.taxInclusive,
  );

  final remaining = math.max(
    0.0,
    roundMoney(source.grandTotal - source.creditedAmount),
  );
  // The last goods back take the exact remainder, so rounding on the bill
  // never leaves a few paise unreturned.
  final total = chosen.isEmpty
      ? 0.0
      : (everything ? remaining : math.min(totals.grandTotal, remaining));

  // A whole bill coming back repeats its own figures, so the two cancel in the
  // GST reports. The bill kept its discount rounded to the paisa, and working
  // the tax out again from that can land a paisa away from what it charged.
  final wholeBill =
      everything &&
      chosen.isNotEmpty &&
      source.creditedAmount <= 0 &&
      lines.every((line) => line.returned == 0);

  return RefundQuote(
    items: chosen,
    subtotal: wholeBill ? source.subtotal : totals.subtotal,
    totalDiscount: wholeBill ? source.totalDiscount : totals.totalDiscount,
    invoiceDiscount: wholeBill
        ? source.invoiceDiscount
        : totals.invoiceDiscount,
    totalTax: wholeBill ? source.totalTax : totals.totalTax,
    total: total,
    offBalance: roundMoney(math.min(total, source.outstanding)),
  );
}
