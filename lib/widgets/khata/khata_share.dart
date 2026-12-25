import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../models/billing_settings_model.dart';
import '../../models/khata_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../services/thermal_receipt_pdf.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/khata_words.dart';
import '../../utils/whatsapp_share.dart';
import '../../utils/whatsapp_share_ui.dart';
import 'khata_data.dart';

/// The language somebody is written to in: their own, else the one last used.
Future<WhatsAppShareLanguage?> languageFor(
  BuildContext context,
  String partyId,
) async {
  final theirs = khatasOf(context, listen: false).khataOf(partyId)?.language;
  if (theirs == 'hinglish') return WhatsAppShareLanguage.hinglish;
  if (theirs == 'english') return WhatsAppShareLanguage.english;
  return whatsAppLanguage(context);
}

/// Opens the chat of whoever paid, with the slip written in it.
Future<void> sendSlip(BuildContext context, ReceiptModel slip) async {
  final bs = context.read<BillingSettingsProvider>().settings;
  final phone = customerPhoneNow(context, slip.partyId, slip.partyPhone);
  final language = await languageFor(context, slip.partyId);
  if (language == null || !context.mounted) return;
  final sent = await WhatsAppShare.shareText(
    phone: phone,
    message: slipMessage(slip, bs, language: language),
  );
  if (!sent && context.mounted) {
    showErrorSnackBar(context, 'Could not open WhatsApp.');
  }
}

/// Prints the slip on the small paper of the till.
Future<void> printSlip(BuildContext context, ReceiptModel slip) async {
  final bs = context.read<BillingSettingsProvider>().settings;
  try {
    final bytes = await slipPdf(slip, bs);
    await Printing.layoutPdf(
      onLayout: (_) => bytes,
      name: 'slip ${slip.partyName}',
      format: ThermalReceiptPdf.pageFormatFor(_width),
    );
  } catch (_) {
    if (context.mounted) {
      showErrorSnackBar(context, 'Could not print the slip.');
    }
  }
}

const double _width = 58;

Future<Uint8List> slipPdf(ReceiptModel slip, BillingSettings bs) async {
  final font = await ThermalReceiptPdf.loadFont();
  final sym = Money.symbolOrFallback(bs.currencySymbol);
  String money(double v) => Money.withSymbol(sym, v);
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: font, bold: font),
  );
  pw.Widget row(String a, String b, {double size = 8}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(a, style: pw.TextStyle(fontSize: size)),
        pw.Text(b, style: pw.TextStyle(fontSize: size)),
      ],
    ),
  );
  doc.addPage(
    pw.Page(
      pageFormat: ThermalReceiptPdf.pageFormatFor(_width),
      build: (_) => pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Text(
            bs.businessName.trim().isEmpty ? 'Money slip' : bs.businessName,
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 11),
          ),
          pw.Text(
            slip.partyName,
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 9),
          ),
          pw.Text(
            AppDates.dayTime.format(slip.date),
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
          ),
          pw.Divider(thickness: .6),
          row(
            slip.kind == ReceiptKind.givenBack ? 'Given back' : 'Got',
            money(slip.amount),
            size: 11,
          ),
          row('How', {for (final w in slip.ways) wayName(w.method)}.join(', ')),
          if (slip.letGo >= 0.005) row('Let go', money(slip.letGo)),
          if (slip.kind == ReceiptKind.taken) ...[
            row('It was', money(slip.owedBefore)),
            row(
              slip.owedAfter < 0 ? 'Kept for later' : 'Left now',
              money(slip.owedAfter.abs()),
              size: 10,
            ),
          ],
          pw.Divider(thickness: .6),
          pw.Text(
            'Thank you!',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}
