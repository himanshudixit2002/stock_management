import 'package:excel/excel.dart';
import 'package:intl/intl.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../utils/gst_helpers.dart';
import '../utils/invoice_tax_split.dart';
import 'excel_service.dart' show ExportResult;
import 'tax_summary_service.dart';

/// Builds CA-ready GSTR-1 and GSTR-3B Excel workbooks from workspace invoices.
class GstExportService {
  GstExportService._();

  static final _dateFmt = DateFormat('dd-MMM-yyyy');
  static final _stampFmt = DateFormat('yyyyMMdd_HHmmss');

  static const Set<InvoiceStatus> _excluded = {
    InvoiceStatus.draft,
    InvoiceStatus.cancelled,
  };

  static bool _inPeriod(InvoiceModel inv, TaxPeriod period) =>
      period.contains(inv.invoiceDate) &&
      !_excluded.contains(inv.status) &&
      !inv.isNonTaxDocument;

  static ExportResult buildGstr1Excel(
    List<InvoiceModel> invoices,
    TaxPeriod period,
    BillingSettings bs,
  ) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    final b2b = excel['B2B'];
    final b2c = excel['B2C'];
    final cdnr = excel['CDNR'];
    final hsn = excel['HSN_Summary'];
    if (defaultSheet != 'B2B' &&
        defaultSheet != 'B2C' &&
        defaultSheet != 'CDNR' &&
        defaultSheet != 'HSN_Summary') {
      excel.delete(defaultSheet);
    }

    _appendRow(b2b, [
      'Customer GSTIN',
      'Customer Name',
      'Invoice Number',
      'Invoice Date',
      'Place of Supply',
      'Reverse Charge',
      'Taxable Value',
      'CGST',
      'SGST',
      'IGST',
      'Invoice Value',
    ]);
    _appendRow(b2c, [
      'Invoice Number',
      'Invoice Date',
      'Customer Name',
      'Place of Supply',
      'Taxable Value',
      'CGST',
      'SGST',
      'IGST',
      'Invoice Value',
    ]);
    _appendRow(cdnr, [
      'Document Type',
      'Note Number',
      'Note Date',
      'Party Name',
      'Party GSTIN',
      'Place of Supply',
      'Taxable Value',
      'CGST',
      'SGST',
      'IGST',
      'Note Value',
    ]);
    _appendRow(hsn, [
      'HSN/SAC',
      'Unit',
      'Total Quantity',
      'Tax Rate %',
      'Taxable Value',
      'CGST',
      'SGST',
      'IGST',
      'Total Value',
    ]);

    final hsnBuckets = <String, _HsnRow>{};

    for (final inv in invoices) {
      if (!_inPeriod(inv, period)) continue;
      final split = taxOf(inv);
      final taxable = _r(inv.taxableTotal);
      final pos = inv.placeOfSupply.isNotEmpty
          ? inv.placeOfSupply
          : bs.businessState;

      if (inv.isSales) {
        final row = [
          inv.invoiceNumber,
          _dateFmt.format(inv.invoiceDate),
          inv.customerName,
          pos,
          taxable,
          split.cgst,
          split.sgst,
          split.igst,
          _r(inv.grandTotal),
        ];
        if (inv.customerGstin.trim().isNotEmpty) {
          _appendRow(b2b, [
            inv.customerGstin.trim().toUpperCase(),
            inv.customerName,
            inv.invoiceNumber,
            _dateFmt.format(inv.invoiceDate),
            pos,
            inv.reverseCharge ? 'Y' : 'N',
            taxable,
            split.cgst,
            split.sgst,
            split.igst,
            _r(inv.grandTotal),
          ]);
        } else {
          _appendRow(b2c, row);
        }
        _accumulateHsn(hsnBuckets, inv);
      } else if (inv.isCreditNote) {
        // Only what customers brought back. A debit note is for goods that went
        // back to a supplier; it lowers the input side of GSTR-3B.
        _appendRow(cdnr, [
          'Credit Note',
          inv.invoiceNumber,
          _dateFmt.format(inv.invoiceDate),
          inv.partyName,
          inv.partyGstin.trim().toUpperCase(),
          pos,
          taxable,
          split.cgst,
          split.sgst,
          split.igst,
          _r(inv.grandTotal),
        ]);
      }
    }

    final sortedKeys = hsnBuckets.keys.toList()..sort();
    for (final k in sortedKeys) {
      final h = hsnBuckets[k]!;
      _appendRow(hsn, [
        h.hsn,
        h.unit,
        h.qty,
        h.rate,
        _r(h.taxable),
        _r(h.cgst),
        _r(h.sgst),
        _r(h.igst),
        _r(h.taxable + h.cgst + h.sgst + h.igst),
      ]);
    }

    final bytes = excel.encode() ?? const <int>[];
    final safeLabel = period.label.replaceAll(RegExp(r'\s+'), '_');
    return ExportResult(
      'GSTR1_${safeLabel}_${_stampFmt.format(DateTime.now())}.xlsx',
      bytes,
    );
  }

  static ExportResult buildGstr3bExcel(
    List<InvoiceModel> invoices,
    TaxPeriod period,
    BillingSettings bs,
  ) {
    final summary = TaxSummaryService.build(invoices, period);
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    final sheet = excel['GSTR3B_Summary'];
    if (defaultSheet != 'GSTR3B_Summary') excel.delete(defaultSheet);

    _appendRow(sheet, ['GSTR-3B Summary', period.label]);
    _appendRow(sheet, ['Business', bs.businessName, 'GSTIN', bs.taxId]);
    _appendRow(sheet, []);
    _appendRow(sheet, [
      'Section',
      'Description',
      'Taxable Value',
      'IGST',
      'CGST',
      'SGST',
      'Total Tax',
    ]);

    double sumCgst(TaxSide s) => s.slabs.fold(0.0, (a, b) => a + b.cgst);
    double sumSgst(TaxSide s) => s.slabs.fold(0.0, (a, b) => a + b.sgst);
    double sumIgst(TaxSide s) => s.slabs.fold(0.0, (a, b) => a + b.igst);

    final outIgst = sumIgst(summary.output) - sumIgst(summary.credits);
    final outCgst = sumCgst(summary.output) - sumCgst(summary.credits);
    final outSgst = sumSgst(summary.output) - sumSgst(summary.credits);
    final inIgst = sumIgst(summary.input) - sumIgst(summary.debits);
    final inCgst = sumCgst(summary.input) - sumCgst(summary.debits);
    final inSgst = sumSgst(summary.input) - sumSgst(summary.debits);

    _appendRow(sheet, [
      '3.1(a)',
      'Outward taxable supplies (net of credit notes)',
      _r(summary.output.taxableValue - summary.credits.taxableValue),
      _r(outIgst),
      _r(outCgst),
      _r(outSgst),
      _r(summary.netOutputTax),
    ]);
    _appendRow(sheet, [
      '4(A)(5)',
      'All other eligible ITC (net of debit notes)',
      _r(summary.input.taxableValue - summary.debits.taxableValue),
      _r(inIgst),
      _r(inCgst),
      _r(inSgst),
      _r(summary.netInputTax),
    ]);
    _appendRow(sheet, [
      '6.1',
      'Net tax payable / (refundable)',
      '',
      _r(outIgst - inIgst),
      _r(outCgst - inCgst),
      _r(outSgst - inSgst),
      _r(summary.netPayable),
    ]);

    final bytes = excel.encode() ?? const <int>[];
    final safeLabel = period.label.replaceAll(RegExp(r'\s+'), '_');
    return ExportResult(
      'GSTR3B_${safeLabel}_${_stampFmt.format(DateTime.now())}.xlsx',
      bytes,
    );
  }

  /// The tax on a bill, by who gets it. An older bill has only its sum.
  static GstSplit taxOf(InvoiceModel inv) {
    if (inv.cgstTotal > 0 || inv.sgstTotal > 0 || inv.igstTotal > 0) {
      return GstSplit(
        cgst: _r(inv.cgstTotal),
        sgst: _r(inv.sgstTotal),
        igst: _r(inv.igstTotal),
        isInterState: inv.isInterState,
      );
    }
    return GstHelpers.splitTax(inv.totalTax, isInterState: inv.isInterState);
  }

  static void _accumulateHsn(Map<String, _HsnRow> buckets, InvoiceModel inv) {
    final preDiscount = inv.items.fold(0.0, (s, i) => s + i.lineTaxable);
    final scale = preDiscount > 0
        ? ((preDiscount - inv.invoiceDiscount).clamp(0.0, preDiscount) /
              preDiscount)
        : 1.0;
    for (final item in inv.items) {
      final code = item.hsnCode.trim().isEmpty
          ? 'UNASSIGNED'
          : item.hsnCode.trim();
      final rate = inv.taxRateOf(item);
      final key = '$code|$rate|${item.unit}';
      final taxable = inv.beforeTax(item, item.lineTaxable) * scale;
      final split = GstHelpers.shareTax(
        taxable * rate / 100,
        isInterState: inv.isInterState,
      );
      final row = buckets.putIfAbsent(
        key,
        () => _HsnRow(hsn: code, unit: item.unit, rate: rate),
      );
      row.qty += item.quantity;
      row.taxable += taxable;
      row.cgst += split.cgst;
      row.sgst += split.sgst;
      row.igst += split.igst;
    }
  }

  static void _appendRow(Sheet sheet, List<Object> values) {
    sheet.appendRow(
      values.map((v) {
        if (v is int) return IntCellValue(v);
        if (v is double) return DoubleCellValue(v);
        return TextCellValue(v.toString());
      }).toList(),
    );
  }

  static double _r(double v) => (v * 100).roundToDouble() / 100;
}

class _HsnRow {
  _HsnRow({required this.hsn, required this.unit, required this.rate});

  final String hsn;
  final String unit;
  final double rate;
  int qty = 0;
  double taxable = 0;
  double cgst = 0;
  double sgst = 0;
  double igst = 0;
}
