import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/utils/whatsapp_share.dart';

void main() {
  group('WhatsAppShare', () {
    test('normalizes Indian local, trunk-zero, and formatted phone numbers', () {
      expect(WhatsAppShare.normalizePhone('98765 43210'), '919876543210');
      expect(WhatsAppShare.normalizePhone('098765-43210'), '919876543210');
      expect(WhatsAppShare.normalizePhone('+91 9876543210'), '919876543210');
      expect(WhatsAppShare.normalizePhone(''), '');
    });

    test('builds wa.me URI with encoded text query parameter', () {
      final uri = WhatsAppShare.buildUri(
        phone: '9876543210',
        message: 'Total ₹100 & due',
      );
      expect(uri.host, 'wa.me');
      expect(uri.path, '/919876543210');
      expect(uri.queryParameters['text'], 'Total ₹100 & due');
    });

    test('includes UPI payment link for unpaid sales invoice', () {
      final inv = InvoiceModel(
        id: '1',
        invoiceNumber: 'INV-0001',
        customerId: 'c1',
        customerName: 'Asha',
        status: InvoiceStatus.sent,
        grandTotal: 500,
        amountDue: 500,
        invoiceDate: DateTime(2026, 4, 1),
        dueDate: DateTime(2026, 4, 15),
        createdAt: DateTime(2026, 4, 1),
        updatedAt: DateTime(2026, 4, 1),
      );
      const bs = BillingSettings(businessName: 'Demo Shop', upiId: 'demo@upi');
      final msg = WhatsAppShare.buildInvoiceMessage(inv, bs);
      expect(msg, contains('INV-0001'));
      expect(msg, contains('upi://pay?'));
      final reminder = WhatsAppShare.buildCustomerReminderMessage(
        customerName: 'Asha',
        totalDue: 500,
        overdueCount: 1,
        bs: bs,
      );
      expect(reminder, contains('1 overdue'));
      expect(reminder, contains('demo@upi'));
    });
  });
}
