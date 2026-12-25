import 'dart:async';
import 'dart:ui';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/guide/guide.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/guide_runner.dart';
import 'package:stock_management/guide/stock_watch.dart';
import 'package:stock_management/guide/target.dart';

/// A screen made of words and where they are.
class Screen implements GuideStage {
  final Map<String, Spot> things = {};
  final List<String> did = [];
  String? page;
  bool mayLeave = true;
  bool story = true;

  @override
  bool isDesk = false;
  @override
  bool isCovered = false;

  void put(
    String words, {
    double top = 100,
    String written = '',
    bool cursor = false,
  }) => things[words] = (
    rect: Rect.fromLTWH(20, top, 200, 48),
    words: words,
    written: written,
    hasCursor: cursor,
  );

  void write(String words, String written) =>
      put(words, top: things[words]!.rect.top, written: written);

  @override
  Spot? find(Target target) => switch (target) {
    WordsTarget(:final words) => things[words],
    StartTarget(:final words) =>
      things.entries.where((e) => e.key.startsWith(words)).firstOrNull?.value,
    AnyTarget(:final targets) =>
      targets.map(find).whereType<Spot>().firstOrNull,
    _ => null,
  };

  /// Further down on the page.
  final Map<String, double> lower = {};

  /// Something lies over the page: it cannot be scrolled there.
  bool isStuck = false;

  @override
  ({int number, String words}) news = (number: 3, words: 'Counted 1 pcs');

  void say(String words) => news = (number: news.number + 1, words: words);

  @override
  bool has(Target target) => switch (target) {
    _ when find(target) != null => true,
    WordsTarget(:final words) => lower.containsKey(words),
    StartTarget(:final words) => lower.keys.any((k) => k.startsWith(words)),
    _ => false,
  };

  @override
  Future<void> bring(Target target) async {
    if (isStuck || find(target) != null) return;
    for (final words in [...lower.keys]) {
      final top = lower[words]!;
      put(words, top: top);
      if (find(target) == null) {
        things.remove(words);
        continue;
      }
      did.add('bring $words');
      lower.remove(words);
    }
  }

  @override
  bool hasFound = true;
  @override
  bool isLoading = false;
  @override
  bool isEmpty = false;

  @override
  bool isOpen(Topic topic) => page == topic.id;

  /// So long a page needs to open.
  Duration opening = Duration.zero;
  @override
  Future<bool> open(Topic topic) async {
    did.add('open ${topic.id}');
    if (opening > Duration.zero) await Future<void>.delayed(opening);
    if (mayLeave) page = topic.id;
    return mayLeave;
  }

  @override
  Future<bool> walkTo(Rect target) {
    did.add('walk ${target.top.round()}');
    final way = _way = Completer<bool>();
    _legs = Timer(const Duration(milliseconds: 900), () => way.complete(true));
    return way.future;
  }

  Completer<bool>? _way;
  Timer? _legs;

  @override
  void hurry() {
    did.add('hurry');
    if (!(_legs?.isActive ?? false)) return;
    _legs!.cancel();
    _way!.complete(true);
  }

  /// The topics whose page he does not go to.
  Set<String> quiet = {};
  @override
  bool staysAway(Topic topic) => quiet.contains(topic.id);

  @override
  Future<bool> tellStory(Topic topic) async {
    did.add('story');
    await Future<void>.delayed(const Duration(seconds: 5));
    return story;
  }
}

const _say = Say('Tap {it}.', '{it} dabaiye.');
const _job = Guide(
  steps: [
    GuideStep([Way(Target.words('Metro'), _say)]),
    GuideStep([Way(Target.words('Chai'), _say)]),
    GuideStep([Way(Target.words('How many'), _say, by: Doing.typing)]),
    GuideStep([Way(Target.words('Next'), _say)], onDesk: false),
    GuideStep([Way(Target.start('Put '), _say)]),
  ],
  done: Target.words('1 thing is in.'),
  changes: Changes.up,
);

Topic topic({Guide? guide = _job, String? needId, Target? shows}) => Topic(
  id: 'job',
  name: 'Goods came in',
  what: const Say('What came.', 'Jo aaya.'),
  route: '/job',
  needId: needId,
  shows: shows,
  ownGuide: guide,
);

void main() {
  late Screen screen;
  late GuideRunner runner;
  late Map<String, ({String name, int quantity})> stock;

  void run(void Function(FakeAsync time) body) => fakeAsync((time) {
    screen = Screen();
    stock = {'chai': (name: 'Masala Chai', quantity: 28)};
    runner = GuideRunner(screen, stock: StockWatch(() => stock));
    body(time);
    runner.stop();
    time.flushMicrotasks();
    expect(time.periodicTimerCount, 0, reason: 'something still runs');
    expect(time.pendingTimers.where((t) => t.isPeriodic), isEmpty);
    runner.dispose();
  });

  void wait(FakeAsync time, double seconds) =>
      time.elapse(Duration(milliseconds: (seconds * 1000).round()));

  /// To the first step, on the page.
  void begin(FakeAsync time, {Topic? on, int? of}) {
    screen
      ..page = 'job'
      ..put('Metro');
    unawaited(runner.start(on ?? topic()));
    wait(time, 7);
    expect(runner.at, GuideAt.step);
    expect((runner.number, runner.of), (1, of ?? (screen.isDesk ? 4 : 5)));
  }

  test('the button is here: he walks to it, says its name, and opens it', () {
    run((time) {
      screen.put('Goods came in', top: 480);
      unawaited(runner.start(topic(guide: null)));
      expect(runner.at, GuideAt.walking);
      wait(time, 1);
      expect(runner.at, GuideAt.here);
      expect(screen.did, ['walk 480']);
      expect(runner.spot!.words, 'Goods came in');
      wait(time, 3);
      expect(screen.did, contains('open job'));
      expect(runner.at, GuideAt.tells);
    });
  });

  test('it is not: the page opens, and he comes in', () {
    run((time) {
      unawaited(runner.start(topic(guide: null)));
      wait(time, 1);
      expect(screen.did, ['open job']);
      expect(runner.at, GuideAt.tells);
    });
  });

  test('the person stays on a half-written page: he goes home', () {
    run((time) {
      screen
        ..page = 'elsewhere'
        ..mayLeave = false;
      unawaited(runner.start(topic()));
      wait(time, 1);
      expect(runner.at, GuideAt.home);
      expect(screen.page, 'elsewhere');
    });
  });

  test('he tells what a page is for, and any tap sends him home', () {
    run((time) {
      screen.page = 'job';
      unawaited(runner.start(topic(guide: null)));
      wait(time, 1);
      expect(runner.at, GuideAt.tells);
      wait(time, 30);
      expect(runner.at, GuideAt.tells, reason: 'he hurries nobody');
      runner.tapped(const Offset(5, 5));
      expect(runner.at, GuideAt.home);
    });
  });

  test('a setting: he shows the very line', () {
    run((time) {
      screen
        ..page = 'job'
        ..put('UPI ID', top: 333);
      unawaited(
        runner.start(topic(guide: null, shows: const Target.words('UPI ID'))),
      );
      wait(time, 2);
      expect(runner.at, GuideAt.tells);
      expect(screen.did, ['walk 333']);
      expect(runner.spot!.words, 'UPI ID');
    });
  });

  test('the picture first; "Do it with me" goes on, closing it ends', () {
    run((time) {
      screen
        ..page = 'job'
        ..put('Metro');
      unawaited(runner.start(topic(needId: 'suppliers')));
      wait(time, 2);
      expect(runner.at, GuideAt.story);
      wait(time, 5);
      expect(runner.at, GuideAt.step);
      runner.stop();
      screen.story = false;
      unawaited(runner.start(topic(needId: 'suppliers')));
      wait(time, 7);
      expect(runner.at, GuideAt.home);
    });
  });

  test('a tap in the ring, and the next thing is there: he goes on', () {
    run((time) {
      begin(time);
      runner.tapped(const Offset(100, 120));
      wait(time, .5);
      expect(runner.number, 1, reason: 'nothing has come yet');
      screen.put('Chai', top: 300);
      wait(time, 1.5);
      expect(runner.number, 2);
      expect(screen.did.last, 'walk 300');
      expect(runner.way!.say.of(GuideTongue.hindi), contains('dabaiye'));
    });
  });

  test('the next thing was there all the time: only a tap leads to it', () {
    run((time) {
      screen.put('Chai', top: 300);
      begin(time);
      wait(time, 5);
      expect(runner.number, 1);
      runner.tapped(const Offset(100, 700));
      wait(time, 2);
      expect(runner.number, 1, reason: 'a tap beside it');
      runner.tapped(const Offset(100, 120));
      wait(time, 2);
      expect(runner.number, 2);
    });
  });

  test('somebody runs ahead: he follows', () {
    run((time) {
      screen.put('Chai', top: 300);
      begin(time);
      runner.tapped(const Offset(100, 320));
      screen.put('How many', top: 500);
      wait(time, 2);
      expect(runner.number, 3);
    });
  });

  test('written, then quiet for a moment: he goes on. Still typing: not', () {
    run((time) {
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..put('How many', top: 500)
        ..put('Next', top: 600);
      wait(time, 1.5);
      expect(runner.number, 3);
      for (final so in ['2', '20', '200', '2000', '20']) {
        screen.write('How many', so);
        wait(time, .8);
        expect(runner.number, 3, reason: so);
      }
      wait(time, 1.5);
      expect(runner.number, 4);
      // It is changed again. He is patient.
      screen.write('How many', '');
      wait(time, 2);
      expect(runner.at, GuideAt.step);
    });
  });

  test('a name is only looked for: Enter takes it, and waiting does not', () {
    run((time) {
      const job = Guide(
        steps: [
          GuideStep([
            Way(Target.words('What'), _say, by: Doing.typing, takes: true),
          ]),
          GuideStep([Way(Target.words('How many'), _say, by: Doing.typing)]),
          GuideStep([Way(Target.words('Save'), _say)]),
        ],
        done: Target.words('Done.'),
      );
      screen
        ..page = 'job'
        ..put('What', cursor: true)
        ..put('Save', top: 600);
      unawaited(runner.start(topic(guide: job)));
      wait(time, 4);
      screen
        ..hasFound = false
        ..put('What', written: 'Rin', cursor: true);
      wait(time, .6);
      expect(runner.finds, isTrue, reason: 'somebody is still typing');
      wait(time, 9);
      expect(runner.number, 1, reason: 'nothing is on the bill');
      expect(runner.finds, isFalse, reason: 'it is not in the list');
      // Another name, and there it is.
      screen
        ..hasFound = true
        ..put('What', written: 'Lux', cursor: true);
      wait(time, 9);
      expect((runner.number, runner.finds), (1, true));
      screen
        ..put('What')
        ..put('How many', top: 300, cursor: true);
      wait(time, 1);
      expect(runner.number, 2);
    });
  });

  test('the cursor comes into the box he shows: that is not the next step', () {
    run((time) {
      const job = Guide(
        steps: [
          GuideStep([
            Way(Target.words('Who'), _say, by: Doing.typing, takes: true),
          ]),
          // Any box with the cursor in it.
          GuideStep([Way(Target.words('cursor'), _say, by: Doing.typing)]),
        ],
        done: Target.words('Done.'),
      );
      screen
        ..page = 'job'
        ..put('Who', top: 100);
      unawaited(runner.start(topic(guide: job)));
      wait(time, 4);
      screen
        ..put('Who', top: 100, cursor: true)
        ..put('cursor', top: 100, cursor: true);
      wait(time, 3);
      expect(runner.number, 1);
      screen
        ..put('Who', top: 100)
        ..put('cursor', top: 300, cursor: true);
      wait(time, 1);
      expect(runner.number, 2);
    });
  });

  test('what only some shops need is not counted', () {
    run((time) {
      const job = Guide(
        steps: [
          GuideStep([Way(Target.words('Metro'), _say)]),
          GuideStep([
            Way(Target.words('Their name'), _say, by: Doing.typing),
          ], maybe: true),
          GuideStep([Way(Target.words('Chai'), _say)]),
        ],
        done: Target.words('Done.'),
      );
      begin(time, on: topic(guide: job), of: 2);
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..put('Their name');
      wait(time, 1.5);
      expect(runner.spot!.words, 'Their name');
      expect((runner.number, runner.of), (1, 2));
      screen
        ..write('Their name', 'Ravi')
        ..put('Chai', top: 300);
      wait(time, 4);
      expect(runner.spot!.words, 'Chai');
      expect((runner.number, runner.of), (2, 2));
    });
  });

  test('the next page comes: what he showed on the old one is gone', () {
    run((time) {
      screen
        ..put('Goods came in')
        ..opening = const Duration(seconds: 1);
      unawaited(runner.start(topic()));
      wait(time, 2);
      expect((runner.at, runner.spot != null), (GuideAt.here, true));
      wait(time, 1.2);
      expect(screen.did.last, 'open job');
      expect((runner.at, runner.spot), (GuideAt.walking, null));
    });
  });

  test('Enter empties the box, or a scanner fills it: he goes on', () {
    run((time) {
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..put('How many', top: 500);
      wait(time, 1.5);
      expect(runner.number, 3);
      screen.write('How many', '20');
      wait(time, .3);
      screen
        ..write('How many', '')
        ..put('Next', top: 600);
      wait(time, .8);
      expect(runner.number, 4, reason: 'it was typed and taken');
      // So fast that he never saw what was typed.
      screen.things.clear();
      screen.put('How many', top: 500);
      wait(time, 1.5);
      expect(runner.number, 3);
      screen.put('Put 1 thing in stock', top: 700);
      wait(time, .8);
      expect(runner.number, 5);
    });
  });

  test('Enter in an empty box takes the cursor on: he follows it', () {
    run((time) {
      const job = Guide(
        steps: [
          GuideStep([Way(Target.words('Who'), _say, by: Doing.typing)]),
          GuideStep([Way(Target.words('Next'), _say)]),
          GuideStep([Way(Target.words('What'), _say, by: Doing.typing)]),
        ],
        done: Target.words('Done.'),
      );
      screen
        ..page = 'job'
        ..put('Who', cursor: true)
        ..put('Next', top: 200)
        ..put('What', top: 300);
      unawaited(runner.start(topic(guide: job)));
      wait(time, 4);
      expect(runner.number, 1);
      screen.put('Who');
      wait(time, 1);
      expect(runner.number, 1, reason: 'it is only gone');
      screen.put('What', top: 300, cursor: true);
      wait(time, 1);
      expect(runner.number, 3);
    });
  });

  test(
    'something only to look at: "Okay" goes on, and so does a tap on it',
    () {
      run((time) {
        const job = Guide(
          steps: [
            GuideStep([Way(Target.words('Condition'), _say, by: Doing.look)]),
            GuideStep([Way(Target.words('Save'), _say)]),
          ],
          done: Target.words('Saved.'),
        );
        for (final byButton in [true, false]) {
          screen
            ..page = 'job'
            ..put('Condition')
            ..put('Save', top: 300);
          unawaited(runner.start(topic(guide: job)));
          wait(time, 3);
          expect(runner.number, 1, reason: 'he hurries nobody');
          byButton ? runner.okay() : runner.tapped(const Offset(100, 120));
          wait(time, 1);
          expect(runner.number, 2);
          runner.stop();
        }
      });
    },
  );

  test('a page he stays away from: first the picture, then he opens it', () {
    run((time) {
      screen
        ..quiet = {'job'}
        ..put('Goods came in', top: 480);
      unawaited(runner.start(topic(needId: 'counter')));
      wait(time, 1);
      expect(runner.at, GuideAt.story);
      expect(screen.did, ['story'], reason: 'nothing is open yet');
      wait(time, 6);
      expect(screen.did.last, 'open job');
      expect(runner.at, GuideAt.home);
      // "No, thank you."
      screen
        ..did.clear()
        ..page = null
        ..story = false;
      unawaited(runner.start(topic(needId: 'counter')));
      wait(time, 7);
      expect(screen.did, ['story']);
      expect(runner.at, GuideAt.home);
    });
  });

  test('the page is still building itself: he does not run about', () {
    run((time) {
      begin(time);
      screen.did.clear();
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..put('Put 1 thing in stock', top: 700);
      wait(time, .3);
      screen
        ..things.clear()
        ..put('Chai', top: 300);
      wait(time, 1.2);
      expect(runner.number, 2);
      expect(screen.did, ['walk 300']);
    });
  });

  test('something is opened again: he begins with its first step', () {
    run((time) {
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..put('Chai', top: 300)
        ..put('Put 1 thing in stock', top: 700);
      wait(time, 1);
      runner.tapped(const Offset(100, 320));
      wait(time, 1);
      expect(runner.number, 5);
      // One more thing: the box and the button under it come up together.
      screen
        ..things.clear()
        ..put('How many', top: 500)
        ..put('Next', top: 600);
      wait(time, 1);
      expect(runner.number, 3);
    });
  });

  test('the next thing is further down: he brings it, but hurries nobody', () {
    run((time) {
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..put('How many', top: 500)
        ..put('Put 1 thing in stock', top: 900)
        ..lower['Next'] = 640;
      wait(time, 1.5);
      expect(runner.number, 3);
      screen.write('How many', '20');
      wait(time, 1.5);
      expect(runner.number, 3, reason: 'they may still be typing');
      wait(time, 2);
      // Not to the last button, which can be seen: this one comes before it.
      expect(runner.number, 4);
      expect(screen.did, contains('bring Next'));
    });
  });

  test('it is covered: he takes the one that can be reached', () {
    run((time) {
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..isStuck = true
        ..things.clear()
        ..put('Put 1 thing in stock', top: 700)
        ..lower['Next'] = 640;
      wait(time, 2);
      expect(runner.number, 5);
    });
  });

  test('the app says it is saved, and the page is gone at once', () {
    run((time) {
      const job = Guide(
        steps: [
          GuideStep([Way(Target.words('Metro'), _say)]),
        ],
        told: r'^Counted \d+',
      );
      begin(time, on: topic(guide: job), of: 1);
      wait(time, 2);
      expect(runner.at, GuideAt.step, reason: 'that was said before');
      screen.say('A copy is made');
      wait(time, 1);
      expect(runner.at, GuideAt.step);
      screen
        ..say('Counted 12 pcs at Shop')
        ..things.clear()
        ..page = null;
      wait(time, .3);
      expect(runner.at, GuideAt.done);
    });
  });

  test('no number is asked for: from 2 to 5, and back when there is more', () {
    run((time) {
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..put('Chai', top: 300);
      wait(time, 1.5);
      expect(runner.number, 2);
      runner.tapped(const Offset(100, 320));
      screen
        ..things.clear()
        ..put('Put 1 thing in stock', top: 700);
      wait(time, 1.5);
      expect(runner.number, 5);
      // Another thing is added: a number is asked for after all.
      screen
        ..things.clear()
        ..put('How many', top: 500);
      wait(time, 1.5);
      expect(runner.number, 3);
    });
  });

  test('the page starts in the middle: he starts there', () {
    run((time) {
      screen
        ..page = 'job'
        ..put('Put 3 things in stock', top: 700);
      unawaited(runner.start(topic()));
      wait(time, 3);
      expect((runner.at, runner.number), (GuideAt.step, 5));
    });
  });

  test('a sheet that is not of his job: he steps aside, and comes back', () {
    run((time) {
      begin(time);
      screen
        ..things.clear()
        ..isCovered = true;
      wait(time, .4);
      expect(runner.at, GuideAt.step, reason: 'it may be the next one of his');
      wait(time, .8);
      expect((runner.at, runner.spot), (GuideAt.aside, null));
      wait(time, 60);
      expect(runner.at, GuideAt.aside);
      runner.tapped(const Offset(100, 120));
      // It was closed again: he is where he was.
      screen
        ..did.clear()
        ..isCovered = false
        ..put('Metro');
      wait(time, 1.5);
      expect((runner.at, runner.number), (GuideAt.step, 1));
      expect(screen.did, ['walk 100']);
      // Or they went on meanwhile.
      screen
        ..things.clear()
        ..isCovered = true;
      wait(time, 5);
      expect(runner.at, GuideAt.aside);
      screen
        ..isCovered = false
        ..put('Chai', top: 300);
      wait(time, 1.5);
      expect((runner.at, runner.number), (GuideAt.step, 2));
    });
  });

  test('a sheet of his job that needs a moment: he stays', () {
    run((time) {
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..isCovered = true;
      wait(time, .5);
      screen.put('Chai', top: 300);
      wait(time, 1);
      expect((runner.at, runner.number), (GuideAt.step, 2));
    });
  });

  test('nothing he knows is there: "Shall we go on?"', () {
    run((time) {
      begin(time);
      screen.things.clear();
      wait(time, 1);
      expect(runner.at, GuideAt.step);
      wait(time, 2);
      expect(runner.at, GuideAt.lost);
      // It comes back by itself, or he is asked to look again.
      screen.put('Chai', top: 300);
      runner.goOn();
      wait(time, 1.5);
      expect((runner.at, runner.number), (GuideAt.step, 2));
    });
  });

  test('the page has nothing on it: he says so, and does not ask to go on', () {
    run((time) {
      // From the beginning: "Nobody owes you."
      screen
        ..page = 'job'
        ..isEmpty = true;
      unawaited(runner.start(topic()));
      wait(time, 4);
      expect((runner.at, runner.isNothing), (GuideAt.tells, true));
      runner.stop();
      expect(runner.isNothing, isFalse);
      // Or after a step.
      screen.isEmpty = false;
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..isEmpty = true
        ..things.clear();
      wait(time, 4);
      expect((runner.at, runner.isNothing), (GuideAt.tells, true));
      wait(time, 30);
      expect(runner.at, GuideAt.tells);
      runner.tapped(const Offset(5, 5));
      expect(runner.at, GuideAt.home);
    });
  });

  test('the page is gone: he goes home without a word', () {
    run((time) {
      begin(time);
      screen
        ..page = null
        ..things.clear();
      wait(time, 1);
      expect(runner.at, GuideAt.home);
      expect(runner.topic, isNull);
    });
  });

  test('another page opens while he is on his way: he does not follow it', () {
    run((time) {
      for (final seconds in [.3, 1.5]) {
        screen
          ..page = 'home'
          ..did.clear()
          ..put('Goods came in', top: 480);
        unawaited(runner.start(topic()));
        wait(time, seconds);
        expect(runner.at, seconds < 1 ? GuideAt.walking : GuideAt.here);
        screen.page = 'returns';
        runner.wentElsewhere();
        expect(runner.at, GuideAt.home, reason: 'after $seconds');
        wait(time, 6);
        expect(screen.page, 'returns');
        expect(screen.did, ['walk 480']);
      }
    });
  });

  test('they open it before he is there: he comes at once', () {
    run((time) {
      for (final seconds in [.3, 1.5]) {
        screen
          ..page = 'home'
          ..did.clear()
          ..put('Goods came in', top: 480)
          ..put('Metro');
        unawaited(runner.start(topic()));
        wait(time, seconds);
        screen.page = 'job';
        runner.wentElsewhere();
        wait(time, .3);
        expect(runner.at, GuideAt.step, reason: 'after $seconds');
        expect(screen.did, isNot(contains('open job')));
        runner.stop();
      }
    });
  });

  test('a tap while he walks: he is there at once, and the help goes on', () {
    run((time) {
      screen.put('Goods came in', top: 480);
      unawaited(runner.start(topic()));
      wait(time, .2);
      runner.tapped(const Offset(10, 700));
      time.flushMicrotasks();
      expect(screen.did, ['walk 480', 'hurry']);
      expect(runner.at, GuideAt.here);
    });
  });

  test(
    'another page in the middle of a job: he is not fooled by its button',
    () {
      run((time) {
        begin(time);
        runner.tapped(const Offset(100, 120));
        // A new order also has "Put …", and a name to choose.
        screen
          ..page = 'order'
          ..things.clear()
          ..put('Chai', top: 300)
          ..put('Put 1 thing on the order', top: 700);
        wait(time, .3);
        expect(runner.at, GuideAt.home);
        expect(screen.did, isNot(contains('walk 300')));
      });
    },
  );

  test('the page is still being fetched: he waits for it', () {
    run((time) {
      screen
        ..page = 'job'
        ..isLoading = true;
      unawaited(runner.start(topic()));
      wait(time, 9);
      expect(runner.at, GuideAt.walking, reason: 'no word yet, and no "lost"');
      screen
        ..isLoading = false
        ..put('Metro');
      wait(time, .6);
      expect((runner.at, runner.number), (GuideAt.step, 1));
      // Also in the middle.
      runner.tapped(const Offset(100, 120));
      screen
        ..isLoading = true
        ..things.clear();
      wait(time, 20);
      expect(runner.at, GuideAt.step);
      screen
        ..isLoading = false
        ..put('Chai', top: 300);
      wait(time, 1);
      expect(runner.number, 2);
    });
  });

  test('it never comes: then he says what the page is for', () {
    run((time) {
      screen
        ..page = 'job'
        ..isLoading = true;
      unawaited(runner.start(topic()));
      wait(time, 30);
      expect(runner.at, GuideAt.tells);
    });
  });

  test('a number that changed at the other counter is not told', () {
    run((time) {
      // Goods come in, and meanwhile somebody sells three.
      begin(time);
      stock = {'chai': (name: 'Masala Chai', quantity: 25)};
      screen
        ..things.clear()
        ..put('1 thing is in.');
      wait(time, 5);
      expect((runner.at, runner.news), (GuideAt.done, null));
      runner.stop();
      // A key for a helper has nothing to do with numbers at all.
      const key = Guide(
        steps: [
          GuideStep([Way(Target.words('Metro'), _say)]),
        ],
        done: Target.words('Give another key'),
      );
      screen.things.clear();
      begin(time, on: topic(guide: key), of: 1);
      stock = {'chai': (name: 'Masala Chai', quantity: 60)};
      screen.put('Give another key');
      wait(time, 5);
      expect((runner.at, runner.news), (GuideAt.done, null));
    });
  });

  test('done, from any step, and what has changed', () {
    run((time) {
      begin(time);
      stock = {'chai': (name: 'Masala Chai', quantity: 48)};
      screen
        ..things.clear()
        ..put('1 thing is in.');
      wait(time, 1);
      expect(runner.at, GuideAt.done);
      expect(runner.news, (name: 'Masala Chai', before: 28, after: 48));
      wait(time, 20);
      expect(runner.at, GuideAt.home, reason: 'he does not stay for ever');
    });
  });

  test('the number comes a moment later', () {
    run((time) {
      begin(time);
      screen
        ..things.clear()
        ..put('1 thing is in.');
      wait(time, .6);
      expect((runner.at, runner.news), (GuideAt.done, null));
      stock = {'chai': (name: 'Masala Chai', quantity: 48)};
      wait(time, .6);
      expect(runner.news!.after, 48);
    });
  });

  test('"done" is still on the screen from last time: not done', () {
    run((time) {
      screen.put('1 thing is in.', top: 10);
      begin(time);
      wait(time, 3);
      expect(runner.at, GuideAt.step);
    });
  });

  test('on a computer some steps are not there', () {
    run((time) {
      screen.isDesk = true;
      begin(time);
      runner.tapped(const Offset(100, 120));
      screen
        ..things.clear()
        ..put('How many')
        ..put('Next')
        ..put('Put 1 thing in stock', top: 700);
      wait(time, 1);
      expect(runner.number, 3);
      screen.write('How many', '20');
      wait(time, 3);
      expect((runner.number, runner.of), (4, 4));
    });
  });

  test('stopped on the way: nobody waits for ever, and nothing runs', () {
    run((time) {
      screen.put('Goods came in', top: 480);
      var over = false;
      runner.start(topic()).then((_) => over = true);
      wait(time, .3);
      runner.stop();
      wait(time, 5);
      expect(over, isTrue);
      expect(runner.at, GuideAt.home);
      expect(screen.did, ['walk 480']);
    });
  });

  test('another wish in the middle ends the first', () {
    run((time) {
      begin(time);
      final other = Topic(
        id: 'other',
        name: 'Returns',
        what: const Say('Back.', 'Wapas.'),
        route: '/other',
      );
      unawaited(runner.start(other));
      wait(time, 2);
      expect((runner.topic!.id, runner.at), ('other', GuideAt.tells));
    });
  });

  test('the app goes away and comes back', () {
    run((time) {
      begin(time);
      runner.pause();
      expect(time.periodicTimerCount, 0);
      screen
        ..things.clear()
        ..put('Chai', top: 300);
      wait(time, 60);
      expect(runner.number, 1);
      runner.resume();
      wait(time, 1.5);
      expect(runner.number, 2);
    });
  });

  group('what changed in the shop', () {
    test('one thing', () {
      var now = {'a': (name: 'A', quantity: 1), 'b': (name: 'B', quantity: 2)};
      final watch = StockWatch(() => now)..begin();
      expect(watch.change, isNull);
      now = {'a': (name: 'A', quantity: 6), 'b': (name: 'B', quantity: 2)};
      expect(watch.change, (name: 'A', before: 1, after: 6));
      now = {'a': (name: 'A', quantity: 6), 'b': (name: 'B', quantity: 3)};
      expect(watch.change, isNull, reason: 'two have changed');
    });

    test('a new product is no change of a number', () {
      var now = {'a': (name: 'A', quantity: 1)};
      final watch = StockWatch(() => now)..begin();
      now = {'a': (name: 'A', quantity: 1), 'c': (name: 'C', quantity: 9)};
      expect(watch.change, isNull);
    });
  });
}
