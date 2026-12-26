import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'guide.dart';
import 'guide_book.dart';
import 'stock_watch.dart';
import 'target.dart';

/// Something on the screen, as it is now: where, what stands on it, what is written
/// in it, and whether the cursor stands there.
typedef Spot = ({Rect rect, String words, String written, bool hasCursor});

/// The screen, for [GuideRunner]. In the app this is `GuideLayer`.
abstract interface class GuideStage {
  /// The menu of a computer stands beside the page.
  bool get isDesk;

  /// A sheet or a question lies over the page.
  bool get isCovered;

  /// What [target] is right now, if a finger can reach it.
  Spot? find(Target target);

  /// Whether it is on the page at all, also further down.
  bool has(Target target);

  /// Scrolls to it.
  Future<void> bring(Target target);

  /// The app has opened a list under the box, with what it found.
  bool get hasFound;

  /// The page still waits for what belongs on it.
  bool get isLoading;

  /// It says that there is nothing on it: "Nobody owes you."
  bool get isEmpty;

  /// The last thing the app said was done, and how many there were.
  ({int number, String words}) get news;

  /// Whether the page of [topic], or one that belongs to its job, is on top.
  bool isOpen(Topic topic);

  /// False when the person chose to stay on a half-written page.
  Future<bool> open(Topic topic);

  /// A camera, or a counter with a customer in front of it: he opens the page and
  /// does not go there himself.
  bool staysAway(Topic topic);

  /// He goes to [target]. Done when he sits there, false when he was called away.
  Future<bool> walkTo(Rect target);

  /// The rest of his way in no time.
  void hurry();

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

  /// They have opened something that is not of the job. He waits in his door until it
  /// is closed.
  aside,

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
  static const _quietLooks = 7, _lostLooks = 8, _cheerLooks = 40;

  /// A sheet of the job needs a moment until it has something on it.
  static const _asideLooks = 3;

  /// Before he moves the page under somebody who may still be typing.
  static const _restLooks = 8;

  /// So long he waits for the first thing to do on a page that is there, and on one
  /// that is still being fetched.
  static const _beginLooks = 3, _loadLooks = 60;

  /// So long after "Done!" the new number may come.
  static const _newsLooks = 12;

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

  /// "2 of 4", without what only some shops need.
  int get number => math.max(1, _counted(_steps.take(_i + 1)));
  int get of => _counted(_steps);
  static int _counted(Iterable<GuideStep> steps) =>
      steps.where((step) => !step.maybe).length;

  /// False when nothing in the shop has the name that was typed.
  bool get finds => _finds;
  bool _finds = true;

  /// True when he [GuideAt.tells] that there is nothing to do.
  bool get isNothing => _nothing;
  bool _nothing = false;

  /// Rises with every wish, so that what waits for an older one gives up.
  int _run = 0;
  Timer? _eye, _clock;
  Completer<bool>? _waiting;

  bool _pressed = false, _wrote = false, _hadCursor = false;
  String _found = '', _last = '';
  int _quiet = 0, _missing = 0, _under = 0, _cheered = 0;

  /// The steps that could be done already when he came to this one.
  Set<int> _there = const {};

  /// Where he would go next. The page may still be building itself, so it has to be
  /// the same in two looks.
  (int, Way)? _coming;

  /// "1 thing is in." may still stand there from last time.
  bool _doneIsNews = false;
  int _newsBefore = 0;

  /// The page is on its way to something further down, and what could not be had
  /// that way: it is covered.
  bool _brings = false;
  final Set<int> _outOfReach = {};

  // ------------------------------------------------------------------ from start

  Future<void> start(Topic topic) async {
    stop();
    final run = ++_run;
    _topic = topic;
    if (topic.hasPicture && stage.staysAway(topic)) {
      _go(GuideAt.story);
      final opens = await stage.tellStory(topic);
      if (run != _run) return;
      stop();
      if (opens) await stage.open(topic);
      return;
    }
    _go(GuideAt.walking);
    if (!stage.isOpen(topic)) {
      final button = Target.words(topic.pageName);
      if (stage.find(button) case final spot?) {
        await stage.walkTo(spot.rect);
        if (run != _run) return;
        if (!stage.isOpen(topic)) {
          _way = Way(button, _opensIt);
          _spot = stage.find(button) ?? spot;
          _go(GuideAt.here);
          if (!await _wait(_namesIt)) return;
        }
        // The next page has something else in that place.
        _way = null;
        _spot = null;
        _go(GuideAt.walking);
      }
      // They may have opened it themselves in the meantime.
      if (!stage.isOpen(topic)) {
        final opened = await stage.open(topic);
        if (run != _run) return;
        if (!opened) return stop();
      }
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

  /// Another page came, and not by his hand. The one he was going to: then he is
  /// there. Any other: they have something else to do.
  void wentElsewhere() {
    final topic = _topic;
    if (topic == null || _at != GuideAt.walking && _at != GuideAt.here) return;
    if (!stage.isOpen(topic)) return stop();
    stage.hurry();
    final waiting = _waiting;
    if (waiting == null) return;
    _clock?.cancel();
    _waiting = null;
    waiting.complete(true);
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
    _doneIsNews = !_seesDone(guide);
    _newsBefore = stage.news.number;
    _brings = false;
    _outOfReach.clear();
    var first = _nextFrom(0);
    for (var looks = 0; first == null; looks++) {
      if (looks >= (stage.isLoading ? _loadLooks : _beginLooks)) break;
      if (!stage.isLoading) {
        // Further down, perhaps.
        await stage.bring(
          Target.any([for (final w in _steps.first.ways) w.target]),
        );
        if (run != _run) return;
      }
      first = _nextFrom(0);
      if (first != null) break;
      if (!await _wait(_often)) return;
      if (!stage.isOpen(_topic!) && !stage.isCovered) return stop();
      first = _nextFrom(0);
    }
    // Then he says that there is nothing to do here now, or what the page is for.
    if (first == null) {
      if (stage.isEmpty) return _tellNothing();
      return _tell(_topic!, run);
    }
    _take(first);
    _watch();
  }

  void _tellNothing() {
    _way = null;
    _spot = null;
    _nothing = true;
    _go(GuideAt.tells);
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
      case GuideAt.step || GuideAt.aside || GuideAt.lost:
        _lookAtStep(topic, topic.guide!);
      case GuideAt.done:
        if (_news == null && _cheered < _newsLooks) {
          _news = _changeBy(topic.guide!);
          if (_news != null) notifyListeners();
        }
        if (++_cheered >= _cheerLooks) stop();
      default:
    }
  }

  bool _seesDone(Guide guide) => switch (guide.done) {
    // Also further down on the page.
    final done? => stage.has(done),
    null => false,
  };

  /// What this job did to a number. In a shop with two counters another one may have
  /// changed at the same time: that is not what happened here.
  ({String name, int before, int after})? _changeBy(Guide guide) {
    final news = _stock?.change;
    if (news == null) return null;
    final up = news.after > news.before;
    return switch (guide.changes) {
      Changes.both => news,
      Changes.up when up => news,
      Changes.down when !up => news,
      _ => null,
    };
  }

  /// The app said it, or it stands on the page.
  bool _isDone(Guide guide) {
    final news = stage.news;
    if (guide.told case final told? when news.number > _newsBefore) {
      if (RegExp(told).hasMatch(news.words)) return true;
    }
    if (_seesDone(guide)) return _doneIsNews;
    _doneIsNews = true;
    return false;
  }

  void _lookAtStep(Topic topic, Guide guide) {
    if (_isDone(guide)) {
      _news = _changeBy(guide);
      _cheered = 0;
      return _go(GuideAt.done);
    }
    // They went to another page. It may have a button with the same words.
    if (!stage.isCovered && !stage.isOpen(topic)) return stop();
    if (_brings) return;
    final here = _onScreen(_i);
    if (here != null) {
      final (way, spot) = here;
      _missing = _under = 0;
      final written = spot.written;
      _quiet = written == _last ? _quiet + 1 : 0;
      _last = written;
      // What stood in it already may be right as it is. Then the person goes on by
      // themselves.
      if (written.isNotEmpty && written != _found) _wrote = true;
      // Enter took the cursor to a later box, also when this one stays empty.
      if (spot.hasCursor) {
        _hadCursor = true;
      } else if (_hadCursor) {
        if (_cursorFrom(_i + 1) case final there?) return _comes(there);
      }
      final next = _nextFrom(_i + 1, but: spot.rect);
      final finished = switch (way.by) {
        Doing.tap || Doing.look => _pressed,
        // Left alone, or taken over and empty again. A scanner is faster than his
        // eye: then he sees only what came of it.
        Doing.typing =>
          (_wrote || next != null && !_there.contains(next)) &&
              (written.isEmpty || !way.takes && _quiet >= _quietLooks),
      };
      final finds =
          !way.takes ||
          written.isEmpty ||
          _quiet < _quietLooks ||
          stage.hasFound;
      if (finds != _finds) {
        _finds = finds;
        notifyListeners();
      }
      if (finished) {
        final lower = _lowerFrom(_i + 1, before: next);
        if (lower == null) {
          if (next != null) return _comes(next);
        } else if (way.by != Doing.typing || _quiet >= _restLooks) {
          unawaited(_bring(lower));
          return;
        }
      }
      if (_at != GuideAt.step || !identical(way, _way)) return _comes(_i);
      _coming = null;
      return _see(spot);
    }
    final next = _nextFrom(_i + 1);
    if (_lowerFrom(_i + 1, before: next) case final lower?) {
      unawaited(_bring(lower));
      return;
    }
    if (next ?? _backFrom(_i) case final other?) return _comes(other);
    _coming = null;
    if (stage.isCovered) {
      _missing = 0;
      if (_at != GuideAt.aside && ++_under >= _asideLooks) {
        _spot = null;
        _go(GuideAt.aside);
      }
      return;
    }
    _under = 0;
    if (stage.isLoading) {
      _missing = 0;
      return;
    }
    if (++_missing == _lostLooks) {
      if (stage.isEmpty) return _tellNothing();
      _spot = null;
      _way = null;
      _go(GuideAt.lost);
    }
  }

  (Way, Spot)? _onScreen(int step) {
    if (_steps[step].asks && !stage.isCovered) return null;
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
            hasCursor: spot.hasCursor,
          ),
        );
      }
    }
    return null;
  }

  /// The first step from [step] on that can be done. What lies at [but] is the thing
  /// he shows already: "the box with the cursor" may be the same one.
  int? _nextFrom(int step, {Rect? but}) {
    for (var i = step; i < _steps.length; i++) {
      final there = _onScreen(i);
      if (there != null && there.$2.rect != but) return i;
    }
    return null;
  }

  int? _cursorFrom(int step) {
    for (var i = step; i < _steps.length; i++) {
      if (_onScreen(i)?.$2.hasCursor ?? false) return i;
    }
    return null;
  }

  /// The first step after this one that is on the page, but further down, and comes
  /// earlier than [before], which can be seen.
  int? _lowerFrom(int step, {int? before}) {
    for (var i = step; i < (before ?? _steps.length); i++) {
      if (_outOfReach.contains(i)) continue;
      if (_steps[i].asks && !stage.isCovered) continue;
      if (_steps[i].ways.any((way) => stage.has(way.target))) return i;
    }
    return null;
  }

  bool get _isAtJob =>
      const {GuideAt.step, GuideAt.aside, GuideAt.lost}.contains(_at);

  Future<void> _bring(int step) async {
    // The page may still be building itself.
    final coming = (step, _steps[step].ways.first);
    if (coming != _coming) {
      _coming = coming;
      return;
    }
    _brings = true;
    final run = _run;
    for (final way in _steps[step].ways) {
      if (!stage.has(way.target)) continue;
      await stage.bring(way.target);
      break;
    }
    if (run != _run) return;
    _brings = false;
    if (!_isAtJob) return;
    if (_onScreen(step) == null) {
      _outOfReach.add(step);
    } else {
      _take(step);
    }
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
    _finds = true;
    _hadCursor = spot.hasCursor;
    _found = _last = spot.written;
    _quiet = _missing = _under = 0;
    _coming = null;
    _outOfReach.clear();
    _there = {
      for (var i = 0; i < _steps.length; i++)
        if (_onScreen(i) != null) i,
    };
    _go(GuideAt.step);
    unawaited(_show(way, spot));
  }

  /// All of it comes into view, and then he goes there.
  Future<void> _show(Way way, Spot spot) async {
    final run = _run;
    await stage.bring(way.target);
    if (run != _run || !identical(way, _way) || _at != GuideAt.step) return;
    final now = stage.find(way.target) ?? spot;
    _see(now);
    await stage.walkTo(now.rect);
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
      case GuideAt.walking:
        // Somebody in a hurry. The way ends, and not the help.
        stage.hurry();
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

  /// "Okay": it is right as it is.
  void okay() {
    if (_at == GuideAt.step && _way?.by == Doing.look) _pressed = true;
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
    _nothing = false;
    _steps = const [];
    _i = 0;
    if (_at != GuideAt.home) _go(GuideAt.home);
  }

  /// The app is not in front.
  void pause() => _eye?.cancel();

  void resume() {
    if (_isAtJob || _at == GuideAt.tells || _at == GuideAt.done) _watch();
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
