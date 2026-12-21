import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../utils/gst_helpers.dart';

/// Pure ESC/POS byte encoder for 58mm (2-inch, 32-char) and 80mm (3-inch, 48-char)
/// Bluetooth/USB thermal receipt printers. Zero platform plugins required.
class EscPosReceiptService {
  EscPosReceiptService._();

  static const int width58mm = 32;
  static const int width80mm = 48;

  static final _dateFmt = DateFormat('dd/MM/yyyy HH:mm');

  static Uint8List buildReceipt(
    InvoiceModel invoice,
    BillingSettings bs, {
    int lineWidth = width58mm,
  }) {
    final out = BytesBuilder(copy: false);
    final w = lineWidth < 24 ? width58mm : lineWidth;

    void raw(List<int> bytes) => out.add(bytes);
    void text(String s) => out.add(latin1.encode('${_ascii(s)}\n'));
    void align(int mode) => raw([0x1B, 0x61, mode]); // 0=left, 1=center, 2=right
    void bold(bool on) => raw([0x1B, 0x45, on ? 1 : 0]);
    void hr() => text('-' * w);

    // Initialize printer (ESC @).
    raw([0x1B, 0x40]);

    // Header.
    align(1);
    if (bs.businessName.isNotEmpty) {
      bold(true);
      text(bs.businessName);
      bold(false);
    }
    if (bs.businessAddress.isNotEmpty) text(bs.businessAddress);
    if (bs.businessPhone.isNotEmpty) text('Ph: ${bs.businessPhone}');
    if (bs.taxId.isNotEmpty) text('${bs.taxLabel}IN: ${bs.taxId}');
    hr();

    align(0);
    text('${invoice.typeLabel}: ${invoice.invoiceNumber}');
    text('Date: ${_dateFmt.format(invoice.invoiceDate)}');
    if (invoice.partyName.isNotEmpty) text('Party: ${invoice.partyName}');
    if (invoice.partyGstin.isNotEmpty) text('GSTIN: ${invoice.partyGstin}');
    hr();

    for (final item in invoice.items) {
      text(_truncate(item.productName, w));
      final left = '${item.quantity}x${item.unitPrice.toStringAsFixed(2)}'
          '${item.hsnCode.isNotEmpty ? ' [${item.hsnCode}]' : ''}';
      final right = item.lineTaxable.toStringAsFixed(2);
      text(_twoCol(left, right, w));
    }
    hr();

    text(_twoCol('Subtotal', invoice.subtotal.toStringAsFixed(2), w));
    if (invoice.totalDiscount > 0) {
      text(_twoCol('Discount', '-${invoice.totalDiscount.toStringAsFixed(2)}', w));
    }
    if (invoice.totalTax > 0) {
      final split = (invoice.cgstTotal > 0 || invoice.sgstTotal > 0 || invoice.igstTotal > 0)
          ? GstSplit(
              cgst: invoice.cgstTotal,
              sgst: invoice.sgstTotal,
              igst: invoice.igstTotal,
              isInterState: invoice.isInterState,
            )
          : GstHelpers.splitTax(invoice.totalTax, isInterState: invoice.isInterState);
      if (split.isInterState) {
        text(_twoCol('IGST', split.igst.toStringAsFixed(2), w));
      } else {
        text(_twoCol('CGST', split.cgst.toStringAsFixed(2), w));
        text(_twoCol('SGST', split.sgst.toStringAsFixed(2), w));
      }
    }
    if (invoice.roundOff != 0) {
      text(_twoCol('Round Off', invoice.roundOff.toStringAsFixed(2), w));
    }
    bold(true);
    text(_twoCol('TOTAL', invoice.grandTotal.toStringAsFixed(2), w));
    bold(false);
    if (bs.enablePaymentTracking) {
      text(_twoCol('Paid', invoice.amountPaid.toStringAsFixed(2), w));
      text(_twoCol('Due', invoice.outstanding.toStringAsFixed(2), w));
    }

    // Native ESC/POS QR code for UPI payment when applicable.
    if (bs.upiId.trim().isNotEmpty &&
        invoice.outstanding > 0 &&
        !invoice.isVendorSide &&
        !invoice.isCreditNote &&
        !invoice.isNonTaxDocument) {
      final upi = GstHelpers.buildUpiPaymentUri(
        upiId: bs.upiId,
        payeeName: bs.businessName,
        amount: invoice.outstanding,
        transactionNote: invoice.invoiceNumber,
      );
      hr();
      align(1);
      text('Scan to Pay via UPI');
      _appendQr(out, upi);
    }

    hr();
    align(1);
    text(bs.invoiceFooter.isNotEmpty ? bs.invoiceFooter : 'Thank you!');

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

  static String _twoCol(String left, String right, int width) {
    final maxLeft = width - right.length - 1;
    final l = maxLeft > 0 ? _truncate(left, maxLeft) : '';
    final gap = width - l.length - right.length;
    return '$l${' ' * (gap > 0 ? gap : 1)}$right';
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);

  /// Replaces non-ASCII glyphs (e.g. `₹`) so latin1 encoding never throws.
  static String _ascii(String s) => s
      .replaceAll('₹', 'Rs.')
      .replaceAll('—', '-')
      .replaceAll('–', '-')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');
}
