import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/services/who_sells.dart';

void main() {
  final day = DateTime(2026, 12, 25);
  VendorModel supplier(String id, {bool active = true}) => VendorModel(
    id: id,
    name: '$id ji',
    isActive: active,
    createdAt: day,
    updatedAt: day,
  );
  final suppliers = {
    for (final one in [
      supplier('gupta'),
      supplier('verma'),
      supplier('sharma'),
      supplier('jain'),
      supplier('gone', active: false),
    ])
      one.id: one,
  };

  List<String> others(ProductModel product) => [
    for (final one in otherSellers(product, suppliers, notFrom: 'gupta'))
      one.id,
  ];

  test('who else has brought it, the last one first', () {
    expect(
      others(
        ProductModel(
          id: 'sugar',
          name: 'Sugar',
          categoryId: '',
          quantity: 0,
          preferredVendorId: 'gupta',
          lastVendorId: 'jain',
          vendorPrices: const {
            'gupta': 42,
            'verma': 43,
            'sharma': 41,
            'gone': 39,
            'deleted': 40,
          },
          vendorPriceDays: {
            'gupta': day,
            'verma': day.subtract(const Duration(days: 9)),
            'sharma': day.subtract(const Duration(days: 40)),
          },
          createdAt: day,
          updatedAt: day,
        ),
      ),
      ['verma', 'sharma', 'jain'],
    );
  });

  test('nobody, when only one ever has', () {
    expect(
      others(
        ProductModel(
          id: 'sugar',
          name: 'Sugar',
          categoryId: '',
          quantity: 0,
          preferredVendorId: 'gupta',
          vendorPrices: const {'gupta': 42},
          createdAt: day,
          updatedAt: day,
        ),
      ),
      isEmpty,
    );
  });
}
