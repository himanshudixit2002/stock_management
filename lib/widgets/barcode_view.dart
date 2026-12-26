import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/shop_barcode.dart';

/// A barcode a scanner can read, with its digits underneath.
///
/// Black on white in dark mode too, because scanners need it. The page used to
/// draw stripes that had nothing to do with the code.
class BarcodeView extends StatelessWidget {
  const BarcodeView({super.key, required this.code, this.height = 64});

  final String code;
  final double height;

  @override
  Widget build(BuildContext context) {
    final barcode = barcodeFor(code);
    return Semantics(
      label: 'Barcode $code',
      image: true,
      excludeSemantics: true,
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (barcode != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: SizedBox(
                  width: double.infinity,
                  height: height,
                  child: CustomPaint(painter: BarcodePainter(barcode, code)),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              code,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                letterSpacing: 2,
                color: Colors.black,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A link as a code for the camera of a phone, with a line under it that says so.
///
/// White at night too: a camera needs it.
class LinkCode extends StatelessWidget {
  const LinkCode({super.key, required this.link, required this.line});

  final String link;
  final String line;

  @override
  Widget build(BuildContext context) => Align(
    child: Semantics(
      image: true,
      label: 'A code with the link, for the camera of their phone',
      child: Column(
        children: [
          Container(
            width: 178,
            height: 178,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: Border.all(color: AppTheme.dividerC(context)),
            ),
            child: CustomPaint(painter: BarcodePainter(Barcode.qrCode(), link)),
          ),
          const SizedBox(height: 6),
          Text(
            line,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
        ],
      ),
    ),
  );
}

class BarcodePainter extends CustomPainter {
  const BarcodePainter(this.barcode, this.code);

  final Barcode barcode;
  final String code;

  @override
  void paint(Canvas canvas, Size size) {
    final black = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (final part in barcode.make(
      code,
      width: size.width,
      height: size.height,
    )) {
      if (part is BarcodeBar && part.black) {
        canvas.drawRect(
          Rect.fromLTWH(part.left, part.top, part.width, part.height),
          black,
        );
      }
    }
  }

  @override
  bool shouldRepaint(BarcodePainter old) => old.code != code;
}
