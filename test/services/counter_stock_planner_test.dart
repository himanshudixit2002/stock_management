import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/counter_stock_planner.dart';

ProductStockPlan plan(
  Map<String, dynamic> product,
  List<StockDemand> demands, {
  bool allowShort = false,
}) => planCounterStock(
  productId: 'p1',
  productName: 'Tea',
  productData: product,
  demands: demands,
  defaultLocation: 'Main',
  allowShort: allowShort,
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
}
