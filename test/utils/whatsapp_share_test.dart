import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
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

    test('a reminder says who writes, how much, and how to pay', () {
      expect(
        WhatsAppShare.buildCustomerReminderMessage(
          customerName: 'Asha',
          totalDue: 1650,
          bs: bs,
        ),
        'Namaste Asha, this is Demo Shop.\n'
        '₹1,650 is left to pay in your khata.\n'
        'Send it when it suits you. Already paid? Then thank you!\n'
        'UPI: demo@upi',
      );
      expect(
        WhatsAppShare.buildCustomerReminderMessage(
          customerName: 'Asha',
          totalDue: 1650,
          bs: bs,
          language: WhatsAppShareLanguage.hinglish,
        ),
        'Namaste Asha, Demo Shop se.\n'
        'Aapke khate mein ₹1,650 baaki hain.\n'
        'Jab suvidha ho, bhej dijiyega. Bhej diya ho to dhanyavaad!\n'
        'UPI: demo@upi',
      );
      expect(
        WhatsAppShare.buildOverdueReminderMessage(_invoice(), bs),
        contains('₹500 is left to pay on bill INV-0001 (01 Apr 2026).'),
      );
      expect(
        WhatsAppShare.buildOverdueReminderMessage(
          _invoice(),
          bs,
          language: WhatsAppShareLanguage.hinglish,
        ),
        contains('Bill INV-0001 (01 Apr 2026) mein ₹500 baaki hain.'),
      );
    });

    test('a reminder shames nobody, and advertises nothing', () {
      for (final language in WhatsAppShareLanguage.values) {
        for (final message in [
          WhatsAppShare.buildOverdueReminderMessage(
            _invoice(),
            bs,
            language: language,
          ),
          WhatsAppShare.buildCustomerReminderMessage(
            customerName: 'Asha',
            totalDue: 500,
            bs: bs,
            language: language,
          ),
        ]) {
          expect(message, isNot(contains(WhatsAppShare.footerFor(language))));
          expect(message.toLowerCase(), isNot(contains('smartshelfkart')));
          expect(message.toLowerCase(), isNot(contains('late')));
          // WhatsApp shows such a link as dead text.
          expect(message, isNot(contains('upi://')));
        }
      }
    });

    test('a shop without a name or a UPI id still sends a whole message', () {
      expect(
        WhatsAppShare.buildCustomerReminderMessage(
          customerName: '',
          totalDue: 99.5,
          bs: const BillingSettings(),
        ),
        'Namaste,\n'
        '₹99.50 is left to pay in your khata.\n'
        'Send it when it suits you. Already paid? Then thank you!',
      );
    });

    test('a link that is too long is known before a chat is opened', () {
      String list(int lines, String name) => [
        for (var i = 1; i <= lines; i++) '$i. $name - 2 box (24 pcs)',
      ].join('\n');
      bool fits(String text) => WhatsAppShare.fitsInLink('9811100001', text);
      expect(fits(list(40, 'Parle-G Biscuit 70g')), isTrue);
      expect(fits(list(12, 'पार्ले जी बिस्कुट 70g')), isTrue);
      // A letter in Hindi takes nine signs in a link.
      expect(fits(list(40, 'पार्ले जी बिस्कुट 70g')), isFalse);
    });
  });
}
