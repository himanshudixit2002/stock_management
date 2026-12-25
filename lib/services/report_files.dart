import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../utils/currency.dart';
import '../utils/date_formats.dart';
import 'excel_service.dart' show ExcelService, ExportResult;
import 'shop_report.dart';

/// The reports as files to print, keep or send to an accountant.
///
/// Made from the same [ShopReport] as the screen. The file used to do its own
/// sums, and carried the shop's database id where its name belongs.
class ReportFiles {
  ReportFiles._();

  static pw.Font? _font;

  static Future<pw.Font> _loadFont() async {
    if (_font case final font?) return font;
    try {
      return _font = pw.Font.ttf(
        await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'),
      );
    } catch (_) {
      return _font = pw.Font.helvetica();
    }
  }

  static String _fileName(String shop, ShopReport report, String ending) {
    final name = shop.trim().replaceAll(RegExp(r'[^\w\u0900-\u097f]+'), '_');
    final f = AppDates.isoDay;
    final range = report.range;
    final days = range.from == null
        ? 'all'
        : range.isOneDay
        ? f.format(range.from!)
        : '${f.format(range.from!)}_to_${f.format(range.lastDay)}';
    return '${name.isEmpty ? 'Shop' : name}_report_$days.$ending';
  }

  /// What the first page says, as names and amounts.
  ///
  /// Without [costs] it stops at the sale, for somebody who may not see what
  /// goods cost. Without [expenses] it stops at what the goods earned: the rest
  /// would be a sum with a part missing.
  static List<(String, double, {bool strong})> summary(
    ShopReport r, {
    bool costs = true,
    bool expenses = true,
  }) => [
    ('Sold, tax included', r.sold + r.returned, strong: false),
    if (r.returned > 0) ('Returned', -r.returned, strong: false),
    if (r.withoutBill > 0)
      ('Went out without a bill', r.withoutBill, strong: false),
    ('Tax inside', -(r.sold + r.withoutBill - r.revenue), strong: false),
    ('Sales without tax', r.revenue, strong: true),
    if (costs) ...[
      ('What the goods cost', -r.cost, strong: false),
      ('Earned on goods', r.grossProfit, strong: true),
      if (expenses) ...[
        if (r.damageLoss > 0) ('Damaged stock', -r.damageLoss, strong: false),
        if (r.letGo.abs() > .005) ('Let go', -r.letGo, strong: false),
        if (r.expenses.netCost > 0)
          ('Shop expenses', -r.expenses.netCost, strong: false),
        ('Kept in the end', r.netProfit, strong: true),
      ],
    ],
  ];

  static Future<ExportResult> pdf(
    ShopReport report, {
    required String shop,
    required String symbol,
    bool costs = true,
    bool expenses = true,
  }) async {
    final font = await _loadFont();
    final doc = pw.Document(
      title: '$shop report',
      author: shop,
      theme: pw.ThemeData.withFont(base: font, bold: font),
    );
    String money(num v) => Money.withSymbol(symbol, v);
    const ink = PdfColors.blueGrey900;
    const quiet = PdfColors.blueGrey500;
    const teal = PdfColor.fromInt(0xFF0E7490);

    pw.Widget heading(String text) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 18, bottom: 6),
      child: pw.Text(
        text,
        style: const pw.TextStyle(fontSize: 13, color: teal),
      ),
    );
    pw.Widget table(
      List<String> headers,
      List<List<String>> rows,
    ) => pw.TableHelper.fromTextArray(
      headers: headers,
      data: rows,
      border: const pw.TableBorder(
        horizontalInside: pw.BorderSide(color: PdfColors.blueGrey100),
        bottom: pw.BorderSide(color: PdfColors.blueGrey100),
      ),
      headerStyle: const pw.TextStyle(fontSize: 9, color: quiet),
      cellStyle: const pw.TextStyle(fontSize: 9.5, color: ink),
      cellPadding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      cellAlignments: {
        for (var i = 1; i < headers.length; i++) i: pw.Alignment.centerRight,
      },
      headerAlignments: {
        0: pw.Alignment.centerLeft,
        for (var i = 1; i < headers.length; i++) i: pw.Alignment.centerRight,
      },
      columnWidths: {0: const pw.FlexColumnWidth(3)},
    );
    List<List<String>> rowsOf(List<ReportRow> rows, {int max = 60}) => [
      for (final r in rows.take(max))
        [
          r.name,
          r.amount,
          money(r.sold),
          if (costs) r.costMissing ? '-' : money(r.profit),
        ],
    ];
    List<String> heads(String first) => [
      first,
      'Pieces',
      'Sold',
      if (costs) 'Earned',
    ];

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        header: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(shop, style: const pw.TextStyle(fontSize: 16, color: ink)),
            pw.Text(
              report.range.dates,
              style: const pw.TextStyle(fontSize: 10, color: quiet),
            ),
          ],
        ),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: quiet),
          ),
        ),
        build: (context) => [
          heading('In short'),
          for (final (name, value, :strong) in summary(
            report,
            costs: costs,
            expenses: expenses,
          ))
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 4),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: PdfColors.blueGrey50),
                ),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    name,
                    style: pw.TextStyle(
                      fontSize: strong ? 11.5 : 10,
                      color: strong ? teal : ink,
                    ),
                  ),
                  pw.Text(
                    money(value),
                    style: pw.TextStyle(
                      fontSize: strong ? 11.5 : 10,
                      color: strong ? teal : ink,
                    ),
                  ),
                ],
              ),
            ),
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6),
            child: pw.Text(
              '${report.bills} bills, about ${money(report.averageBill)} each. '
              '${money(report.onCredit)} of them is still to be paid.'
              '${costs && report.profitIsRough ? ' Some buying prices are missing, so the profit is at most this.' : ''}'
              '${costs && !expenses ? ' Shop expenses are not in this.' : ''}',
              style: const pw.TextStyle(fontSize: 9, color: quiet),
            ),
          ),
          if (report.products.isNotEmpty) ...[
            heading('By item'),
            table(heads('Item'), rowsOf(report.products)),
          ],
          if (report.kinds.length > 1) ...[
            heading('By category'),
            table(heads('Category'), rowsOf(report.kinds)),
          ],
          if (report.customers.length > 1) ...[
            heading('By customer'),
            table(heads('Customer'), rowsOf(report.customers, max: 30)),
          ],
        ],
      ),
    );
    return ExportResult(_fileName(shop, report, 'pdf'), await doc.save());
  }

  /// One sheet for each way of looking at it. Amounts are numbers, so they can
  /// be added up in the sheet.
  static ExportResult excel(
    ShopReport report, {
    required String shop,
    bool costs = true,
    bool expenses = true,
  }) {
    final book = Excel.createExcel();
    double two(double v) => (v * 100).roundToDouble() / 100;
    CellValue text(String s) =>
        TextCellValue(ExcelService.neutralizeFormula(s));
    final bold = CellStyle(bold: true);
    void sheet(String name, List<String> headers, List<List<CellValue?>> rows) {
      final s = book[name];
      s.appendRow([for (final h in headers) TextCellValue(h)]);
      for (var i = 0; i < headers.length; i++) {
        s
                .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
                .cellStyle =
            bold;
        s.setColumnWidth(i, i == 0 ? 34 : 14);
      }
      rows.forEach(s.appendRow);
    }

    List<List<CellValue?>> rowsOf(List<ReportRow> rows) => [
      for (final r in rows)
        [
          text(r.name),
          // Figures that can be added up: a kilo is one, 250 g a quarter.
          r.pieces == r.pieces.roundToDouble()
              ? IntCellValue(r.pieces.round())
              : DoubleCellValue(r.pieces),
          DoubleCellValue(two(r.sold)),
          if (costs) r.costMissing ? null : DoubleCellValue(two(r.profit)),
        ],
    ];

    sheet(
      'Summary',
      [shop.isEmpty ? 'Shop' : shop, report.range.dates],
      [
        for (final (name, value, strong: _) in summary(
          report,
          costs: costs,
          expenses: expenses,
        ))
          [text(name), DoubleCellValue(two(value))],
        [text('Bills'), IntCellValue(report.bills)],
        [text('Still to be paid'), DoubleCellValue(two(report.onCredit))],
      ],
    );
    final headers = ['Pieces', 'Sold', if (costs) 'Earned'];
    sheet('Items', ['Item', ...headers], rowsOf(report.products));
    sheet('Categories', ['Category', ...headers], rowsOf(report.kinds));
    sheet('Customers', ['Customer', ...headers], rowsOf(report.customers));
    sheet('Helpers', ['Sold by', ...headers], rowsOf(report.helpers));
    sheet('Bills', ['Bill', ...headers], rowsOf(report.byBill));
    sheet(
      'Days',
      ['When', 'Bills', 'Sold', if (costs) 'Earned'],
      [
        for (final p in report.points)
          [
            text(p.name),
            IntCellValue(p.bills),
            DoubleCellValue(two(report.totalOf(p))),
            if (costs) DoubleCellValue(two(p.profit)),
          ],
      ],
    );
    if (book.sheets.containsKey('Sheet1')) book.delete('Sheet1');
    book.setDefaultSheet('Summary');
    final bytes = book.encode();
    if (bytes == null) throw Exception('Could not make the Excel file');
    return ExportResult(
      _fileName(shop, report, 'xlsx'),
      Uint8List.fromList(bytes),
    );
  }
}
