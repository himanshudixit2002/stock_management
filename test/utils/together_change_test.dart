import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/unit_conversion_rule.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/services/stock_plan.dart';
import 'package:stock_management/utils/together_change.dart';

final _now = DateTime(2026, 12, 25, 15);

ProductModel _product(
  String id, {
  String kind = 'Snacks',
  String company = '',
  int limit = 10,
  int inBox = 1,
  String unit = 'pcs',
  int left = 40,
  int daysOld = 90,
}) => ProductModel(
  id: id,
  name: 'Product $id',
  categoryId: kind.toLowerCase(),
  categoryName: kind,
  company: company,
  quantity: left,
  lowStockThreshold: limit,
  baseUnit: unit,
  unit: unit,
  unitsPerPack: inBox,
  createdAt: _now.subtract(Duration(days: daysOld)),
  updatedAt: _now,
);

CategoryModel _kind(String name) =>
    CategoryModel(id: name.toLowerCase(), name: name, createdAt: _now);

void main() {
  test('writes only what is new, and says what it was', () {
    final change = TogetherChange(
      category: _kind('Biscuits'),
      company: 'Parle',
      supplier: VendorModel(
        id: 'v1',
        name: 'Sharma Traders',
        createdAt: _now,
        updatedAt: _now,
      ),
      limit: 24,
    );
    final line = change.of(_product('a', company: 'Parle'));
    expect(line.fields, {
      'categoryId': 'biscuits',
      'categoryName': 'Biscuits',
      'preferredVendorId': 'v1',
      'preferredVendorName': 'Sharma Traders',
      'lowStockThreshold': 24,
    });
    expect(line.words, [
      ('Snacks', 'Biscuits'),
      ('none', 'Sharma Traders'),
      ('limit 10', '24'),
    ]);
    expect(
      change.title,
      'Category Biscuits, company Parle, supplier Sharma Traders, '
      'low stock limit 24',
    );
    // Like that already.
    final same = TogetherChange(category: _kind('Snacks'), limit: 10);
    expect(same.of(_product('a')).changes, isFalse);
    expect(same.of(_product('a')).words, isEmpty);
    expect(const TogetherChange().isEmpty, isTrue);
    expect(const TogetherChange(limit: 0).of(_product('a')).fields, {
      'lowStockThreshold': 0,
    });
    expect(const TogetherChange(days: 7).title, 'Low stock limit for 7 days');
  });

  test('tells when the box changes with the kind', () {
    UnitConversionRule rule({int inBox = 10, String unit = 'pcs'}) =>
        UnitConversionRule(
          id: 'r',
          categoryId: 'biscuits',
          packUnit: 'box',
          baseUnit: unit,
          unitsPerPack: inBox,
        );
    TogetherLine move(ProductModel p, UnitConversionRule by) =>
        TogetherChange(category: _kind('Biscuits'), rules: [by]).of(p);

    final boxed = move(_product('a', inBox: 12), rule());
    expect(boxed.warns, 'Its box changes too: from 12 to 10 pcs');
    expect(boxed.fields['unitsPerPack'], 10);
    final loose = move(_product('a'), rule());
    expect(loose.warns, 'It comes by the box of 10 then');
    expect(move(_product('a', inBox: 10), rule()).warns, isEmpty);
    // Counting the stock anew is not done by the way.
    final counted = move(_product('a', unit: 'box'), rule());
    expect(counted.warns, contains('Unit conversions'));
    expect(counted.fields.containsKey('unitsPerPack'), isFalse);
    // A new limit alone does not touch the box.
    final limit = TogetherChange(
      limit: 3,
      rules: [rule()],
    ).of(_product('a', kind: 'Biscuits', inBox: 12));
    expect(limit.fields.keys, ['lowStockThreshold']);
    expect(limit.warns, isEmpty);
  });

  test('a limit that is enough for some days, by what sells', () {
    final products = [
      _product('chai'),
      _product('soap'),
      _product('rice'),
      _product('new', daysOld: 5),
    ];
    List<StockTransactionModel> sold(String id, int each, int every) => [
      for (var day = 1; day <= 60; day += every)
        StockTransactionModel(
          id: '$id$day',
          productId: id,
          type: TransactionType.stockOut,
          quantity: each,
          userId: 'u',
          date: _now.subtract(Duration(days: day)),
        ),
    ];
    final plan = StockPlan.of(products, [
      ...sold('chai', 3, 1),
      ...sold('soap', 1, 10),
      ...sold('new', 4, 1).take(4),
    ], now: _now);
    TogetherLine line(ProductModel p, int days) =>
        TogetherChange(days: days, plan: plan).of(p);

    expect(line(products[0], 7).fields, {'lowStockThreshold': 21});
    expect(line(products[0], 7).words, [('limit 10', '21')]);
    // One in ten days is one, not none.
    expect(line(products[1], 7).fields, {'lowStockThreshold': 1});
    // Nobody can say, so the old one stays, and the line tells why.
    expect(line(products[2], 7).changes, isFalse);
    expect(line(products[2], 7).keeps, 'Does not sell now. Its limit stays 10');
    expect(line(products[3], 7).changes, isFalse);
    expect(line(products[3], 7).keeps, 'Too new to say. Its limit stays 10');
  });
}
