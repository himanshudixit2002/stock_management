import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/stock_places.dart';

void main() {
  test('stock without a place is not lost when more comes in', () {
    final places = placesBeforeAdding({'quantity': 20}, 'Shop');
    places['Shop'] = (places['Shop'] ?? 0) + 5;
    expect(places, {'Shop': 25});
  });

  test('stock with places stays where it is', () {
    expect(
      placesBeforeAdding({
        'quantity': 30,
        'locationQuantities': {'Shop': 10, 'Godown': 20, 'Old shelf': 0},
      }, 'Rack 1.2'),
      {'Shop': 10, 'Godown': 20},
    );
  });

  test('nothing is made up for a product that has none', () {
    expect(placesBeforeAdding({'quantity': 0}, 'Shop'), isEmpty);
    expect(placesBeforeAdding({'quantity': -3}, 'Shop'), isEmpty);
    expect(placesBeforeAdding(null, 'Shop'), isEmpty);
  });
}
