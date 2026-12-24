import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/brand/nova_says.dart';

void main() {
  testWidgets('what Nova says is not drawn as an error over the whole app', (
    tester,
  ) async {
    // As the first hints on Home are: straight on the page, no Scaffold.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Stack(
          children: [
            Align(
              alignment: Alignment.bottomCenter,
              child: NovaSays(text: 'Tap a block to sell.'),
            ),
          ],
        ),
      ),
    );
    final style = tester
        .renderObject<RenderBox>(find.text('Tap a block to sell.'))
        .toString();
    final text = tester.widget<RichText>(
      find.descendant(
        of: find.text('Tap a block to sell.'),
        matching: find.byType(RichText),
      ),
    );
    expect(text.text.style?.decoration, isNot(TextDecoration.underline));
    expect(text.text.style?.fontFamily, AppTheme.fontFamily, reason: style);
  });
}
