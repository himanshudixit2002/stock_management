import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/escpos_receipt_service.dart';
import 'package:stock_management/services/thermal_receipt_text.dart';

void main() {
  final date = DateTime(2026, 4, 10, 14, 35);
  const bs = BillingSettings(
    businessName: 'Apex Medicals',
    businessAddress: '12 MG Road, Pune 411001',
    businessPhone: '9876543210',
    taxId: '27AAPFU0939F1ZV',
    invoiceFooter: 'Goods once sold are not returnable',
  );

  InvoiceModel bill({
    String customerName = 'Walk-in',
    List<InvoiceItem>? items,
    double subtotal = 200,
    double totalDiscount = 20,
    double totalTax = 32.4,
    double cgst = 16.2,
    double sgst = 16.2,
    double igst = 0,
    bool interState = false,
    double grandTotal = 212.4,
    double amountPaid = 212.4,
    InvoiceStatus status = InvoiceStatus.sent,
    List<PaymentRecord>? payments,
  }) {
    return InvoiceModel(
      id: 'inv-1',
      invoiceNumber: 'INV-2044',
      customerId: 'c1',
      customerName: customerName,
      status: status,
      invoiceDate: date,
      dueDate: date,
      createdAt: date,
      updatedAt: date,
      items:
          items ??
          [
            InvoiceItem(
              productId: 'p1',
              productName: 'Paracetamol 500mg Strip',
              quantity: 2,
              unitPrice: 50,
              taxRate: 18,
            ),
            InvoiceItem(
              productId: 'p2',
              productName: 'Cough Syrup',
              quantity: 1,
              unitPrice: 100,
              taxRate: 18,
            ),
          ],
      subtotal: subtotal,
      totalDiscount: totalDiscount,
      totalTax: totalTax,
      cgstTotal: cgst,
      sgstTotal: sgst,
      igstTotal: igst,
      isInterState: interState,
      grandTotal: grandTotal,
      amountPaid: amountPaid,
      amountDue: grandTotal - amountPaid,
      payments:
          payments ??
          [
            PaymentRecord(
              id: 'pay-1',
              amount: amountPaid,
              date: date,
              method: 'upi',
            ),
          ],
    );
  }

  void expectColumnBounds(String receipt, int columns) {
    for (final line in receipt.split('\n')) {
      if (line.isEmpty) continue;
      expect(
        line.length,
        lessThanOrEqualTo(columns),
        reason: 'Line exceeded $columns columns: "$line"',
      );
    }
  }

  test('58mm receipt stays within 32 columns and includes totals', () {
    final text = ThermalReceiptText.format(
      bill(),
      bs,
      columns: ThermalPaper.columns58mm,
    );
    expectColumnBounds(text, 32);
    expect(text, contains('Apex Medicals'));
    expect(text, contains('GSTIN: 27AAPFU0939F1ZV'));
    expect(text, contains('INV-2044'));
    expect(text, contains('10/04/2026 14:35'));
    expect(text, contains('Customer: Walk-in'));
    expect(text, contains('Paracetamol 500mg Strip'));
    expect(text, contains('Subtotal'));
    expect(text, contains('Discount'));
    expect(text, contains('CGST'));
    expect(text, contains('SGST'));
    expect(text, contains('TOTAL'));
    expect(text, contains('Payment'));
    expect(text, contains('UPI'));
    expect(text, contains('Thank you!'));

    final totalLine = text
        .split('\n')
        .firstWhere((line) => line.startsWith('TOTAL'));
    expect(totalLine.length, 32);
    expect(totalLine.endsWith('212.40'), isTrue);
  });

  test('80mm receipt stays within 48 columns and right-aligns amounts', () {
    final text = ThermalReceiptText.format(
      bill(),
      bs,
      columns: ThermalPaper.columns80mm,
    );
    expectColumnBounds(text, 48);
    final subtotal = text
        .split('\n')
        .firstWhere((line) => line.startsWith('Subtotal'));
    expect(subtotal.length, 48);
    expect(subtotal.endsWith('200.00'), isTrue);
    expect(subtotal.contains('Subtotal'), isTrue);
  });

  test('long product names wrap instead of overflowing 32 columns', () {
    final text = ThermalReceiptText.format(
      bill(
        items: [
          InvoiceItem(
            productId: 'p-long',
            productName:
                'Dolo 650mg Paracetamol Tablet Strip of Fifteen Tablets Extra Long Name',
            quantity: 3,
            unitPrice: 32.5,
          ),
        ],
        subtotal: 97.5,
        totalDiscount: 0,
        totalTax: 0,
        cgst: 0,
        sgst: 0,
        grandTotal: 97.5,
        amountPaid: 97.5,
      ),
      bs,
      columns: ThermalPaper.columns58mm,
    );
    expectColumnBounds(text, 32);
    expect(text, contains('Dolo 650mg'));
    expect(text, contains('Fifteen Tablets'));
    expect(
      text.split('\n').where((line) => line.contains('Dolo')).single.length,
      lessThanOrEqualTo(32),
    );
  });

  test('missing optional fields are omitted without blank labels', () {
    const sparse = BillingSettings();
    final invoice = InvoiceModel(
      id: 'inv-empty',
      invoiceNumber: 'INV-9',
      customerId: '',
      invoiceDate: date,
      dueDate: date,
      createdAt: date,
      updatedAt: date,
      items: [
        InvoiceItem(
          productId: 'p1',
          productName: '',
          quantity: 1,
          unitPrice: 10,
        ),
      ],
      subtotal: 10,
      grandTotal: 10,
    );
    final text = ThermalReceiptText.format(
      invoice,
      sparse,
      columns: ThermalPaper.columns58mm,
    );
    expectColumnBounds(text, 32);
    expect(text, isNot(contains('Customer:')));
    expect(text, isNot(contains('GSTIN:')));
    expect(text, isNot(contains('Discount')));
    expect(text, isNot(contains('CGST')));
    expect(text, contains('INV-9'));
    expect(text, contains('Item'));
    expect(text, contains('Thank you!'));
  });

  test('IGST interstate bills print a single tax line', () {
    final text = ThermalReceiptText.format(
      bill(
        totalTax: 36,
        cgst: 0,
        sgst: 0,
        igst: 36,
        interState: true,
        grandTotal: 216,
        amountPaid: 0,
        payments: const [],
      ),
      bs,
      columns: ThermalPaper.columns80mm,
    );
    expect(text, contains('IGST'));
    expect(text, isNot(contains('CGST')));
    expect(text, contains('Unpaid'));
  });

  test('center, wrap, and pair helpers keep exact column widths', () {
    expect(ThermalReceiptText.center('HI', 8), '   HI   ');
    expect(ThermalReceiptText.wrap('abcd efgh ij', 6), ['abcd', 'efgh', 'ij']);
    expect(ThermalReceiptText.wrap('ABCDEFGHIJ', 4), ['ABCD', 'EFGH', 'IJ']);
    final aligned = ThermalReceiptText.pair('TOTAL', '99.00', 16).single;
    expect(aligned.length, 16);
    expect(aligned.startsWith('TOTAL'), isTrue);
    expect(aligned.endsWith('99.00'), isTrue);
  });

  test('ESC/POS plain text helper matches 32 and 48 column formatters', () {
    final invoice = bill();
    expect(
      EscPosReceiptService.buildPlainText(
        invoice,
        bs,
        lineWidth: EscPosReceiptService.width58mm,
      ),
      ThermalReceiptText.format(invoice, bs, columns: ThermalPaper.columns58mm),
    );
    expect(
      EscPosReceiptService.buildPlainText(
        invoice,
        bs,
        lineWidth: EscPosReceiptService.width80mm,
      ),
      ThermalReceiptText.format(invoice, bs, columns: ThermalPaper.columns80mm),
    );
  });

  test('prints HSN, adjustment note, and cancelled/draft markers', () {
    final cancelled = InvoiceModel(
      id: 'inv-c',
      invoiceNumber: 'INV-C1',
      customerId: 'c1',
      status: InvoiceStatus.cancelled,
      invoiceDate: date,
      dueDate: date,
      createdAt: date,
      updatedAt: date,
      items: [
        InvoiceItem(
          productId: 'p1',
          productName: 'Rice',
          hsnCode: '1006',
          quantity: 2,
          unitPrice: 100,
          discountPercent: 10,
          taxRate: 5,
        ),
      ],
      subtotal: 200,
      grandTotal: 189,
    );
    final text = ThermalReceiptText.format(
      cancelled,
      bs,
      columns: ThermalPaper.columns80mm,
    );
    expect(text, contains('HSN: 1006'));
    expect(text, contains('-10%, +5%'));
    expect(text, contains('CANCELLED'));
    expect(text, isNot(contains('Unpaid')));
    expect(text, isNot(contains('Due')));
  });
}
