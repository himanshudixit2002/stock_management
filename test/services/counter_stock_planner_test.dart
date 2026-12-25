import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart'
    show kUnassignedHoldLocation;
import 'package:stock_management/services/counter_stock_planner.dart';

ProductStockPlan plan(
  Map<String, dynamic> product,
  List<StockDemand> demands, {
  bool allowShort = false,
  Map<String, int> own = const {},
  Map<String, int> lent = const {},
}) => planCounterStock(
  productId: 'p1',
  productName: 'Tea',
  productData: product,
  demands: demands,
  defaultLocation: 'Main',
  allowShort: allowShort,
  own: own,
  lent: lent,
);

void main() {
  test('takes stock from the named location only', () {
    final result = plan(
      {
        'quantity': 15,
        'locationQuantities': {'Main': 10, 'Warehouse': 5},
      },
      const [StockDemand(location: 'Main', quantity: 3)],
    );
    expect(result.shortages, isEmpty);
    expect(result.locationQuantities, {'Main': 7, 'Warehouse': 5});
    expect(result.quantity, 12);
  });

  test('two lines at one location are checked against it together', () {
    final result = plan(
      {
        'locationQuantities': {'Main': 5},
      },
      const [
        StockDemand(location: 'Main', quantity: 3),
        StockDemand(location: 'Main', quantity: 3),
      ],
    );
    expect(result.shortages.single.needed, 6);
    expect(result.shortages.single.available, 5);
    expect(result.shortages.single.missing, 1);
  });

  test('an emptied location is dropped, as other stock-outs do', () {
    final result = plan(
      {
        'locationQuantities': {'Main': 2, 'Warehouse': 4},
      },
      const [StockDemand(location: 'Main', quantity: 2)],
    );
    expect(result.locationQuantities, {'Warehouse': 4});
  });

  test('units on hold are not for sale', () {
    final result = plan(
      {
        'locationQuantities': {'Main': 5},
        'heldLocationQuantities': {'Main': 4},
      },
      const [StockDemand(location: 'Main', quantity: 2)],
    );
    expect(result.shortages.single.available, 1);
  });

  test('a hold with no location caps every location', () {
    final result = plan(
      {
        'locationQuantities': {'Main': 5, 'Warehouse': 1},
        'heldLocationQuantities': {'(unassigned)': 4},
      },
      const [StockDemand(location: 'Main', quantity: 3)],
    );
    expect(result.shortages.single.available, 2);
  });

  test('stock with no location sells from the default one', () {
    final result = plan(
      {'quantity': 8},
      const [StockDemand(location: 'Main', quantity: 3)],
    );
    expect(result.shortages, isEmpty);
    expect(result.locationQuantities, {'Main': 5});
  });

  test('a short count is corrected before the units leave', () {
    final result = plan(
      {
        'locationQuantities': {'Main': 1},
      },
      const [StockDemand(location: 'Main', quantity: 4)],
      allowShort: true,
    );
    expect(result.shortages, isEmpty);
    expect(result.movements.single.quantity, 4);
    expect(result.movements.single.correction, 3);
    expect(result.quantity, 0);
  });

  test('a short sale still leaves held units alone', () {
    final result = plan(
      {
        'locationQuantities': {'Main': 5},
        'heldLocationQuantities': {'Main': 5},
      },
      const [StockDemand(location: 'Main', quantity: 2)],
      allowShort: true,
    );
    expect(result.movements.single.correction, 2);
    expect(result.locationQuantities, {'Main': 5});
  });

  group('kept for others, and sold all the same', () {
    // Five stand there, three of them are kept for others.
    const tea = {
      'locationQuantities': {'Main': 5, 'Back': 2},
      'heldLocationQuantities': {'Main': 3, 'Back': 2},
    };

    test('goes last: first what is free', () {
      final result = plan(
        tea,
        const [StockDemand(location: 'Main', quantity: 2)],
        lent: {'Main': 3},
      );
      expect(result.lentUsed, isEmpty);
      expect(result.kept, {'Main': 3, 'Back': 2});
    });

    test('only for what is missing', () {
      final result = plan(
        tea,
        const [StockDemand(location: 'Main', quantity: 3)],
        lent: {'Main': 2},
      );
      expect(result.shortages, isEmpty);
      expect(result.lentUsed, {'Main': 1});
      expect(result.locationQuantities, {'Main': 2, 'Back': 2});
      expect(result.kept, {'Main': 2, 'Back': 2});
    });

    test('no more than was allowed', () {
      final result = plan(
        tea,
        const [StockDemand(location: 'Main', quantity: 5)],
        lent: {'Main': 1},
      );
      expect(result.shortages.single.missing, 2);
    });

    test('from where it lies, also when that is another place', () {
      final result = plan(
        tea,
        const [StockDemand(location: 'Main', quantity: 3)],
        lent: {'Back': 1},
      );
      expect(result.lentUsed, {'Back': 1});
      expect(
        [for (final m in result.movements) (m.location, m.quantity)],
        [('Back', 1), ('Main', 2)],
      );
      expect(result.kept, {'Main': 3, 'Back': 1});
    });

    test('kept without a place it leaves from the counter', () {
      final result = plan(
        {
          'locationQuantities': {'Main': 2},
          'heldLocationQuantities': {kUnassignedHoldLocation: 2},
        },
        const [StockDemand(location: 'Main', quantity: 1)],
        lent: {kUnassignedHoldLocation: 1},
      );
      expect(result.lentUsed, {kUnassignedHoldLocation: 1});
      expect(result.locationQuantities, {'Main': 1});
      expect(result.kept, {kUnassignedHoldLocation: 1});
    });

    test(
      'their own first, then what is free, then what is kept for others',
      () {
        final result = plan(
          {
            'locationQuantities': {'Main': 6},
            'heldLocationQuantities': {'Main': 4},
          },
          const [StockDemand(location: 'Main', quantity: 5)],
          own: {'Main': 2},
          lent: {'Main': 2},
        );
        expect(result.keptUsed, {'Main': 2});
        expect(result.lentUsed, {'Main': 1});
        expect(result.locationQuantities, {'Main': 1});
        expect(result.kept, {'Main': 1});
      },
    );

    test('and only then is a count corrected', () {
      final result = plan(
        tea,
        const [StockDemand(location: 'Main', quantity: 4)],
        lent: {'Main': 1},
        allowShort: true,
      );
      expect(result.lentUsed, {'Main': 1});
      expect(result.movements.single.correction, 1);
      expect(result.locationQuantities, {'Main': 2, 'Back': 2});
      expect(result.kept, {'Main': 2, 'Back': 2});
    });
  });
}
