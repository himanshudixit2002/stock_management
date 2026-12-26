import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/chiku/chiku_door.dart';
import 'package:stock_management/widgets/chiku/chiku_drawing.dart' show Fur;
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/desk/desk_shell.dart';
import 'package:stock_management/widgets/floating_bottom_nav.dart'
    show FloatingNavTabKind;
import 'package:stock_management/widgets/guide/ask_chiku.dart';
import 'package:stock_management/widgets/guide/chiku_hello.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/page_scaffold.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/screen_shots.dart';
import '../screens/inside/people_test_app.dart';

final _pages = GlobalKey<NavigatorState>();
String? _who = 'u1';
int _pressed = 0;

/// Whether he is switched on in super admin.
final _lives = ValueNotifier(true);

class _App extends StatelessWidget {
  const _App({this.still = false, this.letters = 1, this.dark = false});

  final bool still;
  final double letters;
  final bool dark;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    navigatorKey: _pages,
    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
    navigatorObservers: [DeskNav.instance.observer],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: still,
        textScaler: TextScaler.linear(letters),
      ),
      child: ValueListenableBuilder(
        valueListenable: _lives,
        builder: (context, lives, shell) => GuideLayer(
          navigatorKey: _pages,
          person: () => _who,
          lives: lives,
          child: shell!,
        ),
        child: DeskShell(navigatorKey: _pages, child: child!),
      ),
    ),
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => _Page(settings.name!),
    ),
  );
}

class _Page extends StatefulWidget {
  const _Page(this.name);

  final String name;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  void initState() {
    super.initState();
    if (widget.name == '/') {
      DeskNav.instance.enterShop(this, FloatingNavTabKind.home, (_) {});
    }
  }

  @override
  void dispose() {
    DeskNav.instance.leaveShop(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    appBar: AppBar(title: Text('page ${widget.name}')),
    body: Center(
      child: TextButton(
        onPressed: () => _pressed++,
        child: const Text('On the page'),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _who = 'u1';
    _pressed = 0;
    _lives.value = true;
  });

  Future<void> pass(WidgetTester tester, double seconds) async {
    for (var i = 0; i < seconds * 60; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
  }

  Future<GuideLayerState> open(
    WidgetTester tester, {
    double width = 360,
    double height = 760,
    bool still = false,
    double letters = 1,
    bool dark = false,
  }) async {
    final kept = await SharedPreferences.getInstance();
    final was = {for (final key in kept.getKeys()) key: kept.get(key)!};
    await PeopleShop().show(
      tester,
      const SizedBox(),
      app: _App(still: still, letters: letters, dark: dark),
      width: width,
      height: height,
      // The phone remembers.
      stored: was,
      settles: false,
    );
    addTearDown(() => ChikuDoor.out.value = false);
    return tester.state(find.byType(GuideLayer));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  final hello = find.byType(ChikuHello);

  /// How many dots of the picture have the pink of his cheeks and ears. Nothing else
  /// on it has that.
  Future<int> pinkOf(WidgetTester tester) async {
    final picture = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(of: hello, matching: find.byType(RepaintBoundary)).first,
    );
    final dots = (await tester.runAsync(() async {
      final image = await picture.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint32List();
    }))!;
    final pink = Fur.pink.toARGB32() & 0xffffff;
    int near(int dot) {
      // Red, green and blue stand the other way round in a picture.
      final (r, g, b) = (dot & 255, dot >> 8 & 255, dot >> 16 & 255);
      return (r - (pink >> 16)).abs() +
          (g - (pink >> 8 & 255)).abs() +
          (b - (pink & 255)).abs();
    }

    return dots.where((dot) => near(dot) < 24).length;
  }

  testWidgets('switched off he says nothing, and hello once he is back', (
    tester,
  ) async {
    _lives.value = false;
    await open(tester);
    await pass(tester, 4);
    expect(hello, findsNothing);
    expect(ChikuDoor.out.value, isFalse);
    _lives.value = true;
    await pass(tester, 2);
    expect(hello, findsOneWidget);
    // In the middle of it he goes too, and says it another time.
    _lives.value = false;
    await pass(tester, 2);
    expect(hello, findsNothing);
    _lives.value = true;
    await pass(tester, 2);
    expect(hello, findsOneWidget);
    await close(tester);
  });

  testWidgets('he says hello on Home, and never again', (tester) async {
    await open(tester);
    expect(hello, findsNothing, reason: 'Home comes first');
    await pass(tester, 2);
    expect(hello, findsOneWidget);
    expect(ChikuDoor.out.value, isTrue, reason: 'there is only one of him');
    expect(await pinkOf(tester), 0, reason: 'only his parcel');
    await pass(tester, 4.5);
    expect(await pinkOf(tester), greaterThan(100));
    expect(find.text("Hello! I'm Chiku."), findsOneWidget);
    expect(find.text('Need any help? Just ask me.'), findsOneWidget);
    expect(
      find.text('Kuch bhi poochhna ho, mujhse poochhiye.'),
      findsOneWidget,
    );
    // The page under him cannot be pressed by mistake.
    await tester.tap(find.text('On the page'), warnIfMissed: false);
    expect(_pressed, 0);
    await pass(tester, 1.4);
    expect(hello, findsNothing);
    expect(ChikuDoor.out.value, isFalse, reason: 'he is in his door');
    expect(find.text('Tap me here, any time.'), findsOneWidget);
    // Now the page is free again, also under that word.
    await tester.tap(find.text('On the page'));
    await pass(tester, .3);
    expect(_pressed, 1);
    expect(find.text('Tap me here, any time.'), findsNothing);
    await close(tester);

    await open(tester);
    await pass(tester, 4);
    expect(hello, findsNothing);
    await close(tester);

    // Somebody else on the same phone.
    _who = 'u2';
    await open(tester);
    await pass(tester, 2);
    expect(hello, findsOneWidget);
    await close(tester);
  });

  testWidgets('somebody in a hurry: one tap for all the words, one to end it', (
    tester,
  ) async {
    // On the parcel, while it falls, and when half of it is said.
    for (final seconds in const [1.9, 2.6, 5.0]) {
      SharedPreferences.setMockInitialValues({});
      await open(tester);
      await pass(tester, seconds);
      expect(hello, findsOneWidget, reason: 'after $seconds');
      double seen(Finder what) => tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(of: what, matching: find.byType(AnimatedOpacity))
                .first,
          )
          .opacity;
      final button = find.widgetWithText(FilledButton, 'Okay');
      expect(seen(button), 0);
      await tester.tapAt(const Offset(30, 700));
      await pass(tester, .3);
      expect(hello, findsOneWidget, reason: 'the words come before the end');
      expect(seen(button), 1);
      expect(seen(find.text('Need any help? Just ask me.')), 1);
      // The second tap may be anywhere, too.
      await tester.tapAt(const Offset(30, 700));
      await pass(tester, 1.1);
      expect(hello, findsNothing, reason: 'after $seconds');
      final kept = await SharedPreferences.getInstance();
      expect(kept.getBool('guide_hello_u1'), isTrue);
      await close(tester);
    }
  });

  testWidgets('he ends exactly where his door is', (tester) async {
    for (final (width, height) in [(360.0, 760.0), (1366.0, 768.0)]) {
      SharedPreferences.setMockInitialValues({});
      await open(tester, width: width, height: height);
      await pass(tester, 7);
      final stage = tester.state<ChikuHelloState>(hello);
      expect(stage.disc!.width, greaterThan(150));
      await tester.tap(find.text('Okay'));
      var last = stage.disc!;
      for (var i = 0; i < 90 && hello.evaluate().isNotEmpty; i++) {
        last = stage.disc ?? last;
        await tester.pump(const Duration(microseconds: 16667));
      }
      final door = tester.getRect(find.byType(ChikuDoor));
      expect((last.center - door.center).distance, lessThan(3));
      expect(last.width, closeTo(door.width, 4));
      await close(tester);
    }
  });

  testWidgets('only on Home, and only when nothing lies over it', (
    tester,
  ) async {
    await open(tester);
    _pages.currentState!.pushNamed('/elsewhere');
    await pass(tester, 4);
    expect(hello, findsNothing);
    _pages.currentState!.pop();
    await pass(tester, .5);
    showDialog<void>(
      context: _pages.currentContext!,
      builder: (_) => const AlertDialog(title: Text('A question')),
    ).ignore();
    await pass(tester, 4);
    expect(hello, findsNothing);
    _pages.currentState!.pop();
    await pass(tester, 1);
    // Somebody is at work: he waits.
    await tester.tap(find.text('On the page'));
    await pass(tester, 1);
    expect(hello, findsNothing);
    await pass(tester, 1);
    expect(hello, findsOneWidget);
    // A page comes, from a message for instance. He leaves, and comes again.
    _pages.currentState!.pushNamed('/elsewhere');
    await pass(tester, .5);
    expect(hello, findsNothing);
    expect(ChikuDoor.out.value, isFalse);
    _pages.currentState!.pop();
    await pass(tester, 2.5);
    expect(hello, findsOneWidget);
    await close(tester);
  });

  testWidgets('not for somebody who only looks into the shop', (tester) async {
    _who = null;
    await open(tester);
    await pass(tester, 4);
    expect(hello, findsNothing);
    await close(tester);
  });

  testWidgets('nobody is there: he goes in, and says it another time', (
    tester,
  ) async {
    await open(tester);
    await pass(tester, 2);
    for (var i = 0; i < 420; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(hello, findsNothing);
    for (var i = 0; i < 500; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.binding.transientCallbackCount, 0);
    await close(tester);
    await open(tester);
    await pass(tester, 2);
    expect(hello, findsOneWidget);
    await close(tester);
  });

  testWidgets('with less movement it is a still picture', (tester) async {
    await open(tester, still: true);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 100));
    expect(hello, findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
    expect(find.text("Hello! I'm Chiku."), findsOneWidget);
    expect(await pinkOf(tester), greaterThan(100), reason: 'he is in it');
    await tester.tap(find.text('Okay'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(hello, findsNothing);
    expect(find.text('Tap me here, any time.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Tap me here, any time.'), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await close(tester);
  });

  testWidgets('"Back", Escape and Enter end it', (tester) async {
    final ways = <Future<void> Function(GuideLayerState)>[
      (layer) async => expect(layer.takesBack(), isTrue),
      (_) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      (_) => tester.sendKeyEvent(LogicalKeyboardKey.enter),
    ];
    for (final (i, way) in ways.indexed) {
      SharedPreferences.setMockInitialValues({});
      final layer = await open(tester);
      expect(layer.takesBack(), isFalse);
      await pass(tester, 7);
      expect(hello, findsOneWidget);
      await way(layer);
      await pass(tester, .3);
      // One press is one: his door flies, and is not cut off by a second.
      expect(hello, findsOneWidget, reason: 'way $i');
      await pass(tester, 1.1);
      expect(hello, findsNothing, reason: 'way $i');
      expect(_pressed, 0);
      final kept = await SharedPreferences.getInstance();
      expect(kept.getBool('guide_hello_u1'), isTrue);
      await close(tester);
    }
  });

  testWidgets('he can be called right after it', (tester) async {
    await open(tester);
    await pass(tester, 7);
    await tester.tap(find.text('Okay'));
    await pass(tester, 1.4);
    await tester.tap(find.byType(ChikuDoor));
    await pass(tester, 1.6);
    expect(find.byType(AskChiku), findsOneWidget);
    await close(tester);
  });

  testWidgets('it fits: small, large letters, on its side, wide, night', (
    tester,
  ) async {
    for (final (name, width, height, letters, dark) in const [
      ('small', 360.0, 640.0, 1.4, false),
      ('phone', 390.0, 844.0, 1.0, true),
      ('side', 740.0, 360.0, 1.0, false),
      ('desk', 1366.0, 768.0, 1.0, false),
    ]) {
      SharedPreferences.setMockInitialValues({});
      await open(
        tester,
        width: width,
        height: height,
        letters: letters,
        dark: dark,
      );
      await pass(tester, 7);
      expect(tester.takeException(), isNull, reason: name);
      final room = Offset.zero & Size(width, height);
      for (final words in ["Hello! I'm Chiku.", 'Okay']) {
        final at = tester.getRect(find.text(words));
        expect(room.contains(at.topLeft), isTrue, reason: '$name $words');
        expect(room.contains(at.bottomRight), isTrue, reason: '$name $words');
      }
      final stage = tester.state<ChikuHelloState>(hello);
      expect(stage.disc!.width, greaterThan(140), reason: name);
      expect(stage.disc!.top, greaterThanOrEqualTo(0), reason: name);
      await shoot(tester, 'hello_$name');
      await close(tester);
    }
  });

  testWidgets('a screen reader has the words at once', (tester) async {
    final reader = tester.ensureSemantics();
    await open(tester);
    await pass(tester, 1.8);
    expect(find.semantics.byLabel(RegExp("Hello! I'm Chiku")), findsOne);
    expect(find.semantics.byLabel('On the page'), findsNothing);
    await pass(tester, 5);
    await tester.tap(find.text('Okay'));
    await pass(tester, 1.4);
    expect(find.semantics.byLabel('On the page'), findsOne);
    await close(tester);
    reader.dispose();
  });
}
