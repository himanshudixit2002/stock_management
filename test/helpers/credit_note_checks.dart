import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/gst_export_service.dart';
import 'package:stock_management/services/tax_summary_service.dart';
import 'package:stock_management/utils/gst_helpers.dart';
import 'package:stock_management/utils/invoice_totals.dart';

InvoiceItem billLine(
  String product, {
  int quantity = 1,
  required double price,
  double tax = 18,
  double discount = 0,
}) => InvoiceItem(
  productId: product,
  productName: 'Product $product',
  quantity: quantity,
  unitPrice: price,
  taxRate: tax,
  discountPercent: discount,
  hsnCode: '1001',
  unitCostAtSale: 40,
);

/// An unpaid bill, totalled the way the invoice form totals one.
InvoiceModel unpaidBill(
  List<InvoiceItem> items, {
  bool taxInclusive = false,
  bool taxEnabled = true,
  bool interState = false,
  bool roundOff = false,
  double billDiscountPercent = 0,
}) {
  final totals = calculateInvoiceTotals(
    lines: [
      for (final item in items)
        InvoiceTotalsLineInput(
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          lineDiscountPercent: item.discountPercent,
          lineTaxRate: item.taxRate,
        ),
    ],
    invoiceDiscountPercent: billDiscountPercent,
    taxEnabled: taxEnabled,
    taxInclusive: taxInclusive,
    enableRoundOff: roundOff,
  );
  final split = GstHelpers.splitTax(totals.totalTax, isInterState: interState);
  final now = DateTime.now();
  return InvoiceModel(
    id: 'bill-1',
    invoiceNumber: 'INV-0001',
    customerId: 'c1',
    customerName: 'Asha Traders',
    customerGstin: interState ? '29ABCDE1234F1Z5' : '27ABCDE1234F1Z5',
    placeOfSupply: interState ? '29' : '27',
    isInterState: interState,
    status: InvoiceStatus.sent,
    items: items,
    subtotal: totals.subtotal,
    totalDiscount: totals.totalDiscount,
    invoiceDiscount: totals.invoiceDiscount,
    totalTax: totals.totalTax,
    cgstTotal: split.cgst,
    sgstTotal: split.sgst,
    igstTotal: split.igst,
    roundOff: totals.roundOff,
    grandTotal: totals.grandTotal,
    amountDue: totals.grandTotal,
    taxEnabled: taxEnabled,
    taxInclusive: taxInclusive,
    invoiceDate: now,
    dueDate: now,
    createdAt: now,
    updatedAt: now,
  );
}

/// The kinds of bill a credit note has to undo exactly.
final Map<String, InvoiceModel> billsToCancel = {
  'tax-exclusive': unpaidBill([billLine('a', quantity: 3, price: 33.35)]),
  'tax-inclusive': unpaidBill([
    billLine('a', quantity: 3, price: 39.99),
  ], taxInclusive: true),
  'mixed-rate exclusive': unpaidBill([
    billLine('a', price: 100.5, tax: 5),
    billLine('b', quantity: 2, price: 49.99),
    billLine('c', price: 12.25, tax: 0),
  ]),
  'mixed-rate inclusive': unpaidBill([
    billLine('a', price: 100.5, tax: 5),
    billLine('b', quantity: 2, price: 49.99),
    billLine('c', price: 12.25, tax: 0),
  ], taxInclusive: true),
  'discounted exclusive': unpaidBill([
    billLine('a', quantity: 7, price: 14.3, tax: 5, discount: 12.5),
    billLine('b', price: 999),
  ], billDiscountPercent: 7.5),
  'discounted inclusive': unpaidBill(
    [
      billLine('a', quantity: 7, price: 14.3, tax: 5, discount: 12.5),
      billLine('b', price: 999),
    ],
    billDiscountPercent: 7.5,
    taxInclusive: true,
  ),
  'rounded-off': unpaidBill([
    billLine('a', quantity: 3, price: 33.35),
  ], roundOff: true),
  'inter-state': unpaidBill([
    billLine('a', quantity: 3, price: 33.35),
  ], interState: true),
};

TaxPeriod get _thisMonth => TaxPeriod.month(DateTime.now());

List<List<String>> _sheet(List<int> bytes, String name) => [
  for (final row in Excel.decodeBytes(bytes).tables[name]!.rows)
    [for (final cell in row) cell?.value?.toString() ?? ''],
];

/// Expects [note] to take back exactly what [bill] added to each GST report.
void expectCancelsInGstReports(InvoiceModel bill, InvoiceModel note) {
  final documents = [bill, note];

  final summary = TaxSummaryService.build(documents, _thisMonth);
  List<List<double>> figures(TaxSide side) => [
    for (final s in side.slabs)
      [s.rate, s.taxableValue, s.taxAmount, s.cgst, s.sgst, s.igst],
  ];
  expect(
    figures(summary.credits),
    figures(summary.output),
    reason: 'GST summary, rate by rate',
  );

  final gstr3b = _sheet(
    GstExportService.buildGstr3bExcel(
      documents,
      _thisMonth,
      const BillingSettings(),
    ).bytes,
    'GSTR3B_Summary',
  );
  final outward = gstr3b.singleWhere((r) => r.first == '3.1(a)');
  expect(
    outward.skip(2).map((v) => double.parse(v).abs()),
    everyElement(0),
    reason: 'GSTR-3B 3.1(a): $outward',
  );

  final gstr1 = GstExportService.buildGstr1Excel(
    documents,
    _thisMonth,
    const BillingSettings(),
  ).bytes;
  final billed = _sheet(gstr1, 'B2B').last;
  final credited = _sheet(gstr1, 'CDNR').last;
  expect(
    [credited[4], credited[5], ...credited.skip(6)],
    [billed[0], billed[4], ...billed.skip(6)],
    reason: 'GSTR-1 CDNR: GSTIN, place of supply, value, tax and total',
  );
}
