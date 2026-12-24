import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/brand/toy_block.dart';
import 'package:stock_management/widgets/record_card.dart';

const _name = 'Shree Ganesh Wholesale Traders & Distributors Private Limited';

Future<void> _pump(WidgetTester tester, double width, double scale) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 800),
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              RecordCard(
                leading: const LetterBlock(_name),
                title: _name,
                subtitle: '3 items, 24 Dec 2026',
                amount: '₹12,34,56,789.00',
                note: 'Due ₹1,23,45,678.00',
                badges: const [
                  StatusBadge(
                    'Partially received',
                    color: AppTheme.warningColor,
                  ),
                  StatusBadge('25 days late', color: AppTheme.dangerColor),
                ],
                trailing: IconButton(
                  onPressed: () {},
                  icon: const Icon(Icons.more_vert_rounded),
                ),
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final width in const [320.0, 390.0, 900.0]) {
    for (final scale in const [1.0, 1.6]) {
      testWidgets('a long name and a big amount fit $width at ${scale}x', (
        tester,
      ) async {
        await _pump(tester, width, scale);
        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byType(RecordCard));
        for (final text in find.byType(Text).evaluate()) {
          final box = text.renderObject! as RenderBox;
          // As it is seen: a big amount is drawn smaller than it measures.
          final at = MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          );
          expect(at.right, lessThanOrEqualTo(card.right + .5));
        }
        // The name is what people look for: it keeps the most room.
        expect(tester.getSize(find.text(_name)).width, greaterThan(80));
      });
    }
  }

  testWidgets('a screen reader finds one button that says the whole card', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: RecordCard(
            title: 'Asha Stores',
            subtitle: '3 items',
            amount: '₹500',
            onTap: () {},
            trailing: IconButton(
              tooltip: 'More',
              onPressed: () {},
              icon: const Icon(Icons.more_vert),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('Asha Stores')),
      isSemantics(
        label: 'Asha Stores\n3 items\n₹500',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
