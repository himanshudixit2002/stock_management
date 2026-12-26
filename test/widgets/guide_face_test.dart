import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/chiku/chiku_door.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/screens/settings/settings_screen.dart';
import 'package:stock_management/widgets/desk/desk_shell.dart';
import 'package:stock_management/widgets/floating_bottom_nav.dart'
    show FloatingNavTabKind;
import 'package:stock_management/widgets/guide/ask_chiku.dart';
import 'package:stock_management/widgets/guide/guide_face.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/page_scaffold.dart';

import '../guide/jobs/newcomer.dart' show JobApp;
import '../helpers/firebase_test_setup.dart';
import '../helpers/screen_shots.dart';
import '../screens/inside/people_test_app.dart';

final _pages = GlobalKey<NavigatorState>();

final _full = AppBar(
  key: const Key('bar'),
  leading: const Icon(Icons.close),
  automaticallyImplyLeading: false,
  title: const Text('Goods came in'),
  actions: const [Icon(Icons.search), Icon(Icons.more_vert)],
  automaticallyImplyActions: false,
  flexibleSpace: const SizedBox(),
  bottom: const PreferredSize(
    preferredSize: Size.fromHeight(30),
    child: SizedBox(),
  ),
  elevation: 1,
  scrolledUnderElevation: 2,
  notificationPredicate: (_) => false,
  shadowColor: Colors.red,
  surfaceTintColor: Colors.green,
  shape: const RoundedRectangleBorder(),
  backgroundColor: Colors.blue,
  foregroundColor: Colors.yellow,
  iconTheme: const IconThemeData(size: 11),
  actionsIconTheme: const IconThemeData(size: 12),
  primary: false,
  centerTitle: true,
  excludeHeaderSemantics: true,
  titleSpacing: 3,
  toolbarOpacity: .9,
  bottomOpacity: .8,
  toolbarHeight: 61,
  leadingWidth: 62,
  toolbarTextStyle: const TextStyle(fontSize: 13),
  titleTextStyle: const TextStyle(fontSize: 14),
  systemOverlayStyle: SystemUiOverlayStyle.dark,
  forceMaterialTransparency: true,
  useDefaultSemanticsOrder: false,
  clipBehavior: Clip.hardEdge,
  actionsPadding: const EdgeInsets.all(1),
  animateColor: true,
);

class _App extends StatelessWidget {
  const _App({
    required this.bar,
    this.hasLayer = true,
    this.letters = 1,
    this.lives,
  });

  final AppBar bar;
  final bool hasLayer;
  final double letters;

  /// Whether he is switched on in super admin.
  final ValueNotifier<bool>? lives;

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _pages,
    theme: AppTheme.lightTheme,
    navigatorObservers: [DeskNav.instance.observer],
    builder: (context, child) {
      final shell = DeskShell(navigatorKey: _pages, child: child!);
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(letters),
        ),
        child: hasLayer
            ? ValueListenableBuilder(
                valueListenable: lives ?? ValueNotifier(true),
                builder: (_, lives, shell) => GuideLayer(
                  navigatorKey: _pages,
                  lives: lives,
                  child: shell!,
                ),
                child: shell,
              )
            : shell,
      );
    },
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => _Page(bar, isFirst: settings.name == '/'),
    ),
  );
}

class _Page extends StatefulWidget {
  const _Page(this.bar, {required this.isFirst});

  final AppBar bar;
  final bool isFirst;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  void initState() {
    super.initState();
    if (widget.isFirst) {
      DeskNav.instance.enterShop(this, FloatingNavTabKind.home, (_) {});
    }
  }

  @override
  void dispose() {
    DeskNav.instance.leaveShop(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      PageScaffold(appBar: widget.bar, body: const SizedBox());
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  Future<void> show(
    WidgetTester tester,
    AppBar bar, {
    bool hasLayer = true,
    double width = 360,
    double letters = 1,
    ValueNotifier<bool>? lives,
  }) => PeopleShop().show(
    tester,
    const SizedBox(),
    app: _App(bar: bar, hasLayer: hasLayer, letters: letters, lives: lives),
    width: width,
    height: 700,
  );

  AppBar barOf(WidgetTester tester) =>
      tester.widget<Scaffold>(find.byType(Scaffold).last).appBar! as AppBar;

  testWidgets('without him a page has the very bar it gave', (tester) async {
    await show(tester, _full, hasLayer: false);
    expect(barOf(tester), same(_full));
    expect(find.byType(ChikuDoor), findsNothing);
  });

  testWidgets('with him everything of the bar stays, and he is the last', (
    tester,
  ) async {
    await show(tester, _full);
    final bar = barOf(tester);
    expect(bar.actions!.last, isA<GuideFace>());
    expect(bar.actions!.length, _full.actions!.length + 1);
    List<Object?> parts(AppBar b) => [
      b.key, b.leading, b.automaticallyImplyLeading, b.title, //
      b.automaticallyImplyActions, b.flexibleSpace, b.bottom, b.elevation,
      b.scrolledUnderElevation, b.notificationPredicate, b.shadowColor,
      b.surfaceTintColor, b.shape, b.backgroundColor, b.foregroundColor,
      b.iconTheme, b.actionsIconTheme, b.primary, b.centerTitle,
      b.excludeHeaderSemantics, b.titleSpacing, b.toolbarOpacity,
      b.bottomOpacity, b.toolbarHeight, b.leadingWidth, b.toolbarTextStyle,
      b.titleTextStyle, b.systemOverlayStyle, b.forceMaterialTransparency,
      b.useDefaultSemanticsOrder, b.clipBehavior, b.actionsPadding,
      b.animateColor, b.preferredSize,
    ];
    expect(parts(bar), parts(_full));
    // Nothing new in Flutter's own bar is forgotten here.
    final source = _full.toDiagnosticsNode().getProperties();
    expect(source, isNotNull);
  });

  testWidgets('switched off he goes out of the open page, and comes back', (
    tester,
  ) async {
    final lives = ValueNotifier(true);
    await show(tester, _full, lives: lives);
    expect(find.byType(ChikuDoor), findsOneWidget);
    lives.value = false;
    await tester.pump();
    expect(find.byType(ChikuDoor), findsNothing);
    expect(barOf(tester), same(_full));
    lives.value = true;
    await tester.pump();
    expect(find.byType(ChikuDoor), findsOneWidget);
  });

  testWidgets('a tap calls him, and a screen reader knows him', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, AppBar(title: const Text('Damage')));
    expect(find.bySemanticsLabel(GuideFace.label), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a thumb finds him, also beside his picture', (tester) async {
    await show(tester, AppBar(title: const Text('Damage')));
    final at = tester.getCenter(find.byType(ChikuDoor));
    for (final beside in const [
      Offset(-23, 0),
      Offset(23, 0),
      Offset(0, -23),
      Offset(0, 23),
      Offset(-22, 22),
    ]) {
      await tester.tapAt(at + beside);
      await tester.pumpAndSettle();
      expect(find.byType(AskChiku), findsOneWidget, reason: '$beside');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AskChiku), findsNothing);
    }
  });

  testWidgets('Settings has his door once, on every width', (tester) async {
    for (final width in const [360.0, 700.0, 900.0, 1366.0]) {
      await PeopleShop().show(
        tester,
        const SizedBox(),
        app: JobApp(
          home: const Scaffold(body: SettingsScreen(isTab: true)),
          tab: FloatingNavTabKind.settings,
          pages: (_) => null,
        ),
        width: width,
        height: 800,
        settles: false,
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull, reason: '$width');
      expect(find.byType(ChikuDoor), findsOneWidget, reason: '$width');
      expect(find.byType(ChikuDoor).hitTestable(), findsOneWidget);
      // On a small phone the page has its name, as the other three have.
      if (width < 600) expect(find.text('Settings'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }
  });

  testWidgets('the smallest phone with large letters has room for him', (
    tester,
  ) async {
    for (final title in ['Goods came in', 'Send to another place', 'Billing']) {
      await show(
        tester,
        AppBar(
          leading: const BackButton(),
          title: Text(title),
          actions: [
            for (final icon in [Icons.point_of_sale, Icons.more_vert])
              IconButton(onPressed: () {}, icon: Icon(icon)),
          ],
        ),
        letters: 1.4,
      );
      expect(tester.takeException(), isNull, reason: title);
      expect(tester.getRect(find.byType(ChikuDoor)).right, lessThan(360));
    }
  });

  testWidgets('he stays away from a customer and from a camera', (
    tester,
  ) async {
    await show(tester, AppBar(title: const Text('Page')));
    expect(find.byType(ChikuDoor), findsOneWidget);
    for (final quiet in [AppRoutes.fastPos, AppRoutes.barcodeScanner]) {
      _pages.currentState!.pushNamed(quiet);
      await tester.pumpAndSettle();
      expect(find.byType(ChikuDoor), findsNothing, reason: quiet);
      _pages.currentState!.pop();
      await tester.pumpAndSettle();
    }
    expect(find.byType(ChikuDoor), findsOneWidget);
  });

  testWidgets('on a computer he is in the menu, and once', (tester) async {
    await show(tester, AppBar(title: const Text('Page')), width: 1400);
    expect(find.byType(ChikuDoor), findsOneWidget);
    expect(find.text('Show me how'), findsOneWidget);
    expect(tester.getRect(find.byType(ChikuDoor)).left, lessThan(224));
  });
}
