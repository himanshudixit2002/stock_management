import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/billing_pdf_service.dart';
import 'package:stock_management/services/thermal_receipt_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final date = DateTime(2026, 4, 10, 14, 35);
  const fullSettings = BillingSettings(
    businessName: 'Apex Medicals',
    businessAddress: '12 MG Road, Pune 411001',
    businessPhone: '9876543210',
    taxId: '27AAPFU0939F1ZV',
    invoiceFooter: 'Visit again',
  );

  InvoiceItem item(String name, {int qty = 1, double price = 40}) {
    return InvoiceItem(
      productId: name,
      productName: name,
      quantity: qty,
      unitPrice: price,
      taxRate: 18,
    );
  }

  InvoiceModel invoice({
    List<InvoiceItem>? items,
    String customerName = 'Walk-in',
    double discount = 10,
    double tax = 18,
    double grandTotal = 108,
    List<PaymentRecord>? payments,
  }) {
    return InvoiceModel(
      id: 'inv-pdf',
      invoiceNumber: 'INV-7788',
      customerId: 'c1',
      customerName: customerName,
      invoiceDate: date,
      dueDate: date,
      createdAt: date,
      updatedAt: date,
      items: items ?? [item('Paracetamol 500mg', qty: 2, price: 50)],
      subtotal: 100,
      totalDiscount: discount,
      totalTax: tax,
      cgstTotal: tax / 2,
      sgstTotal: tax / 2,
      grandTotal: grandTotal,
      amountPaid: grandTotal,
      payments:
          payments ??
          [
            PaymentRecord(
              id: 'p1',
              amount: grandTotal,
              date: date,
              method: 'cash',
            ),
          ],
    );
  }

  bool isPdf(List<int> bytes) {
    if (bytes.length < 5) return false;
    return ascii.decode(bytes.sublist(0, 5), allowInvalid: true) == '%PDF-';
  }

  double? mediaWidth(List<int> bytes) {
    final raw = latin1.decode(bytes, allowInvalid: true);
    final match = RegExp(
      r'/MediaBox\s*\[\s*([0-9.]+)\s+([0-9.]+)\s+([0-9.]+)\s+([0-9.]+)\s*\]',
    ).firstMatch(raw);
    if (match == null) return null;
    return double.parse(match.group(3)!) - double.parse(match.group(1)!);
  }

  test('58mm thermal PDF is a non-empty receipt at roll width', () async {
    final result = await BillingPdfService().generateReceiptPdf(
      invoice(),
      fullSettings,
      widthMm: 58,
    );
    expect(result.bytes, isNotEmpty);
    expect(isPdf(result.bytes), isTrue);
    expect(result.fileName, contains('58mm'));
    final width = mediaWidth(result.bytes);
    if (width != null) {
      expect(width, closeTo(58 * PdfPageFormat.mm, 1.0));
    }
    expect(
      ThermalReceiptPdf.pageFormatFor(58).width,
      closeTo(58 * PdfPageFormat.mm, 0.01),
    );
  });

  test('80mm thermal PDF is a non-empty receipt at roll width', () async {
    final result = await BillingPdfService().generateReceiptPdf(
      invoice(),
      fullSettings,
      widthMm: 80,
    );
    expect(result.bytes, isNotEmpty);
    expect(isPdf(result.bytes), isTrue);
    expect(result.fileName, contains('80mm'));
    final width = mediaWidth(result.bytes);
    if (width != null) {
      expect(width, closeTo(80 * PdfPageFormat.mm, 1.0));
    }
    expect(
      ThermalReceiptPdf.pageFormatFor(80).width,
      closeTo(80 * PdfPageFormat.mm, 0.01),
    );
  });

  test('58mm and 80mm PDFs both succeed for long names and many items', () async {
    final items = [
      item(
        'Dolo 650mg Paracetamol Tablet Strip of Fifteen Tablets Extra Long Pharmacy Name',
        qty: 4,
        price: 32.5,
      ),
      for (var i = 0; i < 18; i++)
        item('Item $i with a reasonably long label', qty: 2),
    ];
    final bill = invoice(
      items: items,
      grandTotal: 1540,
      tax: 120,
      discount: 25,
    );
    final narrow = await ThermalReceiptPdf.build(
      bill,
      fullSettings,
      widthMm: 58,
    );
    final wide = await ThermalReceiptPdf.build(bill, fullSettings, widthMm: 80);
    expect(isPdf(narrow), isTrue);
    expect(isPdf(wide), isTrue);
    expect(narrow.length, greaterThan(500));
    expect(wide.length, greaterThan(500));
  });

  test(
    'missing optional store and customer fields still produce a PDF',
    () async {
      final sparse = InvoiceModel(
        id: 'inv-sparse',
        invoiceNumber: 'INV-1',
        customerId: '',
        invoiceDate: date,
        dueDate: date,
        createdAt: date,
        updatedAt: date,
        items: [item('Soap')],
        subtotal: 40,
        grandTotal: 40,
      );
      final bytes = await ThermalReceiptPdf.build(
        sparse,
        const BillingSettings(enablePaymentTracking: false),
        widthMm: 58,
      );
      expect(isPdf(bytes), isTrue);
      expect(bytes, isNotEmpty);
    },
  );

  test('discount and tax variants still generate both paper sizes', () async {
    final taxed = invoice(discount: 15, tax: 12.6, grandTotal: 97.6);
    final noTax = invoice(discount: 0, tax: 0, grandTotal: 100);
    for (final width in [58.0, 80.0]) {
      final withTax = await ThermalReceiptPdf.build(
        taxed,
        fullSettings,
        widthMm: width,
      );
      final withoutTax = await ThermalReceiptPdf.build(
        noTax,
        fullSettings,
        widthMm: width,
      );
      expect(isPdf(withTax), isTrue);
      expect(isPdf(withoutTax), isTrue);
    }
  });

  test(
    'plain-text receipt export is non-empty UTF-8 for both widths',
    () async {
      final service = BillingPdfService();
      final text58 = await service.generateReceiptText(
        invoice(),
        fullSettings,
        widthMm: 58,
      );
      final text80 = await service.generateReceiptText(
        invoice(),
        fullSettings,
        widthMm: 80,
      );
      expect(utf8.decode(text58.bytes), contains('INV-7788'));
      expect(utf8.decode(text80.bytes), contains('TOTAL'));
      expect(text58.fileName, contains('58mm'));
      expect(text80.fileName, contains('80mm'));
    },
  );
}
