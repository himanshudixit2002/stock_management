import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;

import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../services/label_pdf_service.dart';
import '../../utils/shop_barcode.dart';
import '../../widgets/barcode_view.dart';

/// One label as it comes out of the printer: the same words in the same sizes,
/// only bigger. Before, one found out on paper.
///
/// Follows `LabelPdfService._buildLabel`. White at night too, because paper is.
class LabelPicture extends StatelessWidget {
  const LabelPicture({super.key, required this.product, required this.options});

  final ProductModel product;
  final LabelOptions options;

  static Size _onPaper(LabelLayout layout) {
    final page = layout.pageFormat;
    double part(double whole, int count) =>
        (whole / PdfPageFormat.mm -
            2 * layout.marginMm -
            layout.gutterMm * (count - 1)) /
        count;
    return Size(
      part(page.width, layout.columns),
      part(page.height, layout.rows),
    );
  }

  Barcode? _bars(String code) => switch (options.symbology) {
    LabelSymbology.none => null,
    LabelSymbology.qr => Barcode.qrCode(),
    // Not every code can be bars; the printer falls back in the same way.
    _ => barcodeFor(code),
  };

  @override
  Widget build(BuildContext context) {
    final paper = _onPaper(options.layout);
    final code = LabelPdfService.codeFor(product, options.symbology);
    final bars = code == null ? null : _bars(code);
    return Semantics(
      label: 'How a label of ${product.name} looks',
      image: true,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth.clamp(0.0, 300.0);
          final height = width * paper.height / paper.width;
          // A point of the printer on this picture.
          final pt = width / (paper.width * PdfPageFormat.mm);
          Widget words(
            String text,
            double size, {
            int lines = 1,
            bool strong = false,
          }) => Text(
            text,
            maxLines: lines,
            overflow: TextOverflow.clip,
            textAlign: TextAlign.center,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: size * pt,
              height: 1.25,
              fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
              color: Colors.black,
            ),
          );
          return Align(
            child: Container(
              width: width,
              height: height,
              clipBehavior: Clip.hardEdge,
              padding: EdgeInsets.all(4 * pt),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AppTheme.dividerStrongC(context)),
                borderRadius: BorderRadius.circular(2 * pt),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (options.showCompanyName && options.companyName.isNotEmpty)
                    words(options.companyName, 5),
                  words(product.name, 7, lines: 2, strong: true),
                  if (options.showSize && product.size.isNotEmpty)
                    words(product.size, 5.5),
                  if (code != null) ...[
                    SizedBox(height: 2 * pt),
                    Expanded(
                      child: bars == null
                          ? const SizedBox.shrink()
                          : options.symbology == LabelSymbology.qr
                          ? AspectRatio(
                              aspectRatio: 1,
                              child: _painted(bars, code),
                            )
                          : SizedBox(
                              width: double.infinity,
                              child: _painted(bars, code),
                            ),
                    ),
                    if (options.showSku) words(code, 5),
                  ],
                  if (options.showPrice)
                    words(
                      LabelPdfService.priceFor(product, options),
                      8,
                      strong: true,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _painted(Barcode bars, String code) => CustomPaint(
    // The painter draws again only for another code, not for another kind.
    key: ValueKey('${options.symbology} $code'),
    painter: BarcodePainter(bars, code),
  );
}
