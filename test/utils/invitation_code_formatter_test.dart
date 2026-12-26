import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/person_key.dart';

// Somebody types the code of their invitation from a message or a piece of paper. It
// looks as it does there while they type, and the cursor stays where they are.

void main() {
  const formatter = InvitationCodeFormatter();

  TextEditingValue at(String marked) => TextEditingValue(
    text: marked.replaceFirst('|', ''),
    selection: TextSelection.collapsed(offset: marked.indexOf('|')),
  );
  String shown(TextEditingValue value) =>
      '${value.text.substring(0, value.selection.end)}|'
      '${value.text.substring(value.selection.end)}';
  String step(String before, String after) =>
      shown(formatter.formatEditUpdate(at(before), at(after)));

  test('letter by letter it becomes what stands on the ticket', () {
    var now = '|';
    for (final (key, then) in [
      ('k', 'K|'),
      ('x', 'KX|'),
      ('7', 'KX7|'),
      ('m', 'KX7M|'),
      ('2', 'KX7M 2|'),
      ('q', 'KX7M 2Q|'),
      ('p', 'KX7M 2QP|'),
      ('a', 'KX7M 2QPA|'),
      // There is no ninth.
      ('b', 'KX7M 2QPA|'),
    ]) {
      now = step(now, now.replaceFirst('|', '$key|'));
      expect(now, then);
    }
  });

  test('a sign in the middle goes and comes without moving the cursor', () {
    expect(step('KX7M 2Q|PA', 'KX7M 2|PA'), 'KX7M 2|PA');
    expect(step('KX7M 2|PA', 'KX7M 2q|PA'), 'KX7M 2Q|PA');
    expect(step('KX7|M 2QPA', 'KX|M 2QPA'), 'KX|M2 QPA');
    // Over the gap: one step back, and the next one takes the letter.
    expect(step('KX7M |2QPA', 'KX7M|2QPA'), 'KX7M| 2QPA');
    expect(step('KX7M 2|', 'KX7M |'), 'KX7M|');
    expect(step('|', '-|'), '|');
  });

  test('out of what is pasted it takes the code', () {
    for (final text in [
      'KX7M2QPA',
      'kx7m-2qpa',
      ' KX7M 2QPA ',
      'https://smartshelfkart.com/app?invite=KX7M2QPA',
      'You are invited to SmartShelfKart.\n\nOpen your shop here:\n'
          'https://smartshelfkart.com/app?invite=KX7M2QPA\n\nIt is free.',
    ]) {
      expect(step('|', '$text|'), 'KX7M 2QPA|', reason: text);
    }
    // The code of a shop is short, and is told apart by whoever reads it.
    expect(step('|', 'CHAI42|'), 'CHAI 42|');
    // What has none in it is not cut down to something that looks like one.
    expect(step('|', 'Good morning, Asha|'), 'Good morning, Asha|');
    expect(
      step('Good morning, Asha|', 'Good morning, Ash|'),
      'Good morning, Ash|',
    );
  });
}
