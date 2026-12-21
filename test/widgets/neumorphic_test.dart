import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/neumorphic.dart';

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  ThemeProvider? themeProvider,
}) {
  final app = MaterialApp(
    theme: brightness == Brightness.dark
        ? AppTheme.darkTheme
        : AppTheme.lightTheme,
    home: Scaffold(body: Center(child: child)),
  );
  if (themeProvider == null) return app;
  return ChangeNotifierProvider<ThemeProvider>.value(
    value: themeProvider,
    child: app,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final brightness in Brightness.values) {
    testWidgets('Neumorphic primitives render cleanly in ${brightness.name}', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NeumorphicThemeToggle(),
              NeumorphicSegmentedPill(
                labels: const ['Sign in', 'Join'],
                selectedIndex: 0,
                onChanged: (_) {},
              ),
              const NeumorphicEmblem(child: Icon(Icons.inventory_2_outlined)),
              const NeumorphicStepDots(count: 3, activeIndex: 1),
              NeumorphicCircleButton(
                tooltip: 'Next',
                onPressed: () {},
                child: const Icon(Icons.arrow_forward_rounded),
              ),
            ],
          ),
          brightness: brightness,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('NeumorphicThemeToggle switches ThemeProvider mode', (
    tester,
  ) async {
    final provider = ThemeProvider();
    await provider.setThemeMode(ThemeMode.light);

    await tester.pumpWidget(
      _host(const NeumorphicThemeToggle(), themeProvider: provider),
    );
    await tester.pumpAndSettle();

    expect(provider.themeMode, ThemeMode.light);
    await tester.tap(find.byType(NeumorphicThemeToggle));
    await tester.pumpAndSettle();
    expect(provider.themeMode, ThemeMode.dark);
  });

  testWidgets('NeumorphicThemeToggle is safe to tap without ThemeProvider', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const NeumorphicThemeToggle()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NeumorphicThemeToggle));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('NeumorphicCircleButton exposes semantic tap action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var tapped = 0;

    await tester.pumpWidget(
      _host(
        NeumorphicCircleButton(
          tooltip: 'Sign In',
          onPressed: () => tapped++,
          child: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final node = tester.getSemantics(find.bySemanticsLabel('Sign In'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tester.semantics.tap(find.semantics.byLabel('Sign In'));
    await tester.pump();
    expect(tapped, 1);
    handle.dispose();
  });

  testWidgets('NeumorphicSegmentedPill reports tapped segment index', (
    tester,
  ) async {
    var selected = 0;
    await tester.pumpWidget(
      _host(
        NeumorphicSegmentedPill(
          labels: const ['Sign in', 'Join'],
          selectedIndex: selected,
          onChanged: (i) => selected = i,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    expect(selected, 1);
  });

  testWidgets(
    'NeumorphicTextField syncs controller, reset(), label, and error',
    (tester) async {
      final controller = TextEditingController();
      final formKey = GlobalKey<FormState>();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _host(
          Form(
            key: formKey,
            child: NeumorphicTextField(
              controller: controller,
              label: 'Email',
              hint: 'you@example.com',
              prefixIcon: Icons.mail_outline_rounded,
              validator: (v) =>
                  (v == null || v.isEmpty) ? 'Email is required' : null,
            ),
          ),
        ),
      );

      // Persistent visible label exists both empty and filled.
      expect(find.text('Email'), findsOneWidget);

      // Validation error renders below well when empty.
      expect(formKey.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Email is required'), findsOneWidget);

      // Programmatic controller update syncs FormFieldState and keeps label visible.
      controller.text = 'dev@example.com';
      await tester.pump();
      expect(find.text('Email'), findsOneWidget);
      expect(formKey.currentState!.validate(), isTrue);

      // Form reset clears controller too.
      formKey.currentState!.reset();
      await tester.pump();
      expect(controller.text, isEmpty);
    },
  );

  testWidgets('ShimmerButton fits narrow 320dp screen at 1.4x text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _host(
        Padding(
          padding: const EdgeInsets.all(16),
          child: ShimmerButton(
            label: 'Create Free Account',
            icon: Icons.arrow_forward_rounded,
            trailingIcon: true,
            onPressed: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Squircle NeumorphicEmblem with darkCore renders cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const NeumorphicEmblem(
          outerSize: 72,
          innerSize: 58,
          circular: false,
          darkCore: true,
          onDarkSurface: true,
          child: Icon(Icons.inventory_2_outlined, color: Colors.white),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final outer = tester.widget<Container>(
      find.descendant(
        of: find.byType(NeumorphicEmblem),
        matching: find.byType(Container),
      ).first,
    );
    final decoration = outer.decoration! as BoxDecoration;
    expect(decoration.color, const Color(0xFF0E141C));
    expect(
      decoration.boxShadow!.any((s) => s.color == const Color(0xE6FFFFFF)),
      isFalse,
    );
  });
}
