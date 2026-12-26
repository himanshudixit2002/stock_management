import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../guide/eyes.dart';
import '../../guide/guide.dart';
import '../../guide/guide_book.dart';
import '../../guide/guide_runner.dart';
import '../../guide/stock_watch.dart';
import '../../guide/target.dart';
import '../../guide/ways.dart';
import '../../providers/home_customization_provider.dart';
import '../../utils/app_news.dart';
import '../chiku/chiku.dart';
import '../chiku/chiku_door.dart';
import '../chiku/chiku_touch.dart';
import '../desk/desk_nav.dart';
import '../floating_bottom_nav.dart' show FloatingNavTabKind;
import 'ask_chiku.dart' deferred as asking;
import 'chiku_hello.dart' deferred as greeting;
import 'guide_say.dart';
import 'how_it_works.dart' deferred as story;

/// Chiku over the whole app: he walks on its pages, points at their buttons and
/// says what to do.
///
/// It stands around the navigator, in the `builder` of the `MaterialApp`, so that
/// he can sit on a sheet and stand on the menu of a computer. A finger goes
/// through him to the page: only his bubble takes a touch, and he himself where
/// he sits on a sheet of his own.
class GuideLayer extends StatefulWidget {
  const GuideLayer({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.products,
    this.person,
    this.lives = true,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  /// False while he is switched off in super admin. Then no page knows of him.
  final bool lives;

  /// Every product with its number, for "28 is now 48".
  final Map<String, ({String name, int quantity})> Function()? products;

  /// Who is signed in, for his one hello. Null while nobody is, or for somebody who
  /// only looks into the shop.
  final String? Function()? person;

  /// His round door has this key, in whichever bar it is.
  static const door = ValueKey('chiku-door');

  /// The layer this page is under. Null where he does not live: on the pages before
  /// signing in, while he is switched off, and in a test that is about something else.
  static GuideLayerState? of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_GuideScope>();
    return scope == null || !scope.lives ? null : scope.layer;
  }

  /// Pages he stays away from: a camera, a counter with a customer in front of it,
  /// and the ones where Nova talks.
  static const quietPages = {
    AppRoutes.fastPos,
    AppRoutes.barcodeScanner,
    AppRoutes.shopScan,
    AppRoutes.onboarding,
    AppRoutes.setupTalk,
    AppRoutes.superAdmin,
    AppRoutes.superAdminCompany,
  };

  /// Has the parts here that come only when they are needed. In a test the clock
  /// stands still while they are loaded.
  @visibleForTesting
  static Future<void> ready() => Future.wait([
    asking.loadLibrary(),
    greeting.loadLibrary(),
    story.loadLibrary(),
  ]);

  @override
  State<GuideLayer> createState() => GuideLayerState();
}

/// His hello, as the layer knows it before it is loaded.
abstract interface class Greeting {
  /// Somebody touched the page, or pressed a key.
  void touched();
}

class _GuideScope extends InheritedWidget {
  const _GuideScope({
    required this.layer,
    required this.lives,
    required super.child,
  });

  final GuideLayerState layer;
  final bool lives;

  @override
  bool updateShouldNotify(_GuideScope old) => old.lives != lives;
}

class GuideLayerState extends State<GuideLayer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver
    implements GuideStage {
  final _nav = DeskNav.instance;
  final Chiku him = Chiku(whims: false);
  late final Ticker _ticker = createTicker(_tick);
  final _app = GlobalKey(debugLabel: 'the app under Chiku');
  late final Eyes _eyes = Eyes(
    _roots,
    ground: () => switch (_app.currentContext?.findRenderObject()) {
      final RenderBox box => box,
      _ => null,
    },
  );
  late final GuideRunner runner = GuideRunner(
    this,
    stock: widget.products == null ? null : StockWatch(widget.products!),
  );

  /// The language he speaks. Hindi at first where the device does.
  final ValueNotifier<GuideTongue> tongue = ValueNotifier(GuideTongue.english);
  static const _tongueKey = 'guide_tongue';

  bool _out = false;
  Duration _last = Duration.zero;

  /// 0 is as small as in his door, 1 as large as at work.
  double _grown = 1, _growTo = 1, _doorSize = .28;

  /// What he sits on, when that is a sheet or his own bubble.
  GlobalKey? _perch;
  bool _onPerch = false;

  /// What he shows now, to follow it when the page moves.
  Seen? _shown;
  final Map<Target, Seen> _lastSeen = {};
  final ValueNotifier<Rect?> _ring = ValueNotifier(null);
  double _sinceSat = 0;
  String _written = '';
  double _counting = 0;

  final _sayKey = GlobalKey();

  bool get isOut => _out;

  /// Everything of his is measured on this. Over it may be the strip of a platform
  /// admin who looks into a shop.
  RenderBox? get box => switch (context.findRenderObject()) {
    final RenderBox box when box.attached && box.hasSize => box,
    _ => null,
  };

  /// False while he is in the moving picture himself. There is only one of him.
  bool _showsHimself = true;
  set showsHimself(bool shows) {
    if (_showsHimself == shows) return;
    _showsHimself = shows;
    _afterThis(() => setState(() {}));
  }

  /// Cards of his open and close in the middle of a build, where nothing may be
  /// changed or looked for.
  void _afterThis(VoidCallback then) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) then();
      })
      ..ensureVisualUpdate();
  }

  // --------------------------------------------------------------------- life

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    runner.addListener(_onRunner);
    _nav.addListener(_onPages);
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    final spoken = WidgetsBinding.instance.platformDispatcher.locale;
    if (spoken.languageCode == 'hi') tongue.value = GuideTongue.hindi;
    SharedPreferences.getInstance().then((prefs) {
      final kept = prefs.getString(_tongueKey);
      if (!mounted || kept == null) return;
      tongue.value = kept == 'hi' ? GuideTongue.hindi : GuideTongue.english;
    });
    tongue.addListener(_onTongue);
  }

  @override
  void didUpdateWidget(GuideLayer old) {
    super.didUpdateWidget(old);
    if (old.lives == widget.lives) return;
    // He goes at once, also in the middle of showing something.
    _afterThis(() {
      if (!widget.lives) runner.stop();
      _thinkOfHello();
    });
  }

  @override
  void dispose() {
    _helloIn?.cancel();
    _hereFor?.cancel();
    _looksAgain?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _nav.removeListener(_onPages);
    runner
      ..removeListener(_onRunner)
      ..dispose();
    him.halt();
    _ticker.dispose();
    him.dispose();
    tongue.dispose();
    _ring.dispose();
    _found.dispose();
    if (_out || _greets) ChikuDoor.out.value = false;
    super.dispose();
  }

  void speak(GuideTongue language) => tongue.value = language;

  void _onTongue() {
    setState(() {});
    final said = tongue.value == GuideTongue.hindi ? 'hi' : 'en';
    SharedPreferences.getInstance().then((p) => p.setString(_tongueKey, said));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      state == AppLifecycleState.resumed ? runner.resume() : runner.pause();

  /// The shop was left, or a page came where he does not go.
  void _onPages() {
    _thinkOfHello();
    final place = (_nav.page, _nav.tab), moved = place != _place;
    _place = place;
    // His door is somewhere else on the next page.
    if (moved) _hideHere();
    if (runner.at == GuideAt.home) return;
    if (!_nav.inShop || GuideLayer.quietPages.contains(_nav.page)) {
      return runner.stop();
    }
    if (moved && !_opens) runner.wentElsewhere();
  }

  /// The page that is open, to see when it is another one. And whether it is he who
  /// opens one.
  (String?, FloatingNavTabKind)? _place;
  bool _opens = false;

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (_greets) {
      // Enter is for his button, where the cursor is.
      if (event.logicalKey != LogicalKeyboardKey.escape) return false;
      _touchHello();
      return true;
    }
    if (runner.at == GuideAt.home) return false;
    if (event.logicalKey != LogicalKeyboardKey.escape) return false;
    // A question over the page is closed first, as everywhere.
    if (_nav.cover != null) return false;
    runner.stop();
    return true;
  }

  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    _hideHere();
    // Somebody is at work. He waits for a quiet moment.
    if (_helloIn != null) _thinkOfHello();
    if (runner.at == GuideAt.home) return;
    final at = box?.globalToLocal(event.position) ?? event.position;
    if (runner.at != GuideAt.done &&
        (_rectOf(_sayKey)?.contains(at) ?? false)) {
      return;
    }
    final ring = _ring.value;
    if (runner.at == GuideAt.step && (ring?.inflate(8).contains(at) ?? false)) {
      him
        ..point = null
        ..play(Move.yes);
    }
    runner.tapped(at);
  }

  void _hideHere() {
    if (_isHere == null) return;
    _hereFor?.cancel();
    setState(() => _isHere = null);
  }

  Rect? _rectOf(GlobalKey key) {
    final it = key.currentContext?.findRenderObject();
    return it is RenderBox && it.attached && it.hasSize
        ? it.localToGlobal(Offset.zero, ancestor: box) & it.size
        : null;
  }

  // -------------------------------------------------------------- what is there

  /// The page on top, and the menu beside it.
  Iterable<Element> _roots() sync* {
    final top = _nav.top;
    final page = top is ModalRoute ? top.subtreeContext : null;
    if (page case final Element page when page.mounted) yield page;
    if (_nav.menuShown && top is! PopupRoute) {
      Element? menu;
      void look(Element e) {
        if (menu != null || e.widget is Navigator) return;
        if (e.widget.key == const ValueKey('desk-menu')) {
          menu = e;
          return;
        }
        e.visitChildElements(look);
      }

      context.visitChildElements(look);
      if (menu case final menu?) yield menu;
    }
  }

  @override
  bool get isDesk => _nav.menuShown;
  @override
  bool get isCovered => _nav.cover != null;

  @override
  bool get hasFound => _eyes.found != null;
  @override
  bool get isLoading => _eyes.isLoading;
  @override
  bool get isEmpty => _eyes.isEmpty;
  @override
  void hurry() => him.arrive();

  @override
  Spot? find(Target target) {
    _found.value = switch (runner.way) {
      Way(:final reads?) => _eyes.find(reads)?.rect,
      Way(by: Doing.typing) => _eyes.found,
      _ => null,
    };
    final seen = _eyes.find(target);
    if (seen == null) {
      _lastSeen.remove(target);
      return null;
    }
    _lastSeen[target] = seen;
    return (
      rect: seen.rect,
      words: seen.words,
      written: seen.written,
      hasCursor: seen.hasCursor,
    );
  }

  @override
  bool has(Target target) => _eyes.has(target);

  @override
  bool staysAway(Topic topic) => GuideLayer.quietPages.contains(topic.route);

  @override
  ({int number, String words}) get news => AppNews.last;

  @override
  Future<void> bring(Target target) async {
    final topic = runner.topic;
    try {
      await _eyes.bring(
        target,
        goesOn: () => mounted && identical(runner.topic, topic),
        ride: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 260),
      );
    } catch (_) {
      // The page went away while it was scrolling.
    }
  }

  @override
  bool isOpen(Topic topic) {
    final page = _nav.page, route = topic.route;
    if (topic.guide?.alsoOn.contains(page) ?? false) return true;
    if (topic.tab case final tab?) return page == null && _nav.tab == tab;
    if (page == null || route == null) return false;
    return page == route || page.startsWith('$route/');
  }

  @override
  Future<bool> open(Topic topic) async {
    _opens = true;
    try {
      return await _open(topic);
    } finally {
      _opens = false;
    }
  }

  Future<bool> _open(Topic topic) async {
    // On his way home already, when he only opens the page and does not go there.
    if (_out && _shown == null && runner.at != GuideAt.home) _runOff();
    for (var i = 0; i < 3 && _nav.cover != null; i++) {
      await _nav.go(route: topic.route, tab: topic.tab);
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    await _nav.go(
      route: topic.tab == null ? topic.route : null,
      arguments: topic.arguments,
      tab: topic.tab,
    );
    for (var i = 0; i < 24 && mounted && !isOpen(topic); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted || !isOpen(topic)) return false;
    // It slides in, and may have to be loaded first.
    await Future<void>.delayed(kSlideTransitionDuration * 1.6);
    return mounted;
  }

  @override
  Future<bool> tellStory(Topic topic) async {
    try {
      await story.loadLibrary();
    } catch (_) {
      // No line, or an older app is still open. He leads without the picture.
      return topic.guide != null;
    }
    final over = widget.navigatorKey.currentContext;
    if (over == null || !over.mounted) return false;
    return await story.showHowItWorks(over, topic, this) ?? false;
  }

  // ------------------------------------------------------------------ his place

  Size get _page => (context.findRenderObject()! as RenderBox).size;
  double get _size => _page.width > 700 ? .6 : .46;
  double get _tall => tallOf(_size);

  /// As high as a sheet of his own may be, with him on its upper edge. One in the
  /// middle of a computer's window has as much room under it as over it.
  ///
  /// On a phone that lies on its side the keyboard leaves no room for both. Then the
  /// box to write in is more important than his ears.
  ///
  /// [sheet] is built anew when the window changes.
  double roomForSheet(BuildContext sheet) {
    final page = MediaQuery.sizeOf(sheet);
    final media = MediaQuery.of(context);
    final all = page.height - media.padding.top;
    final free = all - _tall - 10;
    if (_nav.menuShown || page.width >= 1100) return free - _tall;
    return math.min(all, math.max(free, media.viewInsets.bottom + 200));
  }

  /// What is left of the screen between the edges and the keyboard.
  Rect get _room {
    final media = MediaQuery.of(context);
    return Rect.fromLTRB(
      0,
      media.padding.top,
      _page.width,
      _page.height - math.max(media.viewInsets.bottom, media.padding.bottom),
    );
  }

  /// The same, without the menu when [it] is on the page.
  Rect _roomBeside(Rect it) {
    final room = _room, menu = _menu;
    if (menu == null || it.left < menu.right - 4) return room;
    return Rect.fromLTRB(menu.right, room.top, room.right, room.bottom);
  }

  Rect? get _doorRect => _eyes.find(const Target.key(GuideLayer.door))?.rect;

  void _tick(Duration now) {
    final seconds = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (seconds <= 0) return;
    _grown +=
        (_growTo - _grown) * math.min(1, seconds * (_growTo == 1 ? 6 : 9));
    him.size = _size * _grown + _doorSize * (1 - _grown);
    _follow(seconds);
    him.step(seconds);
  }

  /// The page scrolls, a sheet rises with the keyboard: he goes along.
  void _follow(double seconds) {
    if (_perch case final perch?) {
      final edge = _rectOf(perch);
      if (_onPerch && edge != null && !him.walking) him.at = _seatOn(edge);
      if (identical(perch, _sayKey) && (_sinceFoot += seconds) > .4) {
        _sinceFoot = 0;
        _lookAtFoot();
      }
      return;
    }
    final shown = _shown;
    if (shown == null) return;
    final target = runner.way?.target;
    final now = target == null ? shown : _lastSeen[target] ?? shown;
    if (!now.isThere) return;
    final rect = now.rect;
    if (rect != _ring.value) _ring.value = rect;
    if (him.walking) return;
    him.at = seatFor(rect, _room, _tall).at;
    _sinceSat += seconds;
    // At the thing, and then at the person.
    final there = _sinceSat % 3.4 < 2.1;
    him.look = there ? rect.center : him.head;
    if (him.move == null) him.point = there ? rect.center : null;
    if (runner.way?.by == Doing.typing) _countAlong(now.written, seconds);
  }

  /// Where the lower end of the page is taken: "3 pcs went out, Undo".
  double? _foot;
  double _sinceFoot = 0;

  void _lookAtFoot() {
    final foot = _overButtons(_eyes.foot);
    if (foot != _foot) setState(() => _foot = foot);
  }

  /// Higher than [foot] when a button lies under his words: "Next bill". A page that
  /// is full of lines to press has no better place, and he stays at its end.
  double? _overButtons(double? foot) {
    final say = _rectOf(_sayKey);
    if (say == null || isCovered) return foot;
    final end = math.min(_room.bottom, foot ?? double.infinity);
    final buttons = _eyes.free();
    var top = end;
    while (true) {
      final place = Rect.fromLTWH(
        say.left,
        top - 14 - say.height,
        say.width,
        say.height,
      );
      final under = buttons.where(place.overlaps);
      if (under.isEmpty) return top == end ? foot : top;
      top = under.fold(top, (y, it) => math.min(y, it.top));
      if (top < _page.height * .62) return foot;
    }
  }

  /// What his words may not cover: the list the app opened under the box somebody
  /// writes in, or the place where a number appears that is typed on a pad.
  final ValueNotifier<Rect?> _found = ValueNotifier(null);

  /// And what they leave free when they can.
  List<Rect> _others = const [];

  /// The menu of a computer. His words stay off it, unless it is what he shows.
  Rect? _menu;

  /// He counts while a number is typed.
  void _countAlong(String written, double seconds) {
    if (written != _written) {
      _written = written;
      _counting = 1.2;
      him.point = null;
      if (him.move != Move.count) him.play(Move.count);
    } else if (_counting > 0) {
      _counting -= seconds;
      if (_counting <= 0) him.stop(Move.count);
    }
  }

  /// With less movement there is no picture after picture. Now and then he looks
  /// whether the thing he is at has moved, and is there again.
  Timer? _looksAgain;

  void _followStill() {
    if (!_out || him.walking) return;
    final was = him.at;
    _follow(.15);
    if (him.at != was) _put(him.at, sit: him.sitting, facing: him.flip);
  }

  /// Where his door was when he was called. A sheet may lie over it by now.
  Rect? _doorWas;

  /// Out of his round door, small at first.
  void _comeOut() {
    _growTo = 1;
    if (_out) return;
    final door =
        _doorRect ?? _doorWas ?? Rect.fromLTWH(_page.width - 46, 8, 40, 40);
    _doorSize = door.width / 2 / 64;
    _grown = reduceMotion(context) ? 1 : 0;
    him
      ..at = door.bottomCenter
      ..size = _grown == 1 ? _size : _doorSize
      ..sitting = false
      ..still = false
      ..flip = 1;
    _last = Duration.zero;
    if (reduceMotion(context)) {
      _looksAgain ??= Timer.periodic(
        const Duration(milliseconds: 150),
        (_) => _followStill(),
      );
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
    ChikuDoor.out.value = true;
    setState(() => _out = true);
  }

  bool get _mayRest => const {GuideAt.home, GuideAt.aside}.contains(runner.at);

  Future<void> _goHome() async {
    if (!_out) return;
    _shown = null;
    _perch = null;
    _onPerch = false;
    _ring.value = null;
    him
      ..point = null
      ..look = null
      ..stop();
    if (!reduceMotion(context)) {
      final door = _doorRect;
      final room = _room;
      if (door == null) {
        // This page has no door. He runs off it.
        await him.go([
          Leg(Offset(room.right + 90, him.at.dy), Gait.hop, top: 60),
        ]);
      } else {
        final way = wayTo(him.at, door.bottomCenter, room);
        final speed = speedFor(him.at, way, room);
        if (way.length > 1 &&
            !await him.go(way.sublist(0, way.length - 1), speed: speed)) {
          return;
        }
        _growTo = 0;
        if (!await him.go([way.last])) return;
      }
      if (!mounted) return;
    }
    // Called again in the meantime.
    if (!_mayRest || _perch != null) return;
    _ticker.stop();
    _looksAgain?.cancel();
    _looksAgain = null;
    _lastSeen.clear();
    ChikuDoor.out.value = false;
    setState(() => _out = false);
  }

  // -------------------------------------------------------------------- called

  /// He may be called here.
  bool get isOffered =>
      widget.lives && _nav.inShop && !GuideLayer.quietPages.contains(_nav.page);

  // --------------------------------------------------------------- his one hello

  static const _quiet = Duration(milliseconds: 1500);
  Timer? _helloIn, _hereFor;
  bool _greets = false;
  final _helloKey = GlobalKey();

  /// Where his door is, while he says so.
  Rect? _isHere;

  /// Whose hello is over, so that the phone is not asked with every page.
  String? _greeted;

  static String _helloOf(String person) => 'guide_hello_$person';

  /// Home is open, nothing lies over it, and nobody is in the middle of something.
  bool get _mayGreet =>
      widget.lives &&
      _nav.inShop &&
      _nav.page == null &&
      _nav.tab == FloatingNavTabKind.home &&
      _nav.cover == null &&
      !_out &&
      !_isAsking &&
      runner.at == GuideAt.home;

  void _thinkOfHello() {
    _helloIn?.cancel();
    _helloIn = null;
    if (!_mayGreet) {
      // A page came from somewhere else. He says it another time.
      if (_greets) _helloIsOver(seen: false, tells: false);
      return;
    }
    final person = widget.person?.call();
    if (_greets || person == null || person == _greeted) return;
    _helloIn = Timer(_quiet, () => unawaited(_greet(person)));
  }

  Future<void> _greet(String person) async {
    _helloIn = null;
    final kept = await SharedPreferences.getInstance();
    if (kept.getBool(_helloOf(person)) ?? false) {
      _greeted = person;
      return;
    }
    try {
      await greeting.loadLibrary();
    } catch (_) {
      // No line, or an older app is still open. The next time, then.
      return;
    }
    if (!mounted || _greets || !_mayGreet) return;
    if (person != widget.person?.call()) return;
    ChikuDoor.out.value = true;
    setState(() => _greets = true);
  }

  void _touchHello() {
    if (_helloKey.currentState case final Greeting hello) hello.touched();
  }

  /// "Back" is for him while he says hello.
  bool takesBack() {
    if (!_greets) return false;
    _touchHello();
    return true;
  }

  void _helloIsOver({required bool seen, bool tells = true}) {
    if (!_greets) return;
    ChikuDoor.out.value = false;
    final door = tells ? _eyes.placeOf(GuideLayer.door) : null;
    setState(() {
      _greets = false;
      _isHere = door;
    });
    if (door != null) {
      _hereFor = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _isHere = null);
      });
    }
    if (!seen) return;
    final person = _greeted = widget.person?.call();
    if (person == null) return;
    SharedPreferences.getInstance().then(
      (kept) => kept.setBool(_helloOf(person), true),
    );
  }

  bool _isAsking = false;

  /// Somebody tapped his door. Or a question of his on another page, [about] which he
  /// is to talk.
  Future<void> call([Topic? about]) async {
    if (_isAsking || !isOffered) return;
    if (runner.at != GuideAt.home) runner.stop();
    _doorWas = _eyes.placeOf(GuideLayer.door);
    final over = widget.navigatorKey.currentContext;
    if (over == null) return;
    _isAsking = true;
    unawaited(HapticFeedback.selectionClick());
    try {
      await asking.loadLibrary();
      if (!mounted || !over.mounted) return;
      final topic = await asking.askChiku(
        over,
        this,
        page: _topicOfPage(),
        about: about,
      );
      if (topic != null && mounted) unawaited(runner.start(topic));
    } catch (_) {
      // No line, or an older app is still open. The page stays as it is.
    } finally {
      _isAsking = false;
    }
  }

  /// The page that is open, for "What is this?".
  Topic? _topicOfPage() {
    final page = _nav.page;
    if (page == null) return null;
    return GuideBook.all
        .where((t) => t.route == page && t.setting == null && t.on == null)
        .firstOrNull;
  }

  /// Off this page. He comes in on the next one.
  void _runOff() {
    if (reduceMotion(context)) return;
    final room = _room;
    unawaited(
      him.go([
        Leg(Offset(him.at.dx + 60, room.bottom), Gait.hop, top: 50),
        Leg(Offset(room.right + 90, room.bottom), Gait.run),
      ], speed: math.max(620, room.width * 1.4)),
    );
  }

  @override
  Future<bool> walkTo(Rect target) async {
    _comeOut();
    _perch = null;
    _onPerch = false;
    final way = runner.way;
    _shown = way == null ? _eyes.find(_nameOf(runner.topic)) : null;
    if (way != null) _shown = _lastSeen[way.target];
    _written = _shown?.written ?? '';
    _counting = 0;
    _sinceSat = 0;
    him
      ..point = null
      ..look = null;
    final room = _room, seat = seatFor(target, _room, _tall);
    final facing = target.center.dx < seat.at.dx ? 1.0 : -1.0;
    if (reduceMotion(context)) {
      _put(seat.at, sit: seat.sit, facing: facing);
      return true;
    }
    final legs = wayTo(him.at, seat.at, room, sit: seat.sit);
    final came = await him.go(legs, speed: speedFor(him.at, legs, room));
    if (!came || !mounted) return false;
    him.flip = facing;
    return true;
  }

  /// Not so low that it covers a message, but always in the lower half.
  double get _lowest => math.max(
    _page.height / 2,
    math.min(_room.bottom, _foot ?? double.infinity),
  );

  static Target _nameOf(Topic? topic) => Target.words(topic?.pageName ?? '');

  /// With less movement he does not run. He is simply there.
  void _put(Offset at, {required bool sit, double facing = 1}) {
    him
      ..halt()
      ..at = at
      ..size = _size
      ..sitting = sit
      ..flip = facing;
    for (var i = 0; i < 40; i++) {
      him.step(.034);
    }
    setState(() {});
  }

  /// Away from the cross in the corner.
  static Offset _seatOn(Rect edge) =>
      Offset(edge.right - math.min(96, edge.width * .28), edge.top + 1);

  /// On the upper edge of something of his own: the sheet he listens on, the card
  /// with the moving picture, his bubble at the bottom of the page.
  Future<void> sitOn(GlobalKey edge) async {
    _shown = null;
    _ring.value = null;
    him
      ..point = null
      ..look = null;
    _perch = edge;
    _onPerch = false;
    _comeOut();
    // It slides up first.
    Rect? was;
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (!mounted || !identical(_perch, edge)) return;
      final now = _rectOf(edge);
      if (now != null && now == was) break;
      was = now;
    }
    if (was == null) return;
    if (reduceMotion(context)) {
      _onPerch = true;
      _put(_seatOn(was), sit: true);
      return;
    }
    final legs = wayTo(him.at, _seatOn(was), _room, sit: true);
    // Straight there: it is a sheet of his own, and near.
    final came = await him.go(
      legs.length > 1 ? [Leg(_seatOn(was), Gait.hop, sit: true)] : legs,
    );
    if (!came || !mounted || !identical(_perch, edge)) return;
    him.flip = 1;
    _onPerch = true;
  }

  /// The sheet closes. He goes home, unless there is something to do.
  void leave(GlobalKey edge) {
    if (!identical(_perch, edge)) return;
    _perch = null;
    _onPerch = false;
    him.sitting = false;
    _afterThis(() {
      if (runner.at == GuideAt.home && _perch == null) unawaited(_goHome());
    });
  }

  // ------------------------------------------------------------ as the job goes

  GuideAt _was = GuideAt.home;

  /// The same joy twice in a row is none.
  static const _joys = [Move.flip, Move.dance, Move.clap, Move.hop];
  int _joy = math.Random().nextInt(4);

  void _onRunner() {
    final now = runner.at;
    final it = runner.spot?.rect;
    _others = now == GuideAt.step && it != null
        ? _eyes.free(but: it)
        : const [];
    _menu = isDesk ? _eyes.placeOf(const ValueKey('desk-menu')) : null;
    if (now != _was) {
      _was = now;
      switch (now) {
        case GuideAt.home || GuideAt.aside:
          unawaited(_goHome());
        case GuideAt.walking:
          _comeOut();
        case GuideAt.lost || GuideAt.done:
          _sayBelow(now);
        case GuideAt.tells when runner.spot == null:
          _sayBelow(now);
        default:
      }
    }
    if (mounted) setState(() {});
  }

  /// His bubble stands at the bottom of the page, and he sits on it.
  void _sayBelow(GuideAt at) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || runner.at != at) return;
      _lookAtFoot();
      await sitOn(_sayKey);
      if (!mounted || runner.at != at) return;
      switch (at) {
        case GuideAt.done:
          _joy = (_joy + 1 + math.Random().nextInt(2)) % _joys.length;
          him.play(_joys[_joy]);
        case GuideAt.lost:
          him.play(Move.peek);
        default:
          him.play(Move.hello);
      }
    });
  }

  // ------------------------------------------------------------------ the picture

  static const _okay = Say('Okay', 'Theek hai');
  static const _stopIt = Say('Stop', 'Bas');
  static const _goOnAsk = Say('Shall we go on?', 'Aage karein?');
  static const _goOn = Say('Go on', 'Haan, aage');
  static const _didIt = Say('Done!', 'Ho gaya!');
  static const _nothing = Say(
    'There is nothing to do here now.',
    'Yahan abhi kuch karna nahi hai.',
  );
  static const _notInList = Say(
    'That is not in your list. Try another name.',
    'Yeh list mein nahi hai. Doosra naam likhiye.',
  );
  static const _changed = Say(
    '{name}: {before} is now {after}.',
    '{name}: {before} se {after}.',
  );

  @override
  Widget build(BuildContext context) => _GuideScope(
    layer: this,
    lives: widget.lives,
    child: Stack(
      children: [
        KeyedSubtree(
          key: _app,
          child: ExcludeFocus(
            excluding: _greets,
            child: ExcludeSemantics(excluding: _greets, child: widget.child),
          ),
        ),
        if (_out) ..._over(context),
        if (_greets)
          Positioned.fill(
            child: greeting.ChikuHello(
              key: _helloKey,
              tongue: tongue.value,
              door: () => _eyes.placeOf(GuideLayer.door),
              onOver: _helloIsOver,
            ),
          ),
        if (_isHere case final door?)
          Positioned.fill(
            child: greeting.ChikuIsHere(door: door, tongue: tongue.value),
          ),
      ],
    ),
  );

  List<Widget> _over(BuildContext context) {
    final at = runner.at;
    final shows =
        runner.spot != null &&
        const {GuideAt.here, GuideAt.step, GuideAt.tells}.contains(at);

    /// What he covers while he shows [rect].
    Rect covers(Rect rect) {
      final seat = seatFor(rect, _room, _tall);
      final facing = rect.center.dx < seat.at.dx ? 1.0 : -1.0;
      return petAt(seat.at, _tall, facing: facing);
    }

    return [
      if (shows)
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: CustomPaint(
                painter: _Light(
                  _ring,
                  runner.spot!.rect,
                  him,
                  still: reduceMotion(context),
                  night: AppTheme.isDark(context),
                ),
              ),
            ),
          ),
        ),
      if (_say(context) case final say?)
        if (shows)
          Positioned.fill(
            child: ListenableBuilder(
              listenable: Listenable.merge([_ring, _found]),
              builder: (context, child) {
                final rect = _ring.value ?? runner.spot?.rect ?? Rect.zero;
                return CustomSingleChildLayout(
                  delegate: SayPlace(
                    target: rect,
                    pet: covers(rect),
                    room: _roomBeside(rect),
                    over: runner.way?.by == Doing.typing,
                    found: _found.value,
                    others: _others,
                  ),
                  child: child,
                );
              },
              child: say,
            ),
          )
        else
          AnimatedPositioned(
            // A button may come up late: he and his words make room for it.
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            left: 12,
            right: 12,
            // The buttons of a sheet are at its lower end. Over it is room.
            top: isCovered ? _room.top + _tall + 8 : null,
            bottom: isCovered ? null : _page.height - _lowest + 14,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: say,
              ),
            ),
          ),
      if (_showsHimself)
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: RepaintBoundary(child: CustomPaint(painter: _Him(him))),
            ),
          ),
        ),
      // On a sheet of his own he can be touched. At work the finger goes through
      // him to the page.
      if (_perch != null && runner.at == GuideAt.home)
        Positioned.fill(child: ChikuTouch(him)),
    ];
  }

  Widget? _say(BuildContext context) {
    final language = tongue.value;
    final topic = runner.topic;
    if (topic == null) return null;
    final spot = runner.spot, way = runner.way;
    final next = topic.nextTime(language, onDesk: isDesk, onHome: _onHome());
    return switch (runner.at) {
      GuideAt.here || GuideAt.step when way != null && spot != null => GuideSay(
        key: _sayKey,
        text: (runner.finds ? way.say : _notInList).of(language),
        it: spot.words,
        target: spot.rect,
        others: _others,
        count: runner.at == GuideAt.here || runner.of < 2
            ? null
            : language == GuideTongue.hindi
            ? '${runner.of} mein se ${runner.number}'
            : '${runner.number} of ${runner.of}',
        stop: _stopIt.of(language),
        onStop: runner.stop,
        action: way.by == Doing.look ? _okay.of(language) : null,
        onAction: way.by == Doing.look ? runner.okay : null,
      ),
      GuideAt.tells => GuideSay(
        key: _sayKey,
        text: (runner.isNothing ? _nothing : way?.say ?? topic.what).of(
          language,
        ),
        more: next,
        target: spot?.rect,
        action: _okay.of(language),
        onAction: runner.stop,
      ),
      GuideAt.lost => GuideSay(
        key: _sayKey,
        text: _goOnAsk.of(language),
        stop: _stopIt.of(language),
        onStop: runner.stop,
        action: _goOn.of(language),
        onAction: runner.goOn,
      ),
      GuideAt.done => GuideSay(
        key: _sayKey,
        text: [
          (topic.guide?.said ?? _didIt).of(language),
          if (runner.news case final news?)
            _changed.of(
              language,
              put: {
                'name': news.name,
                'before': '${news.before}',
                'after': '${news.after}',
              },
            ),
        ].join(' '),
        more: next,
      ),
      _ => null,
    };
  }

  /// The pages with a shortcut on Home.
  Set<String> _onHome() {
    final home = context.read<HomeCustomizationProvider?>();
    if (home == null || !home.isSectionVisible(HomeSection.quickActions)) {
      return const {};
    }
    return {
      for (final action in home.visibleActions(FeatureVisibility.read(context)))
        action.featureId,
    };
  }
}

class _Him extends CustomPainter {
  _Him(this.him) : super(repaint: him);

  final Chiku him;

  @override
  void paint(Canvas canvas, Size size) => him.paint(canvas);

  @override
  bool shouldRepaint(_Him old) => old.him != him;
}

/// The page goes a little darker, except for the one thing to press.
class _Light extends CustomPainter {
  _Light(
    this.ring,
    this.first,
    this.him, {
    required this.still,
    required this.night,
  }) : super(repaint: Listenable.merge([ring, if (!still) him]));

  final ValueNotifier<Rect?> ring;
  final Rect first;
  final Chiku him;
  final bool still;
  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final it = RRect.fromRectAndRadius(
      (ring.value ?? first).inflate(5),
      const Radius.circular(AppTheme.radiusMD),
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(it),
      Paint()..color = AppTheme.toyInk.withValues(alpha: night ? .62 : .48),
    );
    if (!still) {
      final beat = math.sin(him.time * 5.6) * .5 + .5;
      canvas.drawRRect(
        it.inflate(3.5 * beat),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7 * beat
          ..color = AppTheme.marigold.withValues(alpha: .28),
      );
    }
    canvas.drawRRect(
      it,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = AppTheme.marigold,
    );
  }

  @override
  bool shouldRepaint(_Light old) =>
      old.first != first || old.still != still || old.night != night;
}
