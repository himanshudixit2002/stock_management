import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/widgets/glass_panel.dart';

void main() {
  // Flutter 3.50 reports an error when a ListTile's nearest Material sits
  // behind a coloured box, because the box hides the tile's ink. GlassPanel is
  // a coloured box, and a dozen screens put a ListTile straight inside one.
  testWidgets('a ListTile inside a panel has a Material to draw ink on', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GlassPanel(
            child: ListTile(title: const Text('Row'), onTap: () {}),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('a panel keeps the text style it inherits', (tester) async {
    const inherited = TextStyle(fontSize: 31, color: Color(0xFF123456));
    late TextStyle inside;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DefaultTextStyle(
            style: inherited,
            child: GlassPanel(
              child: Builder(
                builder: (context) {
                  inside = DefaultTextStyle.of(context).style;
                  return const Text('Row');
                },
              ),
            ),
          ),
        ),
      ),
    );

    expect(inside, inherited);
  });
}
