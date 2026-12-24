import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/record_list.dart';

void main() {
  Future<void> pump(WidgetTester tester, Size size, {int count = 5}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: RecordList(
            count: count,
            head: const Text('Total'),
            card: (_, i) => SizedBox(height: 40, child: Text('Record $i')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, int i) =>
      tester.getTopLeft(find.text('Record $i')).dy;

  testWidgets('one below the other on a phone', (tester) async {
    await pump(tester, const Size(390, 844));
    expect(top(tester, 1), greaterThan(top(tester, 0)));
    expect(tester.getTopLeft(find.text('Total')).dy, lessThan(top(tester, 0)));
  });

  testWidgets('side by side where there is room, and none is lost', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 800));
    expect(top(tester, 0), top(tester, 2));
    expect(top(tester, 3), greaterThan(top(tester, 0)));
    for (var i = 0; i < 5; i++) {
      expect(find.text('Record $i'), findsOneWidget);
    }
  });

  testWidgets('nothing to show is no error', (tester) async {
    await pump(tester, const Size(390, 844), count: 0);
    expect(find.text('Total'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
