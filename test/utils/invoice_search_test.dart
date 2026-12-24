import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/invoice_search.dart';

void main() {
  test('finds the bill number in the reason of a stock change', () {
    for (final (reason, number) in [
      ('INV #INV-0001', 'INV-0001'),
      ('Cancelled INV #INV-0001', 'INV-0001'),
      ('INV #INV-0001: kept-aside stock used', 'INV-0001'),
      ('Count corrected at sale, INV #SK/26-27/0042', 'SK/26-27/0042'),
      ('inv # 17.', '17'),
      // Letters with a space in them, which older settings allowed.
      ('INV #SK 26-0001', 'SK 26-0001'),
      ('Cancelled INV #MY SHOP 26-0001', 'MY SHOP 26-0001'),
      ('INV #SK 26-0001: kept-aside stock used', 'SK 26-0001'),
      ('INV #INV-0001 broken box', 'INV-0001'),
      ('Gift', null),
      ('', null),
    ]) {
      expect(invoiceNumberFromStockReason(reason), number, reason: reason);
    }
  });
}
