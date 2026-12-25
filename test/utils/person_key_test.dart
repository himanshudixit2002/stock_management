import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/person_key.dart';

void main() {
  test('a number can be read aloud and typed', () {
    final random = Random(7);
    final made = {for (var i = 0; i < 2000; i++) PersonKey.newNumber(random)};
    expect(made, hasLength(2000));
    for (final number in made) {
      expect(number, matches(RegExp(r'^[A-HJ-NP-Z2-9]{8}$')));
    }
  });

  test('digits are six, and never the ones people try first', () {
    final random = Random(3);
    for (var i = 0; i < 5000; i++) {
      final digits = PersonKey.newDigits(random);
      expect(digits, matches(RegExp(r'^\d{6}$')));
      expect(PersonKey.isEasy(digits), isFalse, reason: digits);
    }
    for (final easy in ['000000', '123456', '987654', '121212', '111112']) {
      expect(PersonKey.isEasy(easy), isTrue, reason: easy);
    }
    expect(PersonKey.isEasy('471902'), isFalse);
  });

  test('a number is read as people write it', () {
    for (final typed in [
      'KX7M2QPA',
      'kx7m 2qpa',
      ' KX7M-2QPA ',
      'https://smartshelfkart.com/app?key=KX7M2QPA',
      'https://smartshelfkart.com/app?key=kx7m2qpa#/',
    ]) {
      expect(PersonKey.read(typed), 'KX7M2QPA', reason: typed);
    }
    for (final other in [
      '',
      'KX7M2QP',
      'KX7M2QPAB',
      'KX7M2QP0',
      '8901030874413',
      'https://smartshelfkart.com/app?go=start',
      'https://example.test/app?key=1',
      'hello there',
    ]) {
      expect(PersonKey.read(other), isNull, reason: other);
    }
    expect(PersonKey.shown('KX7M2QPA'), 'KX7M 2QPA');
  });

  test('the account behind a key leads back to it, a real email does not', () {
    final address = PersonKey.addressOf('KX7M2QPA');
    expect(address, address.toLowerCase(), reason: 'Firebase stores it so');
    expect(PersonKey.numberOf(address), 'KX7M2QPA');
    expect(PersonKey.isKey(address), isTrue);
    for (final email in ['ravi@gmail.com', 'kx7m2qpa@gmail.com', '', 'x']) {
      expect(PersonKey.isKey(email), isFalse, reason: email);
    }
  });

  test('the password is not the digits alone, and differs for each key', () {
    final one = PersonKey.passwordOf('KX7M2QPA', '471902');
    expect(one, isNot(PersonKey.passwordOf('KX7M2QPB', '471902')));
    expect(one, contains('471902'));
    expect(one.length, greaterThan(12));
  });

  test('the link holds the number, and never the digits', () {
    final link = PersonKey.linkFor('KX7M2QPA').toString();
    expect(link, 'https://smartshelfkart.com/app?key=KX7M2QPA');
  });
}
