import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/validators.dart';

void main() {
  group('validateLocationName', () {
    test('takes what shops really write', () {
      for (final name in ['Shop No. 2', 'Rack 1.2', '1st floor/left', 'A*']) {
        expect(validateLocationName(name), isNull, reason: name);
      }
    });

    test('rejects the signs that part places in a file and in the history', () {
      for (final name in ['Shop: old', 'Shop, back', 'a;b', 'Shop → Godown']) {
        expect(validateLocationName(name), isNotNull, reason: name);
      }
    });

    test('rejects Firestore reserved __name__ style keys', () {
      expect(validateLocationName('__proto__'), isNotNull);
    });

    test('accepts ordinary warehouse names', () {
      for (final name in ['Main', 'Rack A', 'Aisle 3', 'Cold Store 2']) {
        expect(validateLocationName(name), isNull, reason: name);
      }
    });

    test('requires a value', () {
      expect(validateLocationName(''), isNotNull);
      expect(validateLocationName('   '), isNotNull);
      expect(validateLocationName(null), isNotNull);
    });
  });
}
