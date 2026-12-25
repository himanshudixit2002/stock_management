import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'voice_piece.dart';
import 'voice_player.dart';

VoicePlayer newVoicePlayer() => WebVoicePlayer();

/// Puts the pieces on the browser's own clock, so that one follows the other to
/// the millisecond and it is known at any moment where she is.
class WebVoicePlayer implements VoicePlayer {
  web.AudioContext? _context;
  web.GainNode? _volume;
  final List<web.AudioBufferSourceNode> _sources = [];
  final List<double> _starts = [];
  final List<double> _ends = [];
  Future<void> _reading = Future.value();
  Timer? _watch;
  VoidCallback? _onSound;
  void Function(int piece, int ms)? _onAt;
  ValueChanged<bool>? _onDone;
  int _epoch = 0;
  int _coming = 0;
  bool _closed = false;

  /// Seconds of nothing that every MP3 begins with. The server has taken as much
  /// out of the pause between two pieces ([_between]).
  static const _packing = 0.046;
  static const _between = 0.04;

  @override
  void wake() {
    try {
      final context = _context ??= web.AudioContext();
      if (context.state != 'running') context.resume().toDart.ignore();
    } catch (e) {
      debugPrint('No sound in this browser: $e');
    }
  }

  @override
  void begin({
    required VoidCallback onSound,
    required void Function(int piece, int ms) onAt,
    required ValueChanged<bool> onDone,
  }) {
    _epoch++;
    _forget();
    _onSound = onSound;
    _onAt = onAt;
    _onDone = onDone;
    wake();
    final context = _context;
    if (context == null) return;
    _volume = context.createGain()..connect(context.destination);
  }

  @override
  void add(VoicePiece piece, {bool breath = false}) {
    final epoch = _epoch;
    _coming++;
    // One after the other: a short piece is read sooner than the long one before.
    _reading = _reading.then((_) => _place(piece, epoch, breath));
  }

  Future<void> _place(VoicePiece piece, int epoch, bool breath) async {
    final context = _context, volume = _volume;
    if (epoch != _epoch) return;
    if (context == null || volume == null) return _done(false);
    try {
      // Reading empties what it is given, and the piece may be wanted again.
      final copy = Uint8List.fromList(piece.sound).buffer.toJS;
      final sound = await context.decodeAudioData(copy).toDart;
      if (epoch != _epoch) return;
      final pause = breath
          ? VoicePlayer.breath.inMilliseconds / 1000
          : _between;
      final at = math.max(
        _ends.isEmpty ? 0.0 : _ends.last + pause,
        context.currentTime + 0.02,
      );
      final skip = piece.isMp3 ? _packing : 0.0;
      final long = math.min(piece.ms / 1000, sound.duration - skip);
      _sources.add(
        context.createBufferSource()
          ..buffer = sound
          ..connect(volume)
          ..start(at, skip, long),
      );
      _starts.add(at);
      _ends.add(at + long);
      _coming--;
      _watch ??= Timer.periodic(
        const Duration(milliseconds: 40),
        (_) => _look(),
      );
    } catch (e) {
      debugPrint('Nova could not be played: $e');
      if (epoch == _epoch) _done(false);
    }
  }

  /// What is heard is a little behind what is played: with Bluetooth, a lot.
  double _now(web.AudioContext context) {
    final late = (context as JSObject).getProperty<JSNumber?>(
      'outputLatency'.toJS,
    );
    return context.currentTime - (late?.toDartDouble ?? 0);
  }

  int _waited = 0;

  void _look() {
    final context = _context;
    if (context == null || _starts.isEmpty) return;
    if (context.state != 'running') {
      // Nobody has touched the page yet, so the browser keeps quiet.
      if (++_waited > 40) _done(false);
      return;
    }
    final now = _now(context);
    if (now < _starts.first) return;
    _onSound?.call();
    _onSound = null;
    final at = math.max(0, _starts.lastIndexWhere((start) => start <= now));
    _onAt?.call(at, ((now - _starts[at]) * 1000).round());
    if (_closed && _coming == 0 && now >= _ends.last) _done(true);
  }

  @override
  void close() {
    _closed = true;
    if (_coming == 0 && _starts.isEmpty) _done(true);
  }

  void _done(bool well) {
    _watch?.cancel();
    _watch = null;
    final done = _onDone;
    _onDone = null;
    if (!well) unawaited(stop());
    done?.call(well);
  }

  void _forget() {
    _watch?.cancel();
    _watch = null;
    _sources.clear();
    _starts.clear();
    _ends.clear();
    _coming = _waited = 0;
    _closed = false;
    _onSound = null;
    _onAt = null;
    _onDone = null;
  }

  @override
  Future<void> stop() async {
    _epoch++;
    final context = _context, volume = _volume, sources = [..._sources];
    _forget();
    _volume = null;
    if (context == null || volume == null || sources.isEmpty) return;
    final now = context.currentTime;
    volume.gain
      ..setValueAtTime(volume.gain.value, now)
      ..linearRampToValueAtTime(0, now + 0.05);
    for (final source in sources) {
      source.stop(now + 0.06);
    }
    await Future<void>.delayed(const Duration(milliseconds: 60));
    volume.disconnect();
  }
}
