import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/money_input.dart';

void main() {
  test('an amount is read however it was written', () {
    for (final (text, amount) in const [
      ('2000', 2000.0),
      ('2,000', 2000.0),
      ('1,00,000.50', 100000.5),
      ('₹ 2,000', 2000.0),
      ('Rs. 40', 40.0),
      (' 12.5 ', 12.5),
      ('५००', 500.0),
      ('২৫', 25.0),
      ('0', 0.0),
      ('.5', 0.5),
    ]) {
      expect(readAmount(text), amount, reason: text);
    }
    for (final text in ['', '  ', 'tea', '-', '1.2.3', 'Infinity', 'NaN']) {
      expect(readAmount(text), isNull, reason: text);
    }
  });

  test('a field keeps only what belongs to an amount', () {
    String typed(String text) {
      var now = TextEditingValue.empty;
      for (final rune in text.runes) {
        final more = now.text + String.fromCharCode(rune);
        now = const AmountInput().formatEditUpdate(
          now,
          TextEditingValue(
            text: more,
            selection: TextSelection.collapsed(offset: more.length),
          ),
        );
      }
      return now.text;
    }

    expect(typed('2,000'), '2000');
    expect(typed('12.345'), '12.34');
    expect(typed('1..5'), '1.5');
    expect(typed('५००'), '500');
    expect(typed('123456789'), '12345678');
    expect(typed('₹40'), '40');
  });

  test('what was pasted is read whole, not up to the first comma', () {
    final now = const AmountInput().formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: '₹ 1,00,000.75',
        selection: TextSelection.collapsed(offset: 13),
      ),
    );
    expect(now.text, '100000.75');
    expect(now.selection.end, 9);
  });

  test('the cursor stays where it was when a comma falls away', () {
    final now = const AmountInput().formatEditUpdate(
      const TextEditingValue(text: '2000'),
      const TextEditingValue(
        text: '2,000',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    expect(now.text, '2000');
    expect(now.selection.end, 1);
  });
}
