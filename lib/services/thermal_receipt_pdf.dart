import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../utils/bill_foot.dart';
import '../utils/currency.dart';
import '../utils/gst_helpers.dart';
import '../utils/upi_payment_helper.dart';
import 'thermal_receipt_text.dart';

/// Compact 58mm / 80mm roll layout used by counter billing print and share.
class ThermalReceiptPdf {
  ThermalReceiptPdf._();

  static final _dateTimeFmt = DateFormat('dd MMM yyyy, HH:mm');
  static pw.Font? _font;

  static PdfPageFormat pageFormatFor(double widthMm) {
    final width = widthMm <= 58 ? 58.0 : 80.0;
    return PdfPageFormat(
      width * PdfPageFormat.mm,
      double.infinity,
      marginAll: width <= 58 ? 4 : 6,
    );
  }

  static Future<pw.Font> loadFont() async {
    if (_font != null) return _font!;
    try {
      final data = await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
      _font = pw.Font.ttf(data);
    } catch (_) {
      _font = pw.Font.helvetica();
    }
    return _font!;
  }

  static Future<List<int>> build(
    InvoiceModel invoice,
    BillingSettings bs, {
    double widthMm = 80,
  }) async {
    final paperWidth = widthMm <= 58 ? 58.0 : 80.0;
    final compact = paperWidth <= 58;
    final font = await loadFont();
    final theme = pw.ThemeData.withFont(base: font, bold: font);
    final pdf = pw.Document(theme: theme);
    final format = pageFormatFor(paperWidth);
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final titleSize = compact ? 10.0 : 12.0;
    final bodySize = compact ? 7.0 : 8.0;
    final smallSize = compact ? 6.5 : 7.0;
    final totalSize = compact ? 10.0 : 11.0;
    final qrData = _qrDataFor(invoice, bs);
    final qrSize = compact ? 52.0 : 60.0;

    pdf.addPage(
      pw.Page(
        pageFormat: format,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            if (bs.businessName.trim().isNotEmpty)
              pw.Text(
                bs.businessName.trim(),
                style: pw.TextStyle(
                  fontSize: titleSize,
                  fontWeight: pw.FontWeight.bold,
                ),
                textAlign: pw.TextAlign.center,
              ),
            if (bs.businessAddress.trim().isNotEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 1),
                child: pw.Text(
                  bs.businessAddress.trim(),
                  style: pw.TextStyle(fontSize: smallSize),
                  textAlign: pw.TextAlign.center,
                ),
              ),
            if (bs.businessPhone.trim().isNotEmpty)
              pw.Text(
                'Ph: ${bs.businessPhone.trim()}',
                style: pw.TextStyle(fontSize: smallSize),
                textAlign: pw.TextAlign.center,
              ),
            if (bs.taxId.trim().isNotEmpty)
              pw.Text(
                '${_taxIdLabel(bs)}: ${bs.taxId.trim()}',
                style: pw.TextStyle(fontSize: smallSize),
                textAlign: pw.TextAlign.center,
              ),
            pw.SizedBox(height: 4),
            pw.Divider(thickness: 0.6),
            if (invoice.isCancelled || invoice.isDraft)
              pw.Text(
                invoice.isCancelled ? 'CANCELLED' : 'DRAFT',
                style: pw.TextStyle(
                  fontSize: bodySize,
                  fontWeight: pw.FontWeight.bold,
                ),
                textAlign: pw.TextAlign.center,
              ),
            pw.Text(
              '${invoice.typeLabel}: ${invoice.invoiceNumber}',
              style: pw.TextStyle(
                fontSize: bodySize,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            if (invoice.hasTemporaryNumber)
              pw.Text(
                ThermalReceiptText.temporaryNumberNote,
                style: pw.TextStyle(fontSize: smallSize),
              ),
            pw.Text(
              _dateTimeFmt.format(invoice.invoiceDate),
              style: pw.TextStyle(fontSize: smallSize),
            ),
            if (invoice.partyName.trim().isNotEmpty)
              pw.Text(
                '${invoice.isVendorSide ? 'Supplier' : 'Customer'}: ${invoice.partyName.trim()}',
                style: pw.TextStyle(fontSize: bodySize),
              ),
            if (invoice.partyGstin.trim().isNotEmpty)
              pw.Text(
                'GSTIN: ${invoice.partyGstin.trim()}',
                style: pw.TextStyle(fontSize: smallSize),
              ),
            pw.SizedBox(height: 3),
            pw.Divider(thickness: 0.6),
            if (invoice.items.isEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 3),
                child: pw.Text(
                  'No items',
                  style: pw.TextStyle(fontSize: bodySize),
                ),
              )
            else
              ...invoice.items.map(
                (item) => _itemBlock(
                  item,
                  amount: invoice.amountOf(item),
                  taxIncluded: invoice.taxInclusive,
                  sym: sym,
                  bodySize: bodySize,
                  smallSize: smallSize,
                ),
              ),
            pw.Divider(thickness: 0.6),
            _amountRow('Subtotal', _fmt(invoice.subtotal, sym), bodySize),
            if (invoice.totalDiscount > 0)
              _amountRow(
                'Discount',
                '${Money.minus}${_fmt(invoice.totalDiscount, sym)}',
                bodySize,
              ),
            ..._taxRows(invoice, bs, sym, bodySize),
            if (invoice.roundOff.abs() >= 0.005)
              _amountRow(
                'Round Off',
                '${invoice.roundOff > 0 ? '+' : '-'} ${_fmt(invoice.roundOff.abs(), sym)}',
                bodySize,
              ),
            pw.Divider(thickness: 1),
            _amountRow(
              'TOTAL',
              _fmt(invoice.grandTotal, sym),
              totalSize,
              bold: true,
            ),
            if (ThermalReceiptText.paymentModeLabel(invoice).isNotEmpty)
              _amountRow(
                'Payment',
                ThermalReceiptText.paymentModeLabel(invoice),
                bodySize,
              ),
            for (final (label, amount) in ThermalReceiptText.paymentDetails(
              invoice,
            ))
              _amountRow(label, _fmt(amount, sym), bodySize),
            if (invoice.isCreditNote) ...[
              if (invoice.amountPaid > 0.005)
                _amountRow(
                  'Given back',
                  _fmt(invoice.amountPaid, sym),
                  bodySize,
                ),
            ] else if (bs.enablePaymentTracking) ...[
              _amountRow('Paid', _fmt(invoice.amountPaid, sym), bodySize),
              for (final (label, amount) in takenOff(invoice))
                _amountRow(
                  label,
                  amount < 0
                      ? '${Money.minus}${_fmt(-amount, sym)}'
                      : _fmt(amount, sym),
                  bodySize,
                ),
              if (invoice.letGoAmount >= 0.005)
                _amountRow('Let go', _fmt(invoice.letGoAmount, sym), bodySize),
              if (invoice.outstanding > 0.01)
                _amountRow(
                  'Due',
                  _fmt(invoice.outstanding, sym),
                  bodySize,
                  bold: true,
                ),
            ],
            if (invoice.collectedBy.isNotEmpty)
              _amountRow('Taken by', invoice.collectedBy, bodySize),
            for (final (i, (label, amount)) in billFoot(invoice).indexed) ...[
              if (i == 0) pw.Divider(height: 6, thickness: .4),
              _amountRow(
                label,
                _fmt(amount, sym),
                bodySize,
                bold: i == billFoot(invoice).length - 1,
              ),
            ],
            if (qrData.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Center(
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: qrData,
                  width: qrSize,
                  height: qrSize,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                invoice.signedQrCode.trim().isNotEmpty
                    ? 'E-Invoice QR'
                    : 'Scan to Pay (UPI)',
                style: pw.TextStyle(fontSize: smallSize),
                textAlign: pw.TextAlign.center,
              ),
              if (invoice.signedQrCode.trim().isEmpty &&
                  bs.upiId.trim().isNotEmpty)
                pw.Text(
                  bs.upiId.trim(),
                  style: pw.TextStyle(fontSize: smallSize),
                  textAlign: pw.TextAlign.center,
                ),
            ],
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 0.6),
            if (bs.invoiceFooter.trim().isNotEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 4),
                child: pw.Text(
                  bs.invoiceFooter.trim(),
                  style: pw.TextStyle(fontSize: smallSize),
                  textAlign: pw.TextAlign.center,
                ),
              ),
            pw.SizedBox(height: 3),
            pw.Text(
              'Thank you!',
              style: pw.TextStyle(
                fontSize: bodySize + 1,
                fontWeight: pw.FontWeight.bold,
              ),
              textAlign: pw.TextAlign.center,
            ),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  static pw.Widget _itemBlock(
    InvoiceItem item, {
    required double amount,
    required bool taxIncluded,
    required String sym,
    required double bodySize,
    required double smallSize,
  }) {
    final name = item.productName.trim().isEmpty
        ? 'Item'
        : item.productName.trim();
    final adjustments = <String>[
      if (item.discountPercent > 0)
        '-${item.discountPercent == item.discountPercent.roundToDouble() ? item.discountPercent.round() : item.discountPercent.toStringAsFixed(1)}%',
      if (item.taxRate > 0)
        '${taxIncluded ? 'incl. ' : '+'}${item.taxRate == item.taxRate.roundToDouble() ? item.taxRate.round() : item.taxRate.toStringAsFixed(1)}%',
    ];
    final meta =
        adjustments.isNotEmpty &&
            (taxIncluded || (amount - item.lineSubtotal).abs() > 0.005)
        ? ' (${adjustments.join(', ')})'
        : '';
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Text(
            name,
            style: pw.TextStyle(
              fontSize: bodySize,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (item.hsnCode.trim().isNotEmpty)
            pw.Text(
              'HSN: ${item.hsnCode.trim()}',
              style: pw.TextStyle(fontSize: smallSize),
            ),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Text(
                  '${item.quantity} x ${_fmt(item.unitPrice, sym)}$meta',
                  style: pw.TextStyle(fontSize: smallSize),
                ),
              ),
              pw.SizedBox(width: 6),
              pw.Text(
                _fmt(amount, sym),
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  fontSize: bodySize,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static List<pw.Widget> _taxRows(
    InvoiceModel invoice,
    BillingSettings bs,
    String sym,
    double fontSize,
  ) {
    if (invoice.totalTax <= 0) return const [];
    if (invoice.igstTotal > 0) {
      return [_amountRow('IGST', _fmt(invoice.igstTotal, sym), fontSize)];
    }
    if (invoice.cgstTotal > 0 || invoice.sgstTotal > 0) {
      return [
        _amountRow('CGST', _fmt(invoice.cgstTotal, sym), fontSize),
        _amountRow('SGST', _fmt(invoice.sgstTotal, sym), fontSize),
      ];
    }
    final split = GstHelpers.splitTax(
      invoice.totalTax,
      isInterState: invoice.isInterState,
    );
    if (split.isInterState) {
      return [_amountRow('IGST', _fmt(split.igst, sym), fontSize)];
    }
    if (split.cgst > 0 || split.sgst > 0) {
      return [
        _amountRow('CGST', _fmt(split.cgst, sym), fontSize),
        _amountRow('SGST', _fmt(split.sgst, sym), fontSize),
      ];
    }
    final label = bs.taxLabel.trim().isEmpty ? 'Tax' : bs.taxLabel;
    return [_amountRow(label, _fmt(invoice.totalTax, sym), fontSize)];
  }

  static pw.Widget _amountRow(
    String label,
    String value,
    double fontSize, {
    bool bold = false,
  }) {
    final style = pw.TextStyle(
      fontSize: fontSize,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 0.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(child: pw.Text(label, style: style)),
          pw.SizedBox(width: 6),
          pw.Text(value, style: style, textAlign: pw.TextAlign.right),
        ],
      ),
    );
  }

  static String _qrDataFor(InvoiceModel invoice, BillingSettings bs) {
    if (invoice.signedQrCode.trim().isNotEmpty) {
      return invoice.signedQrCode.trim();
    }
    return UpiPaymentHelper.payloadForInvoice(invoice: invoice, settings: bs);
  }

  static String _fmt(double value, String symbol) =>
      Money.withSymbol(symbol, value);

  static String _taxIdLabel(BillingSettings bs) {
    final label = bs.taxLabel.trim();
    if (label.isEmpty || label.toUpperCase() == 'GST') return 'GSTIN';
    return label;
  }
}
