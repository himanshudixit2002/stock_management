import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'nova_clip_player.dart';
import 'nova_voices.dart';
import 'rag_api_service.dart';

/// Shared voice engine for Nova across Android and Web.
///
/// Wraps `speech_to_text` (input) and `flutter_tts` (spoken output) behind one
/// [ChangeNotifier] with epoch guards so async init, release, cancellation,
/// TTS playback, and disposal can never race or leave the mic stuck open.
///
/// Both plugins are one object per app underneath, however many of these exist:
/// whoever used them last receives their events. So an instance takes the
/// callbacks each time it starts listening or speaking, rather than once when
/// it is created. Setting them only once is how the second voice session of the
/// day stopped hearing that it had ended.
class NovaVoiceService extends ChangeNotifier {
  NovaVoiceService({
    SpeechToText? speech,
    FlutterTts? tts,
    NovaClipPlayer? clips,
    Future<Uint8List?> Function(NovaSpeech speech)? clipFor,
  }) : _speech = speech,
       _tts = tts,
       _ownClips = clips,
       _clipFor = clipFor ?? RagApiService.voiceClip;

  /// Shown when a session ends with no words in it.
  static const nothingHeard = "Didn't catch that. Hold the mic and speak.";

  /// The pace of someone chatting: 1.1x each engine's normal speed. Faster
  /// than this and a voice stops sounding like a person. Every platform has its
  /// own scale (Android doubles the number it is given).
  static double get _speechRate {
    if (kIsWeb) return 1.1;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => 0.52,
      _ => 0.55,
    };
  }

  /// A shade brighter than the default, which reads as friendly.
  static const _pitch = 1.06;

  /// Silence that ends a tapped question, once something has been said.
  static const _endPause = Duration(milliseconds: 1300);

  /// The same, once what was said is a whole answer by itself.
  static const _wholeAnswerPause = Duration(milliseconds: 500);

  /// How long to wait for the recogniser's last words after letting go. With
  /// some words already in hand only the tail is missing; with none, all of a
  /// short phrase may still be on its way.
  static const _tailWait = Duration(milliseconds: 600);
  static const _firstWordsWait = Duration(milliseconds: 1300);

  static FlutterTts? _sharedSpeaker;
  static FlutterTts? _configuredSpeaker;
  static NovaClipPlayer? _sharedClips;

  /// The device's Indian voices by language, best first. One that fails to
  /// speak (a network voice with no network) is dropped for the next.
  static final Map<String, List<Map<String, String>>> _voices = {};
  static String? _voiceInUse;

  /// The recogniser is one per device, whichever screen is using it, and it
  /// refuses a second session while one is running.
  static bool _engineOn = false;
  static Completer<void>? _engineOff;

  /// The recognisers this device has, looked up once per app run.
  static Set<String>? _locales;

  SpeechToText? _speech;
  FlutterTts? _tts;
  final NovaClipPlayer? _ownClips;
  final Future<Uint8List?> Function(NovaSpeech speech) _clipFor;
  bool _playingClip = false;

  /// How long a clip may take to start, and how many in a row have not. After
  /// two there is no point paying for a third.
  static const _clipStart = Duration(milliseconds: 1500);
  int _clipsRefused = 0;
  Duration? _pauseNow;
  Duration? _pauseWhenOpen;

  /// Says when a reply is complete as it stands, like "haan" to an offer, so
  /// nobody waits to be sure there is no more. Never set while a yes would
  /// change stock: "haan... lekin 20" has to be heard to the end.
  bool Function(String words)? wholeAnswer;
  List<String> _alternatives = const [];

  bool _speechReady = false;
  bool _disposed = false;
  Future<bool>? _readying;

  /// Incremented on every listen/cancel/dispose, and once a stop has finished,
  /// to invalidate stale awaits.
  int _listenEpoch = 0;

  /// Incremented on every speak/stop/listen/dispose to prevent TTS overlap.
  int _speakEpoch = 0;

  bool _isListening = false;
  bool _isPreparing = false;
  bool _isAskingPermission = false;
  bool _isSpeaking = false;
  bool _isAudible = false;
  Timer? _audibleTimer;
  double _soundLevel = 0;
  String _partialText = '';
  String _finalText = '';
  String? _error;
  String? _speakingMessageId;

  bool _sawFinalCallback = false;
  VoidCallback? _onFinalCallback;

  /// Keep listening through pauses until told to stop.
  bool _hold = false;

  /// What earlier recogniser sessions of the same hold heard.
  String _committed = '';

  /// A recogniser session was started and has not been wound up.
  bool _sessionOpen = false;

  /// That session has delivered everything it is going to.
  bool _sessionDone = true;
  bool _resuming = false;
  int _quickEnds = 0;
  DateTime _sessionStartedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _resumeTimer;
  Completer<void>? _lastWords;
  Future<String>? _stopping;

  /// Completes when the engine has gone quiet after an utterance.
  Completer<void>? _utterance;
  Timer? _utteranceGuard;

  bool get isListening => _isListening;

  /// The mic was asked for and is not open yet.
  bool get isPreparing => _isPreparing;

  /// The system's permission prompt is up. It takes the finger off the button.
  bool get isAskingPermission => _isAskingPermission;
  bool get isSpeaking => _isSpeaking;

  /// Whether the voice can be heard yet. [isSpeaking] starts with the text; the
  /// sound follows once the engine, or the recording, is ready.
  bool get isAudible => _isAudible;
  bool get isAvailable => _speechReady;
  double get soundLevel => _soundLevel;
  String get partialText => _partialText;
  String get finalText => _finalText;
  String get liveTranscript =>
      _partialText.isNotEmpty ? _partialText : _finalText;
  String? get error => _error;

  /// What else the recogniser thought was said, best first. Nova knows what
  /// the shop sells, so she is the better judge of which it was.
  List<String> get alternatives => _alternatives;

  String? get activeLocaleId {
    final wanted = NovaEar.current.locale;
    // A browser takes any language but only ever lists its own, and spells
    // them "hi-IN".
    if (kIsWeb) return wanted.replaceAll('_', '-');
    final known = _locales;
    if (known == null || known.isEmpty) return wanted;
    for (final id in [wanted, 'en_IN', 'hi_IN']) {
      for (final have in known) {
        if (have.replaceAll('-', '_').toLowerCase() == id.toLowerCase()) {
          return have;
        }
      }
    }
    // The list is what works offline; online ones are often missing from it.
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? wanted
        : null;
  }

  String? get speakingMessageId => _speakingMessageId;

  /// How far through the current utterance the voice is, 0 to 1. Stays at 0
  /// on engines that do not report it.
  final ValueNotifier<double> spokenFraction = ValueNotifier(0);

  SpeechToText get _stt => _speech ??= SpeechToText();
  FlutterTts get _speaker => _tts ??= (_sharedSpeaker ??= FlutterTts());
  NovaClipPlayer get _clips =>
      _ownClips ?? (_sharedClips ??= AudioClipPlayer());

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Gets both engines ready ahead of time, without prompting for anything, so
  /// the first words of the first hold are not spent on set-up.
  Future<void> prepare() async {
    unawaited(NovaEar.load());
    unawaited(_ensureTtsReady());
    try {
      if (!_speechReady && await _stt.hasPermission) await ensureSpeechReady();
    } catch (e) {
      debugPrint('NovaVoiceService: prepare skipped: $e');
    }
  }

  /// Initializes speech recognition once.
  Future<bool> ensureSpeechReady() {
    if (_disposed) return Future.value(false);
    if (_speechReady) return Future.value(true);
    return _readying ??= _readySpeech().whenComplete(() => _readying = null);
  }

  Future<bool> _readySpeech() async {
    try {
      _isAskingPermission = !await _stt.hasPermission;
      if (_disposed) return false;
      final ok = await _stt.initialize(
        onStatus: _handleStatus,
        onError: _handleError,
      );
      _isAskingPermission = false;
      if (_disposed) return false;
      _speechReady = ok;
      if (!ok) {
        _error =
            'Microphone or speech recognition is unavailable on this device.';
        _notify();
        return false;
      }
      // Neither of these is worth making someone wait for the mic: one is a
      // preference, and some recognisers never answer the other.
      await NovaEar.load().timeout(
        const Duration(milliseconds: 200),
        onTimeout: () {},
      );
      _locales ??= await _findLocales().timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => const {},
      );
      if (_disposed) return false;
      _error = null;
      _notify();
      return true;
    } catch (e) {
      debugPrint('NovaVoiceService: speech init failed: $e');
      _isAskingPermission = false;
      _speechReady = false;
      _error = 'Could not start speech recognition. Check mic permissions.';
      _notify();
      return false;
    }
  }

  Future<Set<String>> _findLocales() async {
    try {
      return {for (final l in await _stt.locales()) l.localeId};
    } catch (_) {
      return const {};
    }
  }

  Future<bool> _ensureTtsReady() async {
    if (_disposed) return false;
    final tts = _speaker;
    if (identical(_configuredSpeaker, tts)) return true;
    try {
      await tts.awaitSpeakCompletion(false);
      await tts.setSpeechRate(_speechRate);
      await tts.setPitch(_pitch);
      _voiceInUse = null;
      final found = await tts.getVoices;
      if (found is List) {
        for (final lang in const ['hi-IN', 'en-IN']) {
          _voices[lang] = indianVoices(found, lang);
        }
      }
      _configuredSpeaker = tts;
      return true;
    } catch (e) {
      debugPrint('NovaVoiceService: TTS init failed: $e');
      return false;
    }
  }

  /// Starts listening for speech. Interrupts active TTS first and checks
  /// [_listenEpoch] after every `await` so early release or disposal cannot
  /// leave the microphone open.
  ///
  /// With [hold] the mic stays open through pauses until [stopListening] or
  /// [cancelListening]. Recognisers end a session at the first pause, so the
  /// next one is started and its words are added to what was already heard.
  /// Without it, a pause ends the question and calls [onFinalResult].
  Future<bool> startListening({
    VoidCallback? onFinalResult,
    Duration listenFor = const Duration(seconds: 30),
    Duration pauseFor = const Duration(seconds: 5),
    bool hold = false,
  }) async {
    if (_carryOn(
      hold: hold,
      onFinalResult: onFinalResult,
      pauseFor: pauseFor,
    )) {
      return true;
    }
    final epoch = ++_listenEpoch;
    _releaseLastWords();
    _endSession();
    _error = null;
    _committed = '';
    _partialText = '';
    _finalText = '';
    _alternatives = const [];
    _soundLevel = 0;
    _quickEnds = 0;
    _pauseNow = null;
    _hold = hold;
    _isPreparing = true;
    _sawFinalCallback = false;
    _onFinalCallback = onFinalResult;
    _notify();
    // The answer will be wanted aloud a few seconds from now.
    unawaited(_ensureTtsReady());

    await stopSpeaking();
    if (_disposed || epoch != _listenEpoch) return false;

    final ready = await ensureSpeechReady();
    if (epoch == _listenEpoch) _isPreparing = false;
    if (!ready || _disposed || epoch != _listenEpoch) {
      if (epoch == _listenEpoch) {
        _onFinalCallback = null;
        _notify();
      }
      return false;
    }
    return _openSession(
      epoch,
      listenFor: hold ? null : listenFor,
      pauseFor: hold ? null : pauseFor,
    );
  }

  /// Takes over a mic that is already open, instead of closing it to open it
  /// again: Nova opens it for a reply, and people press and hold out of habit.
  /// A second session would be refused, and the words said meanwhile lost.
  bool _carryOn({
    required bool hold,
    VoidCallback? onFinalResult,
    required Duration pauseFor,
  }) {
    if (!_sessionOpen || _sessionDone || !_isListening || _resuming) {
      return false;
    }
    if (_disposed || _stopping != null) return false;
    _hold = hold;
    _error = null;
    _pauseNow = null;
    _sawFinalCallback = false;
    _onFinalCallback = hold ? null : onFinalResult;
    // A hold ends with the finger, not with a pause.
    _allowPause(hold ? const Duration(minutes: 5) : pauseFor);
    _notify();
    return true;
  }

  /// Sets how long a silence ends the session, now or once it has opened: a
  /// quick press is over before the mic is on.
  void _allowPause(Duration pause) {
    _pauseWhenOpen = null;
    try {
      _stt.changePauseFor(pause);
    } catch (_) {
      _pauseWhenOpen = pause;
    }
  }

  static void _engineStopped() {
    _engineOn = false;
    final waiting = _engineOff;
    _engineOff = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  /// Winds up whatever session is still running, and waits until it has.
  Future<void> _freeEngine() async {
    if (!_engineOn) return;
    final off = _engineOff ??= Completer<void>();
    try {
      await _stt.cancel();
      // A browser goes on for a moment after being told to stop.
      if (_engineOn) {
        await off.future.timeout(
          const Duration(milliseconds: 400),
          onTimeout: () {},
        );
      }
    } catch (_) {
      // Nothing was running after all.
    }
    _engineStopped();
  }

  Future<bool> _openSession(
    int epoch, {
    Duration? listenFor,
    Duration? pauseFor,
  }) async {
    if (_engineOn) await _freeEngine();
    if (_disposed || epoch != _listenEpoch) return false;
    final stt = _stt
      ..statusListener = _handleStatus
      ..errorListener = _handleError;
    try {
      _isListening = true;
      _engineOn = true;
      _sessionOpen = true;
      _sessionDone = false;
      _sessionStartedAt = DateTime.now();
      _notify();
      await stt.listen(
        onResult: (result) {
          if (epoch == _listenEpoch) _handleResult(result);
        },
        onSoundLevelChange: (level) {
          if (epoch == _listenEpoch && _isListening) _handleSoundLevel(level);
        },
        listenOptions: SpeechListenOptions(
          partialResults: true,
          // In a hold the next session starts right after an error, and the
          // plugin's own cancel would land on that one.
          cancelOnError: !_hold,
          autoPunctuation: true,
          enableHapticFeedback: false,
          listenMode: _hold ? ListenMode.dictation : ListenMode.confirmation,
          listenFor: listenFor,
          pauseFor: pauseFor,
          localeId: activeLocaleId,
        ),
      );
      if (_disposed || epoch != _listenEpoch) {
        unawaited(stt.cancel().catchError((_) {}));
        return false;
      }
      return true;
    } catch (e) {
      debugPrint('NovaVoiceService: listen failed: $e');
      _engineStopped();
      if (epoch != _listenEpoch) return false;
      _endSession();
      _onFinalCallback = null;
      _error = 'Could not access the microphone. Check app permissions.';
      _notify();
      return false;
    }
  }

  void _endSession() {
    _resumeTimer?.cancel();
    _resuming = false;
    _isListening = false;
    _isPreparing = false;
    _hold = false;
    _pauseWhenOpen = null;
    _sessionOpen = false;
    _sessionDone = true;
    _soundLevel = 0;
  }

  void _releaseLastWords() {
    final waiting = _lastWords;
    _lastWords = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  /// Carries a hold on into a new recogniser session.
  void _resumeHold({Duration after = Duration.zero}) {
    if (!_hold || _disposed || _resuming || _stopping != null) return;
    _committed = _partialText;
    // A session that dies the moment it opens will keep doing so.
    final lasted = DateTime.now().difference(_sessionStartedAt);
    _quickEnds = lasted < const Duration(milliseconds: 400)
        ? _quickEnds + 1
        : 0;
    if (_quickEnds > 3) {
      _listenEpoch++;
      _endSession();
      _error = 'Speech recognition keeps stopping. Try again in a moment.';
      _notify();
      return;
    }
    final epoch = _listenEpoch;
    _resuming = true;
    _resumeTimer?.cancel();
    _resumeTimer = Timer(after, () async {
      try {
        // Android still counts the finished session as running for a while
        // after its result, and refuses a new one until it is cancelled. In a
        // browser it has really ended, and cancelling would hit the next one.
        if (!kIsWeb) await _stt.cancel();
      } catch (_) {
        // Nothing was running.
      }
      _resuming = false;
      if (_hold && !_disposed && epoch == _listenEpoch && _stopping == null) {
        await _openSession(epoch);
      }
    });
  }

  /// Stops listening and returns everything that was heard.
  ///
  /// The last words arrive a moment after the mic closes, so this waits briefly
  /// for them: returning at once cut the end off sentences, and lost short
  /// questions altogether.
  Future<String> stopListening() =>
      _stopping ??= _stop().whenComplete(() => _stopping = null);

  Future<String> _stop() async {
    final epoch = _listenEpoch;
    final wasPreparing = _isPreparing;
    final asked = wasPreparing || _sessionOpen;
    _onFinalCallback = null;
    _isPreparing = false;
    _isListening = false;
    _soundLevel = 0;
    _notify();

    if (_sessionOpen && !_sessionDone && !_resuming) {
      final gate = _lastWords = Completer<void>();
      try {
        await _stt.stop();
      } catch (e) {
        debugPrint('NovaVoiceService: stop failed: $e');
      }
      if (!_sessionDone && !gate.isCompleted) {
        final soFar = liveTranscript.length > _committed.length;
        await gate.future.timeout(
          soFar ? _tailWait : _firstWordsWait,
          onTimeout: () {},
        );
      }
    }
    // Someone started over, or cancelled, while this was waiting.
    if (_disposed || epoch != _listenEpoch) return '';
    _listenEpoch++;
    _lastWords = null;
    _endSession();
    final captured = liveTranscript.trim();
    if (captured.isNotEmpty) {
      _finalText = captured;
      _error = null;
    } else if (asked) {
      _error ??= nothingHeard;
    }
    _notify();
    return captured;
  }

  /// Aborts listening and clears the captured transcript (slide-to-cancel).
  Future<void> cancelListening() async {
    _listenEpoch++;
    _releaseLastWords();
    _onFinalCallback = null;
    final open = _sessionOpen;
    _endSession();
    _committed = '';
    _partialText = '';
    _finalText = '';
    _error = null;
    _notify();
    if (!open || !_speechReady) return;
    try {
      await _stt.cancel();
    } catch (e) {
      debugPrint('NovaVoiceService: cancel failed: $e');
    }
  }

  /// Says an answer aloud: [speech] when the server prepared it, otherwise the
  /// short version of [rawText] (see [spokenSummary]).
  Future<void> speak(
    String rawText, {
    String? messageId,
    NovaSpeech? speech,
  }) async {
    final line = speech ?? NovaSpeech(stripMarkdownForSpeech(rawText), 'en-IN');
    if (line.text.isEmpty || _disposed || _isListening) return;
    if (speech != null) NovaEar.follow(speech.lang);

    final epoch = ++_speakEpoch;
    bool superseded() => _disposed || _isListening || epoch != _speakEpoch;

    // Marked as speaking with the text already on screen, so the two start
    // together instead of the screen going idle while the engine spins up.
    _isSpeaking = true;
    _hushed();
    _speakingMessageId = messageId;
    spokenFraction.value = 0;
    _notify();

    try {
      await _hush();
      if (superseded()) return;
      final clip = _clipsRefused < 2 ? await _clipFor(line) : null;
      if (superseded()) return;
      if (clip != null) {
        if (await _playClip(clip, line, epoch) || superseded()) return;
      }
      final ready = await _ensureTtsReady();
      if (superseded()) return;
      if (!ready) return _finishedSpeaking();
      await _useVoiceFor(line.lang);
      if (superseded()) return;
      _speaker
        ..setStartHandler(() => _heard(epoch))
        ..setProgressHandler((text, _, end, _) {
          if (epoch != _speakEpoch || _disposed || text.isEmpty) return;
          _heard(epoch);
          spokenFraction.value = (end / text.length).clamp(0.0, 1.0);
        })
        ..setCompletionHandler(_wentQuiet)
        ..setCancelHandler(_wentQuiet)
        ..setErrorHandler((msg) {
          debugPrint('NovaVoiceService: TTS error: $msg');
          if (epoch == _speakEpoch && _dropVoice(line.lang)) {
            // Say it with the next best voice rather than not at all.
            _utterance = null;
            unawaited(speak(rawText, messageId: messageId, speech: speech));
          } else {
            _wentQuiet();
          }
        });
      _utterance = Completer<void>();
      // An engine that never reports finishing must not leave Nova "speaking".
      _utteranceGuard?.cancel();
      _utteranceGuard = Timer(
        Duration(seconds: 5 + line.text.length ~/ 8),
        _wentQuiet,
      );
      // Not every engine says when it starts.
      _audibleTimer = Timer(
        const Duration(milliseconds: 700),
        () => _heard(epoch),
      );
      await _speaker.speak(line.text);
    } catch (e) {
      debugPrint('NovaVoiceService: speak failed: $e');
      if (epoch == _speakEpoch) _wentQuiet();
    }
  }

  /// Plays [clip], or returns false when it would not start.
  ///
  /// A browser may refuse sound it thinks nobody asked for, and Safari does it
  /// by never answering. Either way the device's own voice takes over.
  Future<bool> _playClip(Uint8List clip, NovaSpeech line, int epoch) async {
    _playingClip = true;
    final utterance = _utterance = Completer<void>();
    _utteranceGuard?.cancel();
    _utteranceGuard = Timer(
      Duration(seconds: 6 + line.text.length ~/ 8),
      _wentQuiet,
    );
    try {
      await _clips
          .play(
            clip,
            onDone: () {
              if (epoch == _speakEpoch) _wentQuiet();
            },
            onProgress: (fraction) {
              if (epoch != _speakEpoch || _disposed) return;
              spokenFraction.value = fraction.clamp(0.0, 1.0);
            },
          )
          .timeout(_clipStart);
      _clipsRefused = 0;
      _heard(epoch);
      return true;
    } catch (e) {
      debugPrint('NovaVoiceService: clip would not play: $e');
      _clipsRefused++;
      if (identical(_utterance, utterance)) {
        _playingClip = false;
        _utterance = null;
        _utteranceGuard?.cancel();
        unawaited(_clips.stop().catchError((_) {}));
      }
      return false;
    }
  }

  Future<void> _useVoiceFor(String lang) async {
    final voice = _voices[lang]?.firstOrNull;
    final wanted = voice?['name'] ?? lang;
    if (wanted == _voiceInUse) return;
    try {
      // The language first: some engines reset the voice along with it.
      await _speaker.setLanguage(voice?['locale'] ?? lang);
      if (voice != null) await _speaker.setVoice(voice);
      _voiceInUse = wanted;
    } catch (_) {
      // The engine's own default still speaks.
    }
  }

  /// Gives up on the voice in use for [lang]. False when there is no other.
  bool _dropVoice(String lang) {
    final list = _voices[lang];
    if (list == null || list.length < 2) return false;
    list.removeAt(0);
    _voiceInUse = null;
    return true;
  }

  void _wentQuiet() {
    _playingClip = false;
    _utteranceGuard?.cancel();
    final done = _utterance;
    _utterance = null;
    if (done != null && !done.isCompleted) done.complete();
    _finishedSpeaking();
  }

  /// The first sound of the utterance of [epoch] is out.
  void _heard(int epoch) {
    if (epoch != _speakEpoch || _disposed || !_isSpeaking || _isAudible) return;
    _audibleTimer?.cancel();
    _isAudible = true;
    _notify();
  }

  void _hushed() {
    _audibleTimer?.cancel();
    _isAudible = false;
  }

  void _finishedSpeaking() {
    if (_disposed || (!_isSpeaking && _speakingMessageId == null)) return;
    _isSpeaking = false;
    _hushed();
    _speakingMessageId = null;
    _notify();
  }

  /// Silences whatever is being said and waits for the engine to confirm it.
  ///
  /// A browser drops a new utterance that arrives while the old one is still
  /// winding down, and reports the old one's end afterwards.
  Future<void> _hush() async {
    final current = _utterance;
    if (current == null) return;
    if (_playingClip) {
      _playingClip = false;
      _utterance = null;
      try {
        await _clips.stop();
      } catch (_) {
        // Best-effort stop.
      }
      return;
    }
    _speaker
      ..setCompletionHandler(() => _settle(current))
      ..setCancelHandler(() => _settle(current))
      ..setErrorHandler((_) => _settle(current));
    try {
      await _speaker.stop();
      await current.future.timeout(
        const Duration(milliseconds: 250),
        onTimeout: () {},
      );
    } catch (_) {
      // Best-effort stop.
    }
    if (identical(_utterance, current)) _utterance = null;
  }

  void _settle(Completer<void> utterance) {
    if (!utterance.isCompleted) utterance.complete();
  }

  Future<void> stopSpeaking() async {
    _speakEpoch++;
    _utteranceGuard?.cancel();
    _finishedSpeaking();
    await _hush();
  }

  Future<void> stopAll() async {
    await cancelListening();
    await stopSpeaking();
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  void _handleResult(SpeechRecognitionResult result) {
    final words = result.recognizedWords.trim();
    if (words.isNotEmpty) {
      _partialText = _committed.isEmpty ? words : '$_committed $words';
    }
    if (!result.finalResult) {
      if (!_hold && words.isNotEmpty) _shortenPause(words);
      _notify();
      return;
    }

    _finalText = _partialText;
    _sessionDone = true;
    // Guesses at half a sentence are no use for the whole of it.
    _alternatives = _committed.isNotEmpty
        ? const []
        : [
            for (final other in result.alternates.skip(1).take(5))
              if (other.recognizedWords.trim().isNotEmpty)
                other.recognizedWords.trim(),
          ];
    if (_lastWords != null) {
      _notify();
      _releaseLastWords();
    } else if (_hold) {
      _notify();
      _resumeHold();
    } else {
      _isListening = false;
      _soundLevel = 0;
      _notify();
      _announceFinal();
    }
  }

  /// Someone thinking of what to ask gets time to start. Someone who has
  /// finished asking should not sit through the same wait.
  void _shortenPause(String words) {
    final pause = wholeAnswer?.call(words) == true
        ? _wholeAnswerPause
        : _endPause;
    if (pause == _pauseNow) return;
    _pauseNow = pause;
    try {
      _stt.changePauseFor(pause);
    } catch (_) {
      // The session ended by itself in the meantime.
    }
  }

  void _announceFinal() {
    if (_sawFinalCallback) return;
    _sawFinalCallback = true;
    final cb = _onFinalCallback;
    _onFinalCallback = null;
    cb?.call();
  }

  void _handleSoundLevel(double rawLevel) {
    // Android emits roughly [-2, 10]; iOS emits negative dB [-60, 0]; some vendor
    // engines emit [0, 100+]. Normalize smoothly into [0, 1].
    final double normalized;
    if (rawLevel < -2) {
      normalized = ((rawLevel + 50) / 50).clamp(0.0, 1.0);
    } else if (rawLevel <= 12) {
      normalized = ((rawLevel + 2) / 12).clamp(0.0, 1.0);
    } else {
      normalized = (rawLevel / 80).clamp(0.0, 1.0);
    }
    if ((normalized - _soundLevel).abs() > 0.04) {
      _soundLevel = normalized;
      _notify();
    }
  }

  void _handleStatus(String status) {
    if (status == 'listening') {
      final pause = _pauseWhenOpen;
      if (pause != null && _sessionOpen) _allowPause(pause);
      return;
    }
    if (status != 'done' && status != 'notListening') return;
    _engineStopped();
    if (_resuming || !_sessionOpen) return;
    if (_lastWords != null) {
      // A browser sends its last words and then says it stopped. Android says
      // so first, with the words still to come.
      if (kIsWeb) _releaseLastWords();
      return;
    }
    if (_hold) {
      if (kIsWeb) {
        _resumeHold();
      } else {
        // The result normally follows. If it never does, carry on without it.
        _resumeTimer?.cancel();
        _resumeTimer = Timer(const Duration(milliseconds: 1500), _resumeHold);
      }
      return;
    }
    // A browser has sent its last words by the time it says this, so there are
    // none to wait for.
    if (kIsWeb) _sessionDone = true;
    final wasListening = _isListening;
    _isListening = false;
    _soundLevel = 0;
    if (!wasListening) return;
    _notify();
    // Always announced, words or not: whoever is waiting has to be told the
    // question ended, and stopListening collects anything still on its way.
    _announceFinal();
  }

  void _handleError(SpeechRecognitionError err) {
    // The last breath of a session that was already wound up.
    if (!_sessionOpen) return;
    final code = err.errorMsg.toLowerCase();
    final silence = const {
      'error_no_match',
      'error_speech_timeout',
      'no-speech',
      'aborted',
    }.contains(code);

    if (_lastWords != null) {
      // Already letting go: keep what was heard.
      _releaseLastWords();
      return;
    }
    if (_hold && (silence || code == 'error_busy' || code == 'error_client')) {
      _resumeHold(after: const Duration(milliseconds: 150));
      return;
    }

    _listenEpoch++;
    _endSession();
    _onFinalCallback = null;
    if (code == 'aborted') {
      _error = null;
    } else if (silence) {
      _error = nothingHeard;
    } else if (code == 'error_permission' ||
        code == 'not-allowed' ||
        code == 'service-not-allowed') {
      // Allow re-initializing after the user grants permission in settings.
      _speechReady = false;
      _error =
          'Microphone permission denied. Enable it in browser or device settings.';
    } else if (code == 'audio-capture') {
      _error = 'No microphone detected on this device.';
    } else if (code.contains('network') || code == 'error_server') {
      _error = 'Speech needs the internet. Check your connection.';
    } else {
      if (code.contains('language')) _locales = const {'en_IN'};
      _error = nothingHeard;
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _listenEpoch++;
    _speakEpoch++;
    _onFinalCallback = null;
    _resumeTimer?.cancel();
    _utteranceGuard?.cancel();
    _releaseLastWords();
    final speech = _speech;
    if (speech != null) {
      // Leave them alone if another instance has taken over since.
      if (speech.statusListener == _handleStatus) speech.statusListener = null;
      if (speech.errorListener == _handleError) speech.errorListener = null;
      if (_sessionOpen) {
        unawaited(
          speech.cancel().catchError((_) {}).whenComplete(_engineStopped),
        );
      }
    }
    _audibleTimer?.cancel();
    if (_playingClip) {
      unawaited(_clips.stop().catchError((_) {}));
    } else if (_utterance != null) {
      unawaited(_tts!.stop().catchError((_) => null));
    }
    spokenFraction.dispose();
    super.dispose();
  }

  static final RegExp machineTagsPattern = RegExp(
    r'\[(?:STATS|ACTION|PENDING):.*?\]',
    dotAll: true,
  );
  static final RegExp tableRowPattern = RegExp(
    r'^\s*\|.*\|\s*$',
    multiLine: true,
  );
  static final RegExp _codeBlock = RegExp(r'```[\s\S]*?```');
  static final RegExp _inlineCode = RegExp(r'`([^`]+)`');
  static final RegExp _mdLink = RegExp(r'\[([^\]]+)\]\([^\)]+\)');
  static final RegExp _paragraphBreak = RegExp(r'\n\s*\n');
  static final RegExp _notProse = RegExp(r'^\s*(?:#{1,6}\s|\||>)');
  static final RegExp _bullet = RegExp(r'^\s*(?:[-*•]|\d+\.)\s+');
  static final RegExp _formatting = RegExp(r'[*~]+|(?<!\w)_|_(?!\w)');
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _sentenceEnd = RegExp(r'(?<=[.!?।])\s+');
  static final RegExp _rupees = RegExp(r'₹\s?(-?[\d,]+(?:\.\d+)?)');
  static final RegExp _zeroPaise = RegExp(r'(\d)\.00\b');

  /// The part of an answer worth saying out loud: its opening paragraph, at
  /// most [maxSentences] sentences and about [maxChars] characters.
  ///
  /// Answers open with the answer and put the evidence below it, so tables,
  /// headings and side notes are for the eyes. The voice stage shows this same
  /// text, which is what keeps what is heard and what is read identical.
  static String spokenSummary(
    String text, {
    int maxSentences = 3,
    int maxChars = 200,
  }) {
    final plain = text
        .replaceAll(machineTagsPattern, '')
        .replaceAll(_codeBlock, '');
    var said = '';
    for (final paragraph in plain.split(_paragraphBreak)) {
      final lines = [
        for (final line in paragraph.split('\n'))
          if (line.trim().isNotEmpty && !_notProse.hasMatch(line)) line,
      ];
      if (lines.isEmpty) continue;
      // A list is detail under the sentence that introduces it. Read from it
      // only when there is no such sentence.
      final lead = lines.takeWhile((l) => !_bullet.hasMatch(l)).toList();
      said = (lead.isNotEmpty ? lead : lines.take(2))
          .map((l) => l.replaceFirst(_bullet, '').trim())
          .map((l) => RegExp(r'[.!?:,;।]$').hasMatch(l) ? l : '$l.')
          .join(' ');
      break;
    }
    said = said
        .replaceAllMapped(_mdLink, (m) => m.group(1) ?? '')
        .replaceAllMapped(_inlineCode, (m) => m.group(1) ?? '')
        .replaceAll(_formatting, '')
        .replaceAll(_multiSpace, ' ')
        .replaceFirst(RegExp(r':$'), '.')
        .trim();
    if (said.isEmpty) {
      return tableRowPattern.hasMatch(plain)
          ? 'I put the details in a table on your screen.'
          : '';
    }

    final kept = StringBuffer();
    var count = 0;
    for (final sentence in said.split(_sentenceEnd)) {
      if (count == maxSentences) break;
      if (count > 0 && kept.length + sentence.length > maxChars) break;
      if (count > 0) kept.write(' ');
      kept.write(sentence);
      count++;
    }
    final result = kept.toString();
    if (result.length <= maxChars * 1.5) return result;
    final cut = result.substring(0, maxChars);
    final space = cut.lastIndexOf(' ');
    return '${cut.substring(0, space > 0 ? space : maxChars)}…';
  }

  /// [spokenSummary] spelled the way it is pronounced.
  static String stripMarkdownForSpeech(String text) => spokenSummary(text)
      .replaceAllMapped(_rupees, (m) => '${m.group(1)} rupees')
      .replaceAllMapped(_zeroPaise, (m) => m.group(1)!)
      .replaceAll('→', ' to ')
      .replaceAll(_multiSpace, ' ')
      .trim();
}
