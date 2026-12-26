import 'dart:math';
import 'dart:ui' as ui;
import 'dart:ui' show Canvas, Offset, Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/guide/ways.dart';
import 'package:stock_management/widgets/chiku/chiku.dart';

void main() {
  const phone = Rect.fromLTWH(0, 0, 360, 760);
  const desk = Rect.fromLTWH(0, 0, 1366, 768);

  /// All of him, with his ears and his tail, standing at [at].
  Rect body(({Offset at, bool sit}) seat, double tall) =>
      petAt(seat.at, tall, facing: 1);

  /// Every dot of him, as he is drawn at [at] with [size].
  Future<Rect> drawn(Offset at, double size) async {
    final him = Chiku(at: at, whims: false)
      ..size = size
      ..sitting = true;
    var l = 400, t = 400, r = 0;
    for (var k = 0; k < 20; k++) {
      for (var i = 0; i < 6; i++) {
        him.step(1 / 60);
      }
      final pen = ui.PictureRecorder();
      him.paint(Canvas(pen));
      final image = await pen.endRecording().toImage(400, 400);
      final dots = (await image.toByteData())!.buffer.asUint8List();
      for (var y = 0; y < 400; y++) {
        for (var x = 0; x < 400; x++) {
          if (dots[(y * 400 + x) * 4 + 3] < 40) continue;
          l = min(l, x);
          r = max(r, x + 1);
          t = min(t, y);
        }
      }
    }
    him.dispose();
    return Rect.fromLTRB(l + .0, t + .0, r + .0, at.dy);
  }

  test('he covers no more than petAt says, ears and tail and all', () async {
    for (final size in [.46, .6, 1.0]) {
      const at = Offset(180, 300);
      final him = await drawn(at, size);
      final said = petAt(at, tallOf(size), facing: 1);
      expect(said.top, inInclusiveRange(him.top - 8, him.top + 1));
      expect(said.left, inInclusiveRange(him.left - 8, him.left + 1));
      expect(said.right, inInclusiveRange(him.right - 1, him.right + 8));
    }
  });

  final small = tallOf(.46), large = tallOf(.6);

  test('he sits on the upper edge, with room for his tail', () {
    final seat = seatFor(const Rect.fromLTWH(16, 401, 328, 60), phone, small);
    expect(seat.sit, isTrue);
    expect(seat.at.dy, 401);
    expect(body(seat, small).right, closeTo(360, 1));
  });

  test('on a small button he sits in the middle', () {
    final seat = seatFor(const Rect.fromLTWH(126, 479, 109, 107), phone, small);
    expect(seat.at.dx, closeTo(180, 1));
  });

  test('too high up, he stands beside it', () {
    const it = Rect.fromLTWH(1073, 77, 130, 107);
    final seat = seatFor(it, desk, large);
    expect(seat.sit, isFalse);
    expect(seat.at.dx, lessThan(1073));
    expect(body(seat, large).top, greaterThanOrEqualTo(0));
  });

  test('under a box to write in the found things stay free', () {
    const box = Rect.fromLTWH(30, 320, 300, 56);
    final pet = petAt(seatFor(box, phone, small).at, small, facing: 1);
    for (final over in [true, false]) {
      final (box: at, tail: _, above: _) = placeSay(
        target: box,
        say: const Size(290, 110),
        pet: pet,
        room: phone,
        over: over,
      );
      expect(at.bottom <= box.top, over, reason: '$at');
      expect(at.overlaps(pet), isFalse);
    }
  });

  test(
    'what the app found under the box stays free, wherever there is room',
    () {
      // The first box of a page on a computer: no room over it, a list under it.
      const box = Rect.fromLTWH(250, 52, 960, 58);
      const list = Rect.fromLTWH(250, 112, 960, 210);
      final at = seatFor(box, desk, large);
      final pet = petAt(at.at, large, facing: -1);
      final (box: say, tail: _, above: _) = placeSay(
        target: box,
        say: const Size(300, 104),
        pet: pet,
        room: desk,
        over: true,
        found: list,
      );
      expect(say.overlaps(list), isFalse, reason: '$say');
      expect(say.overlaps(box), isFalse);
      expect(say.overlaps(pet), isFalse);
    },
  );

  test('what can be pressed stays free, but his words do not go far', () {
    // "Is it paid?": three choices, four ways to pay, and the button under them.
    const button = Rect.fromLTWH(16, 694, 328, 52);
    const choices = [
      Rect.fromLTWH(20, 502, 101, 68),
      Rect.fromLTWH(129, 502, 101, 68),
      Rect.fromLTWH(239, 502, 101, 68),
      Rect.fromLTWH(20, 584, 66, 44),
      Rect.fromLTWH(94, 584, 54, 44),
      Rect.fromLTWH(157, 584, 64, 44),
      Rect.fromLTWH(229, 584, 64, 44),
    ];
    final pet = petAt(seatFor(button, phone, small).at, small, facing: 1);
    Rect said(Rect target, Rect pet, List<Rect> others, {bool over = false}) =>
        placeSay(
          target: target,
          say: const Size(300, 78),
          pet: pet,
          room: phone,
          over: over,
          others: others,
        ).box;
    final free = said(button, pet, choices);
    expect(choices.any(free.overlaps), isFalse, reason: '$free');
    expect(said(button, pet, const []).overlaps(choices[1]), isTrue);

    // A form: he shows one box, and the next ones are not needed yet.
    const box = Rect.fromLTWH(24, 230, 142, 52);
    const form = [
      Rect.fromLTWH(16, 70, 328, 58),
      Rect.fromLTWH(96, 166, 232, 48),
      Rect.fromLTWH(186, 230, 142, 48),
      Rect.fromLTWH(30, 296, 298, 48),
      Rect.fromLTWH(30, 362, 298, 48),
    ];
    final near = said(
      box,
      petAt(seatFor(box, phone, small).at, small, facing: 1),
      form,
      over: true,
    );
    expect(near.top - box.bottom, lessThan(40), reason: '$near');

    // A button in the corner of a computer's page, and a full table under it.
    const corner = Rect.fromLTWH(1180, 22, 160, 44);
    final row = placeSay(
      target: corner,
      say: const Size(300, 78),
      pet: petAt(seatFor(corner, desk, large).at, large, facing: -1),
      room: desk,
      others: [
        for (var i = 0; i < 12; i++) Rect.fromLTWH(230, 80 + i * 56, 1110, 50),
      ],
    ).box;
    expect(row.right, greaterThan(1100), reason: '$row');
    expect(row.top, lessThan(260), reason: '$row');
  });

  test(
    'a list as long as the page: he and his words do not hide each other',
    () {
      // Under a low bar he has no room on its edge, and stands at the bottom.
      for (final top in const [110.0, 84.0, 56.0]) {
        final list = Rect.fromLTRB(0, top, 360, 760);
        final pet = petAt(seatFor(list, phone, small).at, small, facing: 1);
        for (final say in const [
          Size(300, 72),
          Size(300, 96),
          Size(300, 150),
        ]) {
          final (:box, tail: _, above: _) = placeSay(
            target: list,
            say: say,
            pet: pet,
            room: phone,
          );
          expect(box.overlaps(pet), isFalse, reason: '$box over $pet, $top');
          expect(box.bottom, lessThanOrEqualTo(760));
        }
      }
    },
  );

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
    for (final (size, tall) in [
      (const Size(360, 330), small),
      (const Size(360, 640), small),
      (const Size(390, 844), small),
      (const Size(1366, 768), large),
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
