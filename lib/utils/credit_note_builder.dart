import 'dart:math' as math;

import '../models/invoice_model.dart';
import 'gst_helpers.dart';
import 'invoice_totals.dart';

/// Builds a credit note for [amount] of [source] that takes back the bill's
/// tax along with its value.
///
/// Notes used to carry little more than a total, so crediting a bill left its
/// output GST in the summary and in GSTR-3B, and GSTR-1 listed the note as
/// untaxed.
///
/// [returned] is what came back, from [billedLinesFor]. Without it the note is
/// for money alone and [amount] is shared over every line of the bill, so each
/// tax rate gives up its own part. Crediting the whole bill repeats its figures
/// exactly, which is what makes the two cancel to the paisa in every report.
///
/// For a supplier's bill it is a debit note: goods that went back, taken off
/// what the shop owes. As a credit note it took them off the shop's own sales.
InvoiceModel buildCreditNote({
  required InvoiceModel source,
  required double amount,
  List<InvoiceItem>? returned,
  required String number,
  required String reason,
  required String userId,
  required String userName,
  required DateTime now,
}) {
  final lines =
      returned ??
      [
        for (final item in source.items)
          if (item.quantity > 0) _asMoney(item),
      ];
  final billDiscount = _billDiscountOn(source, lines);

  // A note for more or less than the lines came to on the bill has every line
  // scaled to fit.
  final worth = billedFor(source, lines);
  final share = worth <= 0 || (amount - worth).abs() < 0.005
      ? 1.0
      : amount / worth;

  final items = share == 1.0
      ? lines
      : [
          for (final item in lines)
            item.copyWith(unitPrice: item.unitPrice * share),
        ];
  // The bill keeps its discount rounded to the paisa, so working the whole bill
  // out again can land a paisa away from what it charged.
  final totals = share == 1.0 && (worth - source.grandTotal).abs() < 0.005
      ? _storedTotals(source)
      : _totalsOf(source, items, billDiscount * share);
  final tax = GstHelpers.splitTax(
    totals.totalTax,
    isInterState: source.isInterState,
  );

  return InvoiceModel(
    id: '',
    invoiceType: source.isPurchase
        ? InvoiceType.debitNote
        : InvoiceType.creditNote,
    invoiceNumber: number,
    vendorId: source.vendorId,
    vendorName: source.vendorName,
    vendorGstin: source.vendorGstin,
    customerId: source.customerId,
    customerName: source.customerName,
    customerPhone: source.customerPhone,
    customerAddress: source.customerAddress,
    customerGstin: source.customerGstin,
    placeOfSupply: source.placeOfSupply,
    isInterState: source.isInterState,
    reverseCharge: source.reverseCharge,
    status: InvoiceStatus.sent,
    items: items,
    taxLabel: source.taxLabel,
    taxEnabled: source.taxEnabled,
    taxInclusive: source.taxInclusive,
    // A bill with no priced lines has nothing to share the amount over.
    subtotal: worth > 0 ? totals.subtotal : amount,
    totalDiscount: totals.totalDiscount,
    invoiceDiscount: totals.invoiceDiscount,
    totalTax: totals.totalTax,
    cgstTotal: tax.cgst,
    sgstTotal: tax.sgst,
    igstTotal: tax.igst,
    roundOff: worth > 0 ? _cents(amount - totals.grandTotal) : 0,
    grandTotal: amount,
    amountDue: 0,
    notes: reason,
    invoiceDate: now,
    dueDate: now,
    createdBy: userId,
    createdByName: userName,
    createdAt: now,
    updatedAt: now,
  );
}

/// What the customer was charged for [lines] of [source]: with tax, less their
/// share of any discount on the whole bill and of its round-off.
double billedFor(InvoiceModel source, List<InvoiceItem> lines) {
  final whole = _totalsOf(source, source.items, source.invoiceDiscount);
  if (whole.grandTotal <= 0) return 0;
  final part = _totalsOf(source, lines, _billDiscountOn(source, lines));
  return _cents(source.grandTotal * (part.grandTotal / whole.grandTotal));
}

/// The lines of [source] that [quantities], keyed by product, came from, in the
/// bill's own order and at its own prices and rates.
///
/// A product billed on several lines comes back at its average price until all
/// of it does. Nothing says which piece was returned, and taking the first
/// line's price each time would credit it again on the next return.
List<InvoiceItem> billedLinesFor(
  InvoiceModel source,
  Map<String, int> quantities,
) {
  final left = {...quantities};
  final lines = <InvoiceItem>[];
  for (final line in source.items) {
    final wanted = left[line.productId] ?? 0;
    final taken = math.min(wanted, line.quantity);
    if (taken <= 0) continue;
    left[line.productId] = wanted - taken;

    final billed = [
      for (final other in source.items)
        if (other.productId == line.productId && other.quantity > 0) other,
    ];
    final pieces = billed.fold(0, (sum, l) => sum + l.quantity);
    final returned = line.copyWith(quantity: taken);
    lines.add(
      billed.length == 1 || quantities[line.productId]! >= pieces
          ? returned
          : returned.copyWith(
              unitPrice: _beforeBillDiscount(billed) / pieces,
              discountPercent: 0,
            ),
    );
  }
  return lines;
}

/// [item] as a sum of money rather than goods.
///
/// The goods stay with the customer, so the line names no product and carries
/// no cost: anything counting returned pieces, or reversing their cost, has to
/// pass it by. One piece at the line's full price keeps the arithmetic of the
/// original line.
InvoiceItem _asMoney(InvoiceItem item) => InvoiceItem(
  productId: '',
  productName: 'Credit on ${item.productName}',
  quantity: 1,
  unit: item.unit,
  unitPrice: item.lineSubtotal,
  discountPercent: item.discountPercent,
  taxRate: item.taxRate,
  hsnCode: item.hsnCode,
  unitCostAtSale: 0,
);

double _beforeBillDiscount(List<InvoiceItem> lines) => lines
    .where((line) => line.quantity > 0)
    .fold(0.0, (sum, line) => sum + line.lineTaxable);

/// The part of the discount on the whole bill that fell on [lines].
double _billDiscountOn(InvoiceModel source, List<InvoiceItem> lines) {
  final whole = _beforeBillDiscount(source.items);
  if (whole <= 0) return 0;
  return source.invoiceDiscount * (_beforeBillDiscount(lines) / whole);
}

InvoiceTotals _totalsOf(
  InvoiceModel source,
  List<InvoiceItem> items,
  double billDiscount,
) => calculateInvoiceTotals(
  lines: [
    for (final item in items)
      InvoiceTotalsLineInput(
        quantity: item.quantity,
        unitPrice: item.unitPrice,
        lineDiscountPercent: item.discountPercent,
        lineTaxRate: item.taxRate,
      ),
  ],
  invoiceDiscountAmount: billDiscount,
  // A bill that charged no tax keeps the default rate on its lines.
  taxEnabled: source.taxEnabled && source.totalTax > 0,
  taxInclusive: source.taxInclusive,
);

InvoiceTotals _storedTotals(InvoiceModel source) => InvoiceTotals(
  subtotal: source.subtotal,
  lineDiscount: source.totalDiscount - source.invoiceDiscount,
  invoiceDiscount: source.invoiceDiscount,
  totalDiscount: source.totalDiscount,
  taxableAmount:
      source.subtotal -
      source.totalDiscount -
      (source.taxInclusive ? source.totalTax : 0),
  totalTax: source.totalTax,
  grandTotal: source.grandTotal - source.roundOff,
);

double _cents(double value) => (value * 100).roundToDouble() / 100;
