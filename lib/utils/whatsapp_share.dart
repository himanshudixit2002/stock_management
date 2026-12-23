import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import 'currency.dart';
import 'upi_payment_helper.dart';

/// English or Hinglish copy for a WhatsApp share.
enum WhatsAppShareLanguage { english, hinglish }

/// Builds WhatsApp share payloads (`wa.me` links, message templates, referral
/// footer) and hands them to the platform share path: native share sheet on
/// mobile, `wa.me` deep link on web. No WhatsApp Business API.
class WhatsAppShare {
  WhatsAppShare._();

  static final _dateFmt = DateFormat('dd MMM yyyy');
  static final _nonDigits = RegExp(r'\D');

  static const String englishFooter =
      'Sent via SmartShelfKart — Free Stock & Billing App: smartshelfkart.com/?ref=wa';
  static const String hinglishFooter =
      'SmartShelfKart se bheja gaya — Free Stock & Billing App: smartshelfkart.com/?ref=wa';

  static String footerFor(WhatsAppShareLanguage language) =>
      language == WhatsAppShareLanguage.hinglish
      ? hinglishFooter
      : englishFooter;

  /// Appends the referral footer after a blank line.
  static String withReferralFooter(
    String body, {
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    return '${body.trim()}\n\n${footerFor(language)}';
  }

  /// Digits-only WhatsApp phone id.
  ///
  /// Strips spaces, dashes and punctuation. A bare 10-digit Indian number gets
  /// a `91` prefix. Numbers that already carry a country code are kept.
  /// Blank input returns `''` so callers can fall back to the contact picker.
  static String normalizePhone(
    String phone, {
    String defaultCountryCode = '91',
  }) {
    var digits = phone.replaceAll(_nonDigits, '');
    if (digits.isEmpty) return '';
    // International dial prefix (`00…`) is not part of the WhatsApp id.
    if (digits.startsWith('00') && digits.length > 4) {
      digits = digits.substring(2);
    }
    // Indian trunk prefix: 0 + 10-digit mobile.
    if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (digits.length == 10 && defaultCountryCode.isNotEmpty) {
      return '$defaultCountryCode$digits';
    }
    return digits;
  }

  /// Alias matching the product language for sanitization.
  static String sanitizePhone(
    String phone, {
    String defaultCountryCode = '91',
  }) => normalizePhone(phone, defaultCountryCode: defaultCountryCode);

  static Uri buildUri({required String phone, required String message}) {
    final normalized = normalizePhone(phone);
    final encoded = Uri.encodeComponent(message);
    if (normalized.isEmpty) {
      return Uri.parse('https://wa.me/?text=$encoded');
    }
    return Uri.parse('https://wa.me/$normalized?text=$encoded');
  }

  static String buildWaMeUrl({
    required String phone,
    required String message,
  }) => buildUri(phone: phone, message: message).toString();

  static String purchaseOrderNumber(PurchaseOrderModel order) {
    final id = order.id;
    final short = id.length >= 6 ? id.substring(0, 6) : id;
    return 'PO-${short.toUpperCase()}';
  }

  static String _keyItems(Iterable<String> labels, {int max = 3}) {
    final items = labels.where((s) => s.trim().isNotEmpty).toList();
    if (items.isEmpty) return '';
    if (items.length <= max) return items.join(', ');
    final shown = items.take(max).join(', ');
    return '$shown +${items.length - max} more';
  }

  static String _invoiceItemLabels(InvoiceModel invoice) => _keyItems(
    invoice.items.map((i) {
      final name = i.productName.isNotEmpty ? i.productName : i.productId;
      return '$name x${i.quantity}';
    }),
  );

  static String _poItemLabels(PurchaseOrderModel order) => _keyItems(
    order.items.map((i) {
      final name = i.productName.isNotEmpty ? i.productName : i.productId;
      return '$name x${i.quantity}';
    }),
  );

  static String buildInvoiceMessage(
    InvoiceModel invoice,
    BillingSettings bs, {
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final business = bs.businessName.isNotEmpty ? bs.businessName : 'Our Store';
    final party = invoice.partyName.isNotEmpty
        ? invoice.partyName
        : (hinglish ? 'Party' : 'Customer');
    final items = _invoiceItemLabels(invoice);
    final buf = StringBuffer();
    if (hinglish) {
      buf
        ..writeln('${invoice.typeLabel} ${invoice.invoiceNumber}')
        ..writeln('Dukaan: $business')
        ..writeln('Party: $party')
        ..writeln('Tarikh: ${_dateFmt.format(invoice.invoiceDate)}')
        ..writeln('Kul: ${Money.withSymbol(sym, invoice.grandTotal)}');
    } else {
      buf
        ..writeln(
          '${invoice.typeLabel} ${invoice.invoiceNumber} from $business',
        )
        ..writeln('Party: $party')
        ..writeln('Date: ${_dateFmt.format(invoice.invoiceDate)}')
        ..writeln('Total: ${Money.withSymbol(sym, invoice.grandTotal)}');
    }
    if (items.isNotEmpty) {
      buf.writeln(hinglish ? 'Items: $items' : 'Items: $items');
    }
    if (invoice.outstanding > 0 &&
        !invoice.isNonTaxDocument &&
        !invoice.isCreditNote) {
      buf.writeln(
        hinglish
            ? 'Baaki: ${Money.withSymbol(sym, invoice.outstanding)}'
            : 'Amount Due: ${Money.withSymbol(sym, invoice.outstanding)}',
      );
      buf.writeln(
        hinglish
            ? 'Due date: ${_dateFmt.format(invoice.dueDate)}'
            : 'Due Date: ${_dateFmt.format(invoice.dueDate)}',
      );
      final upi = UpiPaymentHelper.payloadForInvoice(
        invoice: invoice,
        settings: bs,
      );
      if (upi.isNotEmpty) {
        buf.writeln(hinglish ? 'UPI se pay karein: $upi' : 'Pay via UPI: $upi');
        buf.writeln('UPI ID: ${bs.upiId.trim()}');
      }
    }
    buf.writeln(
      hinglish
          ? 'Aapke business ke liye dhanyavaad!'
          : 'Thank you for your business!',
    );
    return withReferralFooter(buf.toString(), language: language);
  }

  static String buildPurchaseOrderMessage(
    PurchaseOrderModel order,
    BillingSettings bs, {
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final business = bs.businessName.isNotEmpty ? bs.businessName : 'Our Store';
    final number = purchaseOrderNumber(order);
    final vendor = order.vendorName.isNotEmpty ? order.vendorName : 'Supplier';
    final items = _poItemLabels(order);
    final buf = StringBuffer();
    if (hinglish) {
      buf
        ..writeln('Purchase Order $number')
        ..writeln('Dukaan: $business')
        ..writeln('Supplier: $vendor')
        ..writeln('Kul: ${Money.withSymbol(sym, order.totalAmount)}')
        ..writeln('Expected: ${_dateFmt.format(order.expectedDate)}');
    } else {
      buf
        ..writeln('Purchase Order $number from $business')
        ..writeln('Supplier: $vendor')
        ..writeln('Total: ${Money.withSymbol(sym, order.totalAmount)}')
        ..writeln('Expected: ${_dateFmt.format(order.expectedDate)}');
    }
    if (items.isNotEmpty) {
      buf.writeln('Items: $items');
    }
    if (order.notes.trim().isNotEmpty) {
      buf.writeln('Notes: ${order.notes.trim()}');
    }
    buf.writeln(
      hinglish
          ? 'Kripya order confirm karein. Dhanyavaad!'
          : 'Please confirm this order. Thank you!',
    );
    return withReferralFooter(buf.toString(), language: language);
  }

  static String buildOverdueReminderMessage(
    InvoiceModel invoice,
    BillingSettings bs, {
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final business = bs.businessName.isNotEmpty ? bs.businessName : 'Our Store';
    final name = invoice.partyName.isNotEmpty
        ? invoice.partyName
        : (hinglish ? 'Customer' : 'Customer');
    final due = Money.withSymbol(sym, invoice.outstanding);
    final buf = StringBuffer();
    if (hinglish) {
      buf
        ..writeln('Namaste $name,')
        ..writeln(
          '$business se reminder: ${invoice.typeLabel} ${invoice.invoiceNumber} '
          'ka baaki $due hai (due ${_dateFmt.format(invoice.dueDate)}).',
        );
    } else {
      buf
        ..writeln('Hi $name,')
        ..writeln(
          'Friendly reminder from $business: ${invoice.typeLabel} '
          '${invoice.invoiceNumber} has a pending balance of '
          '$due (due ${_dateFmt.format(invoice.dueDate)}).',
        );
    }
    final upi = UpiPaymentHelper.payloadForInvoice(
      invoice: invoice,
      settings: bs,
    );
    if (upi.isNotEmpty) {
      buf.writeln(
        hinglish ? 'UPI se $due pay karein: $upi' : 'Pay $due via UPI: $upi',
      );
      buf.writeln('UPI ID: ${bs.upiId.trim()}');
    }
    buf.writeln(
      hinglish
          ? 'Agar payment ho chuka hai to ignore karein. Dhanyavaad!'
          : 'Please ignore if already paid. Thank you!',
    );
    return withReferralFooter(buf.toString(), language: language);
  }

  static String buildCustomerReminderMessage({
    required String customerName,
    required double totalDue,
    required int overdueCount,
    required BillingSettings bs,
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final business = bs.businessName.isNotEmpty ? bs.businessName : 'Our Store';
    final due = Money.withSymbol(sym, totalDue);
    final buf = StringBuffer();
    if (hinglish) {
      final overdueNote = overdueCount > 0 ? ' ($overdueCount overdue)' : '';
      buf
        ..writeln('Namaste $customerName,')
        ..writeln(
          '$business se reminder: aapka kul baaki $due hai$overdueNote.',
        );
    } else {
      final overdueNote = overdueCount > 0 ? ' ($overdueCount overdue)' : '';
      buf
        ..writeln('Hi $customerName,')
        ..writeln(
          'Friendly reminder from $business: your total outstanding balance is '
          '$due$overdueNote.',
        );
    }
    final upi = UpiPaymentHelper.payloadForCustomerDue(
      settings: bs,
      amount: totalDue,
      transactionNote: customerName,
    );
    if (upi.isNotEmpty) {
      buf.writeln(
        hinglish ? 'UPI se $due pay karein: $upi' : 'Pay $due via UPI: $upi',
      );
      buf.writeln('UPI ID: ${bs.upiId.trim()}');
    }
    buf.writeln(hinglish ? 'Dhanyavaad!' : 'Thank you!');
    return withReferralFooter(buf.toString(), language: language);
  }

  static int suggestedReorderQty(ProductModel product) {
    final suggested = (product.lowStockThreshold * 2) - product.quantity;
    if (suggested > 0) return suggested;
    return product.lowStockThreshold > 0 ? product.lowStockThreshold : 1;
  }

  static String buildLowStockNudgeMessage({
    required ProductModel product,
    BillingSettings? bs,
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    return buildLowStockNudgeMessages(
      products: [product],
      bs: bs,
      language: language,
    );
  }

  static String buildLowStockNudgeMessages({
    required List<ProductModel> products,
    BillingSettings? bs,
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final business = (bs?.businessName.isNotEmpty ?? false)
        ? bs!.businessName
        : 'Our Store';
    final buf = StringBuffer();
    if (products.length == 1) {
      final p = products.first;
      final qty = suggestedReorderQty(p);
      if (hinglish) {
        buf
          ..writeln('Low stock reorder — $business')
          ..writeln('Item: ${p.name}')
          ..writeln(
            'Stock: ${p.formatQuantity(p.availableQuantity)} / ${p.formatQuantity(p.lowStockThreshold)}',
          )
          ..writeln('Kripya $qty ${p.unit} order karein.');
      } else {
        buf
          ..writeln('Low stock reorder — $business')
          ..writeln('Item: ${p.name}')
          ..writeln(
            'On hand: ${p.formatQuantity(p.availableQuantity)} / ${p.formatQuantity(p.lowStockThreshold)}',
          )
          ..writeln('Please reorder $qty ${p.unit}.');
      }
    } else {
      buf.writeln(
        hinglish
            ? 'Low stock reorder — $business'
            : 'Low stock reorder — $business',
      );
      for (final p in products.take(12)) {
        final qty = suggestedReorderQty(p);
        buf.writeln(
          '- ${p.name}: ${p.formatQuantity(p.availableQuantity)} / ${p.formatQuantity(p.lowStockThreshold)} (order $qty ${p.unit})',
        );
      }
      if (products.length > 12) {
        buf.writeln(
          hinglish
              ? '+${products.length - 12} aur items'
              : '+${products.length - 12} more items',
        );
      }
    }
    return withReferralFooter(buf.toString(), language: language);
  }

  static Future<bool> open({
    required String phone,
    required String message,
  }) async {
    final uri = buildUri(phone: phone, message: message);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Share a text nudge. Web opens `wa.me`; mobile uses the native share sheet.
  static Future<bool> shareText({
    required String phone,
    required String message,
  }) async {
    if (kIsWeb) {
      return open(phone: phone, message: message);
    }
    final result = await SharePlus.instance.share(ShareParams(text: message));
    return result.status != ShareResultStatus.unavailable;
  }

  /// Share a document. Mobile attaches the PDF plus summary text; web opens
  /// `wa.me` with the summary (PDF attach is not available on the free link).
  static Future<bool> shareDocument({
    required String phone,
    required String message,
    required List<int> pdfBytes,
    required String fileName,
  }) async {
    if (kIsWeb) {
      return open(phone: phone, message: message);
    }
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            Uint8List.fromList(pdfBytes),
            mimeType: 'application/pdf',
            name: fileName,
          ),
        ],
        text: message,
        subject: fileName,
      ),
    );
    return result.status != ShareResultStatus.unavailable;
  }
}
