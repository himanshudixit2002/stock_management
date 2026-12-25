import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/gst_compliance_service.dart';
import 'package:stock_management/services/gst_export_service.dart';
import 'package:stock_management/services/tally_export_service.dart';
import 'package:stock_management/services/tax_summary_service.dart';
import 'package:stock_management/utils/invoice_totals.dart';

/// The filing exports, for a bill whose prices already include tax.
///
/// 118 at 18%, 105 at 5% and 50 at 0% is 273 to the customer: 250 of value and
/// 23 of tax. Every export has to say so.
void main() {
  final date = DateTime(2026, 4, 10);
  final period = TaxPeriod.month(date);
  const bs = BillingSettings(
    businessName: 'Apex & Co',
    taxId: '27AAPFU0939F1ZV',
    businessState: '27',
  );

  InvoiceModel inclusiveBill({
    double billDiscountPercent = 0,
    List<InvoiceItem>? items,
  }) {
    final lines =
        items ??
        [
          InvoiceItem(
            productId: 'p18',
            productName: 'Kettle',
            hsnCode: '8516',
            quantity: 1,
            unitPrice: 118,
            taxRate: 18,
          ),
          InvoiceItem(
            productId: 'p5',
            productName: 'Soap',
            hsnCode: '3401',
            quantity: 1,
            unitPrice: 105,
            taxRate: 5,
          ),
          InvoiceItem(
            productId: 'p0',
            productName: 'Paneer',
            hsnCode: '0406',
            quantity: 1,
            unitPrice: 50,
          ),
        ];
    final totals = calculateInvoiceTotals(
      lines: [
        for (final i in lines)
          InvoiceTotalsLineInput(
            quantity: i.quantity,
            unitPrice: i.unitPrice,
            lineDiscountPercent: i.discountPercent,
            lineTaxRate: i.taxRate,
          ),
      ],
      invoiceDiscountPercent: billDiscountPercent,
      taxInclusive: true,
    );
    return InvoiceModel(
      id: 'inv1',
      invoiceNumber: 'INV-0001',
      customerId: 'c1',
      customerName: 'Buyer',
      customerGstin: '27BBBBB1111B1Z2',
      placeOfSupply: '27',
      status: InvoiceStatus.sent,
      items: lines,
      subtotal: totals.subtotal,
      totalDiscount: totals.totalDiscount,
      invoiceDiscount: totals.invoiceDiscount,
      totalTax: totals.totalTax,
      grandTotal: totals.grandTotal,
      taxInclusive: true,
      invoiceDate: date,
      dueDate: date,
      createdAt: date,
      updatedAt: date,
    );
  }

  /// Data rows of [sheet], with numbers as doubles and the rest as text.
  List<List<Object>> rowsOf(List<int> bytes, String sheet) => [
    for (final row in Excel.decodeBytes(bytes).tables[sheet]!.rows)
      [
        for (final cell in row)
          double.tryParse('${cell?.value ?? ''}') ?? '${cell?.value ?? ''}',
      ],
  ];

  double sum(Iterable<num> values) => values.fold(0.0, (a, b) => a + b);

  test('GSTR-1 lists the value before tax', () {
    final gstr1 = GstExportService.buildGstr1Excel(
      [inclusiveBill()],
      period,
      bs,
    );

    final b2b = rowsOf(gstr1.bytes, 'B2B')[1];
    expect(b2b.sublist(6), [250, 11.5, 11.5, 0, 273]);
  });

  test('GSTR-1 HSN rows add up to the bill', () {
    final bill = inclusiveBill(billDiscountPercent: 10);
    final gstr1 = GstExportService.buildGstr1Excel([bill], period, bs);

    final hsn = {
      for (final row in rowsOf(gstr1.bytes, 'HSN_Summary').skip(1))
        row[3] as double: row.sublist(4).cast<double>(),
    };
    expect(hsn[18]!.first, 90);
    expect(hsn[5]!.first, 90);
    expect(hsn[0]!.first, 45);
    expect(
      sum(hsn.values.map((r) => r[1] + r[2])),
      closeTo(bill.totalTax, .01),
    );
    expect(sum(hsn.values.map((r) => r.last)), closeTo(bill.grandTotal, .01));
  });

  test('GSTR-1 has the notes for customers, none for suppliers', () {
    InvoiceModel note(InvoiceType type, String number) =>
        inclusiveBill().copyWith(
          invoiceType: type,
          invoiceNumber: number,
          vendorName: 'Gupta',
        );
    final gstr1 = GstExportService.buildGstr1Excel(
      [
        note(InvoiceType.creditNote, 'CN-0001'),
        note(InvoiceType.debitNote, 'DN-0001'),
      ],
      period,
      bs,
    );
    final words = [
      for (final sheet in Excel.decodeBytes(gstr1.bytes).tables.values)
        for (final row in sheet.rows)
          for (final cell in row) '${cell?.value}',
    ];
    expect(words, contains('CN-0001'));
    expect(words, isNot(contains('DN-0001')));
  });

  test('GSTR-3B reports the tax the bill charged', () {
    final gstr3b = GstExportService.buildGstr3bExcel(
      [inclusiveBill()],
      period,
      bs,
    );

    final outward = rowsOf(
      gstr3b.bytes,
      'GSTR3B_Summary',
    ).firstWhere((row) => row.first == '3.1(a)');
    expect(outward.sublist(2), [250, 0, 11.5, 11.5, 23]);
  });

  test('e-invoice items and totals agree with the bill', () {
    final bill = inclusiveBill(billDiscountPercent: 10);
    final payload = GstComplianceService.buildEinvoicePayload(bill, bs);
    final items = (payload['ItemList'] as List).cast<Map<String, dynamic>>();
    final totals = payload['ValDtls'] as Map<String, dynamic>;

    expect(items.first['UnitPrice'], 100);
    expect(items.first['TotAmt'], 100);
    expect(items.first['Discount'], 10);
    expect(items.first['AssAmt'], 90);
    expect(items.first['TotItemVal'], 106.2);
    expect(totals['AssVal'], 225);
    expect(sum(items.map((i) => i['AssAmt'] as num)), closeTo(225, .01));
    expect(
      sum(items.map((i) => i['TotItemVal'] as num)),
      closeTo(totals['TotInvVal'] as num, .01),
    );
  });

  test('e-invoice unit price still multiplies up on a large quantity', () {
    // 5 including 18% is 4.23728... Two decimals would be 1.36 out over 500.
    final bill = inclusiveBill(
      items: [
        InvoiceItem(
          productId: 'p',
          productName: 'Pen',
          hsnCode: '9608',
          quantity: 500,
          unitPrice: 5,
          taxRate: 18,
        ),
      ],
    );
    final payload = GstComplianceService.buildEinvoicePayload(bill, bs);
    final item = (payload['ItemList'] as List).single as Map<String, dynamic>;

    expect(item['TotAmt'], 2118.64);
    expect((item['UnitPrice'] as num) * 500, closeTo(2118.64, 0.5));
  });

  test('e-way bill value plus tax is the invoice value', () {
    final payload = GstComplianceService.buildEWayBillPayload(
      inclusiveBill(),
      bs,
    );
    final bill = (payload['billLists'] as List).single as Map<String, dynamic>;
    final items = (bill['itemList'] as List).cast<Map<String, dynamic>>();

    expect(bill['totalValue'], 250);
    expect(items.map((i) => i['taxableAmount']), [100, 100, 50]);
    expect(
      sum([bill['totalValue'], bill['cgstValue'], bill['sgstValue']].cast()),
      closeTo(bill['totInvValue'] as num, .01),
    );
  });

  test('a Tally voucher balances', () {
    final xml = TallyExportService.buildXml([inclusiveBill()], bs);
    final amounts = RegExp(
      r'<AMOUNT>(.+?)</AMOUNT>',
    ).allMatches(xml).map((m) => double.parse(m.group(1)!)).toList();

    expect(amounts, [-273, 250, 11.5, 11.5]);
    expect(sum(amounts), closeTo(0, .001));
  });

  test('a bill made with tax switched off exports no tax', () {
    // The line keeps the shop's default rate, though the bill charged none.
    final bill = InvoiceModel(
      id: 'inv2',
      invoiceNumber: 'INV-0002',
      customerId: 'c1',
      status: InvoiceStatus.sent,
      items: [
        InvoiceItem(
          productId: 'p',
          productName: 'Kettle',
          hsnCode: '8516',
          quantity: 1,
          unitPrice: 1000,
          taxRate: 18,
        ),
      ],
      subtotal: 1000,
      grandTotal: 1000,
      taxEnabled: false,
      invoiceDate: date,
      dueDate: date,
      createdAt: date,
      updatedAt: date,
    );

    final gstr1 = GstExportService.buildGstr1Excel([bill], period, bs);
    expect(rowsOf(gstr1.bytes, 'HSN_Summary')[1].sublist(3), [
      0, 1000, 0, 0, 0, 1000, //
    ]);

    final gstr3b = GstExportService.buildGstr3bExcel([bill], period, bs);
    final outward = rowsOf(
      gstr3b.bytes,
      'GSTR3B_Summary',
    ).firstWhere((row) => row.first == '3.1(a)');
    expect(outward.sublist(2), [1000, 0, 0, 0, 0]);

    final einvoice = GstComplianceService.buildEinvoicePayload(bill, bs);
    final item = (einvoice['ItemList'] as List).single as Map<String, dynamic>;
    expect(item['GstRt'], 0);
    expect(item['TotItemVal'], 1000);

    final eway = GstComplianceService.buildEWayBillPayload(bill, bs);
    final sent = (eway['billLists'] as List).single as Map<String, dynamic>;
    final sentItem = (sent['itemList'] as List).single as Map<String, dynamic>;
    expect(sentItem['cgstRate'], 0);
    expect(sentItem['sgstRate'], 0);
  });
}
