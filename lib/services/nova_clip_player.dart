import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Plays a clip in Nova's voice with the player of the phone.
abstract class NovaClipPlayer {
  /// Starts [clip]. [onDone] is called once, however it ends by itself, and
  /// [onAt] with the milliseconds heard so far.
  Future<void> play(
    Uint8List clip, {
    required VoidCallback onDone,
    required ValueChanged<int> onAt,
  });

  Future<void> stop();
}

class AudioClipPlayer implements NovaClipPlayer {
  AudioPlayer? _player;
  final List<StreamSubscription<void>> _watching = [];

  /// Goes up with every clip and every stop, so that a clip that is still being
  /// loaded when it is stopped does not begin after all.
  int _turn = 0;

  /// The media volume, as for a video. Whether other sounds make room for her is
  /// settled in `VoiceFocus`, for a whole line and not for each clip of it: left
  /// to this player, the shop's music would stop for good.
  static final _manners = AudioContext(
    android: const AudioContextAndroid(
      contentType: AndroidContentType.speech,
      audioFocus: AndroidAudioFocus.none,
    ),
  );

  @override
  Future<void> play(
    Uint8List clip, {
    required VoidCallback onDone,
    required ValueChanged<int> onAt,
  }) async {
    final turn = ++_turn;
    _forget();
    var player = _player;
    if (player == null) {
      player = _player = AudioPlayer();
      await player.setAudioContext(_manners);
      if (turn != _turn) return;
    }
    void over() {
      _forget();
      onDone();
    }

    _watching
      ..add(
        player.onPositionChanged.listen(
          (at) => onAt(at.inMilliseconds),
          onError: (_) {},
        ),
      )
      // Broken off half way: that is an end, too.
      ..add(
        player.onPlayerComplete.listen((_) => over(), onError: (_) => over()),
      );
    await player.setVolume(1);
    if (turn != _turn) return;
    await player.play(
      BytesSource(
        clip,
        mimeType: clip.first == 0xFF ? 'audio/mpeg' : 'audio/wav',
      ),
    );
  }

  void _forget() {
    for (final watch in _watching) {
      unawaited(watch.cancel());
    }
    _watching.clear();
  }

  @override
  Future<void> stop() async {
    _turn++;
    _forget();
    final player = _player;
    if (player == null) return;
    // Cut off in the middle of a word it would crack.
    for (final volume in const [0.4, 0.1]) {
      await player.setVolume(volume);
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    await player.stop();
  }
}
