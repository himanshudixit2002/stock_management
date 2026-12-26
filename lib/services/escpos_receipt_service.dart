import 'dart:convert';
import 'dart:typed_data';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../utils/currency.dart';
import '../utils/upi_payment_helper.dart';
import 'thermal_receipt_text.dart';

/// Pure ESC/POS byte encoder for 58mm (2-inch, 32-char) and 80mm (3-inch, 48-char)
/// Bluetooth/USB thermal receipt printers. Zero platform plugins required.
class EscPosReceiptService {
  EscPosReceiptService._();

  static const int width58mm = ThermalPaper.columns58mm;
  static const int width80mm = ThermalPaper.columns80mm;

  /// Plain-text receipt using the same 32/48 column layout as the printer.
  static String buildPlainText(
    InvoiceModel invoice,
    BillingSettings bs, {
    int lineWidth = width58mm,
  }) {
    return ThermalReceiptText.format(invoice, bs, columns: lineWidth);
  }

  static Uint8List buildReceipt(
    InvoiceModel invoice,
    BillingSettings bs, {
    int lineWidth = width58mm,
  }) {
    final out = BytesBuilder(copy: false);
    final w = lineWidth < 24 ? width58mm : lineWidth;
    final plain = ThermalReceiptText.format(invoice, bs, columns: w);

    void raw(List<int> bytes) => out.add(bytes);
    void text(String s) => out.add(latin1.encode('${_ascii(s)}\n'));
    void align(int mode) =>
        raw([0x1B, 0x61, mode]); // 0=left, 1=center, 2=right
    void bold(bool on) => raw([0x1B, 0x45, on ? 0x01 : 0x00]);

    // Initialize printer (ESC @).
    raw([0x1B, 0x40]);
    align(0);

    final businessHeader = bs.businessName.trim();
    for (final line in plain.split('\n')) {
      if (line.isEmpty) continue;
      final isHeader =
          businessHeader.isNotEmpty && line.trim() == businessHeader;
      final isTotal = line.startsWith('TOTAL ');
      if (isHeader || isTotal) {
        bold(true);
        text(line);
        bold(false);
      } else {
        text(line);
      }
    }

    // Native ESC/POS QR code for UPI payment when applicable.
    final upi = UpiPaymentHelper.payloadForInvoice(
      invoice: invoice,
      settings: bs,
    );
    if (upi.isNotEmpty) {
      text('-' * w);
      align(1);
      text('Scan to pay by UPI');
      _appendQr(out, upi);
      align(0);
    }

    // Feed 4 lines and partial cut (GS V 66 0).
    raw([0x0A, 0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x42, 0x00]);
    return out.toBytes();
  }

  static void _appendQr(BytesBuilder out, String data) {
    final payload = utf8.encode(data);
    final len = payload.length + 3;
    final pL = len & 0xFF;
    final pH = (len >> 8) & 0xFF;
    // Select QR model 2, module size 5, error correction M, store, print.
    out.add([0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00]);
    out.add([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x05]);
    out.add([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31]);
    out.add([0x1D, 0x28, 0x6B, pL, pH, 0x31, 0x50, 0x30]);
    out.add(payload);
    out.add([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]);
    out.add([0x0A]);
  }

  /// Replaces non-ASCII glyphs (e.g. `₹`) so latin1 encoding never throws.
  static String _ascii(String s) => s
      .replaceAll('₹', 'Rs.')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll(Money.minus, '-')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
}
