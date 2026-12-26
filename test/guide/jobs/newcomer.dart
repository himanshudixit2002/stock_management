import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/guide/guide.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/guide_runner.dart';
import 'package:stock_management/providers/batch_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/providers/notification_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/guide/target.dart';
import 'package:stock_management/guide/ways.dart';
import 'package:stock_management/widgets/animations.dart' show ShimmerButton;
import 'package:stock_management/screens/goods_in/widgets/number_pad.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/desk/desk_shell.dart';
import 'package:stock_management/widgets/floating_bottom_nav.dart'
    show FloatingNavTabKind;
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/guide/guide_say.dart';
import 'package:stock_management/widgets/page_scaffold.dart';

import '../../helpers/screen_shots.dart';

const phone = Size(360, 760), computer = Size(1366, 768);

final _pages = GlobalKey<NavigatorState>();

/// The app around the real page of a job. [pages] builds a page by its route, and
/// null is a page nobody needs here.
class JobApp extends StatelessWidget {
  const JobApp({
    super.key,
    required this.pages,
    this.products,
    this.home,
    this.tab = FloatingNavTabKind.home,
    this.somebody,
  });

  final Widget? Function(RouteSettings settings) pages;
  final Map<String, ({String name, int quantity})> Function()? products;

  /// In place of an empty Home.
  final Widget? home;

  /// Which of the four places [home] is.
  final FloatingNavTabKind tab;

  /// Who is signed in, for his one hello. Without it he says none.
  final String? somebody;

  @override
  Widget build(BuildContext context) {
    // What the menu of a computer and the first page ask for, where the shop of
    // the test has none.
    ChangeNotifierProvider<T>? also<T extends ChangeNotifier>(
      T Function() make,
    ) => context.read<T?>() == null
        ? ChangeNotifierProvider<T>(create: (_) => make())
        : null;
    final more = [
      ?also(NotificationProvider.new),
      ?also(HomeCustomizationProvider.new),
      ?also(BillingProvider.new),
      ?also(BillingSettingsProvider.new),
      ?also(CategoryProvider.new),
      ?also(CustomerProvider.new),
      ?also(StockProvider.new),
      ?also(SalesOrderProvider.new),
      ?also(PurchaseOrderProvider.new),
      ?also(BatchProvider.new),
      ?also(ThemeProvider.new),
    ];
    return more.isEmpty
        ? _app()
        : MultiProvider(providers: more, child: _app());
  }

  Widget _app() => MaterialApp(
    navigatorKey: _pages,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    navigatorObservers: [DeskNav.instance.observer],
    builder: (context, child) => GuideLayer(
      navigatorKey: _pages,
      products: products,
      person: somebody == null ? null : () => somebody,
      child: DeskShell(navigatorKey: _pages, child: child!),
    ),
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => settings.name == '/'
          ? _Home(home, tab)
          : pages(settings) ?? Scaffold(body: Text('page ${settings.name}')),
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home(this.child, this.tab);

  final Widget? child;
  final FloatingNavTabKind tab;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  void initState() {
    super.initState();
    DeskNav.instance.enterShop(this, widget.tab, (_) {});
  }

  @override
  void dispose() {
    DeskNav.instance.leaveShop(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.child ??
      PageScaffold(
        appBar: AppBar(title: const Text('Home')),
        body: const SizedBox(),
      );
}

/// Somebody who has never seen the app, and does what Chiku says and nothing else.
///
/// [does] knows for a sentence of his what to do about it. Without an entry the
/// middle of what he points at is tapped.
class Newcomer {
  Newcomer(this.tester, this.topicId, {this.does = const {}, this.watch})
    : topic = GuideBook.byId(topicId)!;

  Newcomer.about(this.tester, this.topic)
    : topicId = topic.id,
      does = const {},
      watch = null;

  final WidgetTester tester;
  final String topicId;
  final Topic topic;

  /// By a piece of his sentence.
  final Map<String, Future<void> Function(Rect at)> does;

  /// Looked at before every deed, and once more at the end.
  final Future<void> Function({required bool isDone})? watch;

  /// What he said, in order.
  final said = <String>[];

  GuideLayerState get layer => tester.state(find.byType(GuideLayer));
  GuideRunner get runner => layer.runner;

  Future<void> pass(double seconds) async {
    for (var i = 0; i < seconds * 30; i++) {
      await tester.pump(const Duration(microseconds: 33333));
    }
  }

  /// Types [text] where the finger was, as the keyboard does. [enter] presses the
  /// key at its end.
  static Future<void> Function(Rect at) types(
    WidgetTester tester,
    String text, {
    bool enter = false,
  }) => (at) async {
    // There may be buttons beside the box: "+5".
    final boxes = find
        .byType(TextField)
        .hitTestable()
        .evaluate()
        .map((e) => tester.getRect(find.byWidget(e.widget)))
        .where(at.inflate(2).overlaps);
    await tester.tapAt(boxes.firstOrNull?.center ?? at.center);
    await tester.pump(const Duration(milliseconds: 300));
    tester.testTextInput.enterText(text);
    await tester.pump(const Duration(milliseconds: 100));
    if (!enter) return;
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 100));
  };

  /// Types [number] on the keys of the app's own pad.
  static Future<void> Function(Rect at) onPad(
    WidgetTester tester,
    String number,
  ) => (_) async {
    for (final figure in number.characters) {
      await tester.tap(
        find.descendant(
          of: find.byType(NumberPad),
          matching: find.text(figure),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  };

  /// Taps the thing with these words on it.
  static Future<void> Function(Rect at) onWords(
    WidgetTester tester,
    String words,
  ) =>
      (_) => tester.tap(find.text(words).hitTestable().first);

  String get _screen => [
    for (final e in find.byType(Text).hitTestable().evaluate())
      (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText(),
  ].join(' | ');

  Never _stuck(String why) => fail(
    '$why\nHe said: ${said.join(' / ')}\nHe is at ${runner.at}, step '
    '${runner.number} of ${runner.of}: ${runner.way?.say.en}\n'
    'On the screen: $_screen',
  );

  Future<void> _until(
    bool Function() isSo,
    String why, {
    double most = 6,
  }) async {
    for (var i = 0; i < most * 30; i++) {
      if (isSo()) return;
      await tester.pump(const Duration(microseconds: 33333));
      // What was begun on the real clock, before the page was there, ends on it.
      if (i % 10 == 9) await tester.runAsync(() async {});
    }
    _stuck(why);
  }

  /// Tells him what they want, and looks at the picture when there is one.
  Future<void> _asks() async {
    unawaited(runner.start(topic));
    await tester.pump();
    if (!topic.hasPicture) return;
    await _until(() => runner.at == GuideAt.story, 'no picture came');
    await pass(1);
    await tester.tap(find.text('Do it with me'));
  }

  /// There is nothing to do on the page: he only says what it is for.
  Future<void> reads() async {
    await _asks();
    await _until(() => runner.at == GuideAt.tells, 'he says nothing');
    await pass(1);
    expect(tester.takeException(), isNull);
  }

  Future<void> follow({int most = 14}) async {
    await _asks();
    // A sheet of the job itself is his business: he may not leave there.
    final him = runner, asides = <String>[];
    him.addListener(() {
      if (him.at == GuideAt.aside) asides.add('after step ${him.number}');
    });
    for (var n = 0; n < most; n++) {
      await _until(
        () =>
            runner.at == GuideAt.done ||
            runner.at == GuideAt.step &&
                runner.spot != null &&
                !layer.him.walking,
        'he does not get to the next step',
      );
      if (runner.at == GuideAt.done) break;
      final way = runner.way!;
      // He is on his way there still, or the page moved under him.
      await pass(.6);
      if (runner.at != GuideAt.step || !identical(runner.way, way)) continue;
      final spot = runner.spot!;
      final sentence = way.say.of(GuideTongue.english, put: {'it': spot.words});
      said.add(sentence);
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      final screen = (Offset.zero & size).inflate(1);
      // A long list goes on below.
      final long = spot.rect.height > size.height * .7;
      if (!screen.contains(spot.rect.topLeft) ||
          !long && !screen.contains(spot.rect.bottomRight)) {
        _stuck('it is not on the screen: ${spot.rect}');
      }
      final bubble = tester.getRect(find.byType(GuideSay));
      if (bubble.contains(spot.rect.center)) _stuck('his words lie over it');
      final him = layer.him;
      final body = petAt(him.at, tallOf(him.size), facing: him.flip);
      final both = bubble.intersect(body);
      if (both.width > 6 && both.height > 6) {
        _stuck('he sits on his own words: $bubble, he is at $body');
      }
      if (way.reads case KeyTarget(:final key)) {
        final typed = tester.getRect(find.byKey(key).first);
        if (bubble.overlaps(typed)) _stuck('his words lie over what is typed');
      }
      await shoot(
        tester,
        'job_${topicId}_${size.width.round()}_${said.length}',
      );
      await watch?.call(isDone: false);
      final before = (runner.number, runner.way, runner.spot?.rect);
      final deed = does.entries
          .where((e) => sentence.contains(e.key))
          .firstOrNull
          ?.value;
      await (deed ?? (at) => tester.tapAt(at.center))(spot.rect);
      await _until(
        () =>
            runner.at == GuideAt.done ||
            (runner.number, runner.way, runner.spot?.rect) != before &&
                (runner.number, runner.way) != (before.$1, before.$2),
        'nothing comes after "$sentence"',
      );
    }
    if (runner.at != GuideAt.done) _stuck('it does not come to an end');
    await pass(1.6);
    await shoot(
      tester,
      'job_${topicId}_${tester.view.physicalSize.width.round()}_${said.length + 1}',
    );
    final wrong = tester.takeException();
    // There is no loudspeaker in a test.
    if (wrong is! MissingPluginException) expect(wrong, isNull);
    // "Undo" can still be pressed.
    for (final message in find.byType(SnackBar).evaluate()) {
      final undo = find.descendant(
        of: find.byWidget(message.widget),
        matching: find.byType(Text),
      );
      expect(
        tester
            .getRect(find.byType(GuideSay))
            .overlaps(tester.getRect(undo.first)),
        isFalse,
        reason: 'he covers what the app says',
      );
    }
    // Nor what comes next: "Next bill".
    final bubble = tester.getRect(find.byType(GuideSay));
    for (final next in find.byType(ShimmerButton).hitTestable().evaluate()) {
      expect(
        bubble.overlaps(tester.getRect(find.byWidget(next.widget))),
        isFalse,
        reason: 'he covers "${(next.widget as ShimmerButton).label}"',
      );
    }
    await watch?.call(isDone: true);
    if (asides.isNotEmpty) _stuck('he goes away in the middle: $asides');
  }

  /// He goes home, and the page with him.
  Future<void> close() async {
    runner.stop();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }
}
