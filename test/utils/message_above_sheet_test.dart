import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/dialogs.dart';

/// A message asked for from inside a sheet lay under it, on the page: somebody
/// pressed, and nothing happened.
void main() {
  Future<void> open(WidgetTester tester, {bool dialog = false}) async {
    Widget inside(BuildContext context) => SizedBox(
      height: 500,
      child: Material(
        child: Column(
          children: [
            for (final (label, show) in [
              ('wrong', () => showErrorSnackBar(context, 'It did not work.')),
              ('told', () => showInfoSnackBar(context, 'Ask Ramesh.')),
              (
                'done',
                () {
                  Navigator.pop(context);
                  showSuccessSnackBar(context, 'Saved.');
                },
              ),
              (
                'again',
                () => showErrorSnackBar(
                  context,
                  'Slow internet.',
                  onRetry: () => showInfoSnackBar(context, 'Tried again.'),
                ),
              ),
            ])
              TextButton(onPressed: show, child: Text(label)),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => dialog
                  ? showDialog<void>(
                      context: context,
                      builder: (_) => Dialog(child: Builder(builder: inside)),
                    )
                  : showModalBottomSheet<void>(
                      context: context,
                      builder: (_) => Builder(builder: inside),
                    ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  for (final dialog in [false, true]) {
    testWidgets('is seen over a ${dialog ? 'question' : 'sheet'}', (
      tester,
    ) async {
      await open(tester, dialog: dialog);
      await tester.tap(find.text('wrong'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('It did not work.').hitTestable(), findsOneWidget);
      // The next one takes its place, and goes by itself.
      await tester.tap(find.text('told'));
      await tester.pumpAndSettle();
      expect(find.text('It did not work.'), findsNothing);
      expect(find.text('Ask Ramesh.').hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Ask Ramesh.'), findsNothing);
      // Once the sheet is gone it is a snack bar like any other.
      await tester.tap(find.text('done'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SnackBar, 'Saved.'), findsOneWidget);
    });
  }

  testWidgets('can be tapped away, and offers to try again', (tester) async {
    await open(tester);
    await tester.tap(find.text('again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();
    expect(find.text('Slow internet.'), findsNothing);
    await tester.tap(find.text('Tried again.'));
    await tester.pumpAndSettle();
    expect(find.text('Tried again.'), findsNothing);
    // One that still stands when the app closes leaves nothing behind.
    await tester.tap(find.text('told'));
    await tester.pump();
  });
}
