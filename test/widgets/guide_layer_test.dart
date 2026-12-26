import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/guide/guide.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/guide_runner.dart';
import 'package:stock_management/guide/target.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/widgets/chiku/chiku.dart';
import 'package:stock_management/widgets/chiku/chiku_door.dart';
import 'package:stock_management/widgets/chiku/chiku_touch.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/desk/desk_shell.dart';
import 'package:stock_management/widgets/floating_bottom_nav.dart'
    show FloatingNavTabKind;
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/guide/guide_say.dart';

import '../helpers/firebase_test_setup.dart';
import '../screens/inside/people_test_app.dart';

final _pages = GlobalKey<NavigatorState>();
int _pressed = 0;
int _left = 28;

/// Whether he is switched on in super admin.
final _lives = ValueNotifier(true);

class _App extends StatelessWidget {
  const _App({
    this.letters = 1,
    this.still = false,
    this.keyboard = 0,
    this.strip = 0,
  });

  final double letters;
  final bool still;
  final double keyboard;

  /// Over the whole app, while a platform admin looks into a shop.
  final double strip;

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _pages,
    theme: AppTheme.lightTheme,
    navigatorObservers: [DeskNav.instance.observer],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: still,
        textScaler: TextScaler.linear(letters),
        viewInsets: EdgeInsets.only(bottom: keyboard),
      ),
      child: Column(
        children: [
          SizedBox(height: strip),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: _lives,
              builder: (context, lives, shell) => GuideLayer(
                navigatorKey: _pages,
                products: () => {
                  'chai': (name: 'Masala Chai', quantity: _left),
                },
                lives: lives,
                child: shell!,
              ),
              child: DeskShell(navigatorKey: _pages, child: child!),
            ),
          ),
        ],
      ),
    ),
    onGenerateRoute: (settings) => PageRouteBuilder<void>(
      settings: settings,
      pageBuilder: (_, _, _) => switch (settings.name) {
        '/' => const _Home(),
        '/job' => const _Job(),
        '/slow' => const _Slow(),
        '/long' => const _Long(),
        _ => _Plain(settings.name!),
      },
    ),
  );
}

AppBar _bar(String title) => AppBar(
  title: Text(title),
  actions: const [
    ChikuDoor(key: GuideLayer.door),
    SizedBox(width: 10),
  ],
);

class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  void initState() {
    super.initState();
    DeskNav.instance.enterShop(this, FloatingNavTabKind.home, (_) {});
  }

  @override
  void dispose() {
    DeskNav.instance.leaveShop(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _bar('Home'),
    body: ListView(
      children: [
        const SizedBox(height: 300),
        Center(
          child: TextButton(
            onPressed: () => Navigator.pushNamed(context, '/job'),
            child: const Text('The job'),
          ),
        ),
        const SizedBox(height: 160),
        Center(
          child: TextButton(
            onPressed: () => Navigator.pushNamed(context, '/other'),
            child: const Text('My own business'),
          ),
        ),
        const SizedBox(height: 900),
      ],
    ),
  );
}

/// Still fetches what belongs on it.
class _Slow extends StatefulWidget {
  const _Slow();

  @override
  State<_Slow> createState() => _SlowState();
}

class _SlowState extends State<_Slow> {
  bool _isHere = false;
  late final _comes = Timer(
    const Duration(seconds: 6),
    () => setState(() => _isHere = true),
  );

  @override
  void initState() {
    super.initState();
    _comes.isActive;
  }

  @override
  void dispose() {
    _comes.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _bar('Slow'),
    body: Center(
      child: _isHere
          ? FilledButton(onPressed: () {}, child: const Text('Metro'))
          : const CircularProgressIndicator(),
    ),
  );
}

final _list = ScrollController();

class _Long extends StatelessWidget {
  const _Long();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _bar('Long'),
    body: ListView.builder(
      controller: _list,
      itemCount: 2000,
      itemBuilder: (_, i) => ListTile(title: Text('Row $i'), onTap: () {}),
    ),
  );
}

class _Plain extends StatelessWidget {
  const _Plain(this.name);

  final String name;

  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: _bar(name), body: const SizedBox());
}

class _Job extends StatefulWidget {
  const _Job();

  @override
  State<_Job> createState() => _JobState();
}

class _JobState extends State<_Job> {
  int _at = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _bar('The job'),
    body: ListView(
      children: [
        const SizedBox(height: 180),
        if (_at == 0)
          Center(
            child: FilledButton(
              onPressed: () {
                _pressed++;
                setState(() => _at = 1);
              },
              child: const Text('Metro'),
            ),
          ),
        if (_at == 1)
          Padding(
            padding: const EdgeInsets.all(20),
            child: TextField(
              decoration: const InputDecoration(labelText: 'How many'),
              onChanged: (_) => setState(() {}),
            ),
          ),
        if (_at == 1)
          TextButton(
            onPressed: () => setState(() {
              _at = 2;
              _left = 48;
            }),
            child: const Text('Put in stock'),
          ),
        if (_at == 2) const Text('1 thing is in.'),
        const SizedBox(height: 900),
      ],
    ),
  );
}

const _tap = Say('Tap {it}.', '{it} dabaiye.');
const _guide = Guide(
  steps: [
    GuideStep([Way(Target.words('Metro'), _tap)]),
    GuideStep([
      Way(
        Target.words('How many'),
        Say('Type how many.', 'Kitne, likhiye.'),
        by: Doing.typing,
      ),
    ]),
    GuideStep([Way(Target.start('Put '), _tap)]),
  ],
  done: Target.words('1 thing is in.'),
  changes: Changes.up,
);

Topic _topic({Guide? guide = _guide, String route = '/job'}) => Topic(
  id: 'job',
  name: 'The job',
  what: const Say('It is only a test.', 'Yeh sirf test hai.'),
  route: route,
  ownGuide: guide,
);

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await GuideLayer.ready();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _pressed = 0;
    _left = 28;
  });

  Future<void> pass(WidgetTester tester, double seconds) async {
    for (var i = 0; i < seconds * 60; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
  }

  Future<GuideLayerState> open(
    WidgetTester tester, {
    Size size = const Size(360, 760),
    double letters = 1,
    bool still = false,
    double keyboard = 0,
    double strip = 0,
    HomeCustomizationProvider? home,
  }) async {
    final app = _App(
      letters: letters,
      still: still,
      keyboard: keyboard,
      strip: strip,
    );
    await PeopleShop().show(
      tester,
      const SizedBox(),
      app: home == null
          ? app
          : ChangeNotifierProvider.value(value: home, child: app),
      width: size.width,
      height: size.height,
    );
    addTearDown(() => ChikuDoor.out.value = false);
    return tester.state(find.byType(GuideLayer));
  }

  Rect say(WidgetTester tester) => tester.getRect(find.byType(GuideSay));

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('from Home to "done", and only the person presses', (
    tester,
  ) async {
    final layer = await open(tester);
    expect(find.byType(GuideSay), findsNothing);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 1.6);
    // On the button that opens it, with its words.
    expect(layer.runner.at, GuideAt.here);
    final words = find.textContaining('I open it for you', findRichText: true);
    expect(words, findsOneWidget);
    expect(layer.him.sitting, isTrue);
    await pass(tester, 3.4);
    expect(DeskNav.instance.page, '/job');
    expect((layer.runner.at, layer.runner.number), (GuideAt.step, 1));
    expect(find.text('1 of 3'), findsOneWidget);
    expect(_pressed, 0, reason: 'he pressed it himself');

    await tester.tap(find.text('Metro'));
    expect(_pressed, 1, reason: 'the finger goes through to the button');
    await pass(tester, 2);
    expect(layer.runner.number, 2);
    await tester.enterText(find.byType(TextField), '20');
    await pass(tester, .3);
    expect(layer.him.move, Move.count);
    await pass(tester, 2.5);
    expect(layer.runner.number, 3);
    await tester.tap(find.text('Put in stock'));
    const joys = {Move.flip, Move.dance, Move.clap, Move.hop};
    var isGlad = false;
    for (var i = 0; i < 120; i++) {
      await pass(tester, 1 / 60);
      isGlad |= joys.contains(layer.him.move);
    }
    expect(isGlad, isTrue);
    expect(layer.runner.at, GuideAt.done);
    expect(
      find.textContaining('28 is now 48', findRichText: true),
      findsOneWidget,
    );
    // Any tap, and he goes home.
    await tester.tapAt(const Offset(180, 200));
    await pass(tester, 3.5);
    expect(layer.isOut, isFalse);
    expect(ChikuDoor.out.value, isFalse);
    expect(find.byType(GuideSay), findsNothing);
    await close(tester);
  });

  testWidgets('the ring and the bubble leave the button free', (tester) async {
    for (final (size, letters, keyboard) in const [
      (Size(360, 760), 1.0, 0.0),
      (Size(360, 640), 1.4, 0.0),
      (Size(360, 640), 1.4, 260.0),
      (Size(1366, 768), 1.0, 0.0),
    ]) {
      final layer = await open(
        tester,
        size: size,
        letters: letters,
        keyboard: keyboard,
      );
      _pages.currentState!.pushNamed('/job');
      await pass(tester, .5);
      unawaited(layer.runner.start(_topic()));
      await pass(tester, 3);
      final why = '$size, letters $letters, keyboard $keyboard';
      expect(layer.runner.at, GuideAt.step, reason: why);
      final button = layer.runner.spot!.rect;
      expect(say(tester).overlaps(button), isFalse, reason: why);
      expect(say(tester).top, greaterThanOrEqualTo(0), reason: why);
      expect(
        say(tester).bottom,
        lessThanOrEqualTo(size.height - keyboard),
        reason: why,
      );
      expect(say(tester).right, lessThanOrEqualTo(size.width), reason: why);
      expect(tester.takeException(), isNull, reason: why);
      await close(tester);
    }
  });

  testWidgets('he goes along when the page is scrolled', (tester) async {
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/job');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 3);
    final before = layer.him.at.dy, bubble = say(tester).top;
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(60);
    await pass(tester, .5);
    expect(layer.him.at.dy, closeTo(before - 60, 1));
    expect(say(tester).top, closeTo(bubble - 60, 1));
    await close(tester);
  });

  testWidgets('"Stop" and Escape send him home', (tester) async {
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/job');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 3);
    await tester.tap(find.text('Stop'));
    expect(layer.runner.at, GuideAt.home);
    await pass(tester, 3);
    expect(layer.isOut, isFalse);

    unawaited(layer.runner.start(_topic()));
    await pass(tester, 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(layer.runner.at, GuideAt.home);
    await pass(tester, 3);
    expect(DeskNav.instance.page, '/job', reason: 'the page stays');
    await close(tester);
  });

  testWidgets('switched off in super admin he goes at once, and comes back', (
    tester,
  ) async {
    addTearDown(() => _lives.value = true);
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/job');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 3);
    expect(layer.runner.at, GuideAt.step);

    _lives.value = false;
    await pass(tester, 3);
    expect(layer.runner.at, GuideAt.home);
    expect(layer.isOut, isFalse);
    expect(layer.isOffered, isFalse);
    // No page knows of him, and a call of his finds nobody.
    final page = tester.element(find.text('Metro'));
    expect(GuideLayer.of(page), isNull);
    await layer.call();
    await pass(tester, 2);
    expect(find.byType(GuideSay), findsNothing);

    _lives.value = true;
    await pass(tester, .5);
    expect(GuideLayer.of(page), layer);
    expect(layer.isOffered, isTrue);
    await close(tester);
  });

  testWidgets('at home nothing is drawn and nothing runs', (tester) async {
    final layer = await open(tester);
    await pass(tester, 50);
    expect(tester.binding.hasScheduledFrame, isFalse);
    unawaited(layer.runner.start(_topic(guide: null)));
    await pass(tester, 6);
    expect(layer.runner.at, GuideAt.tells);
    layer.runner.stop();
    await pass(tester, 50);
    expect(layer.isOut, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await close(tester);
  });

  testWidgets('with less movement he is simply there', (tester) async {
    final layer = await open(tester, still: true);
    _pages.currentState!.pushNamed('/job');
    await tester.pump();
    await tester.pump();
    unawaited(layer.runner.start(_topic()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(layer.him.walking, isFalse);
    expect(layer.runner.at, GuideAt.step);
    expect(
      layer.him.at.dy,
      closeTo(layer.runner.spot!.rect.top, 1),
      reason: 'he sits on it',
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.transientCallbackCount, 0);
    layer.runner.stop();
    await tester.pump(const Duration(seconds: 1));
    expect(layer.isOut, isFalse);
    await close(tester);
  });

  testWidgets('a page is told, with the way there by hand', (tester) async {
    final layer = await open(tester);
    unawaited(layer.runner.start(_topic(guide: null, route: '/elsewhere')));
    await pass(tester, 6);
    expect(DeskNav.instance.page, '/elsewhere');
    expect(
      find.textContaining('only a test', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('Next time'), findsOneWidget);
    // He sits on his own bubble.
    expect(layer.him.at.dy, closeTo(say(tester).top, 3));
    layer.speak(GuideTongue.hindi);
    await tester.pump();
    expect(find.textContaining('Agli baar'), findsOneWidget);
    await tester.tap(find.text('Theek hai'));
    await pass(tester, 3);
    expect(layer.isOut, isFalse);
    final kept = await SharedPreferences.getInstance();
    expect(kept.getString('guide_tongue'), 'hi');
    await close(tester);
  });

  testWidgets('next time: over Home, when it has a shortcut there', (
    tester,
  ) async {
    final home = HomeCustomizationProvider();
    await home.setCompanyId('c1');
    addTearDown(home.dispose);
    final layer = await open(tester, home: home);
    unawaited(layer.runner.start(GuideBook.byId('customers')!));
    await pass(tester, 6);
    final seen = home.idsFor(FeatureVisibility.read(_pages.currentContext!));
    expect(seen, contains('customers'));
    expect(
      find.textContaining('Next time: Home, then Customers'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('back, another page, and out of the shop', (tester) async {
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/job');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 3);
    _pages.currentState!.pop();
    await pass(tester, 1.5);
    expect(layer.runner.at, GuideAt.home);

    unawaited(layer.runner.start(_topic()));
    await pass(tester, 6);
    expect(layer.runner.at, GuideAt.step);
    _pages.currentState!.pushNamed('/pos/fast');
    await pass(tester, .5);
    expect(layer.runner.at, GuideAt.home, reason: 'a customer waits there');
    await close(tester);
  });

  testWidgets('the app goes away and comes back', (tester) async {
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/job');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 30));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.tap(find.text('Metro'));
    await pass(tester, 2);
    expect(layer.runner.number, 2);
    await close(tester);
  });

  testWidgets('his words are read out, he and the ring are not', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/job');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 3);
    // The mark and the words are on the same thing, or nothing is said.
    final read = find.semantics.byPredicate(
      (node) => node.flagsCollection.isLiveRegion,
    );
    expect(read, findsOne);
    expect(read.evaluate().single.label, 'Tap Metro.');
    // "Stop" is a button of its own.
    expect(find.bySemanticsLabel('Stop'), findsOneWidget);
    semantics.dispose();
    await close(tester);
  });

  testWidgets('they go somewhere else while he names the button', (
    tester,
  ) async {
    final layer = await open(tester);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 1.6);
    expect(layer.runner.at, GuideAt.here);
    await tester.tap(find.text('My own business'));
    await pass(tester, 4);
    expect(DeskNav.instance.page, '/other');
    expect(layer.runner.at, GuideAt.home);
    expect(layer.isOut, isFalse);
    await close(tester);
  });

  testWidgets('they press the button before he does: he goes on at once', (
    tester,
  ) async {
    final layer = await open(tester);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 1.6);
    await tester.tap(find.text('The job'));
    await pass(tester, 1.2);
    expect((layer.runner.at, layer.runner.number), (GuideAt.step, 1));
    expect(
      _pages.currentState!.canPop() && find.byType(_Job).evaluate().length == 1,
      isTrue,
      reason: 'the page is there once',
    );
    await close(tester);
  });

  testWidgets('a strip over the app: the ring is still round the button', (
    tester,
  ) async {
    for (final strip in const [0.0, 60.0]) {
      final layer = await open(tester, strip: strip);
      _pages.currentState!.pushNamed('/job');
      await pass(tester, .5);
      unawaited(layer.runner.start(_topic()));
      await pass(tester, 3);
      final button = tester.getRect(find.widgetWithText(FilledButton, 'Metro'));
      final top = tester.getTopLeft(find.byType(GuideLayer));
      final ring = layer.runner.spot!.rect.shift(top);
      expect((ring.top - button.top).abs(), lessThan(8), reason: '$strip');
      expect((ring.bottom - button.bottom).abs(), lessThan(8));
      // And the finger is where he thinks it is.
      await tester.tap(find.text('Metro'));
      await pass(tester, 2);
      expect(layer.runner.number, 2, reason: '$strip');
      await close(tester);
    }
  });

  testWidgets('with less movement he goes along as well', (tester) async {
    final layer = await open(tester, still: true);
    _pages.currentState!.pushNamed('/job');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic()));
    await pass(tester, 2);
    final before = layer.him.at;
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -90));
    await pass(tester, .6);
    expect(layer.him.at.dy, closeTo(before.dy - 90, 14));
    final button = tester.getRect(find.widgetWithText(FilledButton, 'Metro'));
    expect(layer.runner.spot!.rect.top, closeTo(button.top, 8));
    layer.runner.stop();
    await pass(tester, .5);
    expect(layer.isOut, isFalse);
    // No timer of his is left behind.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('the page still loads when he comes: he waits for it', (
    tester,
  ) async {
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/slow');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic(route: '/slow')));
    await pass(tester, 4);
    expect(layer.runner.at, GuideAt.walking);
    expect(find.byType(GuideSay), findsNothing);
    await pass(tester, 3.5);
    expect((layer.runner.at, layer.runner.number), (GuideAt.step, 1));
    await close(tester);
  });

  testWidgets('"Stop" while he looks through a long list: it stands still', (
    tester,
  ) async {
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/long');
    await pass(tester, .5);
    unawaited(layer.runner.start(_topic(route: '/long')));
    await pass(tester, 1);
    expect(_list.offset, greaterThan(0));
    layer.runner.stop();
    await pass(tester, .2);
    final there = _list.offset;
    await pass(tester, 2);
    expect(_list.offset, there);
    await close(tester);
  });

  testWidgets('a sheet of their own: he leaves it to them, and comes back', (
    tester,
  ) async {
    for (final still in const [false, true]) {
      final layer = await open(tester, still: still);
      _pages.currentState!.pushNamed('/job');
      await pass(tester, .5);
      unawaited(layer.runner.start(_topic()));
      await pass(tester, 3);
      expect(find.byType(GuideSay), findsOneWidget);
      unawaited(
        showModalBottomSheet<void>(
          context: _pages.currentContext!,
          builder: (_) => const SizedBox(height: 400, child: Text('Paste')),
        ),
      );
      await pass(tester, 3.5);
      expect(find.text('Paste'), findsOneWidget);
      expect(find.byType(GuideSay), findsNothing);
      expect(layer.isOut, isFalse, reason: 'nor does he stand on it');
      _pages.currentState!.pop();
      await pass(tester, 3);
      expect((layer.runner.at, layer.runner.number), (GuideAt.step, 1));
      expect(find.byType(GuideSay), findsOneWidget);
      expect(layer.isOut, isTrue);
      await tester.tap(find.text('Metro'));
      await pass(tester, 2);
      expect(layer.runner.number, 2);
      await close(tester);
    }
  });

  testWidgets('nothing he knows is there: he asks', (tester) async {
    final layer = await open(tester);
    _pages.currentState!.pushNamed('/job');
    await pass(tester, .5);
    unawaited(
      layer.runner.start(
        _topic(
          guide: const Guide(
            steps: [
              GuideStep([Way(Target.words('Metro'), _tap)]),
              GuideStep([Way(Target.words('Not there'), _tap)]),
            ],
            done: Target.words('Never'),
          ),
        ),
      ),
    );
    await pass(tester, 3);
    // It leads somewhere else than he thought.
    await tester.tap(find.text('Metro'));
    await pass(tester, 4);
    expect(layer.runner.at, GuideAt.lost);
    expect(find.text('Go on'), findsOneWidget);
    await tester.tap(find.text('Go on'));
    await pass(tester, .5);
    expect(layer.runner.at, GuideAt.step);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await pass(tester, 3);
    await close(tester);
  });

  testWidgets('he can be stroked, tickled and poked', (tester) async {
    final him = Chiku(at: const Offset(200, 300), size: .6, whims: false);
    await tester.pumpWidget(
      Directionality(textDirection: TextDirection.ltr, child: ChikuTouch(him)),
    );
    void live(int frames) {
      for (var i = 0; i < frames; i++) {
        him.step(1 / 60);
      }
    }

    live(10);
    Offset on(double x, double y) => him.at + Offset(x, y) * him.size;
    for (final (at, move) in [
      (on(0, -104), Move.boop),
      (on(0, -34), Move.tickle),
      (on(-24, -150), Move.giggle),
      (on(96, -90), Move.tailhug),
    ]) {
      await tester.tapAt(at);
      expect(him.move, move);
      live(200);
      await tester.pump(const Duration(seconds: 4));
    }
    // Beside him the finger goes to what lies under him.
    await tester.tapAt(const Offset(20, 20));
    expect(him.move, isNull);

    final hand = await tester.startGesture(on(-20, -150));
    for (var i = 0; i < 12; i++) {
      await hand.moveBy(Offset(i.isEven ? 12 : -12, 1));
    }
    expect(him.move, Move.pet);
    for (var i = 0; i < 24; i++) {
      await hand.moveBy(Offset(i.isEven ? 14 : -14, 0));
    }
    await hand.up();
    expect(him.move, Move.love);
    live(200);
    await tester.pump(const Duration(seconds: 4));
    for (var i = 0; i < 6; i++) {
      await tester.tapAt(on(0, -34));
      await tester.pump(const Duration(milliseconds: 200));
      live(12);
    }
    expect(him.move, Move.pout);
    him.dispose();
  });
}
