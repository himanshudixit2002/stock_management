import 'dart:async';

import 'package:flutter/foundation.dart';

import '../nova_voices.dart';
import '../rag_api_service.dart';
import 'voice_focus.dart';
import 'voice_lines.dart';
import 'voice_piece.dart';
import 'voice_player.dart';

/// Nova's voice: one for the whole app, whichever page she speaks on.
///
/// Every page used to have a speaker of its own, and behind each of them stood
/// the voice of the phone. Whenever a clip was late, a line long or a page did
/// not ask for one, somebody else went on speaking. Now there is this one, and
/// **where she cannot be heard nobody is**: the words are on the screen, and
/// [quiet] says why.
///
/// So that this is seldom, she begins with the first piece of a line while the
/// rest is still being made ([VoiceLines]), and is let take her time where the
/// server has to be woken first.
class NovaSpeaker extends ChangeNotifier {
  NovaSpeaker({VoiceLines? lines, VoicePlayer? player, VoiceFocus? focus})
    : _lines = lines ?? VoiceLines(ask: RagApiService.voice),
      _player = player ?? newVoicePlayer(),
      _focus = focus ?? VoiceFocus();

  static NovaSpeaker? _shared;

  /// The one everybody uses.
  static NovaSpeaker get shared => _shared ??= NovaSpeaker();

  @visibleForTesting
  static set shared(NovaSpeaker speaker) => _shared = speaker;

  final VoiceLines _lines;
  final VoicePlayer _player;
  final VoiceFocus _focus;

  /// How long she may be on her way. A server that slept needs up to 11 seconds.
  static const _patience = Duration(seconds: 14);
  Timer? _late;

  /// People read a little ahead of what they hear. Words that light up exactly
  /// with the sound feel late.
  static const _ahead = 300;

  /// Goes up with every line that is begun, and with every wish for one.
  int _epoch = 0;
  int _turn = 0;
  Object? _by;
  String? _id;
  bool _speaking = false;
  bool _audible = false;
  bool _bridging = false;
  VoiceQuiet? _quiet;
  Completer<void>? _over;

  /// Each piece with the number of words before it.
  final List<(VoicePiece, int)> _pieces = [];

  /// The page she speaks for.
  Object? get by => _by;
  String? get id => _id;

  /// From the moment the words are there. The sound follows, see [isAudible].
  bool get isSpeaking => _speaking;
  bool get isAudible => _audible;

  /// Why the last line was not heard to its end. Null when it was.
  VoiceQuiet? get quiet => _quiet;

  /// How much of the line she has said, 0 to 1, counted in words.
  final ValueNotifier<double> said = ValueNotifier(0);

  /// How wide her mouth is open, 0 to 1.
  final ValueNotifier<double> level = ValueNotifier(0);

  /// Called inside a tap that she will answer aloud, like the one that opens the
  /// mic. Safari lets no sound out that did not begin with one.
  void wake() => _player.wake();

  /// Has [speech] made before it is needed, so that it is heard at once.
  void getReady(Iterable<NovaSpeech> speech) {
    _lines.take([for (final one in speech) ...one.lines]);
  }

  /// Says [speech] for the page [by], instead of whatever is being said. Comes
  /// back when she has begun, or cannot.
  ///
  /// A [bridge] is the "let me look" over a long wait. What the same page says
  /// next waits for it to end, because half of it sounds like a mistake.
  Future<void> say(
    NovaSpeech speech, {
    required Object by,
    String? id,
    bool bridge = false,
  }) async {
    _player.wake();
    final turn = ++_turn;
    if (_bridging && _audible && identical(by, _by)) {
      await _over?.future.timeout(const Duration(seconds: 2), onTimeout: () {});
      if (turn != _turn) return;
    }
    final epoch = ++_epoch;
    bool gone() => epoch != _epoch;
    // From here on it is this line that is said, or hushed, also while the one
    // before it still fades out.
    final fading = _speaking ? _player.stop() : null;
    _tellOver();

    _pieces.clear();
    _by = by;
    _id = id;
    _bridging = bridge;
    _quiet = null;
    _speaking = true;
    _audible = false;
    said.value = level.value = 0;
    final over = _over = Completer<void>();
    final begun = Completer<void>();
    void start() {
      if (!begun.isCompleted) begun.complete();
    }

    unawaited(over.future.then((_) => start()));
    notifyListeners();

    if (fading != null) await fading;
    if (gone()) return;
    final why = await _focus.hold(() => unawaited(hush()));
    if (gone()) return;
    if (why != null) return _end(why);

    final lines = speech.lines;
    final words = [for (final line in lines) _wordsIn(line.text)];
    final all = _wordsIn(lines.map((line) => line.text).join(' '));
    _late = Timer(_patience, () => _giveUp(VoiceQuiet.offline));
    _player.begin(
      onSound: () {
        if (gone() || !_speaking) return;
        _late?.cancel();
        _audible = true;
        notifyListeners();
        start();
      },
      onAt: (n, ms) {
        if (gone() || n >= _pieces.length) return;
        final (piece, before) = _pieces[n];
        level.value = piece.levelAt(ms);
        if (all > 0) {
          said.value = ((before + piece.wordsBy(ms + _ahead)) / all).clamp(
            0,
            1,
          );
        }
      },
      onDone: (well) {
        if (gone()) return;
        well ? _end(_quiet) : _giveUp(VoiceQuiet.trouble);
      },
    );
    unawaited(_give(lines, words, epoch));
    await begun.future;
  }

  Future<void> _give(List<NovaSpeech> lines, List<int> words, int epoch) async {
    var before = 0;
    try {
      for (final (n, take) in _lines.take(lines).indexed) {
        var at = before;
        await for (final piece in take.read()) {
          if (epoch != _epoch) return;
          _player.add(piece, breath: at == before && n > 0);
          _pieces.add((piece, at));
          at += piece.ends.length;
        }
        before += words[n];
        // Now and then the server cannot tell when the last words are over.
        if (_pieces.lastOrNull case (
          final last,
          final first,
        ) when at < before) {
          _pieces.last = (last.endingWith(before - at), first);
        }
      }
    } on VoiceQuiet catch (why) {
      if (epoch != _epoch) return;
      // What is here already is said. Then she stops, and nobody goes on for her.
      if (_pieces.isEmpty) return _end(why);
      _quiet = why;
    }
    if (epoch == _epoch) _player.close();
  }

  /// The page is told that she cannot, so what still comes of this line is not
  /// played any more.
  void _giveUp(VoiceQuiet why) {
    _epoch++;
    unawaited(_player.stop());
    _end(why);
  }

  static int _wordsIn(String text) =>
      text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;

  void _end([VoiceQuiet? quiet]) {
    if (!_speaking) return;
    _speaking = _audible = _bridging = false;
    _quiet = quiet;
    _by = null;
    _id = null;
    level.value = 0;
    unawaited(_focus.letGo());
    _tellOver();
    notifyListeners();
  }

  /// Whoever waits for the line before this moment need not wait any longer.
  void _tellOver() {
    _late?.cancel();
    final over = _over;
    _over = null;
    if (over != null && !over.isCompleted) over.complete();
  }

  /// Be quiet now. With [by] only if she speaks for that page.
  Future<void> hush({Object? by}) async {
    if (!_speaking || by != null && !identical(by, _by)) return;
    _turn++;
    _epoch++;
    _end();
    await _player.stop();
  }

  @override
  void dispose() {
    _epoch++;
    _tellOver();
    unawaited(_player.stop());
    said.dispose();
    level.dispose();
    super.dispose();
  }
}
