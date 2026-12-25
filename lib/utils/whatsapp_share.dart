import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../models/purchase_order_model.dart';
import '../models/quotation_model.dart';
import 'bill_foot.dart';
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
      'Sent by SmartShelfKart, the free stock and billing app: '
      'smartshelfkart.com/?ref=wa';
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

  /// A longer link is refused somewhere between a browser and WhatsApp, or the
  /// end of the text is missing. A letter in Hindi takes nine signs in it.
  static const int longestLink = 6000;

  static bool fitsInLink(String phone, String message) =>
      buildUri(phone: phone, message: message).toString().length <= longestLink;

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
        buf.writeln(hinglish ? 'UPI se pay karein: $upi' : 'Pay by UPI: $upi');
        buf.writeln('UPI ID: ${bs.upiId.trim()}');
      }
    }
    final foot = billFoot(invoice, hinglish: hinglish);
    // What is left of this bill stands above already.
    for (final (label, amount) in foot.length > 1 ? foot.skip(1) : foot) {
      buf.writeln('$label: ${Money.withSymbol(sym, amount)}');
    }
    buf.writeln(
      hinglish
          ? 'Aapke business ke liye dhanyavaad!'
          : 'Thank you for your business!',
    );
    return withReferralFooter(buf.toString(), language: language);
  }

  /// The prices somebody asked for, thing by thing: that is what they want to know,
  /// and most answer from the chat without opening a PDF. When there are too many
  /// for a link the last ones are only counted.
  static String buildQuotationMessage(
    QuotationModel quotation,
    BillingSettings bs, {
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    String money(double value) => Money.short(sym, value);
    final number = quotation.quoteNumber.isEmpty
        ? ''
        : ' (${quotation.quoteNumber})';
    final lines = [
      for (final line in quotation.lines)
        if (line.quantity > 0) line,
    ];
    final until = quotation.validUntil;
    final tax = bs.taxLabel.trim().isEmpty ? 'GST' : bs.taxLabel.trim();
    String text(int many) => withReferralFooter(
      [
        greeting(quotation.customerName, bs, language),
        hinglish ? 'Aapke liye daam$number:' : 'Our prices for you$number:',
        '',
        for (final line in lines.take(many))
          '- ${line.productName}, ${line.quantity} '
              '${line.unit.isEmpty ? 'pcs' : line.unit} x '
              '${money(line.unitPrice)}'
              '${line.discountPercent > 0 ? ' (-${_plain(line.discountPercent)}%)' : ''}'
              ' = ${money(line.taxable)}',
        if (many < lines.length)
          hinglish
              ? '- aur ${lines.length - many} cheezein'
              : '- and ${lines.length - many} more',
        '',
        if (quotation.totalTax > 0)
          quotation.taxInclusive
              ? (hinglish ? '$tax daam mein hai' : '$tax is in the prices')
              : '$tax: ${money(quotation.totalTax)}',
        '${hinglish ? 'Kul' : 'Total'}: ${money(quotation.grandTotal)}',
        if (until != null)
          hinglish
              ? '${_dateFmt.format(until)} tak yahi daam.'
              : 'These prices hold until ${_dateFmt.format(until)}.',
        if (quotation.notes.trim().isNotEmpty) ...['', quotation.notes.trim()],
        '',
        hinglish
            ? 'Bhej dein? Yahin bata dijiye.'
            : 'Shall we send it? Just answer here.',
      ].join('\n'),
      language: language,
    );
    var many = lines.length;
    while (many > 3 && !fitsInLink(quotation.customerPhone, text(many))) {
      many -= many > 20 ? 5 : 1;
    }
    return text(many);
  }

  static String _plain(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';

  /// Asks for what is left on one bill.
  static String buildOverdueReminderMessage(
    InvoiceModel invoice,
    BillingSettings bs, {
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final left = Money.short(
      Money.symbolOrFallback(bs.currencySymbol),
      invoice.outstanding,
    );
    final bill =
        '${invoice.invoiceNumber} (${_dateFmt.format(invoice.invoiceDate)})';
    return _asking(
      invoice.partyName,
      bs,
      language,
      hinglish
          ? 'Bill $bill mein $left baaki hain.'
          : '$left is left to pay on bill $bill.',
    );
  }

  /// Asks for everything a customer still has to pay.
  static String buildCustomerReminderMessage({
    required String customerName,
    required double totalDue,
    required BillingSettings bs,
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final left = Money.short(
      Money.symbolOrFallback(bs.currencySymbol),
      totalDue,
    );
    return _asking(
      customerName,
      bs,
      language,
      language == WhatsAppShareLanguage.hinglish
          ? 'Aapke khate mein $left baaki hain.'
          : '$left is left to pay in your khata.',
    );
  }

  /// `Namaste Asha, Gupta Kirana se.` Everybody is greeted by name, and told who
  /// writes: a number nobody has saved could be anybody.
  static String greeting(
    String name,
    BillingSettings bs,
    WhatsAppShareLanguage language,
  ) {
    final hello = ['Namaste', name.trim()].where((s) => s.isNotEmpty).join(' ');
    final shop = bs.businessName.trim();
    if (shop.isEmpty) return '$hello,';
    return language == WhatsAppShareLanguage.hinglish
        ? '$hello, $shop se.'
        : '$hello, this is $shop.';
  }

  /// Words that ask for money: short, no "late", and no line about our app. Under
  /// "you owe me" an advert makes the shop look like a stranger.
  ///
  /// The UPI id stands there as it is. WhatsApp shows a `upi://` link as dead
  /// text, and bank apps refuse such links to a private id.
  static String _asking(
    String name,
    BillingSettings bs,
    WhatsAppShareLanguage language,
    String what,
  ) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    return [
      greeting(name, bs, language),
      what,
      hinglish
          ? 'Jab suvidha ho, bhej dijiyega. Bhej diya ho to dhanyavaad!'
          : 'Send it when it suits you. Already paid? Then thank you!',
      if (UpiPaymentHelper.isValidVpa(bs.upiId)) 'UPI: ${bs.upiId.trim()}',
    ].join('\n');
  }

  /// The link of a helper's key, and nothing of its six digits: whoever reads
  /// both is in the shop. In both languages at once, because the owner does not
  /// always know which one the helper reads.
  static String buildKeyMessage({
    required String name,
    required String shop,
    required String owner,
    required Uri link,
  }) {
    final where = shop.isEmpty ? 'dukaan' : shop;
    final who = owner.isEmpty ? 'malik' : owner;
    return 'Namaste $name!\n\n'
        '$where ki chaabi. Is link par tap karo:\n$link\n\n'
        '6 number $who khud batayenge.\n'
        '(Your key to ${shop.isEmpty ? 'the shop' : shop}. Tap the link. '
        '${owner.isEmpty ? 'The owner' : owner} tells you the 6 digits.)';
  }

  static Future<bool> open({
    required String phone,
    required String message,
  }) async {
    final uri = buildUri(phone: phone, message: message);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Sends a text. With a [phone] it opens the chat of that person; without one
  /// the phone asks whom to send it to.
  ///
  /// The share list of a phone takes no number, so every reminder began with
  /// searching WhatsApp for the customer one had just tapped.
  static Future<bool> shareText({
    required String phone,
    required String message,
  }) async {
    if (kIsWeb || normalizePhone(phone).isNotEmpty) {
      var opened = false;
      try {
        opened = await open(phone: phone, message: message);
      } catch (_) {
        // No WhatsApp and no browser. The share list may still know a way.
      }
      if (opened || kIsWeb) return opened;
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
