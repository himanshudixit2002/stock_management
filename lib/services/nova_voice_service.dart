import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'nova_voices.dart';
import 'turn_end.dart';
import 'voice/nova_speaker.dart';
import 'voice/voice_focus.dart';
import 'voice/voice_piece.dart';

/// Listening and speaking for one page, on Android and the web.
///
/// Listening is the phone's own recogniser (`speech_to_text`), with epoch guards
/// so that async init, release, cancellation and disposal can never race or
/// leave the mic stuck open. Speaking is [NovaSpeaker], which is one for the
/// whole app: a page only sees whether she speaks for it.
///
/// The recogniser is one object per app underneath, however many of these exist:
/// whoever used it last receives its events. So an instance takes the callbacks
/// each time it starts listening, rather than once when it is created. Setting
/// them only once is how the second voice session of the day stopped hearing
/// that it had ended.
class NovaVoiceService extends ChangeNotifier {
  NovaVoiceService({SpeechToText? speech, NovaSpeaker? speaker})
    : _speech = speech,
      _ownSpeaker = speaker;

  /// Shown when a session ends with no words in it.
  static const nothingHeard = "Didn't catch that. Hold the mic and speak.";

  /// How long to wait for the recogniser's last words after letting go. With
  /// some words already in hand only the tail is missing; with none, all of a
  /// short phrase may still be on its way.
  static const _tailWait = Duration(milliseconds: 600);
  static const _firstWordsWait = Duration(milliseconds: 1300);

  /// The recogniser is one per device, whichever screen is using it, and it
  /// refuses a second session while one is running.
  static bool _engineOn = false;
  static Completer<void>? _engineOff;

  /// The recognisers this device has, looked up once per app run.
  static Set<String>? _locales;

  SpeechToText? _speech;
  final NovaSpeaker? _ownSpeaker;
  NovaSpeaker get _speaker => _ownSpeaker ?? NovaSpeaker.shared;

  /// Says when a reply is complete as it stands, like "haan" to an offer, so
  /// nobody waits to be sure there is no more.
  bool Function(String words)? wholeAnswer;

  /// A yes would change something now, so it is heard to the end.
  bool careful = false;
  List<String> _alternatives = const [];

  bool _speechReady = false;
  bool _disposed = false;
  Future<bool>? _readying;

  /// Incremented on every listen/cancel/dispose, and once a stop has finished,
  /// to invalidate stale awaits.
  int _listenEpoch = 0;

  bool _isListening = false;
  bool _isPreparing = false;
  bool _isAskingPermission = false;
  double _soundLevel = 0;
  String _partialText = '';
  String _finalText = '';
  String? _error;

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

  /// Ends a tapped question after a silence that fits its last words.
  Timer? _endTimer;

  /// That silence has been, so the question is over whatever its last word.
  bool _heardOut = false;

  /// How long a silence an Android phone puts up with: longer than any we wait
  /// for, so that it does not end the question first.
  static const _phonePause = Duration(milliseconds: 2500);
  Duration _firstWait = beforeTheFirstWord;
  DateTime _listenUntil = DateTime.fromMillisecondsSinceEpoch(0);

  bool get isListening => _isListening;

  /// The mic was asked for and is not open yet.
  bool get isPreparing => _isPreparing;

  /// The system's permission prompt is up. It takes the finger off the button.
  bool get isAskingPermission => _isAskingPermission;

  bool get _hasTheWord => _follows && identical(_speaker.by, this);

  /// She speaks for this page.
  bool get isSpeaking => _hasTheWord && _speaker.isSpeaking;

  /// Whether the voice can be heard yet. [isSpeaking] starts with the text, and
  /// the sound follows.
  bool get isAudible => _hasTheWord && _speaker.isAudible;

  /// Why the last line of this page was not heard to its end.
  VoiceQuiet? get quiet => _quiet;
  VoiceQuiet? _quiet;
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

  String? get speakingMessageId => _hasTheWord ? _speaker.id : null;

  /// How far she is with what she is saying, 0 to 1, counted in words.
  ValueListenable<double> get spokenFraction => _speaker.said;

  /// How wide her mouth is open, 0 to 1.
  ValueListenable<double> get mouth => _speaker.level;

  SpeechToText get _stt => _speech ??= SpeechToText();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Gets the mic ready ahead of time, without prompting for anything, so the
  /// first words of the first hold are not spent on set-up.
  Future<void> prepare() async {
    unawaited(NovaEar.load());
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
        _error = 'The mic or voice typing does not work on this phone.';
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

  /// Starts listening for speech. Whoever speaks is hushed first. Checks
  /// [_listenEpoch] after every `await` so early release or disposal cannot
  /// leave the microphone open.
  ///
  /// With [hold] the mic stays open through pauses until [stopListening] or
  /// [cancelListening]. Recognisers end a session at the first pause, so the
  /// next one is started and its words are added to what was already heard.
  /// Without it, a silence ends the question and calls [onFinalResult]: one of
  /// [pauseFor] while nothing was said, and after that as long as fits the last
  /// words ([waitAfter]).
  Future<bool> startListening({
    VoidCallback? onFinalResult,
    Duration listenFor = const Duration(minutes: 1),
    Duration pauseFor = beforeTheFirstWord,
    bool hold = false,
  }) async {
    // Nova opens the mic for a reply by herself, but not in somebody's pocket.
    if (VoiceFocus.isAway) return false;
    _speaker.wake();
    _firstWait = pauseFor;
    _listenUntil = DateTime.now().add(listenFor);
    if (_carryOn(hold: hold, onFinalResult: onFinalResult)) return true;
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
    _hold = hold;
    _isPreparing = true;
    _sawFinalCallback = false;
    _onFinalCallback = onFinalResult;
    _heardOut = false;
    _notify();

    // For whichever page she speaks: the mic would hear her, too.
    await _speaker.hush();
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
    return _openSession(epoch);
  }

  /// Takes over a mic that is already open, instead of closing it to open it
  /// again: Nova opens it for a reply, and people press and hold out of habit.
  /// A second session would be refused, and the words said meanwhile lost.
  bool _carryOn({required bool hold, VoidCallback? onFinalResult}) {
    if (!_sessionOpen || _sessionDone || !_isListening || _resuming) {
      return false;
    }
    if (_disposed || _stopping != null) return false;
    _hold = hold;
    _error = null;
    _sawFinalCallback = false;
    _onFinalCallback = hold ? null : onFinalResult;
    _waitForEnd();
    _notify();
    return true;
  }

  Duration _waitAfter(String words) => waitAfter(
    words,
    whole: wholeAnswer?.call(words) ?? false,
    careful: careful,
  );

  /// The phone has ended a question by itself, on a word like "aur". Only when
  /// there was something new since it was last carried on.
  bool get _isCutShort =>
      !_hold &&
      !_heardOut &&
      _partialText != _committed &&
      DateTime.now().isBefore(_listenUntil) &&
      _waitAfter(_partialText) > const Duration(seconds: 2);

  /// Ends the question after a silence that fits its last words.
  ///
  /// The recogniser's own pause is not used: it gets shorter each time it is
  /// looked at, so that somebody who spoke steadily was cut off after five
  /// seconds. A hold ends with the finger, not with a pause.
  void _waitForEnd() {
    _endTimer?.cancel();
    if (_hold || !_sessionOpen || _sessionDone) return;
    final words = _partialText;
    var wait = words.isEmpty ? _firstWait : _waitAfter(words);
    // On a phone the words come a little later than in a browser.
    if (!kIsWeb && words.isNotEmpty) wait += const Duration(milliseconds: 150);
    final left = _listenUntil.difference(DateTime.now());
    if (left < wait) wait = left.isNegative ? Duration.zero : left;
    _endTimer = Timer(wait, () {
      _heardOut = true;
      // It says that it has stopped, and [_handleStatus] goes on from there.
      if (_sessionOpen) unawaited(_stt.stop().catchError((_) {}));
    });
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

  Future<bool> _openSession(int epoch) async {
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
          localeId: activeLocaleId,
          pauseFor: kIsWeb || _hold ? null : _phonePause,
        ),
      );
      if (_disposed || epoch != _listenEpoch) {
        unawaited(stt.cancel().catchError((_) {}));
        return false;
      }
      _stopThePluginsClock();
      _waitForEnd();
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

  /// Only the phone was meant with [_phonePause]. The plugin has a clock of its
  /// own for it, which runs faster and faster, and cuts off whoever speaks for
  /// long. It can be told so only while it listens, which some phones say late.
  void _stopThePluginsClock() {
    final stt = _stt;
    if (kIsWeb || _hold || !_sessionOpen || !stt.isListening) return;
    stt.changePauseFor(const Duration(minutes: 5));
  }

  void _endSession() {
    _resumeTimer?.cancel();
    _endTimer?.cancel();
    _resuming = false;
    _isListening = false;
    _isPreparing = false;
    _hold = false;
    _sessionOpen = false;
    _sessionDone = true;
    _soundLevel = 0;
  }

  void _releaseLastWords() {
    final waiting = _lastWords;
    _lastWords = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  /// Carries a hold, or a question that was cut short, on into a new recogniser
  /// session.
  void _resume({Duration after = Duration.zero}) {
    if (_disposed || _resuming || _stopping != null) return;
    if (!_hold && !_isCutShort) return;
    final hold = _hold;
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
      if (_hold == hold &&
          !_disposed &&
          epoch == _listenEpoch &&
          _stopping == null) {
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

  bool _follows = false;
  bool _spoke = false;

  void _follow() {
    if (_follows) return;
    _follows = true;
    _speaker.addListener(_onSpeaker);
  }

  /// Only what happens to a line of this page is news here.
  void _onSpeaker() {
    final mine = _hasTheWord;
    if (!mine && !_spoke) return;
    if (!mine) _quiet = _speaker.isSpeaking ? null : _speaker.quiet;
    _spoke = mine;
    _notify();
  }

  /// Says an answer aloud: [speech] when it was prepared, otherwise the short
  /// version of [rawText] (see [spokenSummary]). Comes back once she can be
  /// heard, or cannot: [quiet] then says why.
  Future<void> speak(
    String rawText, {
    String? messageId,
    NovaSpeech? speech,
  }) async {
    final line = speech ?? NovaSpeech(spokenSummary(rawText), 'en-IN');
    // An answer is in the language of the question. What a page reads out in
    // parts is in the language of the page, which says nothing about people.
    if (speech != null && speech.parts.isEmpty) NovaEar.follow(speech.lang);
    await _say(line, id: messageId);
  }

  /// "Let me look", over a wait that has become long. The answer lets it finish.
  Future<void> bridge(NovaSpeech line) => _say(line, bridge: true);

  Future<void> _say(NovaSpeech line, {String? id, bool bridge = false}) async {
    if (line.text.trim().isEmpty || _disposed || _isListening) return;
    _follow();
    _quiet = null;
    await _speaker.say(line, by: this, id: id, bridge: bridge);
  }

  /// Has lines made before they are needed, so that they are heard at once.
  void getReady(Iterable<NovaSpeech> lines) => _speaker.getReady(lines);

  Future<void> stopSpeaking() async {
    if (_follows) await _speaker.hush(by: this);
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
    final words = result.recognizedWords.trim(), before = _partialText;
    if (words.isNotEmpty) {
      _partialText = _committed.isEmpty ? words : '$_committed $words';
    }
    if (!result.finalResult) {
      // Some recognisers send the same words again while nobody speaks.
      if (_partialText != before) _waitForEnd();
      _notify();
      return;
    }

    _finalText = _partialText;
    _sessionDone = true;
    _endTimer?.cancel();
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
    } else if (_hold || _isCutShort) {
      _notify();
      _resume();
    } else {
      _isListening = false;
      _soundLevel = 0;
      _notify();
      _announceFinal();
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
    if (status == 'listening') _stopThePluginsClock();
    if (status != 'done' && status != 'notListening') return;
    _engineStopped();
    if (_resuming || !_sessionOpen) return;
    if (_lastWords != null) {
      // A browser sends its last words and then says it stopped. Android says
      // so first, with the words still to come.
      if (kIsWeb) _releaseLastWords();
      return;
    }
    if (_hold || _isCutShort) {
      if (kIsWeb) {
        _resume();
      } else {
        // The result normally follows. If it never does, carry on without it.
        _resumeTimer?.cancel();
        _resumeTimer = Timer(const Duration(milliseconds: 1500), _resume);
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
      _resume(after: const Duration(milliseconds: 150));
      return;
    }
    if (!_hold && _committed.isNotEmpty) {
      // Nothing more came after "aur". What was said before it still counts.
      _sessionDone = true;
      _isListening = false;
      _soundLevel = 0;
      _endTimer?.cancel();
      _notify();
      _announceFinal();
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
      _error = 'No mic found on this device.';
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
    _onFinalCallback = null;
    _resumeTimer?.cancel();
    _endTimer?.cancel();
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
    if (_follows) {
      _speaker.removeListener(_onSpeaker);
      unawaited(_speaker.hush(by: this));
    }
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
}
