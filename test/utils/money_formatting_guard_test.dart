import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Screens and bills that built their own money format showed ₹328,381.20 next
/// to ₹3,28,381.20. Only `Money` knows how a currency is grouped, so nothing
/// else may build a money format.
void main() {
  test('only Money decides how an amount is grouped', () {
    final ownFormat = RegExp(
      // NumberFormat.currency(...) and its relatives.
      r'NumberFormat\s*\.\s*\w*[cC]urrency\w*\('
      // A fixed pattern with paise, such as '#,##0.00'.
      r"|NumberFormat\(\s*'[^'$]*0\.0"
      // A symbol joined to a bare number, such as '$symbol${x.toStringAsFixed(2)}'.
      r'|(?:[sS]ym|[sS]ymbol|₹)\}?\$\{[^}]*(?:toStringAsFixed|\.format)\(',
    );
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (file.path.endsWith('utils/currency.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in ownFormat.allMatches(source)) {
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('${file.path}:${line + 1}  ${match.group(0)}');
      }
    }
    expect(offenders, isEmpty, reason: 'Use Money instead.');
  });
}
