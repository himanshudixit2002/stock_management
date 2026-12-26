import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/invoice_model.dart';
import '../models/billing_settings_model.dart';
import '../models/khata_model.dart';
import '../models/purchase_order_model.dart';
import '../models/quotation_model.dart';
import '../utils/whatsapp_share.dart';
import 'excel_service.dart';
import 'file_helper.dart' as file_helper;
import '../utils/bill_foot.dart';
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import '../utils/gst_helpers.dart';
import '../utils/invoice_print_format.dart';
import '../utils/khata.dart';
import '../utils/khata_words.dart';
import '../utils/statement_days.dart';
import '../utils/upi_payment_helper.dart';
import 'thermal_receipt_pdf.dart';
import 'thermal_receipt_text.dart';

class BillingPdfService {
  static final _dateFormat = AppDates.day;

  static pw.Font? _notoSans;

  Future<pw.Font> _loadFont() async {
    if (_notoSans != null) return _notoSans!;
    try {
      final data = await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
      _notoSans = pw.Font.ttf(data);
    } catch (_) {
      _notoSans = pw.Font.helvetica();
    }
    return _notoSans!;
  }

  String _fmt(double v, String symbol) => Money.withSymbol(symbol, v);
  String _signed(double v, String symbol) =>
      v < 0 ? '${Money.minus}${_fmt(-v, symbol)}' : _fmt(v, symbol);

  // ==================== A4 INVOICE PDF ====================

  /// A quotation on the same paper as a bill, with its own name and the day until
  /// which the prices hold. [paper] is what `quotationPaper` made of it.
  Future<ExportResult> generateQuotationPdf(
    QuotationModel quotation,
    InvoiceModel paper,
    BillingSettings bs,
  ) => generateInvoicePdf(paper, bs, quotation: quotation);

  Future<ExportResult> generateInvoicePdf(
    InvoiceModel invoice,
    BillingSettings bs, {
    QuotationModel? quotation,
  }) async {
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final font = await _loadFont();
    final theme = pw.ThemeData.withFont(base: font, bold: font);
    final pdf = pw.Document(theme: theme);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (context) => [
          _buildHeader(invoice, bs, sym, quotation),
          pw.SizedBox(height: 20),
          _buildCustomerBlock(invoice, isOffer: quotation != null),
          pw.SizedBox(height: 16),
          _buildItemsTable(invoice, bs, sym),
          pw.SizedBox(height: 12),
          _buildTotals(invoice, bs, sym),
          if (_hasComplianceDetails(invoice)) ...[
            pw.SizedBox(height: 12),
            _buildComplianceBox(invoice),
          ],
          if (invoice.payments.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            _buildPaymentHistory(invoice, sym),
          ],
          if (_shouldShowBankOrQr(invoice, bs)) ...[
            pw.SizedBox(height: 16),
            _buildBankQrAndSignatory(invoice, bs),
          ] else ...[
            pw.SizedBox(height: 20),
            _buildSignatoryOnly(bs),
          ],
          if (invoice.notes.isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Text(
              'Notes:',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
            ),
            pw.SizedBox(height: 4),
            pw.Text(invoice.notes, style: const pw.TextStyle(fontSize: 9)),
          ],
        ],
        footer: (context) => _buildFooter(bs, context),
      ),
    );

    final bytes = await pdf.save();
    final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    return ExportResult(
      '${quotation == null ? 'invoice' : 'quotation'}'
      '_${invoice.invoiceNumber}_$timestamp.pdf',
      bytes,
    );
  }

  pw.Widget _buildHeader(
    InvoiceModel invoice,
    BillingSettings bs,
    String sym,
    QuotationModel? quotation,
  ) {
    final until = quotation?.validUntil;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (bs.businessName.isNotEmpty)
                pw.Text(
                  bs.businessName,
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              if (bs.businessAddress.isNotEmpty)
                pw.Text(
                  bs.businessAddress,
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
              if (bs.businessPhone.isNotEmpty)
                pw.Text(
                  'Phone: ${bs.businessPhone}',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
              if (bs.businessEmail.isNotEmpty)
                pw.Text(
                  'Email: ${bs.businessEmail}',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
              if (bs.taxId.isNotEmpty)
                pw.Text(
                  '${bs.taxLabel} ID: ${bs.taxId}',
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              if (bs.businessState.isNotEmpty)
                pw.Text(
                  'State: ${GstHelpers.stateLabel(bs.businessState)}',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
            ],
          ),
        ),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(
              quotation != null ? 'QUOTATION' : invoice.typeLabel.toUpperCase(),
              style: pw.TextStyle(
                fontSize: 20,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.teal,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              '# ${invoice.invoiceNumber}',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Date: ${_dateFormat.format(invoice.invoiceDate)}',
              style: const pw.TextStyle(fontSize: 9),
            ),
            if (quotation == null)
              pw.Text(
                'Due: ${_dateFormat.format(invoice.dueDate)}',
                style: const pw.TextStyle(fontSize: 9),
              )
            else if (until != null)
              pw.Text(
                'Good until: ${_dateFormat.format(until)}',
                style: const pw.TextStyle(fontSize: 9),
              ),
            // How an offer stands is for the shop, not for its paper.
            if (quotation == null) pw.SizedBox(height: 6),
            if (quotation == null)
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: pw.BoxDecoration(
                  color: invoice.isPaid
                      ? PdfColors.green100
                      : invoice.isOverdue
                      ? PdfColors.red100
                      : PdfColors.blue100,
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Text(
                  invoice.statusLabel.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: invoice.isPaid
                        ? PdfColors.green800
                        : invoice.isOverdue
                        ? PdfColors.red800
                        : PdfColors.blue800,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  pw.Widget _buildCustomerBlock(InvoiceModel invoice, {bool isOffer = false}) {
    final isVendorSide = invoice.isVendorSide;
    final partyLabel = isVendorSide
        ? 'Bill From:'
        : isOffer
        ? 'For:'
        : 'Bill To:';
    final partyName = invoice.partyName;
    final phone = isVendorSide ? '' : invoice.customerPhone;
    final address = isVendorSide ? '' : invoice.customerAddress;
    final gstin = invoice.partyGstin;

    return pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: PdfColors.grey100,
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            partyLabel,
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.grey600,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            partyName,
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          if (phone.isNotEmpty)
            pw.Text(phone, style: const pw.TextStyle(fontSize: 9)),
          if (address.isNotEmpty)
            pw.Text(address, style: const pw.TextStyle(fontSize: 9)),
          if (gstin.isNotEmpty)
            pw.Text(
              'GSTIN: $gstin',
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            ),
          if (invoice.placeOfSupply.isNotEmpty)
            pw.Text(
              'Place of Supply: ${GstHelpers.stateLabel(invoice.placeOfSupply)}'
              '${invoice.reverseCharge ? '  |  Reverse Charge: Yes' : ''}',
              style: const pw.TextStyle(
                fontSize: 8.5,
                color: PdfColors.grey700,
              ),
            )
          else if (invoice.reverseCharge)
            pw.Text(
              'Reverse Charge: Yes',
              style: const pw.TextStyle(
                fontSize: 8.5,
                color: PdfColors.grey700,
              ),
            ),
        ],
      ),
    );
  }

  pw.Widget _buildItemsTable(
    InvoiceModel invoice,
    BillingSettings bs,
    String sym,
  ) {
    final hasHsn = invoice.items.any((item) => item.hsnCode.trim().isNotEmpty);
    final headers = ['#', 'Item'];
    if (hasHsn) headers.add('HSN');
    headers.addAll(['Qty', 'Price']);
    if (bs.enableDiscounts) headers.add('Disc%');
    if (bs.enableTax) headers.add('${bs.taxLabel}%');
    // "Amount", not "Total", and it carries the pre-tax line value. The column
    // used to print lineTotal (taxable + tax), which ignores the invoice-level
    // discount that the totals block below then applies — so adding the column
    // up gave a customer a different figure from the amount they were charged,
    // with nothing on the page to reconcile the two. Pre-tax line amounts sum
    // to the Subtotal, and the block takes it from there.
    headers.add('Amount');

    final data = <List<String>>[];
    for (var i = 0; i < invoice.items.length; i++) {
      final item = invoice.items[i];
      final row = ['${i + 1}', item.productName];
      if (hasHsn) row.add(item.hsnCode.isNotEmpty ? item.hsnCode : '-');
      row.addAll(['${item.quantity} ${item.unit}', _fmt(item.unitPrice, sym)]);
      if (bs.enableDiscounts) {
        row.add(item.discountPercent > 0 ? item.discountLabel : '-');
      }
      if (bs.enableTax) {
        row.add(item.taxRate > 0 ? '${item.taxRate}%' : '-');
      }
      row.add(_fmt(item.lineTaxable, sym));
      data.add(row);
    }

    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: data,
      headerStyle: pw.TextStyle(
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.teal),
      cellStyle: const pw.TextStyle(fontSize: 9),
      cellHeight: 24,
      cellAlignments: {
        0: pw.Alignment.center,
        headers.length - 1: pw.Alignment.centerRight,
      },
      headerAlignments: {
        0: pw.Alignment.center,
        headers.length - 1: pw.Alignment.centerRight,
      },
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
    );
  }

  pw.Widget _buildTotals(InvoiceModel invoice, BillingSettings bs, String sym) {
    final rows = <pw.Widget>[
      _totalRow('Subtotal', _fmt(invoice.subtotal, sym)),
    ];
    if (bs.enableDiscounts && invoice.totalDiscount > 0) {
      if (invoice.invoiceDiscount > 0 &&
          invoice.totalDiscount > invoice.invoiceDiscount) {
        final lineDiscount = invoice.totalDiscount - invoice.invoiceDiscount;
        rows.add(
          _totalRow(
            'Line Discount',
            '${Money.minus}${_fmt(lineDiscount, sym)}',
          ),
        );
        rows.add(
          _totalRow(
            'Invoice Discount',
            '${Money.minus}${_fmt(invoice.invoiceDiscount, sym)}',
          ),
        );
      } else {
        rows.add(
          _totalRow(
            'Total Discount',
            '${Money.minus}${_fmt(invoice.totalDiscount, sym)}',
          ),
        );
      }
    }
    if (bs.enableTax && invoice.totalTax > 0) {
      if (invoice.igstTotal > 0) {
        rows.add(_totalRow('IGST', _fmt(invoice.igstTotal, sym)));
      } else if (invoice.cgstTotal > 0 || invoice.sgstTotal > 0) {
        rows.add(_totalRow('CGST', _fmt(invoice.cgstTotal, sym)));
        rows.add(_totalRow('SGST', _fmt(invoice.sgstTotal, sym)));
      } else {
        rows.add(_totalRow(bs.taxLabel, _fmt(invoice.totalTax, sym)));
      }
    }
    if (invoice.roundOff.abs() >= 0.005) {
      final sign = invoice.roundOff > 0 ? '+' : '-';
      rows.add(
        _totalRow('Round Off', '$sign ${_fmt(invoice.roundOff.abs(), sym)}'),
      );
    }
    rows.add(pw.Divider(thickness: 0.5));
    rows.add(
      _totalRow(
        'Grand total',
        _fmt(invoice.grandTotal, sym),
        bold: true,
        size: 12,
      ),
    );
    if (invoice.currencyCode.isNotEmpty &&
        invoice.currencyCode != bs.baseCurrencyCode &&
        invoice.exchangeRate > 0 &&
        invoice.exchangeRate != 1.0) {
      rows.add(
        _totalRow(
          'Rate (${invoice.currencyCode} -> ${bs.baseCurrencyCode})',
          invoice.exchangeRate.toStringAsFixed(4),
          size: 8.5,
          color: PdfColors.grey700,
        ),
      );
    }
    if (invoice.isCreditNote) {
      // This paper gives money back or takes it off. It used to say "Amount Due"
      // in red, and asked the customer for what we owe them.
      if (invoice.amountPaid > 0.005) {
        rows.add(_totalRow('Money Given Back', _fmt(invoice.amountPaid, sym)));
      }
    } else if (bs.enablePaymentTracking && !invoice.isNonTaxDocument) {
      rows.add(_totalRow('Amount Paid', _fmt(invoice.amountPaid, sym)));
      for (final (label, amount) in takenOff(invoice)) {
        rows.add(_totalRow(label, _signed(amount, sym)));
      }
      if (invoice.letGoAmount >= 0.005) {
        rows.add(_totalRow('Let go', _fmt(invoice.letGoAmount, sym)));
      }
      rows.add(
        _totalRow(
          'Amount Due',
          _fmt(invoice.outstanding, sym),
          bold: true,
          color: invoice.outstanding > 0
              ? PdfColors.red700
              : PdfColors.green700,
        ),
      );
    }

    for (final (label, amount) in billFoot(invoice)) {
      rows.add(_totalRow(label, _fmt(amount, sym)));
    }

    return pw.Row(
      children: [
        pw.Spacer(),
        pw.SizedBox(width: 220, child: pw.Column(children: rows)),
      ],
    );
  }

  pw.Widget _totalRow(
    String label,
    String value, {
    bool bold = false,
    double size = 10,
    PdfColor? color,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: size,
              fontWeight: bold ? pw.FontWeight.bold : null,
            ),
          ),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: size,
              fontWeight: bold ? pw.FontWeight.bold : null,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildPaymentHistory(InvoiceModel invoice, String sym) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'Payment History',
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        ...invoice.payments.map(
          (p) => pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 2),
            child: pw.Row(
              children: [
                pw.Text(
                  _dateFormat.format(p.date),
                  style: const pw.TextStyle(fontSize: 8),
                ),
                pw.SizedBox(width: 12),
                pw.Text(p.methodLabel, style: const pw.TextStyle(fontSize: 8)),
                pw.SizedBox(width: 12),
                pw.Text(
                  _fmt(p.amount, sym),
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (p.referenceNumber.isNotEmpty) ...[
                  pw.SizedBox(width: 8),
                  pw.Text(
                    'Ref: ${p.referenceNumber}',
                    style: const pw.TextStyle(
                      fontSize: 8,
                      color: PdfColors.grey600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  bool _hasComplianceDetails(InvoiceModel invoice) =>
      invoice.irn.isNotEmpty ||
      invoice.ackNumber.isNotEmpty ||
      invoice.eWayBillNumber.isNotEmpty ||
      invoice.vehicleNumber.isNotEmpty ||
      invoice.transporterName.isNotEmpty;

  pw.Widget _buildComplianceBox(InvoiceModel invoice) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'GST and dispatch details',
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 3),
          if (invoice.irn.isNotEmpty)
            pw.Text(
              'IRN: ${invoice.irn}',
              style: const pw.TextStyle(fontSize: 7.5),
            ),
          if (invoice.ackNumber.isNotEmpty)
            pw.Text(
              'Ack No: ${invoice.ackNumber}'
              '${invoice.ackDate.isNotEmpty ? '  |  Ack Date: ${invoice.ackDate}' : ''}',
              style: const pw.TextStyle(fontSize: 7.5),
            ),
          if (invoice.eWayBillNumber.isNotEmpty)
            pw.Text(
              'E-Way Bill: ${invoice.eWayBillNumber}'
              '${invoice.eWayBillDate.isNotEmpty ? '  |  Date: ${invoice.eWayBillDate}' : ''}',
              style: const pw.TextStyle(fontSize: 7.5),
            ),
          if (invoice.vehicleNumber.isNotEmpty ||
              invoice.transporterName.isNotEmpty)
            pw.Text(
              [
                if (invoice.transporterName.isNotEmpty)
                  'Transporter: ${invoice.transporterName}',
                if (invoice.vehicleNumber.isNotEmpty)
                  'Vehicle: ${invoice.vehicleNumber}',
                if (invoice.distanceKm > 0)
                  'Distance: ${invoice.distanceKm} km',
              ].join('  |  '),
              style: const pw.TextStyle(fontSize: 7.5),
            ),
        ],
      ),
    );
  }

  String _qrDataFor(InvoiceModel invoice, BillingSettings bs) {
    if (invoice.signedQrCode.trim().isNotEmpty) {
      return invoice.signedQrCode.trim();
    }
    return UpiPaymentHelper.payloadForInvoice(invoice: invoice, settings: bs);
  }

  bool _hasBankDetails(BillingSettings bs) =>
      bs.bankName.isNotEmpty ||
      bs.bankAccountNumber.isNotEmpty ||
      bs.bankIfsc.isNotEmpty ||
      bs.upiId.isNotEmpty;

  bool _shouldShowBankOrQr(InvoiceModel invoice, BillingSettings bs) =>
      _hasBankDetails(bs) || _qrDataFor(invoice, bs).isNotEmpty;

  pw.Widget _buildSignatoryOnly(BillingSettings bs) => pw.Align(
    alignment: pw.Alignment.centerRight,
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Text(
          'For ${bs.businessName.isNotEmpty ? bs.businessName : ''}',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 28),
        pw.Container(width: 120, height: 0.5, color: PdfColors.grey500),
        pw.SizedBox(height: 3),
        pw.Text(
          bs.signatoryLabel.isNotEmpty
              ? bs.signatoryLabel
              : 'Authorized Signatory',
          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        ),
      ],
    ),
  );

  pw.Widget _buildBankQrAndSignatory(InvoiceModel invoice, BillingSettings bs) {
    final qrData = _qrDataFor(invoice, bs);
    final qrLabel = invoice.signedQrCode.trim().isNotEmpty
        ? 'E-Invoice QR'
        : 'Scan to Pay (UPI)';

    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        if (qrData.isNotEmpty) ...[
          pw.Column(
            children: [
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: qrData,
                width: 68,
                height: 68,
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                qrLabel,
                style: const pw.TextStyle(
                  fontSize: 7,
                  color: PdfColors.grey700,
                ),
              ),
            ],
          ),
          pw.SizedBox(width: 16),
        ],
        pw.Expanded(
          child: _hasBankDetails(bs)
              ? pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Bank / Payment Details',
                      style: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    if (bs.bankAccountHolder.isNotEmpty)
                      pw.Text(
                        'A/C Holder: ${bs.bankAccountHolder}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    if (bs.bankName.isNotEmpty)
                      pw.Text(
                        'Bank: ${bs.bankName}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    if (bs.bankAccountNumber.isNotEmpty)
                      pw.Text(
                        'A/C No: ${bs.bankAccountNumber}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    if (bs.bankIfsc.isNotEmpty)
                      pw.Text(
                        'IFSC: ${bs.bankIfsc}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    if (bs.upiId.isNotEmpty)
                      pw.Text(
                        'UPI: ${bs.upiId}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                  ],
                )
              : pw.SizedBox.shrink(),
        ),
        pw.SizedBox(width: 12),
        _buildSignatoryOnly(bs),
      ],
    );
  }

  pw.Widget _buildFooter(BillingSettings bs, pw.Context context) {
    return pw.Column(
      children: [
        pw.Divider(thickness: 0.5),
        pw.SizedBox(height: 4),
        if (bs.invoiceFooter.isNotEmpty)
          pw.Text(
            bs.invoiceFooter,
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            textAlign: pw.TextAlign.center,
          ),
        pw.SizedBox(height: 2),
        pw.Text(
          'Page ${context.pageNumber} of ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey400),
        ),
      ],
    );
  }

  // ==================== THERMAL RECEIPT PDF ====================

  Future<ExportResult> generateReceiptPdf(
    InvoiceModel invoice,
    BillingSettings bs, {
    double widthMm = 80.0,
  }) async {
    final bytes = await ThermalReceiptPdf.build(invoice, bs, widthMm: widthMm);
    final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final paper = widthMm <= 58 ? '58mm' : '80mm';
    return ExportResult(
      'receipt_${invoice.invoiceNumber}_${paper}_$timestamp.pdf',
      bytes,
    );
  }

  Future<ExportResult> generateReceiptText(
    InvoiceModel invoice,
    BillingSettings bs, {
    double widthMm = 80.0,
  }) async {
    final columns = ThermalPaper.columnsForWidthMm(widthMm);
    final text = ThermalReceiptText.format(invoice, bs, columns: columns);
    final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final paper = widthMm <= 58 ? '58mm' : '80mm';
    return ExportResult(
      'receipt_${invoice.invoiceNumber}_${paper}_$timestamp.txt',
      utf8.encode(text),
    );
  }

  // ==================== STATEMENT PDF ====================

  /// The rows of a statement: the day, what it was, what was billed, what was
  /// paid, and what was left after it. What was struck through is not on paper.
  @visibleForTesting
  static List<List<String>> statementRows(
    StatementDays days,
    DateTime from,
    KhataWords words,
  ) {
    String money(int paise) =>
        Money.withSymbol(words.symbol, fromPaise(paise.abs()));
    String left(int paise) =>
        paise < 0 ? '${Money.minus}${money(paise)}' : money(paise);
    return [
      if (days.before != 0)
        [
          'Before ${_dateFormat.format(from)}',
          'From before',
          '',
          '',
          left(days.before),
        ],
      for (final line in days.lines)
        if (!line.struck)
          [
            line.isUndated ? '' : _dateFormat.format(line.at),
            [
              words.title(line),
              if (line.kind == KhataLineKind.bill)
                whatWasIn(line.bill!, most: 3),
            ].where((s) => s.isNotEmpty).join(': '),
            if (line.gave > 0) money(line.gave) else '',
            if (line.got > 0) money(line.got) else '',
            left(line.left),
          ],
    ];
  }

  /// The khata of somebody from one day to another, on paper.
  Future<ExportResult> generateStatement({
    required KhataSide side,
    required String name,
    required StatementDays days,
    required DateTime from,
    required DateTime to,
    required BillingSettings bs,
  }) async {
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final words = KhataWords(side, sym);
    final customer = side == KhataSide.customer;
    final font = await _loadFont();
    final theme = pw.ThemeData.withFont(base: font, bold: font);
    final pdf = pw.Document(theme: theme);
    final left = days.left;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (context) => [
          pw.Text(
            customer ? 'Customer statement' : 'Supplier statement',
            style: pw.TextStyle(
              fontSize: 18,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.teal,
            ),
          ),
          pw.SizedBox(height: 8),
          if (bs.businessName.isNotEmpty)
            pw.Text(
              bs.businessName,
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
            ),
          pw.SizedBox(height: 12),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Text(
                  '${customer ? 'Customer' : 'Supplier'}: $name',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.Text(
                '${_dateFormat.format(from)} to ${_dateFormat.format(to)}',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'What', 'Billed', 'Paid', 'Left'],
            data: statementRows(days, from, words),
            columnWidths: const {
              0: pw.FixedColumnWidth(78),
              1: pw.FlexColumnWidth(),
              2: pw.FixedColumnWidth(74),
              3: pw.FixedColumnWidth(74),
              4: pw.FixedColumnWidth(80),
            },
            cellAlignments: const {
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
            },
            headerStyle: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellHeight: 22,
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
          ),
          pw.SizedBox(height: 12),
          pw.Row(
            children: [
              pw.Spacer(),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Text(
                  // Read by the other side too, so not "you hold for them".
                  left > 0
                      ? 'Left to pay: ${_fmt(fromPaise(left), sym)}'
                      : left < 0
                      ? 'Kept for later: ${_fmt(fromPaise(-left), sym)}'
                      : 'Nothing is left to pay',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (customer &&
              left > 0 &&
              UpiPaymentHelper.isValidVpa(bs.upiId)) ...[
            pw.SizedBox(height: 8),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                'UPI: ${bs.upiId.trim()}',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ),
          ],
        ],
        // What the shop writes under its bills is about goods, not about a khata.
        footer: (context) =>
            _buildFooter(bs.copyWith(invoiceFooter: ''), context),
      ),
    );

    final bytes = await pdf.save();
    final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    return ExportResult(
      'statement_${name.replaceAll(RegExp(r'\s+'), '_')}_$timestamp.pdf',
      bytes,
    );
  }

  // ==================== PURCHASE ORDER PDF ====================

  Future<ExportResult> generatePurchaseOrderPdf(
    PurchaseOrderModel order,
    BillingSettings bs,
  ) async {
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final font = await _loadFont();
    final theme = pw.ThemeData.withFont(base: font, bold: font);
    final pdf = pw.Document(theme: theme);
    final number = WhatsAppShare.purchaseOrderNumber(order);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (context) => [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (bs.businessName.isNotEmpty)
                      pw.Text(
                        bs.businessName,
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    if (bs.businessAddress.isNotEmpty)
                      pw.Text(
                        bs.businessAddress,
                        style: const pw.TextStyle(
                          fontSize: 9,
                          color: PdfColors.grey700,
                        ),
                      ),
                    if (bs.businessPhone.isNotEmpty)
                      pw.Text(
                        'Phone: ${bs.businessPhone}',
                        style: const pw.TextStyle(
                          fontSize: 9,
                          color: PdfColors.grey700,
                        ),
                      ),
                    if (bs.taxId.isNotEmpty)
                      pw.Text(
                        '${bs.taxLabel} ID: ${bs.taxId}',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'PURCHASE ORDER',
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(number, style: const pw.TextStyle(fontSize: 11)),
                  pw.Text(
                    'Date: ${_dateFormat.format(order.createdAt)}',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                  pw.Text(
                    'Expected: ${_dateFormat.format(order.expectedDate)}',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'Supplier: ${order.vendorName.isNotEmpty ? order.vendorName : '—'}',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: const ['Item', 'Qty', 'Rate', 'Amount'],
            data: [
              for (final item in order.items)
                [
                  item.productName.isNotEmpty
                      ? item.productName
                      : item.productId,
                  '${item.quantity}',
                  _fmt(item.unitPrice, sym),
                  _fmt(item.quantity * item.unitPrice, sym),
                ],
            ],
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignments: {
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
          ),
          pw.SizedBox(height: 12),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Total: ${_fmt(order.totalAmount, sym)}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
            ),
          ),
          if (order.notes.trim().isNotEmpty) ...[
            pw.SizedBox(height: 16),
            pw.Text(
              'Notes:',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
            ),
            pw.SizedBox(height: 4),
            pw.Text(order.notes, style: const pw.TextStyle(fontSize: 9)),
          ],
        ],
      ),
    );

    final bytes = await pdf.save();
    final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    return ExportResult('purchase_order_${number}_$timestamp.pdf', bytes);
  }

  // ==================== PRINT / SHARE ====================

  Future<void> printInvoice(InvoiceModel invoice, BillingSettings bs) async {
    final result = await generateInvoicePdf(invoice, bs);
    await Printing.layoutPdf(
      onLayout: (_) async => Uint8List.fromList(result.bytes),
    );
  }

  Future<void> shareInvoice(InvoiceModel invoice, BillingSettings bs) async {
    final result = await generateInvoicePdf(invoice, bs);
    await file_helper.saveAndShareFile(result.fileName, result.bytes);
  }

  Future<void> printQuotation(
    QuotationModel quotation,
    InvoiceModel paper,
    BillingSettings bs,
  ) async {
    final result = await generateQuotationPdf(quotation, paper, bs);
    await Printing.layoutPdf(
      onLayout: (_) async => Uint8List.fromList(result.bytes),
    );
  }

  Future<void> shareQuotation(
    QuotationModel quotation,
    InvoiceModel paper,
    BillingSettings bs,
  ) async {
    final result = await generateQuotationPdf(quotation, paper, bs);
    await file_helper.saveAndShareFile(result.fileName, result.bytes);
  }

  Future<void> printReceipt(
    InvoiceModel invoice,
    BillingSettings bs, {
    double widthMm = 80.0,
  }) async {
    final result = await generateReceiptPdf(invoice, bs, widthMm: widthMm);
    await Printing.layoutPdf(
      format: ThermalReceiptPdf.pageFormatFor(widthMm),
      name: result.fileName,
      onLayout: (_) async => Uint8List.fromList(result.bytes),
    );
  }

  Future<void> shareReceipt(
    InvoiceModel invoice,
    BillingSettings bs, {
    double widthMm = 80.0,
  }) async {
    final result = await generateReceiptPdf(invoice, bs, widthMm: widthMm);
    await file_helper.saveAndShareFile(result.fileName, result.bytes);
  }

  Future<void> shareReceiptText(
    InvoiceModel invoice,
    BillingSettings bs, {
    double widthMm = 80.0,
  }) async {
    final result = await generateReceiptText(invoice, bs, widthMm: widthMm);
    await file_helper.saveAndShareFile(result.fileName, result.bytes);
  }

  Future<void> printByFormat(
    InvoiceModel invoice,
    BillingSettings bs,
    InvoicePrintFormat format,
  ) async {
    if (format == InvoicePrintFormat.a4) {
      await printInvoice(invoice, bs);
      return;
    }
    await printReceipt(invoice, bs, widthMm: format.widthMm ?? 80);
  }
}
