import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/animated_list_item.dart';
import 'package:stock_management/widgets/deferred_screen_loader.dart';

void main() {
  testWidgets('AnimatedListItem skips animation overhead past fold threshold', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedListItem(
            index: AnimatedListItem.maxAnimatedIndex + 1,
            child: Text('Deep item'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Deep item'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AnimatedListItem),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('DeferredLibraryLoader retries and renders after failure', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: DeferredLibraryLoader(
          loadLibrary: () async {
            attempts++;
            if (attempts == 1) throw Exception('chunk 404');
          },
          builder: (_) => const Text('Loaded'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load this screen'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Loaded'), findsOneWidget);
  });
}
