import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/gst_helpers.dart';

void main() {
  group('GstHelpers', () {
    test('validates GSTIN format strictly', () {
      expect(GstHelpers.isValidGstin('27AAPFU0939F1ZV'), isTrue);
      expect(GstHelpers.isValidGstin('27aapfu0939f1zv'), isTrue);
      expect(GstHelpers.isValidGstin('27AAPFU0939F1'), isFalse);
      // Empty is allowed because GSTIN is optional on B2C/unregistered parties.
      expect(GstHelpers.isValidGstin(''), isTrue);
    });

    test('extracts state codes from GSTIN, code, or state name', () {
      expect(GstHelpers.stateCodeOf('27AAPFU0939F1ZV'), '27');
      expect(GstHelpers.stateCodeOf('29'), '29');
      expect(GstHelpers.stateCodeOf('Maharashtra'), '27');
      expect(GstHelpers.stateCodeOf(''), '');
    });

    test('detects intra-state vs inter-state supply', () {
      expect(
        GstHelpers.isInterStateSupply(
          sellerGstin: '27AAPFU0939F1ZV',
          partyGstin: '27BBBBB1111B1Z2',
        ),
        isFalse,
      );
      expect(
        GstHelpers.isInterStateSupply(
          sellerState: '27',
          placeOfSupply: '29',
        ),
        isTrue,
      );
      // Missing either state defaults safely to intra-state.
      expect(
        GstHelpers.isInterStateSupply(
          sellerState: '27',
          placeOfSupply: '',
        ),
        isFalse,
      );
    });

    test('splits odd-paisa intra-state tax without losing a paisa', () {
      final intra = GstHelpers.splitTax(1.01, isInterState: false);
      expect(intra.cgst, closeTo(0.51, 0.0001));
      expect(intra.sgst, closeTo(0.50, 0.0001));
      expect(intra.igst, 0.0);
      expect(intra.total, closeTo(1.01, 0.0001));

      final inter = GstHelpers.splitTax(18.0, isInterState: true);
      expect(inter.cgst, 0.0);
      expect(inter.sgst, 0.0);
      expect(inter.igst, closeTo(18.0, 0.0001));
    });

    test('builds UPI payment URI with encoded parameters', () {
      final uri = GstHelpers.buildUpiPaymentUri(
        upiId: 'merchant@upi',
        payeeName: 'My Store',
        amount: 123.45,
        transactionNote: 'INV-0001',
      );
      expect(uri, startsWith('upi://pay?'));
      final parsed = Uri.parse(uri);
      expect(parsed.queryParameters['pa'], 'merchant@upi');
      expect(parsed.queryParameters['pn'], 'My Store');
      expect(parsed.queryParameters['am'], '123.45');
      expect(parsed.queryParameters['tn'], 'INV-0001');
      expect(parsed.queryParameters['cu'], 'INR');
    });
  });
}
