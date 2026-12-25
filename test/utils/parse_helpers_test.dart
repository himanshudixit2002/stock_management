import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/services/shop_money.dart';
import 'package:stock_management/utils/khata.dart';
import 'package:stock_management/utils/parse_helpers.dart';

// One record nobody can read must not take the lists of the whole shop with it.
void main() {
  test('a number that does not end is no number', () {
    for (final no in [double.nan, double.infinity, -double.infinity, 'NaN']) {
      expect(safeInt(no, 7), 7);
      expect(safeDouble(no, 7), 7);
      expect(safeNullableDouble(no), isNull);
    }
    expect(safeInt(2.9), 2);
    expect(safeDouble('2.5'), 2.5);
  });

  test('a slip and a product with such a number are read, and add up', () {
    final slip = ReceiptModel.fromMap({
      'partyId': 'a',
      'amount': double.infinity,
      'ways': [
        {'method': 'cash', 'amount': double.nan},
        {'method': 'upi', 'amount': 40},
      ],
      'spread': [
        {
          'to': 'old',
          'ways': [
            {'method': 'upi', 'amount': 40},
          ],
          'letGo': double.nan,
        },
      ],
    }, 'r1');
    expect(toPaise(slip.amount), 0);
    expect(moneyOffBills([slip]).map((m) => m.amount), [40]);
    expect(shopMoney(bills: const [], slips: [slip]).map((m) => m.amount), [
      40,
    ]);
    expect(
      ProductModel.fromMap({
        'name': 'Soap',
        'quantity': double.nan,
      }, 'p').quantity,
      0,
    );
  });

  test('what is no line in a list is passed over', () {
    final back = ReturnModel.fromMap({
      'type': 'vendorReturn',
      'items': [
        'x',
        {'productId': 'soap', 'quantity': 2},
        null,
      ],
      'stockAppliedLines': 'x',
    }, 'r');
    expect(back.items.map((item) => item.productId), ['soap']);
    expect(back.stockAppliedLines, isEmpty);
    expect(
      TransferOrderModel.fromMap({'openings': 'x'}, 't').openings,
      isEmpty,
    );
  });
}
