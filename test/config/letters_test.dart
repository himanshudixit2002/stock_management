import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';

/// What is printed, and what is drawn, has lettering of its own.
const _notPages = [
  'lib/config/theme.dart',
  'lib/services/',
  'lib/widgets/brand/',
  'lib/widgets/chiku/',
  'lib/widgets/guide/job_plays.dart',
  'lib/widgets/guide/job_scene.dart',
  'lib/widgets/khata/khata_share.dart',
  'lib/widgets/khata/khata_picture.dart',
  'lib/screens/setup/scenes/',
  'lib/screens/labels/label_picture.dart',
  // Only opens the app for measuring. Never in the repository.
  'lib/main_audit.dart',
];

Iterable<(String, String)> _pages() sync* {
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    if (_notPages.any(file.path.startsWith)) continue;
    yield (file.path, file.readAsStringSync());
  }
}

/// Every plain number in what follows [name], up to the end of that argument.
Iterable<(int line, double size)> _numbers(String code, RegExp name) sync* {
  final number = RegExp(r'(?<![\w.])\d+(?:\.\d+)?(?![\w.])');
  for (final match in name.allMatches(code)) {
    var depth = 0;
    var end = match.end;
    for (; end < code.length; end++) {
      final c = code[end];
      if ('([{'.contains(c)) depth++;
      if (')]}'.contains(c)) {
        if (depth == 0) break;
        depth--;
      }
      if (depth == 0 && (c == ',' || c == ';')) break;
    }
    final line = '\n'.allMatches(code.substring(0, match.start)).length + 1;
    for (final n in number.allMatches(code.substring(match.end, end))) {
      yield (line, double.parse(n[0]!));
    }
  }
}

void main() {
  test('no page has a size of letters of its own', () {
    final others = <String>[];
    var seen = 0;
    for (final (path, code) in _pages()) {
      for (final (what, name) in [
        ('fontSize', RegExp(r'\bfontSize:\s*')),
        ('display', RegExp(r'\bAppTheme\.display\(\s*')),
      ]) {
        for (final (line, size) in _numbers(code, name)) {
          seen++;
          // A field that must not be seen has none, and a share of a size that
          // is worked out is no size.
          if (size < 3 || Letters.all.contains(size)) continue;
          others.add('$path:$line $what $size');
        }
      }
    }
    expect(seen, greaterThan(800), reason: 'the test still finds them');
    expect(others, isEmpty, reason: 'take one of Letters');
  });

  test('nothing has a star: what may stay empty says so', () {
    final stars = <String>[];
    for (final (path, code) in _pages()) {
      // There a star stands for a name.
      if (path.endsWith('platform_log_words.dart')) continue;
      for (final (i, line) in code.split('\n').indexed) {
        if (RegExp(r"[A-Za-z?)] \*'").hasMatch(line))
          stars.add('$path:${i + 1}');
      }
    }
    expect(stars, isEmpty, reason: 'write "(optional)" on the others');
  });

  test('reading text has two weights', () {
    final others = <String>[];
    for (final (path, code) in _pages()) {
      for (final (i, line) in code.split('\n').indexed) {
        final weight = RegExp(
          r'fontWeight:.*FontWeight\.(w[1235789]00|bold|normal)',
        ).firstMatch(line);
        if (weight == null) continue;
        // Headings are Anek, which comes in w700 and w800 only.
        final near = code
            .split('\n')
            .sublist(
              (i - 6).clamp(0, i),
              (i + 6).clamp(0, code.split('\n').length),
            )
            .join('\n');
        if (near.contains('displayFamily') ||
            RegExp(r'headline(Large|Medium|Small)|titleLarge').hasMatch(near)) {
          continue;
        }
        others.add('$path:${i + 1} ${weight[1]}');
      }
    }
    expect(others, isEmpty, reason: 'w400 to read, w600 for a name');
  });

  test('a heading is as heavy as its size says', () {
    expect(AppTheme.display(Letters.title).fontWeight, FontWeight.w700);
    expect(AppTheme.display(Letters.deskTitle).fontWeight, FontWeight.w800);
    final theme = AppTheme.lightTheme.textTheme;
    for (final style in [
      theme.displayLarge, theme.displayMedium, theme.displaySmall, //
      theme.headlineLarge, theme.headlineMedium, theme.headlineSmall,
      theme.titleLarge, theme.titleMedium, theme.titleSmall,
      theme.bodyLarge, theme.bodyMedium, theme.bodySmall,
      theme.labelLarge, theme.labelMedium, theme.labelSmall,
    ]) {
      expect(Letters.all, contains(style!.fontSize));
    }
  });
}
