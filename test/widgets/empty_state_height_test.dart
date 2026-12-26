import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/app_screen_scaffold.dart';
import 'package:stock_management/widgets/empty_state_widget.dart';
import 'package:stock_management/widgets/page_scaffold.dart';

/// The elephant with the empty crate stood at another height on every page: one has
/// chips over it, the next a box, and a third puts it in the middle.
void main() {
  const empty = EmptyStateWidget(
    icon: Icons.inventory_2_rounded,
    title: 'Nothing here',
    subtitle: 'What is missing shows here.',
  );
  AppBar bar() => AppBar(title: const Text('Page'));

  Future<double> topOf(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: page),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return tester.getTopLeft(find.byType(EmptyElephant)).dy;
  }

  testWidgets('the elephant stands at one height on every page', (
    tester,
  ) async {
    final pages = {
      'alone': PageScaffold(appBar: bar(), body: empty),
      'in the middle': PageScaffold(
        appBar: bar(),
        body: const Center(child: empty),
      ),
      'under chips': PageScaffold(
        appBar: bar(),
        body: const Column(
          children: [
            SizedBox(height: 56),
            Expanded(child: empty),
          ],
        ),
      ),
      'as most pages have it': const AppScreenScaffold(
        icon: Icons.inventory_2_rounded,
        title: 'Page',
        isEmpty: true,
        emptyState: empty,
        body: SizedBox(),
      ),
    };
    for (final size in const [Size(390, 844), Size(820, 1180)]) {
      final tops = {
        for (final MapEntry(key: name, value: page) in pages.entries)
          name: await topOf(tester, page, size: size),
      };
      expect(tops.values.toSet(), hasLength(1), reason: '$size: $tops');
      expect(tops.values.first, closeTo(size.height * .24, 1));
    }
    // Where there is no room for that it begins at the top, and can be pushed.
    expect(
      await topOf(tester, pages['under chips']!, size: const Size(640, 360)),
      lessThan(200),
    );
  });
}
