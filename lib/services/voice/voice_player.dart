import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../nova_clip_player.dart';
import 'voice_piece.dart';

export 'voice_player_device.dart'
    if (dart.library.js_interop) 'voice_player_web.dart';

/// Plays the pieces of what Nova says one after the other, without a seam.
abstract class VoicePlayer {
  /// Called inside a tap. Safari lets no sound out that a tap did not ask for.
  void wake();

  /// Something new is said. [onSound] comes with the first sound, [onAt] tells
  /// which piece is heard and how far into it, and [onDone] comes once, after the
  /// last piece or, with false, when this device will not play it. No sound comes
  /// after it.
  void begin({
    required VoidCallback onSound,
    required void Function(int piece, int ms) onAt,
    required ValueChanged<bool> onDone,
  });

  /// With [breath] a new line begins, and a moment passes before it.
  void add(VoicePiece piece, {bool breath = false});

  static const breath = Duration(milliseconds: 260);

  /// That was the last one.
  void close();

  /// Fades out within a tenth of a second.
  Future<void> stop();
}

/// Plays clip after clip with the player of the phone.
///
/// The first piece starts at once. By the time it has been said the rest is here
/// nearly always, and is played as one clip.
class ClipVoicePlayer implements VoicePlayer {
  ClipVoicePlayer([NovaClipPlayer? clips])
    : _clips = clips ?? AudioClipPlayer();

  final NovaClipPlayer _clips;
  final List<(VoicePiece, bool)> _waiting = [];
  VoidCallback? _onSound;
  void Function(int piece, int ms)? _onAt;
  ValueChanged<bool>? _onDone;
  int _epoch = 0;
  int _played = 0;
  bool _busy = false;
  bool _closed = false;

  /// The phone has one player for her, and it takes a moment to fade out. A line
  /// begun meanwhile would be stopped with the old one, and never end.
  Future<void> _fading = Future.value();

  @override
  void wake() {}

  @override
  void begin({
    required VoidCallback onSound,
    required void Function(int piece, int ms) onAt,
    required ValueChanged<bool> onDone,
  }) {
    _epoch++;
    _waiting.clear();
    _played = 0;
    _busy = _closed = false;
    _onSound = onSound;
    _onAt = onAt;
    _onDone = onDone;
  }

  @override
  void add(VoicePiece piece, {bool breath = false}) {
    _waiting.add((piece, breath && _played + _waiting.length > 0));
    unawaited(_goOn());
  }

  @override
  void close() {
    _closed = true;
    unawaited(_goOn());
  }

  Future<void> _goOn() async {
    if (_busy) return;
    if (_waiting.isEmpty) {
      if (_closed) _done(true);
      return;
    }
    _busy = true;
    final epoch = _epoch, first = _played;
    final now = [_waiting.first.$1];
    // MP3s can be put behind each other as they are, other sounds cannot.
    for (final (piece, breath) in _waiting.skip(1)) {
      if (breath || !piece.isMp3 || !now.first.isMp3) break;
      now.add(piece);
    }
    final waits = _waiting.first.$2;
    _waiting.removeRange(0, now.length);
    _played += now.length;
    try {
      await _fading;
      if (waits) await Future<void>.delayed(VoicePlayer.breath);
      if (epoch != _epoch) return;
      await _clips
          .play(
            _together(now),
            onDone: () {
              if (epoch != _epoch) return;
              _busy = false;
              unawaited(_goOn());
            },
            onAt: (ms) {
              if (epoch != _epoch) return;
              final (piece, into) = _where(now, ms);
              _onAt?.call(first + piece, into);
            },
          )
          // A phone that never answers must not leave her speaking for ever.
          .timeout(const Duration(seconds: 3));
      if (epoch == _epoch && first == 0) _onSound?.call();
    } catch (e) {
      debugPrint('Nova could not be played: $e');
      if (epoch == _epoch) _done(false);
    }
  }

  void _done(bool well) {
    final done = _onDone;
    _onDone = null;
    // The phone may only be slow, and begin when nobody expects her any more.
    if (!well) unawaited(stop());
    done?.call(well);
  }

  static Uint8List _together(List<VoicePiece> pieces) {
    if (pieces.length == 1) return pieces.single.sound;
    final all = BytesBuilder(copy: false);
    for (final piece in pieces) {
      all.add(piece.sound);
    }
    return all.takeBytes();
  }

  /// Which of [pieces] is heard [ms] into the clip they were put together to.
  static (int, int) _where(List<VoicePiece> pieces, int ms) {
    var start = 0;
    for (var n = 0; n < pieces.length; n++) {
      // At 64 kbit/s eight bytes last a millisecond. A piece on its own is as
      // long as it says.
      final long = pieces.length == 1
          ? pieces[n].ms
          : pieces[n].sound.length ~/ 8;
      if (ms < start + long || n == pieces.length - 1) return (n, ms - start);
      start += long;
    }
    return (0, 0);
  }

  @override
  Future<void> stop() {
    _epoch++;
    _waiting.clear();
    _onDone = null;
    if (_busy) {
      _busy = false;
      _fading = _fadeOut();
    }
    return _fading;
  }

  Future<void> _fadeOut() async {
    try {
      await _clips.stop().timeout(const Duration(seconds: 1));
    } catch (_) {
      // It was over already.
    }
  }
}
