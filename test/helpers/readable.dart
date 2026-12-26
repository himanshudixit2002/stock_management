import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Relative luminance per WCAG 2.1.
double _light(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// How well [ink] is seen on [ground]: 1 is not at all, 21 is black on white.
double contrast(Color ink, Color ground) {
  final a = _light(Color.alphaBlend(ink, ground));
  final b = _light(ground);
  return (math.max(a, b) + .05) / (math.min(a, b) + .05);
}

/// Fails for every word in [where] that cannot be read on [ground]: 4.5 to 1, and
/// 3 to 1 for big letters.
void expectReadable(WidgetTester tester, Finder where, Color ground) {
  final weak = <String>[];
  var seen = 0;
  final texts = find.descendant(
    of: where,
    matching: find.byElementPredicate(
      (e) => e.renderObject is RenderParagraph && e is RenderObjectElement,
    ),
  );
  for (final element in texts.evaluate()) {
    final span = (element.renderObject! as RenderParagraph).text;
    void look(InlineSpan span, TextStyle given) {
      final style = given.merge(span.style);
      if (span is! TextSpan) return;
      final words = span.text?.trim() ?? '';
      final icon = style.fontFamily?.contains('Icons') ?? false;
      if (words.isNotEmpty && !icon) {
        seen++;
        final size = style.fontSize ?? 14;
        final big =
            size >= 24 ||
            (size >= 18.66 && (style.fontWeight?.value ?? 400) >= 700);
        final found = contrast(style.color ?? Colors.black, ground);
        if (found < (big ? 3 : 4.5)) {
          weak.add('"$words" ${found.toStringAsFixed(2)} to 1');
        }
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        look(child, style);
      }
    }

    look(span, const TextStyle());
  }
  expect(seen, greaterThan(0), reason: 'there are words to read');
  expect(weak, isEmpty);
}
