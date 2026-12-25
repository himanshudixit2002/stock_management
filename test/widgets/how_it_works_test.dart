import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/need_guides.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/guide/guide.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/widgets/chiku/chiku.dart';
import 'package:stock_management/widgets/chiku/chiku_door.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/guide/how_it_works.dart';
import 'package:stock_management/widgets/guide/job_plays.dart';
import 'package:stock_management/widgets/guide/job_scene.dart';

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
    providers: [
      ChangeNotifierProvider(create: (_) => CategoryProvider()),
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ChangeNotifierProvider(create: (_) => HomeCustomizationProvider()),
    ],
    child: MaterialApp(
      navigatorKey: _pages,
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      navigatorObservers: [DeskNav.instance.observer],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: still,
          textScaler: TextScaler.linear(letters),
        ),
        child: GuideLayer(navigatorKey: _pages, child: child!),
      ),
      home: Scaffold(
        appBar: AppBar(actions: const [ChikuDoor(key: GuideLayer.door)]),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    // The pictures are laid out for the app's own letters.
    await loadAppFonts();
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
    await PeopleShop().show(
      tester,
      const SizedBox(),
      app: _App(still: still, letters: letters, dark: dark),
      width: width,
      height: height,
    );
    addTearDown(() => ChikuDoor.out.value = false);
    return tester.state(find.byType(GuideLayer));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<bool?> show(GuideLayerState layer, Topic topic) =>
      showHowItWorks(_pages.currentContext!, topic, layer);

  test('the pictures with him: three easy sentences, in both languages', () {
    expect(jobPictures.keys.toSet(), Topic.drawn);
    for (final MapEntry(key: id, value: picture) in jobPictures.entries) {
      expect(GuideBook.byId(id)!.needId, isNull, reason: id);
      expect(picture.lines, hasLength(3), reason: id);
      for (final line in picture.lines) {
        expect(line.en, isNot(line.hi), reason: id);
        for (final words in [line.en, line.hi]) {
          expect(words, matches(RegExp(r'[.?!]$')), reason: words);
          expect(words, isNot(contains('—')), reason: words);
          expect(words.split(' ').length, lessThanOrEqualTo(12), reason: words);
        }
      }
    }
  });

  for (final id in Topic.drawn) {
    testWidgets('$id: it plays to its end, one sentence after the other', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 190) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      for (final still in const [false, true]) {
        final lines = <int>[];
        var isOver = false;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: JobScene(
                key: ValueKey(still),
                picture: jobPictures[id]!,
                words: const JobWords(
                  inStock: 'in stock',
                  shop: 'Sharma Kirana and General Store',
                  symbol: '₹',
                ),
                dress: const Dress(scarf: Dress.rani),
                onLine: lines.add,
                onEnd: () => isOver = true,
              ),
            ),
          ),
        );
        var seconds = 0.0;
        while (!isOver && seconds < 15) {
          for (var i = 0; i < 9; i++) {
            await tester.pump(const Duration(microseconds: 33333));
          }
          seconds += .3;
          if ((seconds * 10).round() % 9 == 0) {
            await shoot(tester, 'scene_${id}_${(seconds * 10).round()}');
          }
        }
        expect(isOver, isTrue, reason: '$still');
        // Nobody waits longer than that for a picture.
        expect(seconds, still ? lessThan(1) : inInclusiveRange(4, 11));
        expect(lines, still ? [2] : [1, 2]);
        expect(tester.takeException(), isNull);
        await shoot(tester, 'scene_${id}_${still ? 'still' : 'end'}');
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('goods come in: the sentences go along with the boxes', (
    tester,
  ) async {
    final layer = await open(tester);
    bool? answer;
    unawaited(show(layer, GuideBook.byId('stockIn')!).then((a) => answer = a));
    await pass(tester, .6);
    expect(find.text('Goods come to the shop.'), findsOneWidget);
    expect(find.text('The number goes up by itself.'), findsOneWidget);
    expect(find.byType(JobScene), findsOneWidget);
    await pass(tester, 9);
    // It stands still after a while, and does not end by itself.
    expect(answer, isNull);
    await tester.tap(find.text('Show again'));
    await pass(tester, 1);
    expect(answer, isNull);
    await tester.binding.handlePopRoute();
    await pass(tester, 1);
    expect(answer, isNot(true));
    await close(tester);
  });

  testWidgets('every job with a picture: in both languages, on any phone', (
    tester,
  ) async {
    for (final (letters, height, dark) in const [
      (1.0, 760.0, false),
      (1.4, 640.0, true),
    ]) {
      final layer = await open(
        tester,
        letters: letters,
        height: height,
        dark: dark,
      );
      for (final (i, id) in NeedGuide.all.keys.indexed) {
        final topic = GuideBook.byId(NeedGuide.of(id).opens)!;
        layer.tongue.value = GuideTongue.values[i % 2];
        unawaited(show(layer, topic));
        await pass(tester, .5);
        final steps = topic.steps;
        expect(find.text(steps.first.of(layer.tongue.value)), findsOneWidget);
        expect(find.text(topic.name), findsWidgets);
        expect(tester.takeException(), isNull, reason: '$id at $letters');
        _pages.currentState!.pop();
        await pass(tester, .4);
      }
      await close(tester);
    }
  });

  testWidgets('without steps on the page it ends with "Okay"', (tester) async {
    final layer = await open(tester);
    bool? answer;
    final topic = Topic(
      id: 'x',
      name: 'Quotations',
      what: const Say('a', 'b'),
      route: '/x',
      needId: 'quotes',
    );
    unawaited(show(layer, topic).then((a) => answer = a));
    await pass(tester, 1);
    expect(find.text('Do it with me'), findsNothing);
    expect(find.textContaining('Next time'), findsOneWidget);
    await tester.tap(find.text('Okay'));
    await pass(tester, .5);
    expect(answer, isFalse);
    await close(tester);
  });

  testWidgets('with less movement: the last picture, all lines', (
    tester,
  ) async {
    final layer = await open(tester, still: true);
    unawaited(show(layer, GuideBook.byId('stockIn')!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('The number goes up by itself.'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
    await close(tester);
  });
}
