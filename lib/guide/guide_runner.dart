import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'guide.dart';
import 'guide_book.dart';
import 'stock_watch.dart';
import 'target.dart';

/// Something on the screen, as it is now: where, what stands on it, and what is
/// written in it.
typedef Spot = ({Rect rect, String words, String written});

/// The screen, for [GuideRunner]. In the app this is `GuideLayer`.
abstract interface class GuideStage {
  /// The menu of a computer stands beside the page.
  bool get isDesk;

  /// A sheet or a question lies over the page.
  bool get isCovered;

  /// What [target] is right now, if a finger can reach it.
  Spot? find(Target target);

  /// Scrolls to it.
  Future<void> bring(Target target);

  /// Whether the page of [topic], or one that belongs to its job, is on top.
  bool isOpen(Topic topic);

  /// False when the person chose to stay on a half-written page.
  Future<bool> open(Topic topic);

  /// He goes to [target]. Done when he sits there, false when he was called away.
  Future<bool> walkTo(Rect target);

  /// The moving picture. True for "Do it with me".
  Future<bool> tellStory(Topic topic);
}

enum GuideAt {
  /// In his round door. Nothing runs.
  home,
  walking,

  /// On the button of a page, about to open it.
  here,
  story,

  /// He says what a page or a setting is for.
  tells,
  step,

  /// Nothing he knows is on the screen.
  lost,
  done,
}

/// Decides what comes next, from what is on the screen and what the person does.
///
/// He only watches: nothing here presses, writes or saves.
class GuideRunner extends ChangeNotifier {
  GuideRunner(this.stage, {StockWatch? stock}) : _stock = stock;

  final GuideStage stage;
  final StockWatch? _stock;

  static const _often = Duration(milliseconds: 250);

  /// So long he says the name of a page before he opens it.
  static const _namesIt = Duration(milliseconds: 1700);

  /// In looks: written and then left alone; nothing there; cheering.
  static const _quietLooks = 5, _lostLooks = 8, _cheerLooks = 40;

  static const _opensIt = Say(
    'This is {it}. I open it for you.',
    'Yeh hai {it}. Main khol deta hoon.',
  );

  GuideAt _at = GuideAt.home;
  Topic? _topic;
  Way? _way;
  Spot? _spot;
  ({String name, int before, int after})? _news;

  GuideAt get at => _at;
  Topic? get topic => _topic;

  /// What he shows now, and what he says about it.
  Way? get way => _way;
  Spot? get spot => _spot;

  /// What was changed, when he is [GuideAt.done].
  ({String name, int before, int after})? get news => _news;

  List<GuideStep> _steps = const [];
  int _i = 0;
  int get number => _i + 1;
  int get of => _steps.length;

  /// Rises with every wish, so that what waits for an older one gives up.
  int _run = 0;
  Timer? _eye, _clock;
  Completer<bool>? _waiting;

  bool _pressed = false, _wrote = false;
  String _found = '', _last = '';
  int _quiet = 0, _missing = 0, _cheered = 0;

  /// The steps that could be done already when he came to this one.
  Set<int> _there = const {};

  /// Where he would go next. The page may still be building itself, so it has to be
  /// the same in two looks.
  (int, Way)? _coming;

  /// "1 thing is in." may still stand there from last time.
  bool _doneIsNews = false;

  // ------------------------------------------------------------------ from start

  Future<void> start(Topic topic) async {
    stop();
    final run = ++_run;
    _topic = topic;
    _go(GuideAt.walking);
    if (!stage.isOpen(topic)) {
      final button = Target.words(topic.name);
      if (stage.find(button) case final spot?) {
        await stage.walkTo(spot.rect);
        if (run != _run) return;
        _way = Way(button, _opensIt);
        _spot = stage.find(button) ?? spot;
        _go(GuideAt.here);
        if (!await _wait(_namesIt)) return;
      }
      final opened = await stage.open(topic);
      if (run != _run) return;
      if (!opened) return stop();
    }
    _way = null;
    _spot = null;
    final guide = topic.guide;
    if (topic.hasPicture) {
      _go(GuideAt.story);
      final together = await stage.tellStory(topic);
      if (run != _run) return;
      if (!together || guide == null) return stop();
    }
    guide == null ? await _tell(topic, run) : await _begin(guide, run);
  }

  Future<bool> _wait(Duration time) {
    final waiting = _waiting = Completer<bool>();
    _clock = Timer(time, () {
      _waiting = null;
      waiting.complete(true);
    });
    return waiting.future;
  }

  /// One sentence about a page, or about one line of it.
  Future<void> _tell(Topic topic, int run) async {
    if (topic.shows case final shows?) {
      await stage.bring(shows);
      if (run != _run) return;
      if (stage.find(shows) case final spot?) {
        await stage.walkTo(spot.rect);
        if (run != _run) return;
        _way = Way(shows, topic.what);
        _spot = stage.find(shows) ?? spot;
      }
    }
    _go(GuideAt.tells);
    _watch();
  }

  Future<void> _begin(Guide guide, int run) async {
    _steps = guide.stepsFor(desk: stage.isDesk);
    _stock?.begin();
    _doneIsNews = stage.find(guide.done) == null;
    var first = _nextFrom(0);
    if (first == null) {
      // Further down, perhaps.
      await stage.bring(
        Target.any([for (final w in _steps.first.ways) w.target]),
      );
      if (run != _run) return;
      first = _nextFrom(0);
    }
    if (first == null) {
      _i = 0;
      _way = null;
      _go(GuideAt.step);
    } else {
      _take(first);
    }
    _watch();
  }

  // ----------------------------------------------------------------- as it goes

  void _watch() {
    _eye?.cancel();
    _eye = Timer.periodic(_often, (_) => look());
  }

  /// Looks at the screen, and goes on when there is reason to.
  @visibleForTesting
  void look() {
    final topic = _topic;
    if (topic == null) return;
    switch (_at) {
      case GuideAt.tells:
        if (!stage.isOpen(topic) && !stage.isCovered) return stop();
        if (_way case final way?) _see(stage.find(way.target));
      case GuideAt.step || GuideAt.lost:
        _lookAtStep(topic, topic.guide!);
      case GuideAt.done:
        final news = _stock?.change;
        if (news != null && news != _news) {
          _news = news;
          notifyListeners();
        }
        if (++_cheered >= _cheerLooks) stop();
      default:
    }
  }

  void _lookAtStep(Topic topic, Guide guide) {
    if (stage.find(guide.done) == null) {
      _doneIsNews = true;
    } else if (_doneIsNews) {
      _news = _stock?.change;
      _cheered = 0;
      return _go(GuideAt.done);
    }
    final here = _onScreen(_i);
    if (here != null) {
      final (way, spot) = here;
      _missing = 0;
      final written = spot.written;
      _quiet = written == _last ? _quiet + 1 : 0;
      _last = written;
      // What stood in it already may be right as it is. Then the person goes on by
      // themselves.
      if (written.isNotEmpty && written != _found) _wrote = true;
      final next = _nextFrom(_i + 1);
      final finished = switch (way.by) {
        Doing.tap => _pressed,
        // Left alone, or taken over and empty again. A scanner is faster than his
        // eye: then he sees only what came of it.
        Doing.typing =>
          (_wrote || next != null && !_there.contains(next)) &&
              (written.isEmpty || _quiet >= _quietLooks),
      };
      if (finished && next != null) return _comes(next);
      if (_at == GuideAt.lost || !identical(way, _way)) return _comes(_i);
      _coming = null;
      return _see(spot);
    }
    if (_nextFrom(_i + 1) ?? _backFrom(_i) case final other?) {
      return _comes(other);
    }
    _coming = null;
    if (stage.isCovered) {
      _missing = 0;
      return;
    }
    if (!stage.isOpen(topic)) return stop();
    if (++_missing == _lostLooks) {
      _spot = null;
      _way = null;
      _go(GuideAt.lost);
    }
  }

  (Way, Spot)? _onScreen(int step) {
    for (final way in _steps[step].ways) {
      if (stage.find(way.target) case final spot?) {
        final reads = way.reads;
        if (reads == null) return (way, spot);
        return (
          way,
          (
            rect: spot.rect,
            words: spot.words,
            written: stage.find(reads)?.written ?? '',
          ),
        );
      }
    }
    return null;
  }

  int? _nextFrom(int step) {
    for (var i = step; i < _steps.length; i++) {
      if (_onScreen(i) != null) return i;
    }
    return null;
  }

  /// Something earlier has to be done again. The first of what has just appeared,
  /// or else the nearest.
  int? _backFrom(int step) {
    int? last;
    for (var i = 0; i < step; i++) {
      if (_onScreen(i) == null) continue;
      if (!_there.contains(i)) return i;
      last = i;
    }
    return last;
  }

  void _comes(int step) {
    final coming = (step, _onScreen(step)!.$1);
    if (coming == _coming) return _take(step);
    _coming = coming;
  }

  /// Now it is this step's turn.
  void _take(int step) {
    final (way, spot) = _onScreen(step)!;
    _i = step;
    _way = way;
    _spot = spot;
    _pressed = _wrote = false;
    _found = _last = spot.written;
    _quiet = _missing = 0;
    _coming = null;
    _there = {
      for (var i = 0; i < _steps.length; i++)
        if (_onScreen(i) != null) i,
    };
    _go(GuideAt.step);
    unawaited(stage.walkTo(spot.rect));
  }

  void _see(Spot? spot) {
    if (spot == null || spot == _spot) return;
    _spot = spot;
    notifyListeners();
  }

  // --------------------------------------------------------------- from the person

  /// A finger went down, anywhere but on his own bubble.
  void tapped(Offset at) {
    switch (_at) {
      case GuideAt.tells || GuideAt.done:
        stop();
      case GuideAt.step:
        bool on(Spot? spot) => spot?.rect.inflate(8).contains(at) ?? false;
        if (on(_spot)) {
          _pressed = true;
          return;
        }
        // Somebody who knows the next step already.
        for (var i = _i + 1; i < _steps.length; i++) {
          final there = _onScreen(i);
          if (there == null || !on(there.$2)) continue;
          _take(i);
          _pressed = true;
          return;
        }
      default:
    }
  }

  /// "Go on", when he had lost the way.
  void goOn() {
    if (_at != GuideAt.lost) return;
    _missing = 0;
    final next = _nextFrom(0);
    next == null ? _go(GuideAt.step) : _take(next);
  }

  void stop() {
    _run++;
    _eye?.cancel();
    _clock?.cancel();
    final waiting = _waiting;
    _waiting = null;
    waiting?.complete(false);
    _topic = null;
    _way = null;
    _spot = null;
    _news = null;
    _steps = const [];
    _i = 0;
    if (_at != GuideAt.home) _go(GuideAt.home);
  }

  /// The app is not in front.
  void pause() => _eye?.cancel();

  void resume() {
    const watched = {GuideAt.tells, GuideAt.step, GuideAt.lost, GuideAt.done};
    if (watched.contains(_at)) _watch();
  }

  void _go(GuideAt at) {
    _at = at;
    notifyListeners();
  }

  @override
  void dispose() {
    _run++;
    _eye?.cancel();
    _clock?.cancel();
    super.dispose();
  }
}
