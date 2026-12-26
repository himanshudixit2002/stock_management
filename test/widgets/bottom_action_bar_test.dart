import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/dialogs.dart';
import 'package:stock_management/widgets/bottom_action_bar.dart';
import 'package:stock_management/widgets/form_sides.dart';

/// A screen shaped like Bulk Stock In: a list of rows above two buttons.
Widget _screen({required double maxWidth}) => MaterialApp(
  home: Scaffold(
    appBar: AppBar(title: const Text('Bulk Stock In')),
    body: ListView(
      children: const [SizedBox(height: 200, child: Text('Item 1'))],
    ),
    bottomNavigationBar: BottomActionBar(
      maxWidth: maxWidth,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: 48, child: Text('Add Another Item')),
          SizedBox(height: 12),
          SizedBox(height: 52, child: Text('Submit All')),
        ],
      ),
    ),
  ),
);

Future<void> _pumpAt(WidgetTester tester, Size size, Widget app) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
}

void main() {
  testWidgets('takes only its buttons\' height, leaving the body the rest', (
    tester,
  ) async {
    await _pumpAt(tester, const Size(1200, 800), _screen(maxWidth: 900));

    // 8 + 48 + 12 + 52 + 12. A Center in this slot took all 800, and the
    // list above was laid out at zero height — the blank Bulk Stock In.
    final bar = tester.getRect(find.byType(BottomActionBar));
    expect(bar.height, 132);
    expect(bar.bottom, 800);

    final body = tester.getRect(find.byType(ListView));
    expect(body.height, greaterThan(500));
    expect(find.text('Item 1').hitTestable(), findsOneWidget);
  });

  testWidgets('is centred and capped at its width on a wide screen', (
    tester,
  ) async {
    await _pumpAt(tester, const Size(1200, 800), _screen(maxWidth: 600));

    final button = tester.getRect(find.text('Submit All'));
    // 600 wide less the 32 at the sides of a page here, centred in 1200.
    expect(button.width, 536);
    expect(button.left, 332);
  });

  testWidgets('spans a phone', (tester) async {
    await _pumpAt(tester, const Size(360, 740), _screen(maxWidth: 600));

    expect(tester.getRect(find.text('Submit All')).width, 328);
    expect(find.text('Item 1').hitTestable(), findsOneWidget);
  });

  testWidgets('a message stands over the button of a form, and not on it', (
    tester,
  ) async {
    var saved = 0;
    await _pumpAt(
      tester,
      const Size(360, 740),
      MaterialApp(
        home: Builder(
          builder: (page) => Scaffold(
            appBar: AppBar(title: const Text('A form')),
            body: FormColumn(
              button: TextButton(
                onPressed: () {
                  saved++;
                  showInfoSnackBar(page, 'Choose the product first.');
                },
                child: const Text('Save'),
              ),
              children: const [Text('The first field')],
            ),
          ),
        ),
      ),
    );
    tester.view.padding = const FakeViewPadding(bottom: 40);
    tester.view.viewPadding = const FakeViewPadding(bottom: 40);
    await tester.pump();
    final button = tester.getRect(find.byType(TextButton));
    // Clear of the bar of the phone.
    expect(button.bottom, lessThan(700));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final message = tester.getRect(find.text('Choose the product first.'));
    expect(message.bottom, lessThan(button.top));
    expect(message.bottom, greaterThan(button.top - 50), reason: 'near it');
    // The button takes the next tap for itself.
    await tester.tap(find.text('Save'));
    expect(saved, 2);
    await tester.pumpAndSettle();

    // Once the form is gone the messages stand at the edge again.
    expect(StandsAtFoot.height, greaterThan(50));
    await tester.pumpWidget(const SizedBox());
    expect(StandsAtFoot.height, 0);
  });
}
