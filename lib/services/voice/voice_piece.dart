import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

/// Why Nova says nothing.
enum VoiceQuiet implements Exception {
  /// Nothing came back: no internet, or a very slow one.
  offline,

  /// What Google gives away every month is used up.
  resting,

  /// Somebody is on the phone.
  call,

  /// The phone was locked, or another app in front.
  away,

  /// Turned off on the server, or no words in the line.
  off,
  trouble;

  static VoiceQuiet of(Object? why) => switch (why) {
    'resting' => resting,
    'off' || 'nothing' => off,
    _ => trouble,
  };

  /// For somebody who pressed "Listen" and hears nothing.
  String get words => switch (this) {
    offline => 'I cannot speak without internet. You can read it here.',
    resting => 'My voice is resting until the 1st. You can read it here.',
    call => 'You are on a call, so I stay quiet.',
    away => 'You were away, so I stayed quiet. You can read it here.',
    off || trouble => 'I cannot speak right now. You can read it here.',
  };
}

/// A part of a line in Nova's voice, ready to play. The server cuts a line where
/// she takes a breath, and sends each part as soon as it is made (`/api/voice`).
class VoicePiece {
  const VoicePiece({
    required this.sound,
    required this.ms,
    this.ends = const [],
    this.shape = '',
  });

  factory VoicePiece.fromJson(Map<String, dynamic> json) => VoicePiece(
    sound: base64Decode(json['sound'] as String),
    ms: (json['ms'] as num).toInt(),
    ends: [
      for (final end in json['ends'] as List? ?? const []) (end as num).toInt(),
    ],
    shape: json['shape'] as String? ?? '',
  );

  /// An MP3, or a WAV from a server on somebody's desk.
  final Uint8List sound;
  final int ms;

  /// When each of its words is over, in milliseconds.
  final List<int> ends;

  /// How loud she is, a digit for every [shapeMs].
  final String shape;

  static const shapeMs = 40;

  bool get isMp3 => sound.isNotEmpty && sound.first == 0xFF;

  /// The same with [more] words that are over when it is.
  VoicePiece endingWith(int more) => VoicePiece(
    sound: sound,
    ms: ms,
    ends: [...ends, for (var n = 0; n < more; n++) ms],
    shape: shape,
  );

  /// How many of its words are over after [ms].
  int wordsBy(int ms) => ends.where((end) => end <= ms).length;

  /// How wide her mouth is open after [ms], 0 to 1.
  double levelAt(int ms) {
    final at = ms ~/ shapeMs;
    if (at < 0 || at >= shape.length) return 0;
    return (shape.codeUnitAt(at) - 0x30).clamp(0, 9) / 9;
  }

  Map<String, dynamic> toJson() => {
    'sound': base64Encode(sound),
    'ms': ms,
    'ends': ends,
    'shape': shape,
  };
}

/// One line in her voice, also while it is still on its way.
class VoiceTake {
  final List<VoicePiece> pieces = [];
  bool _over = false;
  VoiceQuiet? _quiet;
  Completer<void> _news = Completer();

  bool get isOver => _over;

  void add(VoicePiece piece) {
    pieces.add(piece);
    _tell();
  }

  /// That was the last piece, or with [quiet] the reason why there are no more.
  void close([VoiceQuiet? quiet]) {
    if (_over) return;
    _over = true;
    _quiet = quiet;
    _tell();
  }

  void _tell() {
    final news = _news;
    _news = Completer();
    news.complete();
  }

  /// The pieces as they come. Ends with a [VoiceQuiet] when some are missing.
  Stream<VoicePiece> read() async* {
    var at = 0;
    while (true) {
      while (at < pieces.length) {
        yield pieces[at++];
      }
      if (_over) {
        if (_quiet case final quiet?) throw quiet;
        return;
      }
      await _news.future;
    }
  }
}
