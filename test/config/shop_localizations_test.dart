import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_localizations.dart';

void main() {
  const words = ShopLocalizations();

  test('a day is typed as people write it: the day, then the month', () {
    final day = DateTime(2026, 12, 5);
    for (final typed in ['05/12/2026', '5/12/2026', '5-12-26', '5.12.2026']) {
      expect(words.parseCompactDate(typed), day, reason: typed);
    }
    for (final typed in ['', '12', '31/02/2026', '5/13/2026', 'a/b/c', null]) {
      expect(words.parseCompactDate(typed), isNull, reason: '$typed');
    }
    // What the box shows can be read back.
    expect(words.parseCompactDate(words.formatCompactDate(day)), day);
  });

  testWidgets('the calendar speaks like the rest of the app', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [ShopLocalizations.delegate],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDatePicker(
              context: context,
              initialDate: DateTime(2026, 12, 26),
              firstDate: DateTime(2026),
              lastDate: DateTime(2027),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a day'), findsOneWidget);
    expect(find.text('Sat, 26 Dec'), findsOneWidget);
    await tester.tap(find.byTooltip('Write the day'));
    await tester.pumpAndSettle();
    expect(find.text('26/12/2026'), findsOneWidget);
  });
}
