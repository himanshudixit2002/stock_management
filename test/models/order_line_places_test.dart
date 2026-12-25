import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/sales_order_model.dart';

void main() {
  SOItem line(Map<String, int> from, {int sent = 0}) => SOItem(
    productId: 'p',
    quantity: 20,
    dispatchedQuantity: sent,
    sentFrom: from,
  );

  test('sent goods go back to where they came from', () {
    expect(
      line({'Godown': 6, 'Shop': 4}).placesToReturn(10, otherwise: 'Shop'),
      {'Godown': 6, 'Shop': 4},
    );
  });

  test('what the customer brought back already is not counted twice', () {
    expect(
      line({'Godown': 6, 'Shop': 4}).placesToReturn(7, otherwise: 'Shop'),
      {'Godown': 6, 'Shop': 1},
    );
    expect(line({'Godown': 6}).placesToReturn(0, otherwise: 'Shop'), isEmpty);
  });

  test('an order from before goes to the main place', () {
    expect(line({}).placesToReturn(5, otherwise: 'Shop'), {'Shop': 5});
    expect(line({'Godown': 2}).placesToReturn(5, otherwise: 'Shop'), {
      'Godown': 2,
      'Shop': 3,
    });
  });

  test('is saved with the order and read again, and old ones have none', () {
    final stored = line({'Godown': 6}).toMap();
    expect(stored['sentFrom'], {'Godown': 6});
    expect(SOItem.fromMap(stored).sentFrom, {'Godown': 6});
    expect(line({}).toMap().containsKey('sentFrom'), isFalse);
    expect(SOItem.fromMap(const {'productId': 'p'}).sentFrom, isEmpty);
  });
}
