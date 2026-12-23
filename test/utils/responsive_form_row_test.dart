import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/responsive.dart';

const _first = Key('first');
const _second = Key('second');
const _row = Key('row');

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  double? stackedSpacing,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final fields = [TextFormField(key: _first), TextFormField(key: _second)];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: stackedSpacing == null
              ? ResponsiveFormRow(key: _row, children: fields)
              : ResponsiveFormRow(
                  key: _row,
                  stackedSpacing: stackedSpacing,
                  children: fields,
                ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('fields stacked on a phone do not touch', (tester) async {
    await _pump(tester, width: 390);
    final first = tester.getRect(find.byKey(_first));
    final second = tester.getRect(find.byKey(_second));
    expect(second.top - first.bottom, 16);
    // The gap goes between fields only; the form spaces what comes after.
    expect(tester.getRect(find.byKey(_row)).bottom, second.bottom);
  });

  testWidgets('fields that bring their own padding can opt out', (
    tester,
  ) async {
    await _pump(tester, width: 390, stackedSpacing: 0);
    final first = tester.getRect(find.byKey(_first));
    final second = tester.getRect(find.byKey(_second));
    expect(second.top, first.bottom);
  });

  testWidgets('fields sit side by side on a wide screen', (tester) async {
    await _pump(tester, width: 1280);
    final first = tester.getRect(find.byKey(_first));
    final second = tester.getRect(find.byKey(_second));
    expect(second.top, first.top);
    expect(second.left - first.right, 12);
  });
}
