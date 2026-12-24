import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/shop_options.dart';
import 'package:stock_management/config/shop_type_presets.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/setup/scenes/need_scenes.dart';
import 'package:stock_management/screens/setup/scenes/option_scenes.dart';
import 'package:stock_management/screens/setup/scenes/scene_kit.dart';

import '../helpers/screen_shots.dart';

void main() {
  setUpAll(loadAppFonts);

  final scenes = {
    ...needScenes,
    for (final MapEntry(:key, :value) in optionScenes.entries)
      'option-${key.name}': value,
  };

  test('everything that can be set and has a picture has a scene', () {
    expect(needScenes.keys.toSet(), {for (final n in BusinessNeeds.all) n.id});
    for (final option in ShopOptions.all) {
      if (option is NeedOption) continue;
      final hasOne =
          option.picture == OptionPicture.none ||
          option.picture == OptionPicture.bill ||
          sceneFor(option) != null;
      expect(hasOne, isTrue, reason: option.id);
    }
  });

  test('every kind of shop has its own things in the pictures', () {
    for (final preset in kShopTypePresets) {
      final shop = SceneShop.of(kind: preset.id, name: '');
      expect(shop.items, hasLength(3), reason: preset.id);
      expect(shop.name, 'Your shop');
    }
    final own = SceneShop.of(
      kind: 'kirana',
      name: 'Verma Store',
      own: [('Basmati Rice', 90)],
    );
    expect(own.item(0), 'Basmati Rice');
    expect(own.item(1), 'Tata Salt');
  });

  for (final (mode, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('every scene draws at every moment, $mode', (tester) async {
      tester.view.physicalSize = const Size(640, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final paper = GlobalKey();
      // A long name is what breaks a picture.
      final shop = SceneShop.of(
        kind: 'other',
        name: 'Shree Ganesh General Store and Sons',
        own: [('Haldiram Aloo Bhujia Family Pack', 1240)],
      );
      for (final MapEntry(key: id, value: scene) in scenes.entries) {
        for (final t in [0.0, 0.17, 0.33, 0.48, 0.61, 0.79, 1.0]) {
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: Center(
                child: RepaintBoundary(
                  key: paper,
                  child: ColoredBox(
                    color: theme.colorScheme.surface,
                    child: SizedBox(
                      width: 640,
                      height: 380,
                      child: FittedBox(
                        child: SizedBox.fromSize(
                          size: SceneStage.size,
                          child: Builder(
                            builder: (context) => ColoredBox(
                              color: AppTheme.isDark(context)
                                  ? AppTheme.well(context)
                                  : AppTheme.primaryTint(context),
                              child: Stack(
                                children: scene(
                                  context,
                                  Beat(t),
                                  shotsFolder.isEmpty
                                      ? shop
                                      : SceneShop.of(
                                          kind: 'kirana',
                                          name: 'Verma Kirana',
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull, reason: '$id at $t');
          if (shotsFolder.isNotEmpty && (t == 1.0 || t == 0.48)) {
            await tester.runAsync(() async {
              final boundary =
                  paper.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final image = await boundary.toImage();
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              File('$shotsFolder/$mode-$id-${(t * 100).round()}.png')
                ..createSync(recursive: true)
                ..writeAsBytesSync(data!.buffer.asUint8List());
            });
          }
        }
      }
    });
  }
}
