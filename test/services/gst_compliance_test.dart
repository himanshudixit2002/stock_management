import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/escpos_receipt_service.dart';
import 'package:stock_management/services/gst_compliance_service.dart';
import 'package:stock_management/services/gst_export_service.dart';
import 'package:stock_management/services/integrations_payload_service.dart';
import 'package:stock_management/services/tally_export_service.dart';
import 'package:stock_management/services/tax_summary_service.dart';

void main() {
  final date = DateTime(2026, 4, 10);
  const bs = BillingSettings(
    businessName: 'Apex & Co',
    businessAddress: '1 MG Road',
    businessPhone: '9876543210',
    taxId: '27AAPFU0939F1ZV',
    businessState: '27',
    upiId: 'apex@upi',
  );

  final b2bSale = InvoiceModel(
    id: 'inv1',
    invoiceType: InvoiceType.sales,
    invoiceNumber: 'INV-0001',
    customerId: 'c1',
    customerName: 'Buyer & Sons',
    customerGstin: '29BBBBB1111B1Z2',
    placeOfSupply: '29',
    isInterState: true,
    status: InvoiceStatus.sent,
    items: [
      InvoiceItem(
        productId: 'p1',
        productName: 'Laptop',
        hsnCode: '8471',
        quantity: 2,
        unit: 'pcs',
        unitPrice: 30000,
        taxRate: 18,
      ),
    ],
    subtotal: 60000,
    totalTax: 10800,
    igstTotal: 10800,
    grandTotal: 70800,
    amountDue: 70800,
    invoiceDate: date,
    dueDate: date.add(const Duration(days: 15)),
    createdAt: date,
    updatedAt: date,
  );

  test('GSTR-1 and GSTR-3B workbooks produce non-empty expected sheets', () {
    final period = TaxPeriod.month(date);
    final gstr1 = GstExportService.buildGstr1Excel([b2bSale], period, bs);
    expect(gstr1.bytes, isNotEmpty);
    final wb1 = Excel.decodeBytes(gstr1.bytes);
    expect(wb1.tables.keys, containsAll(['B2B', 'B2C', 'CDNR', 'HSN_Summary']));

    final gstr3b = GstExportService.buildGstr3bExcel([b2bSale], period, bs);
    expect(gstr3b.bytes, isNotEmpty);
    final wb3 = Excel.decodeBytes(gstr3b.bytes);
    expect(wb3.tables.keys, contains('GSTR3B_Summary'));
  });

  test('E-Invoice validation and JSON payload v1.1 + E-Way Bill payload', () {
    expect(GstComplianceService.suggestsEWayBill(b2bSale), isTrue);
    expect(GstComplianceService.validateForEinvoice(b2bSale, bs), isEmpty);

    final einv =
        jsonDecode(GstComplianceService.buildEinvoiceJson(b2bSale, bs))
            as Map<String, dynamic>;
    expect(einv['Version'], '1.1');
    expect((einv['DocDtls'] as Map)['No'], 'INV-0001');
    expect((einv['BuyerDtls'] as Map)['Gstin'], '29BBBBB1111B1Z2');

    final bad = b2bSale.copyWith(customerGstin: '');
    expect(GstComplianceService.validateForEinvoice(bad, bs), isNotEmpty);

    final ewb =
        jsonDecode(GstComplianceService.buildEWayBillJson(b2bSale, bs))
            as Map<String, dynamic>;
    final bill = (ewb['billLists'] as List).single as Map<String, dynamic>;
    expect(bill['docNo'], 'INV-0001');
    expect(bill['toGstin'], '29BBBBB1111B1Z2');
  });

  test('Tally XML escapes entity characters and emits voucher', () {
    final xml = TallyExportService.buildXml([b2bSale], bs);
    expect(xml, contains('Apex &amp; Co'));
    expect(xml, contains('Buyer &amp; Sons'));
    expect(xml, contains('VCHTYPE="Sales"'));
    expect(xml, contains('IGST'));
  });

  test('ESC/POS receipt emits init, sanitized text, QR command, and cut', () {
    final bytes = EscPosReceiptService.buildReceipt(
      b2bSale,
      bs,
      lineWidth: EscPosReceiptService.width58mm,
    );
    expect(bytes.sublist(0, 2), [0x1B, 0x40]);
    final asLatin = latin1.decode(bytes);
    expect(asLatin, contains('INV-0001'));
    expect(asLatin, contains('upi://pay?'));
    // GS ( k QR command prefix
    expect(asLatin, contains('\x1D(k'));
    // Partial cut GS V 66 0
    expect(bytes.sublist(bytes.length - 4), [0x1D, 0x56, 0x42, 0x00]);
  });

  test('Integrations payload builders produce expected structures', () {
    final rzp = IntegrationsPayloadService.buildRazorpayPaymentLinkPayload(
      b2bSale,
      bs,
    );
    expect(rzp['amount'], 7080000);
    expect(rzp['reference_id'], 'INV-0001');

    final ship = IntegrationsPayloadService.buildShiprocketOrderPayload(
      b2bSale,
    );
    expect(ship['order_id'], 'INV-0001');
    expect((ship['order_items'] as List).single['hsn'], '8471');

    final feed = IntegrationsPayloadService.buildMarketplaceStockFeed([
      ProductModel(
        id: 'p1',
        name: 'Laptop',
        categoryId: 'c',
        quantity: 5,
        heldQuantity: 2,
        createdAt: date,
        updatedAt: date,
      ),
    ]);
    expect(feed.single['available_quantity'], 3);
  });
}
