import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/home_actions.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/home/home_sections.dart';
import 'package:stock_management/widgets/empty_state_widget.dart';
import 'package:stock_management/widgets/feature_tour.dart';
import 'package:stock_management/widgets/tab_context_header.dart';

import '../helpers/screen_shots.dart';

/// Pumps [child] at [width] with the text scaled by [textScale], and fails on
/// any layout exception (a RenderFlex overflow is reported as one in tests).
Future<void> _pumpAt(
  WidgetTester tester,
  Widget child, {
  required double width,
  double height = 800,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: child),
    ),
  );
  await tester.pump(const Duration(milliseconds: 800));
}

/// Every block Home can show, as it lays them out: three beside each other on a
/// phone. The names come from the menu, so a new name is measured here too.
Widget _actionGrid() => SingleChildScrollView(
  child: LayoutBuilder(
    builder: (context, constraints) => Wrap(
      runSpacing: 12,
      children: [
        for (final action in HomeActionsRegistry.allActions)
          SizedBox(
            width: constraints.maxWidth / 3,
            child: HomeActionCard(
              icon: action.icon,
              label: action.label,
              gradient: action.gradient,
              onTap: _noop,
            ),
          ),
      ],
    ),
  ),
);

/// Every tool Home can show under them, two beside each other on a phone.
Widget _tileGrid() => SingleChildScrollView(
  child: LayoutBuilder(
    builder: (context, constraints) => Wrap(
      children: [
        for (final feature in FeatureMap.all)
          SizedBox(
            width: constraints.maxWidth / 2,
            child: HomeNavTile(
              icon: feature.icon,
              label: feature.label,
              onTap: _noop,
            ),
          ),
      ],
    ),
  ),
);

/// The words on screen that did not get the room they need.
List<String> _cut(WidgetTester tester) => [
  for (final text in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  ))
    if (text.didExceedMaxLines) text.text.toPlainText(),
];

void main() {
  setUpAll(loadAppFonts);

  for (final width in const [320.0, 360.0, 390.0]) {
    for (final scale in const [1.0, 1.4]) {
      testWidgets('Home quick actions fit $width px at ${scale}x', (
        tester,
      ) async {
        await _pumpAt(
          tester,
          Padding(padding: const EdgeInsets.all(16), child: _actionGrid()),
          width: width,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        // Only the smallest phone with big letters has no room for four of the
        // names. "Keep stock…" still says what it is.
        if (width > 320 || scale == 1) expect(_cut(tester), isEmpty);
      });

      testWidgets('Home feature tiles fit $width px at ${scale}x', (
        tester,
      ) async {
        await _pumpAt(
          tester,
          Padding(padding: const EdgeInsets.all(24), child: _tileGrid()),
          width: width,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        // A tile has its picture beside the name, so there is less room.
        if (width > 320 && scale == 1) expect(_cut(tester), isEmpty);
      });
    }
  }

  testWidgets('an empty state scrolls instead of overflowing a short box', (
    tester,
  ) async {
    await _pumpAt(
      tester,
      const SizedBox(
        height: 180,
        child: EmptyStateWidget(
          icon: Icons.receipt_long_rounded,
          title: 'No invoices yet',
          subtitle: 'Create your first invoice to get started',
          buttonText: 'New invoice',
          onButtonPressed: _noop,
        ),
      ),
      width: 360,
      textScale: 1.4,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tab header with shortcuts fits at 1.4x', (tester) async {
    await _pumpAt(
      tester,
      CompactTabHeader(
        icon: Icons.analytics_rounded,
        title: 'Reports',
        subtitle: 'Select a tab below or choose a deep report shortcut.',
        initiallyExpanded: true,
        shortcuts: [
          for (final id in const ['profitLoss', 'deadStock', 'dashboard'])
            FeatureMap.getById(id)!,
        ],
      ),
      width: 360,
      textScale: 1.4,
    );
    expect(tester.takeException(), isNull);
  });

  group('the first hints', () {
    Future<void> show(
      WidgetTester tester,
      FeatureTourNavigation navigation, {
      VoidCallback onComplete = _noop,
    }) => _pumpAt(
      tester,
      FeatureTour(onComplete: onComplete, navigation: navigation),
      width: 360,
      height: 700,
      textScale: 1.4,
    );

    testWidgets('speak only of what this user has', (tester) async {
      await show(
        tester,
        const FeatureTourNavigation(isWide: false, hasQuickActions: false),
      );
      expect(tester.takeException(), isNull);
      // No quick actions: nothing about the blocks.
      expect(find.textContaining('shortcuts'), findsNothing);
      expect(find.textContaining('All features'), findsOneWidget);
      expect(find.bySemanticsLabel('Next, hint 1 of 2'), findsOneWidget);
    });

    testWidgets('leave the app under them usable', (tester) async {
      var tapped = 0;
      await _pumpAt(
        tester,
        SizedBox(
          height: 600,
          child: Stack(
            children: [
              Align(
                alignment: Alignment.topLeft,
                child: TextButton(
                  onPressed: () => tapped++,
                  child: const Text('Sell'),
                ),
              ),
              const FeatureTour(
                onComplete: _noop,
                navigation: FeatureTourNavigation(isWide: false),
              ),
            ],
          ),
        ),
        width: 360,
        height: 700,
      );
      await tester.tap(find.text('Sell'));
      expect(tapped, 1);
    });

    testWidgets('are over after the last one', (tester) async {
      SharedPreferences.setMockInitialValues({});
      var done = false;
      await show(
        tester,
        const FeatureTourNavigation(isWide: false),
        onComplete: () => done = true,
      );
      for (final button in ['Next', 'Next', 'Got it']) {
        await tester.tap(find.text(button));
        await tester.pumpAndSettle();
      }
      expect(done, isTrue);
      expect(await FeatureTour.isCompleted(), isTrue);
    });
  });
}

void _noop() {}
