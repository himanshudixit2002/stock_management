import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/customer_provider.dart';
import '../providers/vendor_provider.dart';
import '../services/billing_pdf_service.dart';
import 'dialogs.dart';
import 'shop_plan.dart';
import 'whatsapp_share.dart';
import '../widgets/show_sheet.dart';

const _languagePrefKey = 'whatsapp_share_language';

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
  if (invoice.customerPhone.trim().isNotEmpty) return invoice.customerPhone;
  try {
    return context
            .read<CustomerProvider>()
            .getCustomerById(invoice.customerId)
            ?.phone ??
        '';
  } catch (_) {
    return '';
  }
}

String vendorPhoneForOrder(BuildContext context, PurchaseOrderModel order) {
  try {
    return context
            .read<VendorProvider>()
            .getVendorById(order.vendorId)
            ?.phone ??
        '';
  } catch (_) {
    return '';
  }
}

String vendorPhoneForProduct(BuildContext context, ProductModel product) {
  final vendorId = product.preferredVendorId.isNotEmpty
      ? product.preferredVendorId
      : product.lastVendorId;
  if (vendorId.isEmpty) return '';
  try {
    return context.read<VendorProvider>().getVendorById(vendorId)?.phone ?? '';
  } catch (_) {
    return '';
  }
}

Future<void> _runShare(
  BuildContext context,
  Future<bool> Function(WhatsAppShareLanguage language) action,
) async {
  final language = await chooseWhatsAppLanguage(context);
  if (language == null || !context.mounted) return;
  try {
    final ok = await action(language);
    if (!ok && context.mounted) {
      showErrorSnackBar(context, 'Could not open WhatsApp share.');
    }
  } catch (e) {
    if (context.mounted) {
      showErrorSnackBar(context, 'WhatsApp share failed: $e');
    }
  }
}

Future<void> shareInvoiceOnWhatsApp(
  BuildContext context,
  InvoiceModel invoice, {
  BillingSettings? settings,
}) {
  final bs = settings ?? context.read<BillingSettingsProvider>().settings;
  final phone = partyPhoneForInvoice(context, invoice);
  return _runShare(context, (language) async {
    final message = WhatsAppShare.buildInvoiceMessage(
      invoice,
      bs,
      language: language,
    );
    if (kIsWeb) {
      return WhatsAppShare.shareText(phone: phone, message: message);
    }
    final pdf = await BillingPdfService().generateInvoicePdf(invoice, bs);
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
  required int overdueCount,
}) {
  final bs = context.read<BillingSettingsProvider>().settings;
  return _runShare(context, (language) async {
    final message = totalDue > 0
        ? WhatsAppShare.buildCustomerReminderMessage(
            customerName: customerName,
            totalDue: totalDue,
            overdueCount: overdueCount,
            bs: bs,
            language: language,
          )
        : WhatsAppShare.withReferralFooter(
            language == WhatsAppShareLanguage.hinglish
                ? 'Namaste $customerName, aapke business ke liye dhanyavaad!'
                : 'Hi $customerName, thank you for your business with '
                      '${bs.businessName.isNotEmpty ? bs.businessName : 'us'}!',
            language: language,
          );
    return WhatsAppShare.shareText(phone: phone, message: message);
  });
}

Future<void> sharePurchaseOrderOnWhatsApp(
  BuildContext context,
  PurchaseOrderModel order,
) {
  final bs = context.read<BillingSettingsProvider>().settings;
  final phone = vendorPhoneForOrder(context, order);
  return _runShare(context, (language) async {
    final message = WhatsAppShare.buildPurchaseOrderMessage(
      order,
      bs,
      language: language,
    );
    if (kIsWeb) {
      return WhatsAppShare.shareText(phone: phone, message: message);
    }
    final pdf = await BillingPdfService().generatePurchaseOrderPdf(order, bs);
    return WhatsAppShare.shareDocument(
      phone: phone,
      message: message,
      pdfBytes: pdf.bytes,
      fileName: pdf.fileName,
    );
  });
}

Future<void> shareLowStockNudgeOnWhatsApp(
  BuildContext context, {
  required List<ProductModel> products,
  String phone = '',
}) {
  if (products.isEmpty) return Future.value();
  final bs = context.read<BillingSettingsProvider>().settings;
  final resolvedPhone = phone.isNotEmpty
      ? phone
      : vendorPhoneForProduct(context, products.first);
  final lines = [
    for (final p in products) productPlan(context, p, listen: false),
  ];
  return _runShare(context, (language) async {
    final message = WhatsAppShare.buildLowStockNudgeMessages(
      lines: lines,
      bs: bs,
      language: language,
    );
    return WhatsAppShare.shareText(phone: resolvedPhone, message: message);
  });
}
