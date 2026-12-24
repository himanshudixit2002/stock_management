import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_type_presets.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/onboarding/widgets/setup_describe_step.dart';

import '../helpers/screen_shots.dart';

void main() {
  // How much room a name takes only shows in the app's own letters.
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    double letters = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final words = TextEditingController();
    addTearDown(words.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(letters)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: SetupDescribeStep(
              controller: words,
              isExisting: false,
              onSubmit: () {},
              onPickType: (_) {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the button stays in sight above the keyboard', (tester) async {
    await pump(tester, size: const Size(360, 640));
    await tester.ensureVisible(find.byType(TextField));
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    await tester.pumpAndSettle();

    final button = tester.getRect(
      find.widgetWithText(ElevatedButton, 'Set it up for me'),
    );
    expect(button.bottom, lessThanOrEqualTo(640 - 290));
  });

  for (final width in [320.0, 360.0, 390.0, 412.0]) {
    for (final letters in [1.0, 1.15, 1.4]) {
      testWidgets('no kind of shop is cut at $width with letters x$letters', (
        tester,
      ) async {
        await pump(tester, size: Size(width, 800), letters: letters);
        for (final kind in kShopTypePresets.take(7)) {
          final name = tester.renderObject<RenderParagraph>(
            find.text(kind.label),
          );
          expect(name.didExceedMaxLines, isFalse, reason: kind.label);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
