import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'frame_picker.dart';

/// A video on this device, opened to take pictures and sound out of.
///
/// The video itself never leaves the device. Uploading a minute of it would be
/// 60 to 100 MB on mobile data; the pictures and words in it are about one.
abstract class ShopVideo {
  Duration get length;

  /// Small pictures for choosing between moments. Null where one failed.
  Future<List<Thumb?>> thumbs(List<Duration> moments);

  /// A JPEG sharp enough to read a pack from.
  Future<Uint8List?> photo(Duration moment);

  /// What was said between two moments, or null when there is nothing to hear.
  Future<Uint8List?> sound(Duration from, Duration to);

  Future<void> dispose();
}

/// The video could not be opened, or is not one.
class ShopVideoException implements Exception {
  const ShopVideoException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Longest side of a picture that is sent. The model reads a photo at a fixed
/// amount of detail, so more pixels than this only cost upload time.
const int kPhotoSide = 1600;
const double kPhotoQuality = 0.82;
const int kThumbWidth = 96;

/// A thumbnail of a photo that is already in memory.
Future<Thumb?> thumbOfPhoto(Uint8List bytes) async {
  ui.Image? image;
  try {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: kThumbWidth,
    );
    image = (await codec.getNextFrame()).image;
    codec.dispose();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return data == null
        ? null
        : Thumb(data.buffer.asUint8List(), image.width, image.height);
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
  }
}

/// 16-bit mono WAV, or null when [samples] are silence.
Uint8List? wavOf(Float32List samples, int rate) {
  if (samples.isEmpty) return null;
  var energy = 0.0;
  for (final s in samples) {
    energy += s * s;
  }
  // Quieter than a still room: a video filmed without a word.
  if (math.sqrt(energy / samples.length) < 0.003) return null;

  final bytes = ByteData(44 + samples.length * 2);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  bytes.setUint32(4, 36 + samples.length * 2, Endian.little);
  text(8, 'WAVEfmt ');
  bytes
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  bytes.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final value = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    bytes.setInt16(44 + i * 2, value, Endian.little);
  }
  return bytes.buffer.asUint8List();
}
