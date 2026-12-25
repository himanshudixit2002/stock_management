import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../models/product_model.dart';
import 'gst_helpers.dart';
import 'invoice_totals.dart';

/// [bill] with its sums: the total, the discounts, the GST and how that is split.
///
/// Every bill is added up here, whoever makes it: New bill, an order, a quotation,
/// a schedule. Each did it by itself before, and a thing of 118 with GST in its
/// price was 118 on one page and 139.24 on the next.
///
/// [gstInside] is whether the prices on this bill have GST in them, and
/// [roundsOff] whether it goes to the full rupee. Null takes what the shop does.
/// [partyState] is where the customer or the supplier is, for a bill that does not
/// say where it goes to.
InvoiceModel withSums(
  InvoiceModel bill, {
  required BillingSettings shop,
  bool? gstInside,
  bool? roundsOff,
  String partyState = '',
}) {
  final inside = gstInside ?? shop.taxInclusive;
  final totals = calculateInvoiceTotals(
    lines: [
      for (final item in bill.items)
        InvoiceTotalsLineInput(
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          lineDiscountPercent: item.discountPercent,
          lineTaxRate: item.taxRate,
        ),
    ],
    invoiceDiscountPercent: bill.discountPercent,
    invoiceDiscountAmount: bill.discountAmount,
    taxEnabled: shop.enableTax,
    discountEnabled: shop.enableDiscounts,
    taxInclusive: inside,
    enableRoundOff: roundsOff ?? shop.enableRoundOff,
  );
  final goesTo = GstHelpers.stateCodeOf(
    [bill.placeOfSupply, partyState, bill.partyGstin].firstWhere(
      (said) => GstHelpers.stateCodeOf(said).isNotEmpty,
      orElse: () => '',
    ),
  );
  final away = GstHelpers.isInterStateSupply(
    sellerGstin: shop.taxId,
    sellerState: shop.businessState,
    partyGstin: bill.partyGstin,
    placeOfSupply: goesTo,
  );
  final gst = GstHelpers.splitTax(totals.totalTax, isInterState: away);
  final left = totals.grandTotal - bill.amountPaid;
  return bill.copyWith(
    taxLabel: shop.taxLabel,
    taxEnabled: shop.enableTax,
    taxInclusive: inside,
    currencyCode: shop.baseCurrencyCode,
    subtotal: totals.subtotal,
    totalDiscount: totals.totalDiscount,
    invoiceDiscount: totals.invoiceDiscount,
    totalTax: totals.totalTax,
    roundOff: totals.roundOff,
    grandTotal: totals.grandTotal,
    placeOfSupply: goesTo,
    isInterState: away,
    cgstTotal: gst.cgst,
    sgstTotal: gst.sgst,
    igstTotal: gst.igst,
    // Nobody pays on a paper that is no bill.
    amountDue: bill.isNonTaxDocument || left <= 0.01 ? 0 : left,
  );
}

/// The GST rate of [product], or the shop's usual one when it has none of its
/// own. None at all in a shop that charges no GST.
double gstRateOf(ProductModel? product, BillingSettings shop) =>
    shop.enableTax ? product?.taxRate ?? shop.defaultTaxRate : 0;
