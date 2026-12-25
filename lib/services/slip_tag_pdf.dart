import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/name_slip.dart';
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import '../utils/slip_words.dart';
import 'thermal_receipt_pdf.dart';

/// The name slip on paper, for the receipt printer: it is tied to the bundle.
///
/// The name and the day are large, to be read from where one stands. The code
/// opens the slip at the counter when it is scanned.
class SlipTagPdf {
  SlipTagPdf._();

  static Future<Uint8List> build(
    NameSlip slip, {
    required String shop,
    required String symbol,
    required String Function(String productId, int many) amountOf,
    required double? total,
    double given = 0,
    double widthMm = 80,
  }) async {
    final small = widthMm <= 58;
    final font = await ThermalReceiptPdf.loadFont();
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: font, bold: font),
    );
    pw.Widget line(String text, double size, {bool centred = false}) => pw.Text(
      text,
      style: pw.TextStyle(fontSize: size),
      textAlign: centred ? pw.TextAlign.center : pw.TextAlign.left,
    );
    final money = slip.moneyWords(
      Money.symbolOrFallback(symbol),
      total: total,
      given: given,
    );
    pdf.addPage(
      pw.Page(
        pageFormat: ThermalReceiptPdf.pageFormatFor(widthMm),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // Where the string goes through.
            pw.Center(
              child: pw.Container(
                width: 11,
                height: 11,
                decoration: pw.BoxDecoration(
                  shape: pw.BoxShape.circle,
                  border: pw.Border.all(width: 1.2),
                ),
              ),
            ),
            pw.SizedBox(height: 6),
            line('KEPT FOR', small ? 7 : 8, centred: true),
            line(slip.name, small ? 17 : 22, centred: true),
            if (slip.until case final day?) ...[
              pw.SizedBox(height: 3),
              line(
                'till ${AppDates.of('EEEE').format(day)}, '
                '${AppDates.shortDay.format(day)}',
                small ? 11 : 13,
                centred: true,
              ),
            ],
            pw.SizedBox(height: 5),
            pw.Divider(thickness: 0.8),
            for (final id in slip.productIds)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: line(
                        slip.lines
                            .firstWhere((l) => l.productId == id)
                            .productName,
                        small ? 8 : 9.5,
                      ),
                    ),
                    pw.SizedBox(width: 6),
                    line(amountOf(id, slip.remainingOf(id)), small ? 8 : 9.5),
                  ],
                ),
              ),
            pw.Divider(thickness: 0.8),
            if (money.isNotEmpty) ...[
              line(money, small ? 9 : 10.5, centred: true),
              pw.SizedBox(height: 4),
            ],
            pw.Center(
              child: pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: slipCodeOf(slip.id),
                width: small ? 58 : 70,
                height: small ? 58 : 70,
              ),
            ),
            pw.SizedBox(height: 3),
            line(
              [
                if (slip.code.isNotEmpty) slip.code,
                if (shop.trim().isNotEmpty) shop.trim(),
              ].join(', '),
              small ? 7 : 8,
              centred: true,
            ),
          ],
        ),
      ),
    );
    return Uint8List.fromList(await pdf.save());
  }

  static Future<void> print(
    NameSlip slip, {
    required String shop,
    required String symbol,
    required String Function(String productId, int many) amountOf,
    required double? total,
    double given = 0,
    double widthMm = 80,
  }) async {
    final bytes = await build(
      slip,
      shop: shop,
      symbol: symbol,
      amountOf: amountOf,
      total: total,
      given: given,
      widthMm: widthMm,
    );
    await Printing.layoutPdf(
      format: ThermalReceiptPdf.pageFormatFor(widthMm),
      name: 'kept-${slip.code.isEmpty ? slip.id : slip.code}',
      onLayout: (_) async => bytes,
    );
  }
}
