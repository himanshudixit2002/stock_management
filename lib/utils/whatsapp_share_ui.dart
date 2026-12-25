import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../models/name_slip.dart';
import '../models/quotation_model.dart';
import '../models/transfer_order_model.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/customer_provider.dart';
import '../providers/product_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/vendor_provider.dart';
import '../services/billing_pdf_service.dart';
import 'currency.dart';
import 'dialogs.dart';
import 'parcel_words.dart';
import 'slip_money.dart';
import 'slip_words.dart';
import 'whatsapp_share.dart';
import '../widgets/khata/khata_data.dart' show withOldDues;
import '../widgets/show_sheet.dart';

const _languagePrefKey = 'whatsapp_share_language';

/// The language messages are written in. Asked for once: with ten people to
/// remind, the question came ten times.
Future<WhatsAppShareLanguage?> whatsAppLanguage(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString(_languagePrefKey);
  if (saved != null) {
    return saved == 'hinglish'
        ? WhatsAppShareLanguage.hinglish
        : WhatsAppShareLanguage.english;
  }
  if (!context.mounted) return null;
  return chooseWhatsAppLanguage(context);
}

/// The language somebody has chosen, without asking. Null when nobody has.
Future<WhatsAppShareLanguage?> chosenWhatsAppLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  return switch (prefs.getString(_languagePrefKey)) {
    null => null,
    'hinglish' => WhatsAppShareLanguage.hinglish,
    _ => WhatsAppShareLanguage.english,
  };
}

/// Offers English or Hinglish, highlighting the last choice.
Future<WhatsAppShareLanguage?> chooseWhatsAppLanguage(
  BuildContext context,
) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString(_languagePrefKey);
  if (!context.mounted) return null;

  final picked = await showSheet<WhatsAppShareLanguage>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Share on WhatsApp',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Choose English or Hinglish for this message.',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(ctx).textTheme.bodySmall?.color,
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.language_rounded),
              title: const Text('English'),
              selected: saved != 'hinglish',
              onTap: () => Navigator.pop(ctx, WhatsAppShareLanguage.english),
            ),
            ListTile(
              leading: const Icon(Icons.translate_rounded),
              title: const Text('Hinglish'),
              selected: saved == 'hinglish',
              onTap: () => Navigator.pop(ctx, WhatsAppShareLanguage.hinglish),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked == null) return null;
  await prefs.setString(
    _languagePrefKey,
    picked == WhatsAppShareLanguage.hinglish ? 'hinglish' : 'english',
  );
  return picked;
}

String partyPhoneForInvoice(BuildContext context, InvoiceModel invoice) {
  if (invoice.isVendorSide) {
    try {
      return context
              .read<VendorProvider>()
              .getVendorById(invoice.vendorId)
              ?.phone ??
          '';
    } catch (_) {
      return '';
    }
  }
  return customerPhoneNow(context, invoice.customerId, invoice.customerPhone);
}

/// The number a customer has today. The one [onTheBill] is from the day of the
/// bill, and may belong to somebody else by now.
String customerPhoneNow(BuildContext context, String id, String onTheBill) {
  try {
    final now = context.read<CustomerProvider>().getCustomerById(id)?.phone;
    if (now != null && now.trim().isNotEmpty) return now;
  } catch (_) {
    // Shown outside the app's own providers.
  }
  return onTheBill;
}

/// True when WhatsApp was opened.
Future<bool> _runShare(
  BuildContext context,
  Future<bool> Function(WhatsAppShareLanguage language) action,
) async {
  final language = await whatsAppLanguage(context);
  if (language == null || !context.mounted) return false;
  try {
    final ok = await action(language);
    if (!ok && context.mounted) {
      showErrorSnackBar(context, 'Could not open WhatsApp share.');
    }
    return ok;
  } catch (e) {
    if (context.mounted) {
      showErrorSnackBar(context, 'WhatsApp share failed: $e');
    }
    return false;
  }
}

/// Sends the prices of [quotation], with the PDF where the phone can attach one.
/// [paper] is what `quotationPaper` made of it. Says whether WhatsApp opened.
Future<bool> shareQuotationOnWhatsApp(
  BuildContext context,
  QuotationModel quotation, {
  required InvoiceModel paper,
  required BillingSettings settings,
}) async {
  var sent = false;
  await _runShare(context, (language) async {
    final message = WhatsAppShare.buildQuotationMessage(
      quotation.copyWith(customerPhone: paper.customerPhone),
      settings,
      language: language,
    );
    if (kIsWeb) {
      return sent = await WhatsAppShare.shareText(
        phone: paper.customerPhone,
        message: message,
      );
    }
    final pdf = await BillingPdfService().generateQuotationPdf(
      quotation,
      paper,
      settings,
    );
    return sent = await WhatsAppShare.shareDocument(
      phone: paper.customerPhone,
      message: message,
      pdfBytes: pdf.bytes,
      fileName: pdf.fileName,
    );
  });
  return sent;
}

Future<void> shareInvoiceOnWhatsApp(
  BuildContext context,
  InvoiceModel invoice, {
  BillingSettings? settings,
}) {
  final bs = settings ?? context.read<BillingSettingsProvider>().settings;
  final phone = partyPhoneForInvoice(context, invoice);
  final paper = withOldDues(context, invoice);
  return _runShare(context, (language) async {
    final message = WhatsAppShare.buildInvoiceMessage(
      paper,
      bs,
      language: language,
    );
    if (kIsWeb) {
      return WhatsAppShare.shareText(phone: phone, message: message);
    }
    final pdf = await BillingPdfService().generateInvoicePdf(paper, bs);
    return WhatsAppShare.shareDocument(
      phone: phone,
      message: message,
      pdfBytes: pdf.bytes,
      fileName: pdf.fileName,
    );
  });
}

Future<void> sharePaymentNudgeOnWhatsApp(
  BuildContext context,
  InvoiceModel invoice, {
  BillingSettings? settings,
}) {
  final bs = settings ?? context.read<BillingSettingsProvider>().settings;
  final phone = partyPhoneForInvoice(context, invoice);
  return _runShare(context, (language) async {
    final message = WhatsAppShare.buildOverdueReminderMessage(
      invoice,
      bs,
      language: language,
    );
    return WhatsAppShare.shareText(phone: phone, message: message);
  });
}

Future<void> shareCustomerReminderOnWhatsApp(
  BuildContext context, {
  required String phone,
  required String customerName,
  required double totalDue,
}) {
  final bs = context.read<BillingSettingsProvider>().settings;
  return _runShare(context, (language) async {
    final message = totalDue > 0
        ? WhatsAppShare.buildCustomerReminderMessage(
            customerName: customerName,
            totalDue: totalDue,
            bs: bs,
            language: language,
          )
        // Nothing to ask for: open the chat, the rest is typed there.
        : WhatsAppShare.greeting(customerName, bs, language);
    return WhatsAppShare.shareText(phone: phone, message: message);
  });
}

/// Tells whoever waits at the other end what is coming, to count along.
Future<void> shareParcelOnWhatsApp(
  BuildContext context,
  TransferOrderModel parcel,
) {
  final products = context.read<ProductProvider>();
  return _runShare(
    context,
    (language) => WhatsAppShare.shareText(
      phone: '',
      message: parcel.message(
        language: language,
        amountOf: (line) => parcelAmount(
          line.sentQuantity > 0 ? line.sentQuantity : line.quantity,
          line.unit,
          products.productById(line.productId),
        ),
      ),
    ),
  );
}

/// Tells somebody what is kept for them, till when, and what is left to pay. It
/// opens their own chat.
///
/// With [wanted] somebody else asks for the same thing, and they are asked if they
/// still want it. True when WhatsApp was opened.
Future<bool> shareSlipOnWhatsApp(
  BuildContext context,
  NameSlip slip, {
  bool wanted = false,
}) {
  final products = context.read<ProductProvider>();
  final business = context
      .read<BillingSettingsProvider>()
      .settings
      .businessName;
  final shop = business.isNotEmpty
      ? business
      : context.read<SettingsProvider>().company?.companyName ?? '';
  final money = SlipMoney.of(context, listen: false);
  final symbol = Money.symbolOf(context, listen: false);
  return _runShare(
    context,
    (language) => WhatsAppShare.shareText(
      phone: slip.phone,
      message: slip.message(
        shop: shop,
        symbol: symbol,
        total: money.totalToPay(slip),
        given: money.givenFor(slip),
        wanted: wanted,
        language: language,
        amountOf: (id, many) =>
            parcelAmount(many, '', products.productById(id)),
      ),
    ),
  );
}
