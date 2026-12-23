import '../models/billing_settings_model.dart';
import '../models/customer_model.dart';
import '../models/invoice_model.dart';
import '../models/pos_cart.dart';
import 'gst_helpers.dart';

/// Turns a counter bill and the money taken for it into an invoice.
///
/// The number is left empty: the save allocates it together with everything
/// else, so a sale that fails cannot use one up.
InvoiceModel buildCounterInvoice({
  required PosCart cart,
  required BillingSettings settings,
  required DateTime now,
  required String userId,
  required String userName,
  required List<PosTender> tenders,
  CustomerModel? customer,
  String registerSessionId = '',
}) {
  final totals = cart.totals(settings);
  final placeOfSupply = customer?.state ?? '';
  final customerGstin = customer?.gstin ?? '';
  final interState = GstHelpers.isInterStateSupply(
    sellerGstin: settings.taxId,
    sellerState: settings.businessState,
    partyGstin: customerGstin,
    placeOfSupply: placeOfSupply,
  );
  final gst = GstHelpers.splitTax(totals.totalTax, isInterState: interState);

  final payments = [
    for (final (index, tender) in tenders.indexed)
      if (tender.amount > 0)
        PaymentRecord(
          id: 'pay-${cart.id}-$index',
          amount: roundMoney(tender.amount),
          date: now,
          method: tender.method,
          referenceNumber: tender.reference,
          tendered: tender.change > 0 ? tender.received : 0,
        ),
  ];
  final paid = roundMoney(payments.fold(0.0, (t, p) => t + p.amount));
  final due = roundMoney(totals.grandTotal - paid);
  final settled = due <= 0.01;

  // The customer's own terms, when they have any.
  final termDays = (customer?.paymentTermDays ?? 0) > 0
      ? customer!.paymentTermDays
      : settings.defaultPaymentTermDays;

  return InvoiceModel(
    id: cart.id,
    invoiceNumber: '',
    // Stamped so the shift that rang this sale up can count it at close.
    registerSessionId: registerSessionId,
    customerId: cart.customerId,
    customerName: cart.customerName.isEmpty
        ? 'Walk-in Customer'
        : cart.customerName,
    customerPhone: customer?.phone ?? cart.customerPhone,
    customerAddress: customer?.address ?? '',
    status: settled
        ? InvoiceStatus.paid
        : (paid > 0 ? InvoiceStatus.partiallyPaid : InvoiceStatus.sent),
    items: [
      for (final line in cart.lines)
        InvoiceItem(
          productId: line.productId,
          productName: line.name,
          quantity: line.quantity,
          unit: line.baseUnit,
          unitPrice: line.unitPrice,
          discountPercent: settings.enableDiscounts ? line.discountPercent : 0,
          taxRate: line.rateFor(settings),
          location: line.location,
          hsnCode: line.hsnCode,
          costPrice: line.costPrice,
          unitCostAtSale: line.isCustom ? null : line.costPrice,
        ),
    ],
    discountPercent: settings.enableDiscounts && cart.discount.isPercent
        ? cart.discount.value
        : 0,
    discountAmount: settings.enableDiscounts && !cart.discount.isPercent
        ? cart.discount.value
        : 0,
    taxLabel: settings.taxLabel,
    subtotal: totals.subtotal,
    totalDiscount: totals.totalDiscount,
    invoiceDiscount: totals.invoiceDiscount,
    totalTax: totals.totalTax,
    roundOff: totals.roundOff,
    grandTotal: totals.grandTotal,
    placeOfSupply: placeOfSupply,
    customerGstin: customerGstin,
    isInterState: interState,
    cgstTotal: gst.cgst,
    sgstTotal: gst.sgst,
    igstTotal: gst.igst,
    taxEnabled: settings.enableTax,
    taxInclusive: settings.taxInclusive,
    currencyCode: settings.baseCurrencyCode,
    amountPaid: paid,
    amountDue: settled ? 0 : due,
    payments: payments,
    invoiceDate: now,
    dueDate: now.add(Duration(days: termDays)),
    notes: cart.note,
    termsText: settings.invoiceFooter,
    createdBy: userId,
    createdByName: userName,
    createdAt: now,
    updatedAt: now,
  );
}
