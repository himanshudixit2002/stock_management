import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/utils/khata.dart';
import 'package:stock_management/utils/khata_words.dart';
import 'package:stock_management/widgets/khata/khata_paper.dart';

import '../helpers/screen_shots.dart';

final _day = DateTime(2026, 12, 6);

/// Long amounts, so that on a phone they stand under the words.
KhataPage _page() => KhataPage([
  for (var i = 0; i < 4; i++)
    KhataLine(
      at: _day.add(Duration(days: i)),
      kind: KhataLineKind.bill,
      gave: 11788881,
      left: 11788881 * (i + 1),
    ),
]);

/// How many red pixels of a column line lie in [where] on [picture].
int _red(ByteData picture, int width, Rect where) {
  final red = KhataPaint.margin.toARGB32() & 0xFFFFFF;
  var found = 0;
  for (var y = where.top.ceil(); y < where.bottom.floor(); y++) {
    for (var x = where.left.ceil(); x < where.right.floor(); x++) {
      if (picture.getUint32((y * width + x) * 4) >> 8 == red) found++;
    }
  }
  return found;
}

void main() {
  setUpAll(loadAppFonts);

  // The lines ran from the top of the page to its foot, straight through the
  // names of the goods. It is a page that people send to their customers.
  for (final (width, under) in [(330.0, true), (390.0, true), (900.0, false)]) {
    testWidgets('no line goes through the words, $width wide', (tester) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: const Key('page'),
              child: KhataPaper(
                page: _page(),
                words: const KhataWords(KhataSide.customer, '₹'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await shoot(tester, 'khata_${width.round()}');
      final page = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('page')),
      );
      final picture = await tester.runAsync(() async {
        final image = await page.toImage();
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      });
      int red(Rect where) => _red(picture!, page.size.width.round(), where);

      final figures = find.text('1,17,888.81');
      expect(figures, findsWidgets);
      final words = find.textContaining('Bill');
      expect(words, findsWidgets);
      final first = tester.getRect(words.first);
      expect(tester.getRect(figures.first).top > first.bottom, under);
      for (final e in words.evaluate()) {
        // The whole room of the words, as far as the page goes.
        final at = tester.getRect(find.byWidget(e.widget));
        final row = under
            ? Rect.fromLTRB(4, at.top, page.size.width - 4, at.bottom)
            : at;
        expect(red(row), 0, reason: '${(e.widget as Text).data}');
      }
      // Beside the amounts they are there, and so they are on the empty lines.
      final amount = tester.getRect(figures.first);
      expect(
        red(Rect.fromLTRB(4, amount.top, page.size.width - 4, amount.bottom)),
        greaterThan(amount.height),
      );
      // Less the few that a blue line covers where it crosses them.
      final last = tester.getRect(figures.last).bottom + 12;
      expect(
        red(Rect.fromLTRB(4, last, page.size.width - 4, last + 20)),
        greaterThan((under ? 2 : 3) * 18),
      );
    });
  }
}
