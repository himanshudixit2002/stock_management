import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/billing_pdf_service.dart';
import 'package:stock_management/utils/upi_payment_helper.dart';

InvoiceModel _unpaidInvoice() {
  final now = DateTime(2026, 4, 1);
  return InvoiceModel(
    id: 'inv-1',
    invoiceNumber: 'INV-0099',
    customerId: 'c1',
    customerName: 'Asha',
    status: InvoiceStatus.sent,
    items: [
      InvoiceItem(
        productId: 'p1',
        productName: 'Rice 5kg',
        quantity: 1,
        unitPrice: 450,
      ),
    ],
    grandTotal: 450,
    amountDue: 450,
    invoiceDate: now,
    dueDate: now.add(const Duration(days: 7)),
    createdAt: now,
    updatedAt: now,
  );
}

int _indexOf(List<int> bytes, List<int> pattern, int start) {
  for (var i = start; i <= bytes.length - pattern.length; i++) {
    var matched = true;
    for (var j = 0; j < pattern.length; j++) {
      if (bytes[i + j] != pattern[j]) {
        matched = false;
        break;
      }
    }
    if (matched) return i;
  }
  return -1;
}

/// Inflates PDF content streams so QR labels and vector counts can be checked.
String _pdfHaystack(List<int> bytes) {
  final out = StringBuffer(latin1.decode(bytes, allowInvalid: true));
  final stream = 'stream'.codeUnits;
  final endstream = 'endstream'.codeUnits;
  var cursor = 0;
  while (true) {
    final start = _indexOf(bytes, stream, cursor);
    if (start < 0) break;
    var dataStart = start + stream.length;
    if (dataStart < bytes.length && bytes[dataStart] == 13) dataStart++;
    if (dataStart < bytes.length && bytes[dataStart] == 10) dataStart++;
    final end = _indexOf(bytes, endstream, dataStart);
    if (end < 0) break;
    var dataEnd = end;
    if (dataEnd > dataStart && bytes[dataEnd - 1] == 10) dataEnd--;
    if (dataEnd > dataStart && bytes[dataEnd - 1] == 13) dataEnd--;
    try {
      final inflated = zlib.decode(
        Uint8List.fromList(bytes.sublist(dataStart, dataEnd)),
      );
      out.write(latin1.decode(inflated, allowInvalid: true));
    } catch (_) {
      // Font files and already-plain streams are ignored.
    }
    cursor = end + endstream.length;
  }
  return out.toString();
}

int _drawingOps(String haystack) =>
    RegExp(r'\bre\b').allMatches(haystack).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const withUpi = BillingSettings(
    businessName: 'Demo Shop',
    upiId: 'shop@okaxis',
  );
  const withoutUpi = BillingSettings(businessName: 'Demo Shop');

  test(
    'invoice PDF embeds a UPI QR payload when a VPA is configured',
    () async {
      final invoice = _unpaidInvoice();
      final payload = UpiPaymentHelper.payloadForInvoice(
        invoice: invoice,
        settings: withUpi,
      );
      expect(payload, startsWith('upi://pay?'));

      final withQr = await BillingPdfService().generateInvoicePdf(
        invoice,
        withUpi,
      );
      final withoutQr = await BillingPdfService().generateInvoicePdf(
        invoice,
        withoutUpi,
      );
      expect(withQr.bytes, isNotEmpty);
      expect(withoutQr.bytes, isNotEmpty);

      final withHaystack = _pdfHaystack(withQr.bytes);
      final withoutHaystack = _pdfHaystack(withoutQr.bytes);

      // The collect QR is drawn as vector modules, so a UPI invoice produces a
      // denser content stream than the same invoice without a VPA.
      expect(
        _drawingOps(withHaystack),
        greaterThan(_drawingOps(withoutHaystack)),
      );
      expect(withQr.bytes.length, greaterThan(withoutQr.bytes.length));
    },
  );

  test('invoice PDF omits the UPI QR when no VPA is configured', () async {
    final invoice = _unpaidInvoice();
    expect(
      UpiPaymentHelper.payloadForInvoice(
        invoice: invoice,
        settings: withoutUpi,
      ),
      '',
    );

    final pdf = await BillingPdfService().generateInvoicePdf(
      invoice,
      withoutUpi,
    );
    expect(pdf.bytes, isNotEmpty);
    expect(_pdfHaystack(pdf.bytes), isNot(contains('upi://pay?')));
  });

  test(
    'paid invoices do not carry a collect QR even when UPI is set',
    () async {
      final paid = _unpaidInvoice().copyWith(
        status: InvoiceStatus.paid,
        amountPaid: 450,
        amountDue: 0,
      );
      expect(
        UpiPaymentHelper.payloadForInvoice(invoice: paid, settings: withUpi),
        '',
      );

      final paidPdf = await BillingPdfService().generateInvoicePdf(
        paid,
        withUpi,
      );
      final unpaidPdf = await BillingPdfService().generateInvoicePdf(
        _unpaidInvoice(),
        withUpi,
      );
      expect(
        _drawingOps(_pdfHaystack(unpaidPdf.bytes)),
        greaterThan(_drawingOps(_pdfHaystack(paidPdf.bytes))),
      );
    },
  );

  test(
    'thermal receipt PDF embeds a UPI QR when a VPA is configured',
    () async {
      final invoice = _unpaidInvoice();
      final withQr = await BillingPdfService().generateReceiptPdf(
        invoice,
        withUpi,
        widthMm: 58,
      );
      final withoutQr = await BillingPdfService().generateReceiptPdf(
        invoice,
        withoutUpi,
        widthMm: 58,
      );
      expect(withQr.bytes, isNotEmpty);
      expect(withoutQr.bytes, isNotEmpty);
      expect(
        _drawingOps(_pdfHaystack(withQr.bytes)),
        greaterThan(_drawingOps(_pdfHaystack(withoutQr.bytes))),
      );
      expect(withQr.bytes.length, greaterThan(withoutQr.bytes.length));
    },
  );

  test(
    'paid thermal receipts omit the collect QR even when UPI is set',
    () async {
      final paid = _unpaidInvoice().copyWith(
        status: InvoiceStatus.paid,
        amountPaid: 450,
        amountDue: 0,
      );
      final paidPdf = await BillingPdfService().generateReceiptPdf(
        paid,
        withUpi,
        widthMm: 80,
      );
      final unpaidPdf = await BillingPdfService().generateReceiptPdf(
        _unpaidInvoice(),
        withUpi,
        widthMm: 80,
      );
      expect(
        _drawingOps(_pdfHaystack(unpaidPdf.bytes)),
        greaterThan(_drawingOps(_pdfHaystack(paidPdf.bytes))),
      );
    },
  );
}
