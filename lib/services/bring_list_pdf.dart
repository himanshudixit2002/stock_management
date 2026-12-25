import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../utils/bring_words.dart';
import '../utils/date_formats.dart';
import '../utils/racks.dart';
import 'thermal_receipt_pdf.dart';

/// The list of what to bring, on the receipt printer: with a box to tick beside
/// each, for whoever walks to the godown with it.
class BringListPdf {
  BringListPdf._();

  static Future<Uint8List> build({
    required String from,
    required String to,
    required List<ToFetch> goods,
    required DateTime day,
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
    final size = small ? 8.5 : 10.0;
    pdf.addPage(
      pw.Page(
        pageFormat: ThermalReceiptPdf.pageFormatFor(widthMm),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            line('Bring from $from', small ? 13 : 16, centred: true),
            line(
              'to $to, ${AppDates.shortDay.format(day)}',
              small ? 9 : 10.5,
              centred: true,
            ),
            pw.SizedBox(height: 4),
            pw.Divider(thickness: .8),
            for (final one in asOneWalks(goods, from))
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 3),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Container(
                      width: size,
                      height: size,
                      margin: const pw.EdgeInsets.only(top: 1, right: 6),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(width: .9),
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          line(one.product.name, size),
                          if (one.product.rackAt(from) case final rack
                              when rack.isNotEmpty)
                            line(rackSaid(rack), size - 1.5),
                        ],
                      ),
                    ),
                    pw.SizedBox(width: 6),
                    line(amountIn(one), size),
                  ],
                ),
              ),
            pw.Divider(thickness: .8),
            line(
              goods.length == 1 ? '1 thing' : '${goods.length} things',
              size - 1,
              centred: true,
            ),
          ],
        ),
      ),
    );
    return Uint8List.fromList(await pdf.save());
  }

  static Future<void> print({
    required String from,
    required String to,
    required List<ToFetch> goods,
    required DateTime day,
    double widthMm = 80,
  }) async {
    final bytes = await build(
      from: from,
      to: to,
      goods: goods,
      day: day,
      widthMm: widthMm,
    );
    await Printing.layoutPdf(
      format: ThermalReceiptPdf.pageFormatFor(widthMm),
      name: 'bring-${AppDates.isoDay.format(day)}',
      onLayout: (_) async => bytes,
    );
  }
}
