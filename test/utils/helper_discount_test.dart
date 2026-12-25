import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/utils/helper_discount.dart';

void main() {
  test('a lower price and a discount count alike', () {
    expect(reductionPercent(usual: 200, asked: 180), 10);
    expect(reductionPercent(usual: 200, asked: 200), 0);
    expect(reductionPercent(usual: 200, asked: 250), 0);
    expect(reductionPercent(usual: 0, asked: 0), 0);
  });

  String? asks(double off, double limit, {bool admin = false}) =>
      discountProblem(
        off,
        BillingSettings(posMaxDiscountPercent: limit),
        isAdmin: admin,
        askOwner: 'Ask Ramesh',
      );

  test('up to the limit is fine, more is for the owner', () {
    expect(asks(10, 10), isNull);
    expect(asks(10.02, 10), 'You can give up to 10% off. Ask Ramesh for more.');
    expect(asks(8, 7.5), contains('up to 7.5% off'));
    expect(asks(50, 10, admin: true), isNull);
    expect(asks(50, 0), isNull, reason: 'the shop has no limit');
  });
}
