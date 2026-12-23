/// Which pictures are worth paying to have read.
///
/// A minute of video is 1,800 frames, most of them smeared or the same shelf
/// again. Every picture sent costs money and time, so blurred, dark and
/// repeated ones are left out here, on the device, from tiny thumbnails.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// A small picture as raw pixels, four bytes each (red, green, blue, alpha).
class Thumb {
  const Thumb(this.pixels, this.width, this.height);

  final Uint8List pixels;
  final int width;
  final int height;

  bool get isValid =>
      width > 8 && height > 8 && pixels.length >= width * height * 4;
}

/// What a thumbnail says about the picture it came from.
class FrameLook {
  const FrameLook({
    required this.sharpness,
    required this.light,
    required this.print,
  });

  /// Fine detail relative to contrast. Only means something beside others from
  /// the same camera.
  final double sharpness;

  /// Average brightness, 0 to 1.
  final double light;

  /// 64 bits of which way brightness falls across the picture. Two pictures of
  /// the same thing agree on nearly all of them.
  final Uint8List print;

  static FrameLook? of(Thumb thumb) {
    if (!thumb.isValid) return null;
    final (w, h) = (thumb.width, thumb.height);
    final grey = Float64List(w * h);
    var sum = 0.0;
    for (var i = 0; i < grey.length; i++) {
      final at = i * 4;
      final value =
          0.299 * thumb.pixels[at] +
          0.587 * thumb.pixels[at + 1] +
          0.114 * thumb.pixels[at + 2];
      grey[i] = value;
      sum += value;
    }
    final mean = sum / grey.length;
    var spread = 0.0;
    for (final value in grey) {
      spread += (value - mean) * (value - mean);
    }
    spread /= grey.length;

    // How strongly each point differs from its neighbours. Motion smears that
    // away long before the picture as a whole loses contrast.
    var edges = 0.0;
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final at = y * w + x;
        final step =
            4 * grey[at] -
            grey[at - 1] -
            grey[at + 1] -
            grey[at - w] -
            grey[at + w];
        edges += step * step;
      }
    }
    edges /= (w - 2) * (h - 2);

    return FrameLook(
      sharpness: edges / (spread + 25),
      light: mean / 255,
      print: _print(grey, w, h),
    );
  }

  /// Compares neighbouring cells of a 9 by 8 grid.
  static Uint8List _print(Float64List grey, int w, int h) {
    final cells = List.filled(72, 0.0);
    for (var row = 0; row < 8; row++) {
      final top = row * h ~/ 8, bottom = math.max(top + 1, (row + 1) * h ~/ 8);
      for (var col = 0; col < 9; col++) {
        final left = col * w ~/ 9;
        final right = math.max(left + 1, (col + 1) * w ~/ 9);
        var total = 0.0;
        for (var y = top; y < bottom; y++) {
          for (var x = left; x < right; x++) {
            total += grey[y * w + x];
          }
        }
        cells[row * 9 + col] = total / ((bottom - top) * (right - left));
      }
    }
    final bits = Uint8List(64);
    for (var row = 0; row < 8; row++) {
      for (var col = 0; col < 8; col++) {
        bits[row * 8 + col] = cells[row * 9 + col] < cells[row * 9 + col + 1]
            ? 1
            : 0;
      }
    }
    return bits;
  }

  /// How many of the 64 bits differ.
  int differenceFrom(FrameLook other) {
    var differing = 0;
    for (var i = 0; i < 64; i++) {
      if (print[i] != other.print[i]) differing++;
    }
    return differing;
  }
}

/// Darker than this and nothing on a pack can be read.
const double kTooDark = 0.13;

/// Fewer differing bits than this and it is the same view again.
const int kSameView = 9;

/// The frames of one stretch of video to read, as positions in [looks], in the
/// order they were filmed.
///
/// [already] are views sent from earlier in the video. When everything here is
/// a repeat of those, the sharpest frame is still kept if [keepOne] is set:
/// words spoken over it need something to be about.
List<int> pickFrames(
  List<FrameLook?> looks, {
  int most = 4,
  List<FrameLook> already = const [],
  bool keepOne = false,
}) {
  final usable = [
    for (var i = 0; i < looks.length; i++)
      if (looks[i] != null && looks[i]!.light >= kTooDark) i,
  ];
  if (usable.isEmpty) return const [];
  usable.sort((a, b) => looks[b]!.sharpness.compareTo(looks[a]!.sharpness));

  // Against a good frame rather than the best, which may be a one-off.
  final good = looks[usable[usable.length ~/ 4]]!.sharpness;
  final picked = <int>[];
  for (final i in usable) {
    if (picked.length >= most) break;
    final look = looks[i]!;
    if (look.sharpness < good * 0.4) break;
    final repeat = [
      ...already,
      for (final p in picked) looks[p]!,
    ].any((other) => look.differenceFrom(other) < kSameView);
    if (!repeat) picked.add(i);
  }
  if (picked.isEmpty && keepOne) picked.add(usable.first);
  return picked..sort();
}
