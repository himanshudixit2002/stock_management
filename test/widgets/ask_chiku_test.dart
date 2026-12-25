import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/guide/guide.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/guide_runner.dart';
import 'package:stock_management/guide/ways.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/screens/help/help_screen.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/widgets/chiku/chiku.dart';
import 'package:stock_management/widgets/chiku/chiku_door.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/desk/desk_shell.dart';
import 'package:stock_management/widgets/floating_bottom_nav.dart'
    show FloatingNavTabKind;
import 'package:stock_management/widgets/guide/ask_chiku.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/guide/new_names_sheet.dart';
import 'package:stock_management/widgets/page_scaffold.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/screen_shots.dart';
import '../screens/inside/people_test_app.dart';

final _pages = GlobalKey<NavigatorState>();

class _App extends StatelessWidget {
  const _App({this.still = false, this.letters = 1, this.dark = false});

  final bool still;
  final double letters;
  final bool dark;

  @override
  Widget build(BuildContext context) => MultiProvider(
    // What the moving pictures ask about the shop.
    providers: [
      ChangeNotifierProvider(create: (_) => CategoryProvider()),
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ChangeNotifierProvider(create: (_) => HomeCustomizationProvider()),
    ],
    child: _app(),
  );

  Widget _app() => MaterialApp(
    navigatorKey: _pages,
    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
    navigatorObservers: [DeskNav.instance.observer],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: still,
        textScaler: TextScaler.linear(letters),
      ),
      child: GuideLayer(
        navigatorKey: _pages,
        child: DeskShell(navigatorKey: _pages, child: child!),
      ),
    ),
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => settings.name == AppRoutes.help
          ? const HelpScreen()
          : _Page(settings.name!),
    ),
  );
}

/// An ear that hears nothing, but knows whether it is open.
class _Ear extends NovaVoiceService {
  bool isOpen = false, isGone = false;

  @override
  bool get isListening => isOpen;
  @override
  Future<bool> startListening({
    VoidCallback? onFinalResult,
    Duration listenFor = const Duration(seconds: 30),
    Duration pauseFor = const Duration(seconds: 5),
    bool hold = false,
  }) async {
    isOpen = true;
    notifyListeners();
    return true;
  }

  @override
  Future<String> stopListening() async {
    isOpen = false;
    return '';
  }

  @override
  Future<void> cancelListening() async => isOpen = false;

  @override
  void dispose() {
    isGone = true;
    isOpen = false;
    super.dispose();
  }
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
    body: const SizedBox.expand(),
  );
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  Future<void> pass(WidgetTester tester, double seconds) async {
    for (var i = 0; i < seconds * 60; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
  }

  Future<GuideLayerState> open(
    WidgetTester tester, {
    PeopleShop? shop,
    double width = 360,
    double height = 760,
    bool still = false,
    double letters = 1,
    bool dark = false,
    bool calls = true,
  }) async {
    await (shop ?? PeopleShop()).show(
      tester,
      const SizedBox(),
      app: _App(still: still, letters: letters, dark: dark),
      width: width,
      height: height,
    );
    addTearDown(() => ChikuDoor.out.value = false);
    final layer = tester.state<GuideLayerState>(find.byType(GuideLayer));
    if (calls) {
      await tester.tap(find.byType(ChikuDoor));
      await pass(tester, 1.6);
      expect(find.byType(AskChiku), findsOneWidget);
    }
    return layer;
  }

  Future<void> ask(WidgetTester tester, String words) async {
    await tester.enterText(find.byKey(const Key('talk-box')), words);
    // The box grows, and the sheet slides along with it.
    await pass(tester, .3);
    await tester.tap(find.byKey(const Key('talk-send')));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('a tap on his door: he sits on the sheet and can be stroked', (
    tester,
  ) async {
    final layer = await open(tester);
    expect(find.text('What happened?'), findsOneWidget);
    expect(ChikuDoor.out.value, isTrue);
    final sheet = tester.getRect(find.byType(AskChiku));
    expect(layer.him.at.dy, closeTo(sheet.top, 3));
    expect(layer.him.sitting, isTrue);
    // On his belly: he laughs, and the sheet stays.
    await tester.tapAt(layer.him.at - Offset(0, 34 * layer.him.size));
    await tester.pump();
    expect(layer.him.move, Move.tickle);
    expect(find.byType(AskChiku), findsOneWidget);
    // Beside him is the page: a tap there closes the sheet.
    await tester.tapAt(const Offset(30, 120));
    await pass(tester, 3);
    expect(find.byType(AskChiku), findsNothing);
    expect(layer.isOut, isFalse, reason: 'he went home');
    await close(tester);
  });

  testWidgets('he listens, thinks, and goes there', (tester) async {
    final layer = await open(tester);
    await tester.enterText(find.byKey(const Key('talk-box')), 'aaj maal');
    await tester.pump(const Duration(milliseconds: 60));
    expect(layer.him.move, Move.listen);
    await ask(tester, 'Goods came in');
    expect(layer.him.move, Move.think);
    expect(find.textContaining('let me think'), findsOneWidget);
    await pass(tester, 1.2);
    expect(
      find.textContaining('Come, I show you', findRichText: true),
      findsOneWidget,
    );
    await pass(tester, 2.6);
    expect(find.byType(AskChiku), findsNothing);
    expect(DeskNav.instance.page, AppRoutes.goodsIn);
    expect(layer.runner.topic!.id, 'stockIn');
    await close(tester);
  });

  // He says "Come", and goes 1.5 seconds later. The sheet needs a moment to slide
  // away: in between it is still there, and already closed.
  for (final seconds in const [1.2, 1.38, 1.45]) {
    testWidgets('closed $seconds s after "Come": the page under it stays', (
      tester,
    ) async {
      final layer = await open(tester, calls: false);
      // One that asks before it is left, and one that does not.
      var asked = 0;
      for (final isHalfWritten in const [false, true]) {
        _pages.currentState!.push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/half-way'),
            builder: (_) => PopScope(
              canPop: !isHalfWritten,
              onPopInvokedWithResult: (did, _) => asked += did ? 0 : 1,
              child: const _Page('/half-way'),
            ),
          ),
        );
        await pass(tester, .6);
        unawaited(layer.call());
        await pass(tester, 1.6);
        await ask(tester, 'Goods came in');
        for (
          var i = 0;
          i < 200 &&
              find
                  .textContaining('Come, I show you', findRichText: true)
                  .evaluate()
                  .isEmpty;
          i++
        ) {
          await tester.pump(const Duration(microseconds: 16667));
        }
        await pass(tester, seconds);
        await tester.tap(find.byTooltip('Close'));
        await pass(tester, 2.5);
        expect(find.byType(AskChiku), findsNothing);
        expect(DeskNav.instance.page, '/half-way');
        expect(find.text('page /half-way'), findsWidgets);
        expect(asked, 0, reason: 'nobody wanted to leave it');
        expect(layer.runner.at, GuideAt.home);
        expect(layer.isOut, isFalse);
      }
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  testWidgets('his ear is only open while the sheet is', (tester) async {
    final layer = await open(tester, calls: false);
    final ear = _Ear();
    unawaited(askChiku(_pages.currentContext!, layer, voice: () => ear));
    await pass(tester, 1.6);
    await tester.tap(find.byTooltip('Speak'));
    await pass(tester, .4);
    expect(ear.isOpen, isTrue);
    await tester.tap(find.byTooltip('Close'));
    await pass(tester, 2);
    expect(find.byType(AskChiku), findsNothing);
    expect((ear.isOpen, ear.isGone), (false, true));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('"No, something else" stops him before he goes', (tester) async {
    final layer = await open(tester);
    await ask(tester, 'Damage');
    await pass(tester, 1.4);
    await tester.tap(find.text('No, something else'));
    await pass(tester, 3);
    expect(find.byType(AskChiku), findsOneWidget);
    expect(layer.runner.at, GuideAt.home);
    expect(find.text('Or choose'), findsOneWidget);
    await close(tester);
  });

  testWidgets('not sure: he asks which', (tester) async {
    final layer = await open(tester);
    await ask(tester, 'print price stickers');
    await pass(tester, 1.6);
    expect(find.text('Is it one of these?'), findsOneWidget);
    expect(find.text('None of these'), findsOneWidget);
    expect(layer.runner.at, GuideAt.home);
    await tester.tap(find.text('None of these'));
    await tester.pump();
    expect(find.text('Or choose'), findsOneWidget);
    await close(tester);
  });

  testWidgets('he does not know: he says so', (tester) async {
    final layer = await open(tester);
    await ask(tester, 'my cycle has a flat tyre');
    await pass(tester, 1.3);
    expect(layer.him.move, Move.shrug);
    expect(find.textContaining('I do not guess'), findsOneWidget);
    expect(find.text('Write to us'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a question words answer', (tester) async {
    await open(tester);
    await ask(tester, 'I did it wrong, how do I put it back');
    await pass(tester, 1.6);
    final card = find.text('I made a mistake. Can I put it back?');
    if (card.evaluate().isNotEmpty) {
      await tester.tap(card);
      await tester.pump();
    }
    expect(find.textContaining('Undo', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Okay'));
    await pass(tester, 3);
    expect(find.byType(AskChiku), findsNothing);
    await close(tester);
  });

  testWidgets('what somebody may not open stays shut, with a reason', (
    tester,
  ) async {
    final helper = testOwner().copyWith(
      role: 'staff',
      roleId: 'staff',
      permissions: {
        ...AppPermissions.allTrue(),
        AppPermissions.manageUsers: false,
        AppPermissions.manageCompanySettings: false,
      },
    );
    final layer = await open(tester, shop: PeopleShop(user: helper));
    expect(find.text('Add a helper'), findsNothing);
    await ask(tester, 'People');
    await pass(tester, 1.6);
    expect(
      find.textContaining('Only the owner', findRichText: true),
      findsOneWidget,
    );
    await pass(tester, 3);
    expect(layer.runner.at, GuideAt.home);
    expect(DeskNav.instance.page, isNull);
    await close(tester);
  });

  testWidgets('hello and thank you: a friend answers, and goes on', (
    tester,
  ) async {
    final layer = await open(tester);
    for (final (said, answer) in const [
      ('Hello', 'Good that you are here'),
      ('kaise ho', 'badaam'),
      ('Thank you', 'Happy to help'),
    ]) {
      layer.speak(GuideTongue.english);
      await ask(tester, said);
      await pass(tester, 1.4);
      expect(find.textContaining(answer), findsOneWidget, reason: said);
      // What he can do stands right below.
      expect(
        find.text('Add a helper').evaluate().length +
            find.text('Naya helper jodna').evaluate().length,
        1,
      );
    }
    await close(tester);
  });

  testWidgets('he answers in the language he was asked in', (tester) async {
    final layer = await open(tester);
    await ask(tester, 'mujhe apne samaan ka hisaab dekhna hai');
    await pass(tester, 1.6);
    expect(find.text('In mein se kaunsa?'), findsOneWidget);
    expect(layer.tongue.value, GuideTongue.hindi);
    await ask(tester, 'where do I see what my things are worth');
    await pass(tester, 1.6);
    expect(find.text('What happened?'), findsOneWidget);
    expect(layer.tongue.value, GuideTongue.english);
    await close(tester);
  });

  testWidgets('on a computer the cursor is in his box at once', (tester) async {
    for (final width in const [1366.0, 360.0]) {
      await open(tester, width: width);
      final box = tester.widget<TextField>(find.byKey(const Key('talk-box')));
      // On a phone the keyboard would lie over the choices.
      expect(box.focusNode!.hasFocus, width > 700, reason: '$width');
      // Nor does an answer take it away.
      await ask(tester, 'hello');
      await pass(tester, 1.4);
      expect(find.textContaining('Good that you are here'), findsOneWidget);
      expect(box.focusNode!.hasFocus, width > 700, reason: '$width');
      await close(tester);
    }
  });

  testWidgets('the window grows, and his sheet with it', (tester) async {
    await open(tester, width: 1366, height: 560);
    await ask(tester, 'mujhe apne samaan ka hisaab dekhna hai');
    await pass(tester, 2);
    final before = tester.getSize(find.byType(AskChiku)).height;
    tester.view.physicalSize =
        const Size(1366, 900) * tester.view.devicePixelRatio;
    await pass(tester, .5);
    expect(
      tester.getSize(find.byType(AskChiku)).height,
      greaterThan(before + 40),
    );
    await close(tester);
  });

  testWidgets('Hindi, and he remembers it', (tester) async {
    final layer = await open(tester);
    await tester.tap(find.text('Hindi'));
    await tester.pump();
    expect(find.text('Kya hua?'), findsOneWidget);
    expect(find.text('Naya maal aaya'), findsOneWidget);
    expect(layer.tongue.value, GuideTongue.hindi);
    await close(tester);
  });

  testWidgets('a question he offers himself does not change his language', (
    tester,
  ) async {
    final layer = await open(tester, calls: false);
    layer.speak(GuideTongue.hindi);
    unawaited(_pages.currentState!.pushNamed(AppRoutes.help));
    await pass(tester, 1);
    await tester.tap(find.text('Does it work without internet?'));
    await pass(tester, 2);
    expect(layer.tongue.value, GuideTongue.hindi);
    expect(
      find.textContaining('Bina internet ke bhi', findRichText: true),
      findsOneWidget,
    );
    // And under the answer it can be changed, with a thumb.
    final english = find.ancestor(
      of: find.text('English'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(english).height, greaterThanOrEqualTo(48));
    await tester.tap(english);
    await pass(tester, .3);
    expect(layer.tongue.value, GuideTongue.english);
    expect(
      find.textContaining('sell without internet', findRichText: true),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('"Write to us" takes along what was asked', (tester) async {
    await open(tester);
    await ask(tester, 'my cycle has a flat tyre');
    await pass(tester, 1.4);
    await tester.tap(find.text('Write to us'));
    await pass(tester, 2);
    expect(find.byType(AskChiku), findsNothing);
    expect(
      find.widgetWithText(TextField, 'my cycle has a flat tyre'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('a choice is enough', (tester) async {
    final layer = await open(tester);
    await tester.tap(find.text('New goods came'));
    await pass(tester, 4);
    expect(DeskNav.instance.page, AppRoutes.goodsIn);
    expect(layer.runner.topic!.id, 'stockIn');
    await close(tester);
  });

  testWidgets('on a page he offers that page first', (tester) async {
    await open(tester, calls: false);
    _pages.currentState!.pushNamed(AppRoutes.returns);
    await pass(tester, 1);
    await tester.tap(find.byType(ChikuDoor).last);
    await pass(tester, 1.6);
    expect(find.text('What is "Returns"?'), findsOneWidget);
    await close(tester);
  });

  testWidgets('Help is his: ask him, or the people behind the app', (
    tester,
  ) async {
    final layer = await open(tester, calls: false);
    unawaited(_pages.currentState!.pushNamed(AppRoutes.help));
    await pass(tester, 1);
    expect(find.text('Ask Chiku'), findsOneWidget);
    for (final id in HelpScreen.asked) {
      expect(find.text(GuideBook.byId(id)!.name), findsOneWidget, reason: id);
    }
    await shoot(tester, 'help');
    await tester.tap(find.widgetWithText(FilledButton, 'What happened?'));
    await pass(tester, 1.6);
    expect(find.byType(AskChiku), findsOneWidget);
    expect(layer.him.sitting, isTrue);
    await tester.tap(find.byTooltip('Close'));
    await pass(tester, 3);

    // A question from the list is asked at once.
    await tester.tap(find.text('Does it work without internet?'));
    await pass(tester, 3.4);
    expect(find.byType(AskChiku), findsOneWidget);
    expect(
      find.textContaining('sell without internet', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Okay'));
    await pass(tester, 3);
    await tester.drag(find.byType(HelpScreen), const Offset(0, -900));
    await pass(tester, 1);
    expect(find.text('Contact support'), findsOneWidget);
    expect(find.text('Send feedback'), findsOneWidget);
    await close(tester);
  });

  testWidgets('who knew "Stock In" finds all the new names', (tester) async {
    // Its products are from October.
    await open(tester);
    if (!looksForOldNames(DateTime(2026, 10))) return close(tester);
    await tester.tap(find.text('Where is "Stock In" now?'));
    await pass(tester, .5);
    await tester.tap(find.text('Show all the names'));
    await pass(tester, 3);
    expect(find.text('Before: Stock In, Bulk Stock In'), findsOneWidget);
    await close(tester);
  });

  testWidgets('it fits: small, large letters, keyboard, night, wide', (
    tester,
  ) async {
    for (final (width, height, letters, keyboard, dark) in const [
      (360.0, 640.0, 1.4, 0.0, false),
      (360.0, 640.0, 1.4, 280.0, true),
      (390.0, 844.0, 1.0, 320.0, false),
      (800.0, 1100.0, 1.0, 0.0, true),
      (1366.0, 768.0, 1.0, 0.0, false),
    ]) {
      final why = '$width x $height, $letters, keyboard $keyboard';
      final layer = await open(
        tester,
        width: width,
        height: height,
        letters: letters,
        dark: dark,
      );
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      addTearDown(tester.view.resetViewInsets);
      await pass(tester, .6);
      expect(tester.takeException(), isNull, reason: why);
      expect(
        tester.getRect(find.byKey(const Key('talk-box'))).bottom,
        lessThanOrEqualTo(height - keyboard),
        reason: why,
      );
      expect(layer.him.at.dy, greaterThan(60), reason: why);
      await ask(tester, 'mujhe apne samaan ka hisaab dekhna hai');
      await pass(tester, 1.6);
      expect(tester.takeException(), isNull, reason: why);
      tester.view.resetViewInsets();
      await close(tester);
    }
  });

  testWidgets('a long story: the arrow to send it never slides away', (
    tester,
  ) async {
    await open(tester, height: 640, letters: 1.4);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetViewInsets);
    await pass(tester, .6);
    await tester.enterText(
      find.byKey(const Key('talk-box')),
      'ek grahak kal wala tel ka dabba wapas laya hai, uska paisa bhi dena '
      'hai aur saaman bhi shelf par rakhna hai, kaise karun',
    );
    await pass(tester, .5);
    final send = find.byKey(const Key('talk-send'));
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(640 - 280));
    expect(send.hitTestable(), findsOneWidget);
    await tester.tap(send);
    await pass(tester, 1.4);
    // The keyboard goes, so that the answer has room.
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isFalse,
    );
    await close(tester);
  });

  testWidgets('his ears are on the screen, on the smallest one too', (
    tester,
  ) async {
    final layer = await open(tester, height: 640, letters: 1.4);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetViewInsets);
    await pass(tester, .6);
    expect(layer.him.at.dy - tallOf(layer.him.size), greaterThanOrEqualTo(0));
    await close(tester);
  });

  testWidgets('a phone on its side still shows where to write', (tester) async {
    await open(tester, width: 740, height: 360);
    tester.view.viewInsets = const FakeViewPadding(bottom: 170);
    addTearDown(tester.view.resetViewInsets);
    await tester.showKeyboard(find.byKey(const Key('talk-box')));
    await pass(tester, .6);
    expect(tester.takeException(), isNull);
    final box = tester.getRect(find.byKey(const Key('talk-box')));
    expect(box.top, greaterThanOrEqualTo(0));
    expect(box.bottom, lessThanOrEqualTo(360 - 170));
    await close(tester);
  });

  testWidgets('closed at once, nothing of him goes on', (tester) async {
    await open(tester, calls: false);
    await tester.tap(find.byType(ChikuDoor));
    await pass(tester, .5);
    expect(find.byType(AskChiku), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    // A timer of his that waits any longer makes this test fail.
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('with less movement the keyboard lifts him with his sheet', (
    tester,
  ) async {
    final layer = await open(tester, still: true, calls: false);
    unawaited(layer.call());
    await pass(tester, 1.6);
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    addTearDown(tester.view.resetViewInsets);
    await pass(tester, .8);
    final sheet = tester.getRect(find.byType(AskChiku));
    expect(layer.him.at.dy, closeTo(sheet.top, 3));
    // Where he sat before, a finger gets to the sheet again.
    await tester.tapAt(sheet.topLeft + const Offset(60, 40));
    await tester.pump();
    expect(layer.him.move, isNot(Move.tickle));
    await close(tester);
  });

  testWidgets('with less movement he is there and answers', (tester) async {
    final layer = await open(tester, still: true, calls: false);
    unawaited(layer.call());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AskChiku), findsOneWidget);
    await ask(tester, 'Customers');
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.textContaining('Come, I show you', findRichText: true),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    await close(tester);
  });
}
