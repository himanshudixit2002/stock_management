import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Short tones for scanning, so the cashier can keep their eyes on the goods.
///
/// Made in memory: two beeps are not worth an asset, or a download on the web.
class PosSounds {
  AudioPlayer? _player;
  bool _failed = false;

  void scanned() {
    unawaited(HapticFeedback.selectionClick());
    unawaited(_play(_good));
  }

  void rejected() {
    unawaited(HapticFeedback.heavyImpact());
    unawaited(_play(_bad));
  }

  /// Over the shop's music, not instead of it: by itself the player takes the
  /// sound away from every other app, and the music did not come back.
  static final _manners = AudioContext(
    android: const AudioContextAndroid(
      contentType: AndroidContentType.sonification,
      audioFocus: AndroidAudioFocus.none,
    ),
  );

  static final Uint8List _good = _tone(const [(1760, 70)]);
  static final Uint8List _bad = _tone(const [(330, 120), (0, 50), (330, 160)]);

  Future<void> _play(Uint8List wav) async {
    if (_failed) return;
    try {
      var player = _player;
      if (player == null) {
        player = _player = AudioPlayer();
        await player.setAudioContext(_manners);
      }
      await player.stop();
      await player.play(BytesSource(wav, mimeType: 'audio/wav'), volume: 0.5);
    } catch (_) {
      // No sound on this device. Scanning works the same without it.
      _failed = true;
    }
  }

  void dispose() {
    final player = _player;
    _player = null;
    if (player != null) unawaited(player.dispose().catchError((_) {}));
  }

  /// 16-bit mono WAV of (frequency, milliseconds) steps, faded at both ends so
  /// it does not click.
  static Uint8List _tone(List<(int, int)> steps) {
    const rate = 22050;
    final samples = <int>[];
    for (final (frequency, ms) in steps) {
      final count = rate * ms ~/ 1000;
      final fade = math.min(200, count ~/ 4);
      for (var i = 0; i < count; i++) {
        final edge = math.min(1.0, math.min(i, count - i) / fade);
        final wave = math.sin(2 * math.pi * frequency * i / rate);
        samples.add((wave * edge * 12000).round());
      }
    }
    final data = ByteData(44 + samples.length * 2);
    void text(int at, String value) {
      for (var i = 0; i < value.length; i++) {
        data.setUint8(at + i, value.codeUnitAt(i));
      }
    }

    text(0, 'RIFF');
    data.setUint32(4, 36 + samples.length * 2, Endian.little);
    text(8, 'WAVEfmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, rate, Endian.little);
    data.setUint32(28, rate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    text(36, 'data');
    data.setUint32(40, samples.length * 2, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      data.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return data.buffer.asUint8List();
  }
}
