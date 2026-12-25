import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/guide/ways.dart';
import 'package:stock_management/widgets/chiku/chiku.dart';

void main() {
  const phone = Rect.fromLTWH(0, 0, 360, 760);
  const desk = Rect.fromLTWH(0, 0, 1366, 768);

  /// All of him, with his ears and his tail, standing at [at].
  Rect body(({Offset at, bool sit}) seat, double tall) =>
      petAt(seat.at, tall, facing: 1);

  test('he sits on the upper edge, with room for his tail', () {
    final seat = seatFor(const Rect.fromLTWH(16, 401, 328, 60), phone, 77);
    expect(seat.sit, isTrue);
    expect(seat.at.dy, 401);
    expect(seat.at.dx, closeTo(294, 4));
  });

  test('on a small button he sits in the middle', () {
    final seat = seatFor(const Rect.fromLTWH(126, 479, 109, 107), phone, 77);
    expect(seat.at.dx, closeTo(180, 1));
  });

  test('too high up, he stands beside it', () {
    const it = Rect.fromLTWH(1073, 77, 130, 107);
    final seat = seatFor(it, desk, 101);
    expect(seat.sit, isFalse);
    expect(seat.at.dx, lessThan(1073));
    expect(body(seat, 101).top, greaterThanOrEqualTo(0));
  });

  test('near things are one hop, far ones go along the edge', () {
    final near = wayTo(const Offset(100, 300), const Offset(200, 360), phone);
    expect([for (final leg in near) leg.how], [Gait.hop]);

    final far = wayTo(const Offset(324, 52), const Offset(180, 484), phone);
    expect([for (final leg in far) leg.how], [Gait.hop, Gait.climb, Gait.hop]);
    expect(far[1].to.dx, 360);

    final long = wayTo(const Offset(34, 632), const Offset(1140, 160), desk);
    expect(
      [for (final leg in long) leg.how],
      [Gait.hop, Gait.run, Gait.hop, Gait.climb, Gait.hop],
    );
    expect(long[1].to.dy, 768);
  });

  test('anywhere, on any screen', () {
    final dice = Random(7);
    double any(double from, double to) =>
        from + dice.nextDouble() * (to - from);
    for (final (size, tall) in const [
      (Size(360, 330), 77.0),
      (Size(360, 640), 77.0),
      (Size(390, 844), 77.0),
      (Size(1366, 768), 101.0),
    ]) {
      final room = Offset.zero & size;
      for (var i = 0; i < 500; i++) {
        final w = any(40, size.width * .95), h = any(36, size.height * .3);
        final it = Rect.fromLTWH(
          any(0, size.width - w),
          any(0, size.height - h),
          w,
          h,
        );
        final why = '$it in $size';
        final seat = seatFor(it, room, tall);
        final pet = body(seat, tall);
        expect(pet.left, greaterThanOrEqualTo(-.01), reason: why);
        expect(pet.top, greaterThanOrEqualTo(-.01), reason: why);
        expect(pet.bottom, lessThanOrEqualTo(size.height + .01), reason: why);
        for (final say in const [Size(250, 64), Size(250, 118)]) {
          final (:box, :tail, :above) = placeSay(
            target: it,
            say: say,
            pet: pet,
            room: room,
          );
          expect(box.width, closeTo(say.width, .01));
          expect(box.height, closeTo(say.height, .01));
          expect(box.left, greaterThanOrEqualTo(8 - .01), reason: why);
          expect(box.right, lessThanOrEqualTo(size.width - 8 + .01));
          expect(box.top, greaterThanOrEqualTo(-.01), reason: why);
          expect(box.bottom, lessThanOrEqualTo(size.height + .01), reason: why);
          expect(tail, inInclusiveRange(box.left + 16, box.right - 16));
          expect(above, box.center.dy < it.center.dy, reason: why);
          final free = size.height - it.height;
          // In a very small room something has to give: then he does, and never
          // the thing itself.
          if (free > say.height * 2 + 40) {
            expect(
              box.overlaps(it.deflate(1)),
              isFalse,
              reason: '$box on $why',
            );
          }
        }
        final from = Offset(any(0, size.width), any(60, size.height));
        final way = wayTo(from, seat.at, room, sit: seat.sit);
        expect(way.last.to, seat.at);
        final him = Chiku(at: from, whims: false);
        var time = 0.0;
        him.go(way, speed: speedFor(from, way, room));
        while (him.walking && time < 9) {
          him.step(1 / 60);
          time += 1 / 60;
        }
        expect(time, lessThan(2.4), reason: '$from to $why: $way');
        him.dispose();
      }
    }
  });
}
