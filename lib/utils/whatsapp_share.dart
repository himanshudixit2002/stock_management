import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import 'currency.dart';
import 'gst_helpers.dart';

/// Builds WhatsApp share links (`https://wa.me/...`) for invoices and payment reminders.
class WhatsAppShare {
  WhatsAppShare._();

  static final _dateFmt = DateFormat('dd MMM yyyy');
  static final _nonDigits = RegExp(r'\D');

  static String normalizePhone(String phone, {String defaultCountryCode = '91'}) {
    var digits = phone.replaceAll(_nonDigits, '');
    if (digits.isEmpty) return '';
    if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (digits.length == 10 && defaultCountryCode.isNotEmpty) {
      return '$defaultCountryCode$digits';
    }
    return digits;
  }

  static Uri buildUri({required String phone, required String message}) {
    final normalized = normalizePhone(phone);
    final path = normalized.isEmpty ? '' : '/$normalized';
    return Uri.https('wa.me', path, {'text': message});
  }

  static String buildInvoiceMessage(InvoiceModel invoice, BillingSettings bs) {
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final business = bs.businessName.isNotEmpty ? bs.businessName : 'Our Store';
    final buf = StringBuffer()
      ..writeln('${invoice.typeLabel} ${invoice.invoiceNumber} from $business')
      ..writeln('Date: ${_dateFmt.format(invoice.invoiceDate)}')
      ..writeln('Total: ${Money.withSymbol(sym, invoice.grandTotal)}');
    if (invoice.outstanding > 0 && !invoice.isNonTaxDocument) {
      buf.writeln('Amount Due: ${Money.withSymbol(sym, invoice.outstanding)}');
      buf.writeln('Due Date: ${_dateFmt.format(invoice.dueDate)}');
      if (bs.upiId.trim().isNotEmpty && !invoice.isVendorSide && !invoice.isCreditNote) {
        final upi = GstHelpers.buildUpiPaymentUri(
          upiId: bs.upiId,
          payeeName: business,
          amount: invoice.outstanding,
          transactionNote: invoice.invoiceNumber,
        );
        buf.writeln('Pay via UPI: $upi');
      }
    }
    buf.writeln('Thank you for your business!');
    return buf.toString().trim();
  }

  static String buildOverdueReminderMessage(
    InvoiceModel invoice,
    BillingSettings bs,
  ) {
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final business = bs.businessName.isNotEmpty ? bs.businessName : 'Our Store';
    final name = invoice.partyName.isNotEmpty ? invoice.partyName : 'Customer';
    final buf = StringBuffer()
      ..writeln('Hi $name,')
      ..writeln(
        'Friendly reminder from $business: ${invoice.typeLabel} '
        '${invoice.invoiceNumber} has a pending balance of '
        '${Money.withSymbol(sym, invoice.outstanding)} '
        '(due ${_dateFmt.format(invoice.dueDate)}).',
      );
    if (bs.upiId.trim().isNotEmpty) {
      buf.writeln('UPI ID: ${bs.upiId.trim()}');
    }
    buf.writeln('Please ignore if already paid. Thank you!');
    return buf.toString().trim();
  }

  static String buildCustomerReminderMessage({
    required String customerName,
    required double totalDue,
    required int overdueCount,
    required BillingSettings bs,
  }) {
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final business = bs.businessName.isNotEmpty ? bs.businessName : 'Our Store';
    final overdueNote = overdueCount > 0 ? ' ($overdueCount overdue)' : '';
    final buf = StringBuffer()
      ..writeln('Hi $customerName,')
      ..writeln(
        'Friendly reminder from $business: your total outstanding balance is '
        '${Money.withSymbol(sym, totalDue)}$overdueNote.',
      );
    if (bs.upiId.trim().isNotEmpty) {
      buf.writeln('Pay easily via UPI: ${bs.upiId.trim()}');
    }
    buf.writeln('Thank you!');
    return buf.toString().trim();
  }

  static Future<bool> open({
    required String phone,
    required String message,
  }) async {
    final uri = buildUri(phone: phone, message: message);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
