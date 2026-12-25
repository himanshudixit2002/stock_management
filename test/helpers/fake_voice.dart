import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:stock_management/services/nova_voices.dart';
import 'package:stock_management/services/voice/nova_speaker.dart';
import 'package:stock_management/services/voice/voice_files.dart';
import 'package:stock_management/services/voice/voice_focus.dart';
import 'package:stock_management/services/voice/voice_lines.dart';
import 'package:stock_management/services/voice/voice_piece.dart';
import 'package:stock_management/services/voice/voice_player.dart';

/// Plays nothing and says so when told to.
class PretendPlayer implements VoicePlayer {
  final List<VoicePiece> pieces = [];
  final List<bool> breaths = [];
  int begun = 0, stopped = 0, woken = 0;
  bool closed = false;
  VoidCallback? onSound;
  void Function(int piece, int ms)? onAt;
  ValueChanged<bool>? onDone;

  @override
  void wake() => woken++;

  @override
  void begin({
    required VoidCallback onSound,
    required void Function(int piece, int ms) onAt,
    required ValueChanged<bool> onDone,
  }) {
    begun++;
    pieces.clear();
    breaths.clear();
    closed = false;
    this.onSound = onSound;
    this.onAt = onAt;
    this.onDone = onDone;
  }

  @override
  void add(VoicePiece piece, {bool breath = false}) {
    pieces.add(piece);
    breaths.add(breath);
  }

  @override
  void close() => closed = true;

  /// Set to have her fade out for as long as a test needs.
  Completer<void>? fade;

  @override
  Future<void> stop() async {
    stopped++;
    await fade?.future;
  }
}

/// Keeps nothing on the device.
class NoFiles implements VoiceFiles {
  @override
  Future<String?> read(String name) async => null;
  @override
  Future<void> write(String name, String text) async {}
  @override
  Future<void> clear() async {}
}

/// A piece as the server sends it, with a word every 200 milliseconds.
Map<String, dynamic> pieceRow(int line, int words) => {
  'line': line,
  'sound': base64Encode(Uint8List.fromList([0xFF, 0xF3, line, words])),
  'ms': words * 200,
  'ends': [for (var n = 1; n <= words; n++) n * 200],
  'shape': '9' * (words * 5),
};

int _wordsIn(String text) => text.split(' ').length;

/// A server that has every line in one piece at once, unless [rows] says
/// something else.
class PretendServer {
  final List<List<NovaSpeech>> asked = [];
  Stream<Map<String, dynamic>> Function(List<NovaSpeech> lines)? rows;

  /// Everything she was asked to say, line by line.
  List<String> get texts => [
    for (final lines in asked)
      for (final line in lines) line.text,
  ];

  Stream<Map<String, dynamic>> call(List<NovaSpeech> lines) {
    asked.add(lines);
    return rows?.call(lines) ??
        Stream.fromIterable([
          {'voice': 'Sulafat-1'},
          for (final (n, line) in lines.indexed) ...[
            pieceRow(n, _wordsIn(line.text)),
            {'line': n, 'end': true},
          ],
        ]);
  }
}

/// A phone on which nothing else makes a sound.
class QuietPhone extends VoiceFocus {
  @override
  Future<VoiceQuiet?> hold(VoidCallback onLost) async => null;
  @override
  Future<void> letGo() async {}
}

NovaSpeaker pretendSpeaker(
  PretendServer server,
  VoicePlayer player, {
  VoiceFiles? files,
  VoiceFocus? focus,
}) => NovaSpeaker(
  lines: VoiceLines(ask: server.call, files: files ?? NoFiles()),
  player: player,
  focus: focus ?? QuietPhone(),
);

/// Behaves like the plugin on Android: one object for the whole app that only
/// takes callbacks from the first `initialize`, and says it has stopped before
/// the last words are in.
class PretendMic implements SpeechToText {
  bool ready = false;
  bool active = false;
  int sessions = 0;
  int cancels = 0;
  SpeechListenOptions? options;

  /// How long the plugin's own clock lets a silence last.
  Duration? allowed;

  @override
  void changePauseFor(Duration pauseFor) {
    if (!active) throw ListenNotStartedException();
    allowed = pauseFor;
  }

  SpeechResultListener? onResult;

  @override
  SpeechStatusListener? statusListener;
  @override
  SpeechErrorListener? errorListener;

  void hear(
    String words, {
    bool isFinal = false,
    List<String> orMaybe = const [],
  }) => onResult?.call(
    SpeechRecognitionResult([
      SpeechRecognitionWords(words, null, 0.9),
      for (final other in orMaybe) SpeechRecognitionWords(other, null, 0.4),
    ], (isFinal ? ResultType.finalResult : ResultType.partial).value),
  );

  /// Says that it has stopped, and then what went wrong: an Android phone does
  /// it in this order.
  void fail(String code) {
    if (active) {
      active = false;
      statusListener?.call('notListening');
    }
    errorListener?.call(SpeechRecognitionError(code, true));
  }

  @override
  Future<bool> get hasPermission async => true;
  @override
  bool get isListening => active;

  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = Duration.zero,
    List<SpeechConfigOption>? options,
  }) async {
    if (!ready) {
      errorListener = onError;
      statusListener = onStatus;
    }
    return ready = true;
  }

  @override
  Future<List<LocaleName>> locales() async => [LocaleName('en_IN', 'English')];

  @override
  Future<void> stop() async {
    active = false;
    statusListener?.call('notListening');
  }

  @override
  Future<void> cancel() async {
    active = false;
    cancels++;
    statusListener?.call('notListening');
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #listen) {
      // What every platform does: one session at a time.
      if (active) throw ListenNotStartedException();
      active = true;
      sessions++;
      onResult = call.namedArguments[#onResult] as SpeechResultListener?;
      options = call.namedArguments[#listenOptions] as SpeechListenOptions?;
      return Future<dynamic>.value();
    }
    return super.noSuchMethod(call);
  }
}
