import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/widgets/chiku/chiku.dart';
import 'package:stock_management/widgets/chiku/chiku_door.dart';
import 'package:stock_management/widgets/chiku/chiku_moves.dart';
import 'package:stock_management/widgets/chiku/chiku_pose.dart';

/// The same dice as the drawing page, so the pictures can be laid over each other.
double Function() dice(int seed) {
  var s = seed;
  return () => (s = (s * 16807) % 2147483647) / 2147483647;
}

const out = String.fromEnvironment('OUT');

Future<void> save(
  String name,
  int w,
  int h,
  double scale,
  void Function(Canvas c) draw,
) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(scale);
  c.drawColor(const Color(0xFFE8F2F1), BlendMode.src);
  draw(c);
  final image = await rec.endRecording().toImage(
    (w * scale).round(),
    (h * scale).round(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

void run(Chiku k, int frames) {
  for (var i = 0; i < frames; i++) {
    k.step(1 / 60);
  }
}

void main() {
  const moves = [
    (Move.hello, 30),
    (Move.think, 90),
    (Move.aha, 30),
    (Move.listen, 60),
    (Move.flip, 40),
    (Move.dance, 70),
    (Move.held, 70), //
    (Move.fall, 50),
    (Move.sleep, 160),
    (Move.tailhug, 90),
    (Move.pout, 60),
    (Move.eat, 60),
    (Move.tickle, 40),
    (Move.love, 60), //
    (Move.boop, 20),
    (Move.oops, 40),
    (Move.yawn, 50),
    (Move.count, 50),
    (Move.land, 5),
    (Move.dizzy, 40),
    (Move.hug, 60),
  ];

  testWidgets('pictures', (tester) async {
    await tester.runAsync(() async {
      await save('app_moves', 1470, 750, 1, (c) {
        for (final (i, (move, frames)) in moves.indexed) {
          final k = Chiku(whims: false, chance: dice(7 + i));
          run(k, 30);
          k.play(move);
          run(k, frames);
          c
            ..save()
            ..translate(80 + (i % 7) * 210, 235 + (i ~/ 7) * 250);
          k.paint(c);
          c.restore();
        }
      });
      await save('app_ways', 1200, 260, 1, (c) {
        for (final (i, what) in [
          'run',
          'back',
          'climb',
          'hop',
          'sit',
          'show',
        ].indexed) {
          final k = Chiku(whims: false, chance: dice(40 + i));
          run(k, 20);
          switch (what) {
            case 'run':
              k.go([const Leg(Offset(300, 0), Gait.run)], speed: 340);
            case 'back':
              k.go([const Leg(Offset(-300, 0), Gait.run)], speed: 340);
            case 'climb':
              k.go([const Leg(Offset(0, -300), Gait.climb)], speed: 340);
            case 'hop':
              k.go([const Leg(Offset(120, -60), Gait.hop, top: 40)]);
            case 'sit':
              k.sitting = true;
            case 'show':
              k
                ..sitting = true
                ..point = const Offset(-60, 60)
                ..look = const Offset(-60, 60);
          }
          run(
            k,
            what == 'hop' ? 13 : (what == 'sit' || what == 'show' ? 50 : 26),
          );
          c
            ..save()
            ..translate(100 + i * 200 - k.at.dx, 235 - k.at.dy);
          k.paint(c);
          c.restore();
        }
      });
    });
  }, skip: out.isEmpty);

  testWidgets('what one picture costs', (tester) async {
    final k = Chiku(whims: false, chance: dice(3))..play(Move.dance);
    void one() {
      k.step(1 / 60);
      final rec = ui.PictureRecorder();
      k.paint(Canvas(rec));
      rec.endRecording().dispose();
    }

    for (var i = 0; i < 400; i++) {
      one();
    }
    final times = <int>[];
    for (var i = 0; i < 2000; i++) {
      if (i % 180 == 0) k.play(Move.dance);
      final w = Stopwatch()..start();
      one();
      times.add(w.elapsedMicroseconds);
    }
    times.sort();
    // ignore: avoid_print
    print(
      'one picture, moves and drawing: ${times[1000]} us in the middle, ${times[1980]} us at worst 1 in 100',
    );
  });

  testWidgets(
    'in his door he draws nothing between two blinks, and rests when nobody is there',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Center(child: ChikuDoor(chance: dice(5))),
          ),
        ),
      );
      final him = tester.state<ChikuDoorState>(find.byType(ChikuDoor)).chiku;
      const frame = Duration(microseconds: 16667);
      Future<(int, int, int)> watch(int seconds) async {
        var (drawn, blinks, looks) = (0, 0, 0);
        var shut = false;
        var saw = him.pose[B.lx];
        for (var i = 0; i < 60 * seconds; i++) {
          if (tester.binding.hasScheduledFrame) drawn++;
          await tester.pump(frame);
          final now = him.pose[B.open] < .3;
          if (now && !shut) blinks++;
          shut = now;
          if ((him.pose[B.lx] - saw).abs() > .2) {
            looks++;
            saw = him.pose[B.lx];
          }
        }
        return (drawn, blinks, looks);
      }

      final first = await watch(38),
          alone = await watch(60),
          later = await watch(60);
      await tester.tapAt(const Offset(20, 580));
      await watch(1);
      final eyes = Offset(him.pose[B.lx], him.pose[B.ly]);
      final again = await watch(30);
      // ignore: avoid_print
      print(
        '38 s in use $first of ${38 * 60}; then alone $alone, then $later of 3600; a touch down left: eyes $eyes; again $again of 1800',
      );
      expect(first.$2, greaterThan(4));
      expect(first.$1, lessThan(38 * 60 * .25));
      expect(later, (0, 0, 0));
      expect(eyes.dx, lessThan(-.5));
      expect(eyes.dy, greaterThan(.5));
      expect(again.$2, greaterThan(2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('with animations off he keeps still', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Material(child: Center(child: ChikuDoor())),
        ),
      ),
    );
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 30));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('every move ends or can be stopped', (tester) async {
    for (final move in Move.values) {
      final k = Chiku(whims: false, chance: dice(11))..still = true;
      k.play(move);
      final length = clips[move]!.seconds;
      run(k, ((length.isFinite ? length : 1) * 60 + 30).round());
      if (length.isInfinite) k.stop();
      expect(k.move, isNull, reason: '$move');
      run(k, 150);
      k.slept(0);
      for (final b in [B.sy, B.sx, B.tilt, B.yaw, B.curl, B.ask, B.bang]) {
        final rest = b == B.sx || b == B.sy ? 1 : 0;
        // He may be looking about by now, which turns his head a little.
        expect(
          k.pose[b],
          closeTo(rest, b == B.yaw ? .4 : .02),
          reason: '$move left $b',
        );
      }
      k.dispose();
    }
  });

  testWidgets('called away on his way, whoever waits hears it', (tester) async {
    final k = Chiku(whims: false);
    final heard = <bool>[];
    k.go([const Leg(Offset(500, 0), Gait.run)]).then(heard.add);
    run(k, 10);
    k
        .go([
          const Leg(Offset(0, 0), Gait.hop),
          const Leg(Offset(200, 0), Gait.run),
        ])
        .then(heard.add);
    await tester.pump();
    expect(heard, [false]);
    run(k, 200);
    await tester.pump();
    expect(heard, [false, true]);
    expect(k.at, const Offset(200, 0));
  });

  testWidgets('his numbers stay sound whatever happens', (tester) async {
    final r = math.Random(4);
    final k = Chiku(chance: dice(9));
    for (var i = 0; i < 20000; i++) {
      if (r.nextDouble() < .02) {
        k.play(Move.values[r.nextInt(Move.values.length)]);
      }
      if (r.nextDouble() < .01) {
        k.go([
          for (var n = 0; n <= r.nextInt(3); n++)
            Leg(
              Offset(r.nextDouble() * 900, r.nextDouble() * 700),
              Gait.values[r.nextInt(3)],
              sit: r.nextBool(),
            ),
        ], speed: 200 + r.nextDouble() * 700);
      }
      if (r.nextDouble() < .01) {
        k.look = r.nextBool()
            ? null
            : Offset(r.nextDouble() * 900, r.nextDouble() * 700);
      }
      if (r.nextDouble() < .01) {
        k.point = r.nextBool()
            ? null
            : Offset(r.nextDouble() * 900, r.nextDouble() * 700);
      }
      k.step(r.nextDouble() * (r.nextInt(50) == 0 ? 2 : .05));
      for (final b in k.pose.all) {
        expect(
          b.isFinite && b.abs() < 1e6,
          isTrue,
          reason: 'step $i, ${k.move}',
        );
      }
      expect(k.at.isFinite && k.turned.isFinite, isTrue);
    }
  });
}
