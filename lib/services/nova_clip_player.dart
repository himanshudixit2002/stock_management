import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Plays a line Nova's natural voice has recorded.
abstract class NovaClipPlayer {
  /// Starts [mp3]. [onDone] is called once, however it ends by itself.
  Future<void> play(
    Uint8List mp3, {
    required VoidCallback onDone,
    required ValueChanged<double> onProgress,
  });

  Future<void> stop();
}

class AudioClipPlayer implements NovaClipPlayer {
  AudioPlayer? _player;
  final List<StreamSubscription<void>> _watching = [];

  @override
  Future<void> play(
    Uint8List mp3, {
    required VoidCallback onDone,
    required ValueChanged<double> onProgress,
  }) async {
    await stop();
    final player = _player ??= AudioPlayer();
    var length = Duration.zero;
    _watching
      ..add(player.onDurationChanged.listen((d) => length = d, onError: (_) {}))
      ..add(
        player.onPositionChanged.listen((at) {
          if (length > Duration.zero) {
            onProgress(at.inMilliseconds / length.inMilliseconds);
          }
        }, onError: (_) {}),
      )
      ..add(
        player.onPlayerComplete.listen(
          (_) {
            _forget();
            onDone();
          },
          // Broken off half way: that is an end, too.
          onError: (_) {
            _forget();
            onDone();
          },
        ),
      );
    await player.play(BytesSource(mp3, mimeType: 'audio/mpeg'));
  }

  void _forget() {
    for (final watch in _watching) {
      unawaited(watch.cancel());
    }
    _watching.clear();
  }

  @override
  Future<void> stop() async {
    _forget();
    await _player?.stop();
  }
}
