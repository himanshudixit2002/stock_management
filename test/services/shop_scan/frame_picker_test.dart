import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/shop_scan/frame_picker.dart';

const _w = 96, _h = 72;

/// A shelf of packets; [seed] decides which shelf it is.
Thumb shelf(int seed, {double light = 1}) {
  final random = math.Random(seed);
  final pixels = Uint8List(_w * _h * 4);
  final packs = [
    for (var i = 0; i < 48; i++)
      [for (var c = 0; c < 3; c++) 40 + random.nextInt(215)],
  ];
  for (var y = 0; y < _h; y++) {
    for (var x = 0; x < _w; x++) {
      final pack = packs[(y ~/ 12) * 8 + x ~/ 12];
      // Printed text: fine marks on every pack.
      final ink = (x % 4 < 2 && y % 6 < 3) ? 0.45 : 1.0;
      for (var c = 0; c < 3; c++) {
        pixels[(y * _w + x) * 4 + c] = (pack[c] * ink * light).round();
      }
      pixels[(y * _w + x) * 4 + 3] = 255;
    }
  }
  return Thumb(pixels, _w, _h);
}

/// The same picture smeared sideways, as when the phone moves.
Thumb smeared(Thumb thumb, int by) {
  final out = Uint8List(thumb.pixels.length);
  for (var y = 0; y < _h; y++) {
    for (var x = 0; x < _w; x++) {
      for (var c = 0; c < 4; c++) {
        var sum = 0;
        for (var d = 0; d < by; d++) {
          sum += thumb.pixels[(y * _w + math.min<int>(_w - 1, x + d)) * 4 + c];
        }
        out[(y * _w + x) * 4 + c] = sum ~/ by;
      }
    }
  }
  return Thumb(out, _w, _h);
}

FrameLook look(Thumb thumb) => FrameLook.of(thumb)!;

void main() {
  test('a smeared picture is less sharp than a still one', () {
    final still = look(shelf(1));
    final moving = look(smeared(shelf(1), 7));
    expect(moving.sharpness, lessThan(still.sharpness * 0.5));
  });

  test('a dim picture is still sharp, just dark', () {
    final dim = look(shelf(1, light: 0.1));
    expect(dim.light, lessThan(kTooDark));
    expect(look(shelf(1, light: 0.6)).light, greaterThan(kTooDark));
  });

  test('the same shelf is the same view, another shelf is not', () {
    final one = look(shelf(1));
    expect(one.differenceFrom(look(shelf(1, light: 0.8))), lessThan(kSameView));
    expect(one.differenceFrom(look(shelf(2))), greaterThan(kSameView));
  });

  test('picks the sharp frame of each view, in filming order', () {
    final looks = [
      look(smeared(shelf(1), 9)),
      look(shelf(1)),
      look(shelf(1)),
      look(smeared(shelf(2), 9)),
      look(shelf(2)),
      null,
      look(shelf(3)),
    ];
    final picked = pickFrames(looks);
    expect(picked, hasLength(3));
    expect(picked.where((i) => i == 1 || i == 2), hasLength(1));
    expect(picked.sublist(1), [4, 6]);
  });

  test('never more than asked for', () {
    final looks = [for (var i = 0; i < 12; i++) look(shelf(i))];
    expect(pickFrames(looks, most: 4), hasLength(4));
  });

  test('a view already read is not read again', () {
    final before = [look(shelf(1))];
    expect(pickFrames([look(shelf(1))], already: before), isEmpty);
    // Unless someone was talking over it.
    expect(pickFrames([look(shelf(1))], already: before, keepOne: true), [0]);
  });

  test('nothing to pick from the dark, or from nothing', () {
    expect(pickFrames([look(shelf(1, light: 0.05))], keepOne: true), isEmpty);
    expect(pickFrames([null, null]), isEmpty);
    expect(pickFrames([]), isEmpty);
  });

  test('a thumbnail that is not one is refused', () {
    expect(FrameLook.of(Thumb(Uint8List(10), 96, 72)), isNull);
    expect(FrameLook.of(Thumb(Uint8List(0), 0, 0)), isNull);
  });
}
