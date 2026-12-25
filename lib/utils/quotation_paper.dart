import '../models/billing_settings_model.dart';
import '../models/customer_model.dart';
import '../models/invoice_model.dart';
import '../models/quotation_model.dart';
import 'bill_sums.dart';

/// [quotation] as a paper that can be shown, printed and sent like a bill. It is
/// never stored: a quotation takes no number of a bill and moves nothing.
///
/// The sums are those it was promised with, whatever the settings say today.
InvoiceModel quotationPaper(
  QuotationModel quotation, {
  required BillingSettings shop,
  CustomerModel? customer,
}) => withSums(
  InvoiceModel(
    id: quotation.id,
    // Nobody pays it, and no report counts it.
    invoiceType: InvoiceType.proforma,
    invoiceNumber: quotation.quoteNumber,
    customerId: quotation.customerId,
    customerName: quotation.customerName,
    customerPhone: quotation.customerPhone.isNotEmpty
        ? quotation.customerPhone
        : customer?.phone ?? '',
    customerAddress: customer?.address ?? '',
    customerGstin: customer?.gstin ?? '',
    placeOfSupply: customer?.state ?? '',
    status: InvoiceStatus.sent,
    items: [
      for (final line in quotation.lines)
        if (line.quantity > 0)
          InvoiceItem(
            productId: line.productId,
            productName: line.productName,
            quantity: line.quantity,
            unit: line.unit.isEmpty ? 'pcs' : line.unit,
            unitPrice: line.unitPrice,
            discountPercent: line.discountPercent,
            taxRate: line.taxRate,
          ),
    ],
    notes: quotation.notes,
    termsText: quotation.termsText,
    invoiceDate: quotation.createdAt,
    dueDate: quotation.validUntil ?? quotation.createdAt,
    createdBy: quotation.createdBy,
    createdByName: quotation.createdByName,
    createdAt: quotation.createdAt,
    updatedAt: quotation.updatedAt,
  ),
  shop: shop.copyWith(enableTax: quotation.taxEnabled, enableDiscounts: true),
  gstInside: quotation.taxInclusive,
  roundsOff: quotation.roundsOff,
  partyState: customer?.state ?? '',
);
