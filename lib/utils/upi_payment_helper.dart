import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';

/// NPCI UPI deep links and VPA checks used by invoices, PDFs and reminders.
///
/// Empty VPAs are allowed so older company docs without `upiId` keep working.
/// A non-empty value must match [vpaPattern] before a QR or pay link is built.
class UpiPaymentHelper {
  UpiPaymentHelper._();

  /// Shopkeeper VPAs such as `shop@okaxis` or `9876543210@paytm`.
  static final RegExp vpaPattern = RegExp(r'^[\w.\-_]{2,}@[a-zA-Z]{2,}$');

  static String normalizeVpa(String? value) => (value ?? '').trim();

  /// True when [value] is blank (UPI is optional) or a well-formed VPA.
  static bool isBlankOrValidVpa(String? value) {
    final vpa = normalizeVpa(value);
    return vpa.isEmpty || vpaPattern.hasMatch(vpa);
  }

  /// True only for a non-empty, well-formed VPA.
  static bool isValidVpa(String? value) {
    final vpa = normalizeVpa(value);
    return vpa.isNotEmpty && vpaPattern.hasMatch(vpa);
  }

  /// Builds `upi://pay?...` with NPCI query keys.
  ///
  /// Returns `''` when [vpa] is missing or invalid. [amount] is included only
  /// when it is greater than zero, always with two decimal places. Query
  /// values are percent-encoded.
  static String buildPaymentUri({
    required String vpa,
    String payeeName = '',
    double amount = 0,
    String transactionNote = '',
    String currency = 'INR',
  }) {
    final pa = normalizeVpa(vpa);
    if (!isValidVpa(pa)) return '';

    final cu = currency.trim().isEmpty ? 'INR' : currency.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(cu)) return '';

    final parts = <String>['pa=${Uri.encodeComponent(pa)}'];
    final pn = payeeName.trim();
    if (pn.isNotEmpty) {
      parts.add('pn=${Uri.encodeComponent(pn)}');
    }
    if (amount.isFinite && amount > 0) {
      parts.add('am=${Uri.encodeComponent(amount.toStringAsFixed(2))}');
    }
    parts.add('cu=${Uri.encodeComponent(cu)}');
    final tn = transactionNote.trim();
    if (tn.isNotEmpty) {
      parts.add('tn=${Uri.encodeComponent(tn)}');
    }
    return 'upi://pay?${parts.join('&')}';
  }

  /// Dynamic collect QR payload for an unpaid customer invoice.
  ///
  /// Empty when UPI is unset/invalid, nothing is due, or the document is not a
  /// customer tax invoice / bill that can take a receipt.
  static String payloadForInvoice({
    required InvoiceModel invoice,
    required BillingSettings settings,
  }) {
    if (!isValidVpa(settings.upiId)) return '';
    if (invoice.outstanding <= 0) return '';
    if (invoice.isVendorSide ||
        invoice.isCreditNote ||
        invoice.isNonTaxDocument) {
      return '';
    }
    final payee = settings.businessName.trim().isNotEmpty
        ? settings.businessName.trim()
        : 'Store';
    return buildPaymentUri(
      vpa: settings.upiId,
      payeeName: payee,
      amount: invoice.outstanding,
      transactionNote: invoice.invoiceNumber,
    );
  }

  /// Collect link for a customer's total outstanding balance.
  static String payloadForCustomerDue({
    required BillingSettings settings,
    required double amount,
    String transactionNote = '',
  }) {
    if (!isValidVpa(settings.upiId) || !amount.isFinite || amount <= 0) {
      return '';
    }
    final payee = settings.businessName.trim().isNotEmpty
        ? settings.businessName.trim()
        : 'Store';
    return buildPaymentUri(
      vpa: settings.upiId,
      payeeName: payee,
      amount: amount,
      transactionNote: transactionNote,
    );
  }
}
