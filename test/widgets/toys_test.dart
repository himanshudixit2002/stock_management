import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_type_presets.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/brand/toy_block.dart';
import 'package:stock_management/widgets/brand/toy_elephant.dart';
import 'package:stock_management/widgets/brand/toy_pen.dart';
import 'package:stock_management/widgets/brand/toy_road.dart';
import 'package:stock_management/widgets/brand/toys.dart';

Widget _host(Widget child, {bool still = false}) => MaterialApp(
  theme: AppTheme.lightTheme,
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: Center(child: child)),
  ),
);

double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (la > lb ? la + .05 : lb + .05) / (la > lb ? lb + .05 : la + .05);
}

void main() {
  group('path text is read as a browser reads it', () {
    test('lines, curves and arcs, from the corner and from the pen', () {
      expect(
        toyPath('M10 10h20v10H10z').getBounds(),
        const Rect.fromLTRB(10, 10, 30, 20),
      );
      expect(toyPath('M0 0c0 10 10 10 10 0s10-10 10 0').getBounds().right, 20);
      // A half circle of radius 5.
      expect(toyPath('M0 0a5 5 0 0 1 10 0z').getBounds().top, closeTo(-5, .1));
    });

    test('a command it does not know is an error, not a blank toy', () {
      expect(() => toyPath('M0 0q5 5 10 0'), throwsFormatException);
    });
  });

  test('every kind of shop has its toy, and goods that exist', () {
    for (final preset in kShopTypePresets) {
      expect(toys, contains(toyForShopType(preset.id)), reason: preset.id);
      for (final id in goodsForShopType(preset.id)) {
        expect(toys, contains(id), reason: preset.id);
      }
    }
    // "box" is for "Something else"; no other kind should have ended there.
    expect(
      [
        for (final p in kShopTypePresets)
          if (toyForShopType(p.id) == 'box') p.id,
      ],
      ['other'],
    );
  });

  test('all toys can be drawn', () {
    for (final MapEntry(key: id, value: toy) in toys.entries) {
      final recorder = PictureRecorder();
      expect(
        () => toy.draw(ToyPen(Canvas(recorder))),
        returnsNormally,
        reason: id,
      );
      recorder.endRecording().dispose();
    }
  });

  test('the icon on a block can be read, by day and by night', () {
    for (final color in const [
      AppTheme.primaryColor,
      AppTheme.primaryLight,
      AppTheme.successColor,
      AppTheme.warningColor,
      AppTheme.dangerColor,
      AppTheme.infoColor,
      AppTheme.indigoColor,
      AppTheme.violetColor,
      AppTheme.pinkColor,
      AppTheme.marigold,
      AppTheme.rani,
    ]) {
      final paint = ToyBlock.paintFor(color);
      expect(
        _contrast(ToyBlock.inkOn(paint), paint),
        greaterThanOrEqualTo(3),
        reason: '$color',
      );
    }
  });

  testWidgets('the elephant rests when nothing happens', (tester) async {
    await tester.pumpWidget(_host(const ToyElephant(goods: ['chai'])));
    // Settles, so it costs no battery standing on Home all day.
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a loading elephant stands still with reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const RollingElephant(), still: true));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the road fits a narrow phone, with a long name', (tester) async {
    tester.view.physicalSize = const Size(300, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        const ToyRoad(
          height: 112,
          progress: .4,
          name: 'Shree Ganesh Wholesale Traders and Distributors',
        ),
        still: true,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
