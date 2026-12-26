import 'package:flutter/material.dart';
// Already resolved through the pdf package; used here so invoice screens can
// draw a scannable UPI QR without adding another dependency.
// ignore: depend_on_referenced_packages
import 'package:qr/qr.dart';

import '../config/theme.dart';

/// Square UPI QR drawn from [data] (`upi://pay?...`).
class UpiQrView extends StatelessWidget {
  const UpiQrView({super.key, required this.data, this.size = 168});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    QrImage? image;
    if (data.trim().isNotEmpty) {
      try {
        final qrCode = QrCode.fromData(
          data: data,
          errorCorrectLevel: QrErrorCorrectLevel.M,
        );
        image = QrImage(qrCode);
      } on InputTooLongException {
        image = null;
      } catch (_) {
        image = null;
      }
    }

    return Semantics(
      label: image == null
          ? 'UPI QR code not available'
          : 'UPI payment QR code',
      image: image != null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: image == null
              ? SizedBox.square(
                  dimension: size,
                  child: const Center(
                    child: Text(
                      'No QR for this payment link. Use the UPI ID below.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
                    ),
                  ),
                )
              : CustomPaint(
                  size: Size.square(size),
                  painter: _UpiQrPainter(image, data),
                ),
        ),
      ),
    );
  }
}

class _UpiQrPainter extends CustomPainter {
  _UpiQrPainter(this.image, this.data);

  final QrImage image;
  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final modules = image.moduleCount;
    if (modules <= 0) return;

    final cell = size.shortestSide / modules;
    // Smoothed edges left a pale seam between neighbouring squares.
    final dark = Paint()
      ..color = const Color(0xFF111827)
      ..isAntiAlias = false;
    final light = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, light);

    for (var row = 0; row < modules; row++) {
      for (var col = 0; col < modules; col++) {
        if (!image.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTWH(col * cell, row * cell, cell, cell),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _UpiQrPainter oldDelegate) =>
      oldDelegate.data != data;
}
