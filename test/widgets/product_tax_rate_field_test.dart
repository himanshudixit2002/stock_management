import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/widgets/product_tax_rate_field.dart';

void main() {
  testWidgets('offers the usual rate, and hands back null for it', (
    tester,
  ) async {
    double? rate = 5;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductTaxRateField(
            label: 'GST rate',
            rate: rate,
            defaultRate: 18,
            onChanged: (value) => rate = value,
          ),
        ),
      ),
    );
    expect(find.text('5%'), findsOneWidget);
    await tester.tap(find.byKey(const Key('product-tax-rate')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usual rate, 18%').last);
    await tester.pumpAndSettle();
    expect(rate, isNull);
  });

  test('a product without a rate keeps none, and nil is a rate', () {
    ProductModel read(Map<String, dynamic> map) =>
        ProductModel.fromMap({'name': 'x', ...map}, 'p');
    expect(read({}).taxRate, isNull);
    expect(read({'taxRate': 0}).taxRate, 0);
    expect(read({'taxRate': -4}).taxRate, isNull);
    expect(read({'taxRate': 5}).toMap()['taxRate'], 5);
  });

  test('the counter settings are off unless set', () {
    final old = BillingSettings.fromMap(const {});
    expect(old.allowSaleBeyondStock, isFalse);
    expect(old.posMaxDiscountPercent, 0);
    final set = BillingSettings.fromMap(
      old
          .copyWith(allowSaleBeyondStock: true, posMaxDiscountPercent: 12.5)
          .toMap(),
    );
    expect(set.allowSaleBeyondStock, isTrue);
    expect(set.posMaxDiscountPercent, 12.5);
  });
}
