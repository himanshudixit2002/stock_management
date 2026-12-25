import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/shop_barcode.dart';

void main() {
  test('the pack in a carton', () {
    for (final (carton, pack) in [
      // The example of GS1 itself.
      ('10614141000415', '0614141000418'),
      ('18901030000017', '8901030000010'),
      ('28901030000014', '8901030000010'),
      // A long code says 01 first, and more behind it.
      ('0118901030000017', '8901030000010'),
      ('(01)18901030000017(10)L42', '8901030000010'),
      (']C1011890103000001717270131', '8901030000010'),
    ]) {
      expect(packInCarton(carton), pack, reason: carton);
      expect(isEan13(pack), isTrue, reason: pack);
    }
  });

  test('everything else is no carton', () {
    for (final code in [
      '8901030000010', // a pack
      '18901030000019', // the last digit is wrong
      '08901030000010', // a pack with a 0 in front
      '98901030000013', // 9 is for goods that are weighed
      '1234',
      '',
      'ABC18901030000017',
    ]) {
      expect(packInCarton(code), isNull, reason: code);
    }
  });
}
