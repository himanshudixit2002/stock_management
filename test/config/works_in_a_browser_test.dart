import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Slips that every test here lets through, because tests do not run in a
/// browser.
void main() {
  test('no shift by more than 30 bits: in a browser 1 << 32 is 0', () {
    final wide = RegExp(r'1 << (3[1-9]|[4-9]\d)');
    final found = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final (i, line) in file.readAsLinesSync().indexed)
            if (!line.trimLeft().startsWith('//') && wide.hasMatch(line))
              '${file.path}:${i + 1}',
    ];
    expect(found, isEmpty, reason: 'Random().nextInt(1 << 32) throws there');
  });
}
