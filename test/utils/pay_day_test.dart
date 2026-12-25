import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/pay_day.dart';

void main() {
  test('on the 5th, when the salary comes', () {
    for (final (sold, due) in [
      (DateTime(2026, 1, 4, 18), DateTime(2026, 1, 5, 18)),
      // On the day itself they have paid already. The next one is meant.
      (DateTime(2026, 1, 5, 9), DateTime(2026, 2, 5, 9)),
      (DateTime(2026, 1, 31), DateTime(2026, 2, 5)),
      (DateTime(2026, 12, 25), DateTime(2027, 1, 5)),
    ]) {
      expect(dueDateFor(day: sold, payDay: 5, termDays: 15), due);
    }
    expect(
      dueDateFor(day: DateTime(2026, 1, 30), payDay: 31),
      DateTime(2026, 2, 28),
    );
  });

  test('else their own days, else those of the shop, else no day', () {
    final day = DateTime(2026, 2, 20);
    expect(
      dueDateFor(day: day, termDays: 7, shopDays: 30),
      DateTime(2026, 2, 27),
    );
    expect(dueDateFor(day: day, shopDays: 30), DateTime(2026, 3, 22));
    expect(dueDateFor(day: day), day);
  });

  test('in words', () {
    expect(payRuleWords(payDay: 1), 'on the 1st of the month');
    expect(payRuleWords(termDays: 15), 'after 15 days');
    expect(payRuleWords(), '');
    expect(
      [2, 3, 4, 11, 12, 13, 21, 22, 23].map(nth).join(' '),
      '2nd 3rd 4th 11th 12th 13th 21st 22nd 23rd',
    );
  });
}
