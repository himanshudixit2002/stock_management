import 'package:flutter/material.dart';
// Already resolved through the pdf package; used here so invoice screens can
// draw a scannable UPI QR without adding another dependency.
// ignore: depend_on_referenced_packages
import 'package:qr/qr.dart';

/// Square UPI QR drawn from [data] (`upi://pay?...`).
class UpiQrView extends StatelessWidget {
  const UpiQrView({super.key, required this.data, this.size = 168});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'UPI payment QR code',
      image: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: CustomPaint(
            size: Size.square(size),
            painter: _UpiQrPainter(data),
          ),
        ),
      ),
    );
  }
}

class _UpiQrPainter extends CustomPainter {
  _UpiQrPainter(this.data);

  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    if (data.trim().isEmpty) return;
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final image = QrImage(qrCode);
    final modules = image.moduleCount;
    if (modules <= 0) return;

    final cell = size.shortestSide / modules;
    final dark = Paint()..color = const Color(0xFF111827);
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
