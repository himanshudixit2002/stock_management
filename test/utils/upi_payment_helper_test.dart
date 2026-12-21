import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/utils/upi_payment_helper.dart';

InvoiceModel _invoice({
  InvoiceStatus status = InvoiceStatus.sent,
  InvoiceType type = InvoiceType.sales,
  double grandTotal = 250,
  double amountPaid = 0,
  String number = 'INV-0042',
}) {
  final now = DateTime(2026, 4, 1);
  return InvoiceModel(
    id: 'inv-1',
    invoiceType: type,
    invoiceNumber: number,
    customerId: 'c1',
    customerName: 'Asha',
    status: status,
    grandTotal: grandTotal,
    amountPaid: amountPaid,
    amountDue: grandTotal - amountPaid,
    invoiceDate: now,
    dueDate: now.add(const Duration(days: 7)),
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('UpiPaymentHelper VPA validation', () {
    test('accepts common Indian shop VPAs', () {
      expect(UpiPaymentHelper.isValidVpa('shop@okaxis'), isTrue);
      expect(UpiPaymentHelper.isValidVpa('  store.name@ybl  '), isTrue);
      expect(UpiPaymentHelper.isValidVpa('9876543210@paytm'), isTrue);
      expect(UpiPaymentHelper.isValidVpa('apex@upi'), isTrue);
    });

    test('treats blank as optional and rejects malformed values', () {
      expect(UpiPaymentHelper.isBlankOrValidVpa(''), isTrue);
      expect(UpiPaymentHelper.isBlankOrValidVpa(null), isTrue);
      expect(UpiPaymentHelper.isValidVpa(''), isFalse);
      expect(UpiPaymentHelper.isValidVpa('not-a-vpa'), isFalse);
      expect(UpiPaymentHelper.isValidVpa('shop@okaxis!'), isFalse);
      expect(UpiPaymentHelper.isValidVpa('a@upi'), isFalse);
      expect(UpiPaymentHelper.isValidVpa('shop@x'), isFalse);
      expect(UpiPaymentHelper.isBlankOrValidVpa('shop@okaxis extra'), isFalse);
    });
  });

  group('UpiPaymentHelper URI builder', () {
    test(
      'builds an NPCI collect link with encoded names and 2-decimal amount',
      () {
        final uri = UpiPaymentHelper.buildPaymentUri(
          vpa: 'shop@okaxis',
          payeeName: 'Raju Kirana & Stores',
          amount: 123.4,
          transactionNote: 'INV 42 / due',
        );
        expect(uri, startsWith('upi://pay?'));
        expect(uri, contains('pa=shop%40okaxis'));
        expect(uri, contains('pn=Raju%20Kirana%20%26%20Stores'));
        expect(uri, contains('am=123.40'));
        expect(uri, contains('cu=INR'));
        expect(uri, contains('tn=INV%2042%20%2F%20due'));

        final parsed = Uri.parse(uri);
        expect(parsed.scheme, 'upi');
        expect(parsed.host, 'pay');
        expect(parsed.queryParameters['pa'], 'shop@okaxis');
        expect(parsed.queryParameters['pn'], 'Raju Kirana & Stores');
        expect(parsed.queryParameters['am'], '123.40');
        expect(parsed.queryParameters['cu'], 'INR');
        expect(parsed.queryParameters['tn'], 'INV 42 / due');
      },
    );

    test('omits amount when it is zero or negative', () {
      final zero = UpiPaymentHelper.buildPaymentUri(
        vpa: 'shop@okaxis',
        payeeName: 'Store',
        amount: 0,
      );
      expect(Uri.parse(zero).queryParameters.containsKey('am'), isFalse);

      final negative = UpiPaymentHelper.buildPaymentUri(
        vpa: 'shop@okaxis',
        amount: -10,
      );
      expect(Uri.parse(negative).queryParameters.containsKey('am'), isFalse);
    });

    test('returns empty for blank or invalid VPAs', () {
      expect(
        UpiPaymentHelper.buildPaymentUri(
          vpa: '',
          payeeName: 'Store',
          amount: 10,
        ),
        '',
      );
      expect(
        UpiPaymentHelper.buildPaymentUri(
          vpa: 'bad vpa',
          payeeName: 'Store',
          amount: 10,
        ),
        '',
      );
    });

    test('defaults currency to INR and omits empty optional fields', () {
      final uri = UpiPaymentHelper.buildPaymentUri(vpa: 'shop@okaxis');
      final parsed = Uri.parse(uri);
      expect(parsed.queryParameters['cu'], 'INR');
      expect(parsed.queryParameters.containsKey('pn'), isFalse);
      expect(parsed.queryParameters.containsKey('tn'), isFalse);
      expect(parsed.queryParameters['am'], isNull);
    });

    test('rejects non-finite amounts and invalid currency codes', () {
      final nanAmt = UpiPaymentHelper.buildPaymentUri(
        vpa: 'shop@okaxis',
        amount: double.nan,
      );
      expect(Uri.parse(nanAmt).queryParameters.containsKey('am'), isFalse);

      final infAmt = UpiPaymentHelper.buildPaymentUri(
        vpa: 'shop@okaxis',
        amount: double.infinity,
      );
      expect(Uri.parse(infAmt).queryParameters.containsKey('am'), isFalse);

      expect(
        UpiPaymentHelper.buildPaymentUri(vpa: 'shop@okaxis', currency: '12'),
        '',
      );
      expect(
        UpiPaymentHelper.payloadForCustomerDue(
          settings: const BillingSettings(upiId: 'shop@okaxis'),
          amount: double.infinity,
        ),
        '',
      );
    });
  });

  group('UpiPaymentHelper invoice payloads', () {
    const settings = BillingSettings(
      businessName: 'Demo Shop',
      upiId: 'shop@okaxis',
    );

    test('builds a dynamic QR payload for unpaid and partial invoices', () {
      final unpaid = UpiPaymentHelper.payloadForInvoice(
        invoice: _invoice(),
        settings: settings,
      );
      expect(unpaid, contains('am=250.00'));
      expect(Uri.parse(unpaid).queryParameters['tn'], 'INV-0042');

      final partial = UpiPaymentHelper.payloadForInvoice(
        invoice: _invoice(amountPaid: 50, status: InvoiceStatus.partiallyPaid),
        settings: settings,
      );
      expect(Uri.parse(partial).queryParameters['am'], '200.00');
    });

    test('omits the QR when UPI is unset, invalid, or nothing is due', () {
      expect(
        UpiPaymentHelper.payloadForInvoice(
          invoice: _invoice(),
          settings: const BillingSettings(businessName: 'Demo Shop'),
        ),
        '',
      );
      expect(
        UpiPaymentHelper.payloadForInvoice(
          invoice: _invoice(),
          settings: const BillingSettings(upiId: 'not-valid'),
        ),
        '',
      );
      expect(
        UpiPaymentHelper.payloadForInvoice(
          invoice: _invoice(status: InvoiceStatus.paid, amountPaid: 250),
          settings: settings,
        ),
        '',
      );
      expect(
        UpiPaymentHelper.payloadForInvoice(
          invoice: _invoice(type: InvoiceType.purchase),
          settings: settings,
        ),
        '',
      );
    });

    test(
      'builds a customer-due collect link only when amount and VPA are set',
      () {
        final uri = UpiPaymentHelper.payloadForCustomerDue(
          settings: settings,
          amount: 800,
          transactionNote: 'Asha',
        );
        expect(Uri.parse(uri).queryParameters['am'], '800.00');
        expect(
          UpiPaymentHelper.payloadForCustomerDue(settings: settings, amount: 0),
          '',
        );
      },
    );
  });

  group('BillingSettings upiId compatibility', () {
    test('reads missing and null upiId as empty', () {
      expect(BillingSettings.fromMap(const {}).upiId, '');
      expect(BillingSettings.fromMap(const {'upiId': null}).upiId, '');
      expect(
        BillingSettings.fromMap(const {'upiId': 'shop@okaxis'}).upiId,
        'shop@okaxis',
      );
    });
  });
}
