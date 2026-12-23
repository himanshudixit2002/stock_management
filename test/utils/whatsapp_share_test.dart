import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/utils/whatsapp_share.dart';

InvoiceModel _invoice({
  String number = 'INV-0001',
  String customerName = 'Asha',
  String customerPhone = '9876543210',
  double grandTotal = 500,
}) {
  final now = DateTime(2026, 4, 1);
  return InvoiceModel(
    id: '1',
    invoiceNumber: number,
    customerId: 'c1',
    customerName: customerName,
    customerPhone: customerPhone,
    status: InvoiceStatus.sent,
    items: [
      InvoiceItem(
        productId: 'p1',
        productName: 'Blue Widget',
        quantity: 2,
        unitPrice: 250,
      ),
    ],
    grandTotal: grandTotal,
    amountDue: grandTotal,
    invoiceDate: now,
    dueDate: DateTime(2026, 4, 15),
    createdAt: now,
    updatedAt: now,
  );
}

PurchaseOrderModel _po() {
  final now = DateTime(2026, 4, 1);
  return PurchaseOrderModel(
    id: 'abcdef123',
    vendorId: 'v1',
    vendorName: 'Metro Supplies',
    items: [
      POItem(
        productId: 'p1',
        productName: 'Blue Widget',
        quantity: 10,
        unitPrice: 40,
      ),
    ],
    totalAmount: 400,
    expectedDate: DateTime(2026, 4, 10),
    createdAt: now,
    updatedAt: now,
  );
}

ProductModel _product() {
  final now = DateTime(2026, 4, 1);
  return ProductModel(
    id: 'p1',
    name: 'Blue Widget',
    categoryId: 'c1',
    quantity: 3,
    lowStockThreshold: 10,
    unit: 'pcs',
    createdAt: now,
    updatedAt: now,
  );
}

void _expectFooterAfterBlankLine(
  String message,
  WhatsAppShareLanguage language,
) {
  final footer = WhatsAppShare.footerFor(language);
  expect(message.endsWith(footer), isTrue);
  expect(message, contains('\n\n$footer'));
  expect(message.contains('?ref=wa'), isTrue);
}

void main() {
  const bs = BillingSettings(businessName: 'Demo Shop', upiId: 'demo@upi');

  group('WhatsAppShare phone sanitization', () {
    test('prefixes 91 on bare 10-digit Indian numbers', () {
      expect(WhatsAppShare.sanitizePhone('9876543210'), '919876543210');
      expect(WhatsAppShare.normalizePhone('98765 43210'), '919876543210');
      expect(WhatsAppShare.normalizePhone('98765-43210'), '919876543210');
    });

    test('strips Indian trunk zero then prefixes 91', () {
      expect(WhatsAppShare.normalizePhone('098765-43210'), '919876543210');
    });

    test('preserves +91 and already-prefixed numbers', () {
      expect(WhatsAppShare.normalizePhone('+91 9876543210'), '919876543210');
      expect(WhatsAppShare.normalizePhone('919876543210'), '919876543210');
    });

    test(
      'preserves international numbers that already include a country code',
      () {
        expect(WhatsAppShare.sanitizePhone('+1 (415) 555-2671'), '14155552671');
        expect(WhatsAppShare.sanitizePhone('+44 20 7946 0958'), '442079460958');
        expect(WhatsAppShare.sanitizePhone('001 415 555 2671'), '14155552671');
      },
    );

    test(
      'blank phone falls back to empty so wa.me opens the contact picker',
      () {
        expect(WhatsAppShare.normalizePhone(''), '');
        expect(WhatsAppShare.normalizePhone('   '), '');
        expect(WhatsAppShare.normalizePhone('+-'), '');
      },
    );
  });

  group('WhatsAppShare wa.me URLs', () {
    test('builds wa.me URI with encoded text query parameter', () {
      final uri = WhatsAppShare.buildUri(
        phone: '9876543210',
        message: 'Total ₹100 & due',
      );
      expect(uri.host, 'wa.me');
      expect(uri.path, '/919876543210');
      expect(uri.queryParameters['text'], 'Total ₹100 & due');
    });

    test('blank phone uses wa.me/?text= contact picker', () {
      final url = WhatsAppShare.buildWaMeUrl(phone: '', message: 'Hello party');
      expect(url, startsWith('https://wa.me/?text='));
      expect(Uri.parse(url).queryParameters['text'], 'Hello party');
    });

    test('URL-encodes spaces, ampersands, rupee signs and newlines', () {
      const message = 'Invoice INV-1\nTotal ₹500 & due';
      final url = WhatsAppShare.buildWaMeUrl(
        phone: '+91 98765 43210',
        message: message,
      );
      expect(url, startsWith('https://wa.me/919876543210?text='));
      expect(url, isNot(contains(' ')));
      expect(url, contains('%0A'));
      expect(url, contains('%26'));
      expect(Uri.parse(url).queryParameters['text'], message);
    });
  });

  group('WhatsAppShare templates', () {
    test(
      'English GST invoice includes party, total, items and referral footer',
      () {
        final msg = WhatsAppShare.buildInvoiceMessage(_invoice(), bs);
        expect(msg, contains('INV-0001'));
        expect(msg, contains('Asha'));
        expect(msg, contains('Blue Widget x2'));
        expect(msg, contains('upi://pay?'));
        expect(msg, contains('UPI ID: demo@upi'));
        _expectFooterAfterBlankLine(msg, WhatsAppShareLanguage.english);
        expect(
          msg,
          contains(
            'Sent by SmartShelfKart, the free stock and billing app: smartshelfkart.com/?ref=wa',
          ),
        );
      },
    );

    test('a bill of a lakh and above is grouped for its currency', () {
      final bill = _invoice(grandTotal: 328381.2);
      final rupees = WhatsAppShare.buildInvoiceMessage(bill, bs);
      expect(rupees, contains('Total: ₹3,28,381.20'));
      expect(rupees, contains('Amount Due: ₹3,28,381.20'));
      // The payment link is read by a bank app, so it keeps a plain number.
      expect(rupees, contains('am=328381.20'));

      final dollars = WhatsAppShare.buildInvoiceMessage(
        bill,
        bs.copyWith(currencySymbol: r'$'),
      );
      expect(dollars, contains(r'Total: $328,381.20'));
    });

    test('credit note message omits Amount Due and Due Date', () {
      final now = DateTime(2026, 4, 1);
      final cn = InvoiceModel(
        id: 'cn-1',
        invoiceType: InvoiceType.creditNote,
        invoiceNumber: 'CN-0001',
        customerId: 'c1',
        customerName: 'Asha',
        status: InvoiceStatus.sent,
        grandTotal: 200,
        amountDue: 0,
        invoiceDate: now,
        dueDate: now,
        createdAt: now,
        updatedAt: now,
      );
      final msg = WhatsAppShare.buildInvoiceMessage(cn, bs);
      expect(msg, isNot(contains('Amount Due:')));
      expect(msg, isNot(contains('Due Date:')));
      expect(msg, isNot(contains('upi://pay?')));
    });

    test('Hinglish GST invoice uses the Hinglish referral footer', () {
      final msg = WhatsAppShare.buildInvoiceMessage(
        _invoice(),
        bs,
        language: WhatsAppShareLanguage.hinglish,
      );
      expect(msg, contains('INV-0001'));
      expect(msg, contains('Asha'));
      expect(msg, contains('Kul:'));
      _expectFooterAfterBlankLine(msg, WhatsAppShareLanguage.hinglish);
      expect(
        msg,
        contains(
          'SmartShelfKart se bheja gaya — Free Stock & Billing App: smartshelfkart.com/?ref=wa',
        ),
      );
    });

    test('English and Hinglish supplier PO templates carry the footer', () {
      final english = WhatsAppShare.buildPurchaseOrderMessage(_po(), bs);
      expect(english, contains('PO-ABCDEF'));
      expect(english, contains('Metro Supplies'));
      expect(english, contains('Blue Widget x10'));
      _expectFooterAfterBlankLine(english, WhatsAppShareLanguage.english);

      final hinglish = WhatsAppShare.buildPurchaseOrderMessage(
        _po(),
        bs,
        language: WhatsAppShareLanguage.hinglish,
      );
      expect(hinglish, contains('PO-ABCDEF'));
      expect(hinglish, contains('Supplier: Metro Supplies'));
      _expectFooterAfterBlankLine(hinglish, WhatsAppShareLanguage.hinglish);
    });

    test('English and Hinglish payment nudges carry due amount and footer', () {
      final english = WhatsAppShare.buildOverdueReminderMessage(_invoice(), bs);
      expect(english, contains('INV-0001'));
      expect(english, contains('Asha'));
      expect(english, contains('left to pay'));
      expect(english, contains('upi://pay?'));
      expect(english, contains('demo@upi'));
      _expectFooterAfterBlankLine(english, WhatsAppShareLanguage.english);

      final hinglish = WhatsAppShare.buildOverdueReminderMessage(
        _invoice(),
        bs,
        language: WhatsAppShareLanguage.hinglish,
      );
      expect(hinglish, contains('Namaste Asha'));
      expect(hinglish, contains('baaki'));
      _expectFooterAfterBlankLine(hinglish, WhatsAppShareLanguage.hinglish);

      final customer = WhatsAppShare.buildCustomerReminderMessage(
        customerName: 'Asha',
        totalDue: 500,
        overdueCount: 1,
        bs: bs,
      );
      expect(customer, contains('1 late'));
      expect(customer, contains('demo@upi'));
      expect(customer, contains('upi://pay?'));
      expect(customer, contains('Pay ₹500.00 by UPI:'));
      _expectFooterAfterBlankLine(customer, WhatsAppShareLanguage.english);
    });

    test(
      'English and Hinglish low-stock nudges carry item, qty and footer',
      () {
        final english = WhatsAppShare.buildLowStockNudgeMessage(
          product: _product(),
          bs: bs,
        );
        expect(english, contains('Blue Widget'));
        expect(english, contains('Please reorder'));
        _expectFooterAfterBlankLine(english, WhatsAppShareLanguage.english);

        final hinglish = WhatsAppShare.buildLowStockNudgeMessage(
          product: _product(),
          bs: bs,
          language: WhatsAppShareLanguage.hinglish,
        );
        expect(hinglish, contains('Blue Widget'));
        expect(hinglish, contains('Kripya'));
        _expectFooterAfterBlankLine(hinglish, WhatsAppShareLanguage.hinglish);
      },
    );
  });
}
