import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';

/// Set to a folder to also write what is drawn there as pictures:
/// `flutter test --dart-define=SHOTS=/tmp/shots test/screens/setup_scenes_test.dart`
const shotsFolder = String.fromEnvironment('SHOTS');

/// The app's own letters. The ones tests have by default are far wider, and
/// everything would look too long.
Future<void> loadAppFonts() async {
  for (final (family, start) in [
    (AppTheme.fontFamily, 'Inter'),
    ('Anek Shelf', 'AnekShelf'),
  ]) {
    final loader = FontLoader(family);
    for (final file in Directory('assets/fonts').listSync()) {
      if (file is File && file.uri.pathSegments.last.startsWith(start)) {
        loader.addFont(file.readAsBytes().then(ByteData.sublistView));
      }
    }
    await loader.load();
  }
  final sdk = Platform.environment['FLUTTER_ROOT'];
  final icons = File(
    '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(icons.readAsBytes().then(ByteData.sublistView))).load();
  }
}

/// Writes the whole screen as [name], when a folder was given.
Future<void> shoot(WidgetTester tester, String name) async {
  if (shotsFolder.isEmpty) return;
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & (view.size * view.flutterView.devicePixelRatio),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$shotsFolder/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
  });
}
