import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/signup_defaults.dart';

void main() {
  group('signupDisplayName', () {
    test('keeps a typed name', () {
      expect(
        signupDisplayName(email: 'priya@shop.com', name: 'Priya Sharma'),
        'Priya Sharma',
      );
    });

    test('falls back to the email local-part', () {
      expect(signupDisplayName(email: 'priya@shop.com'), 'priya');
    });

    test('uses a stable fallback when email has no local-part', () {
      expect(signupDisplayName(email: '@shop.com'), 'Shop owner');
    });
  });

  group('signupCompanyName', () {
    test('keeps a typed business name', () {
      expect(signupCompanyName('Acme Distributors'), 'Acme Distributors');
    });

    test('defaults a blank business name so signup is not blocked', () {
      expect(signupCompanyName('  '), kDefaultSignupCompanyName);
    });
  });
}
