import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Shared voice engine for Nova across Android and Web.
///
/// Wraps `speech_to_text` (input) and `flutter_tts` (spoken output) behind one
/// [ChangeNotifier] with epoch guards so async init, release, cancellation,
/// TTS playback, and disposal can never race or leave the mic stuck open.
class NovaVoiceService extends ChangeNotifier {
  NovaVoiceService({
    SpeechToText? speech,
    FlutterTts? tts,
  })  : _speech = speech,
        _tts = tts;

  SpeechToText? _speech;
  FlutterTts? _tts;

  bool _speechReady = false;
  bool _ttsReady = false;
  bool _disposed = false;

  /// Incremented on every listen/stop/cancel/dispose to invalidate stale awaits.
  int _listenEpoch = 0;

  /// Incremented on every speak/stop/listen/dispose to prevent TTS overlap.
  int _speakEpoch = 0;

  bool _isListening = false;
  bool _isSpeaking = false;
  double _soundLevel = 0;
  String _partialText = '';
  String _finalText = '';
  String? _error;
  String? _activeLocaleId;
  String? _speakingMessageId;

  bool _sawFinalCallback = false;
  VoidCallback? _onFinalCallback;

  bool get isListening => _isListening;
  bool get isSpeaking => _isSpeaking;
  bool get isAvailable => _speechReady;
  double get soundLevel => _soundLevel;
  String get partialText => _partialText;
  String get finalText => _finalText;
  String get liveTranscript =>
      _partialText.isNotEmpty ? _partialText : _finalText;
  String? get error => _error;
  String? get activeLocaleId => _activeLocaleId;
  String? get speakingMessageId => _speakingMessageId;

  SpeechToText get _stt => _speech ??= SpeechToText();
  FlutterTts get _speaker => _tts ??= FlutterTts();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Initializes speech recognition once and prefers `en_IN` when exposed
  /// (best fit for English + Hinglish shop queries).
  Future<bool> ensureSpeechReady() async {
    if (_disposed) return false;
    if (_speechReady) return true;
    try {
      final ok = await _stt.initialize(
        onStatus: _handleStatus,
        onError: _handleError,
      );
      if (_disposed) return false;
      _speechReady = ok;
      if (!ok) {
        _error =
            'Microphone or speech recognition is unavailable on this device.';
        _notify();
        return false;
      }

      final picked = await _pickLocale();
      if (_disposed) return false;
      _activeLocaleId = picked;
      _error = null;
      _notify();
      return true;
    } catch (e) {
      debugPrint('NovaVoiceService: speech init failed: $e');
      _speechReady = false;
      _error = 'Could not start speech recognition. Check mic permissions.';
      _notify();
      return false;
    }
  }

  Future<String?> _pickLocale() async {
    try {
      final locales = await _stt.locales();
      for (final l in locales) {
        if (l.localeId.toLowerCase() == 'en_in') return l.localeId;
      }
      for (final l in locales) {
        if (l.localeId.toLowerCase().startsWith('hi_in')) return l.localeId;
      }
      final system = await _stt.systemLocale();
      return system?.localeId;
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureTtsReady() async {
    if (_ttsReady || _disposed) return;
    try {
      final tts = _speaker;
      await tts.awaitSpeakCompletion(false);
      // Web SpeechSynthesis uses 1.0 as normal speed; Android uses ~0.5.
      await tts.setSpeechRate(kIsWeb ? 1.0 : 0.5);
      await tts.setPitch(1.04);
      try {
        await tts.setLanguage(_activeLocaleId?.replaceAll('_', '-') ?? 'en-IN');
      } catch (_) {
        // Device lacks en-IN voice pack; fall back to system default.
      }
      if (_disposed) return;
      tts.setCompletionHandler(() {
        if (_disposed) return;
        _isSpeaking = false;
        _speakingMessageId = null;
        _notify();
      });
      tts.setCancelHandler(() {
        // Ignored when a newer speak() superseded the cancelled utterance.
      });
      tts.setErrorHandler((msg) {
        debugPrint('NovaVoiceService: TTS error: $msg');
        if (_disposed) return;
        _isSpeaking = false;
        _speakingMessageId = null;
        _notify();
      });
      _ttsReady = true;
    } catch (e) {
      debugPrint('NovaVoiceService: TTS init failed: $e');
      _ttsReady = false;
    }
  }

  /// Starts listening for speech. Interrupts active TTS first and checks
  /// [_listenEpoch] after every `await` so early release or disposal cannot
  /// leave the microphone open.
  Future<bool> startListening({
    VoidCallback? onFinalResult,
    Duration listenFor = const Duration(seconds: 30),
    Duration pauseFor = const Duration(seconds: 3),
  }) async {
    final epoch = ++_listenEpoch;
    await stopSpeaking();
    if (_disposed || epoch != _listenEpoch) return false;

    _error = null;
    _partialText = '';
    _finalText = '';
    _soundLevel = 0;
    _sawFinalCallback = false;
    _onFinalCallback = onFinalResult;

    final ready = await ensureSpeechReady();
    if (!ready || _disposed || epoch != _listenEpoch) {
      _onFinalCallback = null;
      return false;
    }

    try {
      _isListening = true;
      _notify();
      await _stt.listen(
        onResult: (result) {
          if (epoch == _listenEpoch) _handleResult(result);
        },
        onSoundLevelChange: (level) {
          if (epoch == _listenEpoch) _handleSoundLevel(level);
        },
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          autoPunctuation: true,
          enableHapticFeedback: false,
          listenFor: listenFor,
          pauseFor: pauseFor,
          localeId: _activeLocaleId,
        ),
      );
      if (_disposed || epoch != _listenEpoch) {
        unawaited(_stt.cancel().catchError((_) {}));
        _isListening = false;
        _soundLevel = 0;
        _notify();
        return false;
      }
      return true;
    } catch (e) {
      debugPrint('NovaVoiceService: listen failed: $e');
      _isListening = false;
      _soundLevel = 0;
      _onFinalCallback = null;
      _error = 'Could not access the microphone. Check app permissions.';
      _notify();
      return false;
    }
  }

  /// Stops listening and returns whatever transcript was captured so far.
  Future<String> stopListening() async {
    _listenEpoch++;
    _onFinalCallback = null;
    if (_speechReady && _stt.isListening) {
      try {
        await _stt.stop();
      } catch (e) {
        debugPrint('NovaVoiceService: stop failed: $e');
      }
    }
    _isListening = false;
    _soundLevel = 0;
    final captured = liveTranscript.trim();
    if (captured.isNotEmpty) _finalText = captured;
    _notify();
    return captured;
  }

  /// Aborts listening and clears the captured transcript (slide-to-cancel).
  Future<void> cancelListening() async {
    _listenEpoch++;
    _onFinalCallback = null;
    if (_speechReady && _stt.isListening) {
      try {
        await _stt.cancel();
      } catch (e) {
        debugPrint('NovaVoiceService: cancel failed: $e');
      }
    }
    _isListening = false;
    _soundLevel = 0;
    _partialText = '';
    _finalText = '';
    _error = null;
    _notify();
  }

  /// Reads [rawText] aloud after stripping markdown syntax and machine tags.
  Future<void> speak(String rawText, {String? messageId}) async {
    final clean = stripMarkdownForSpeech(rawText);
    if (clean.isEmpty || _disposed || _isListening) return;

    final epoch = ++_speakEpoch;
    await _ensureTtsReady();
    if (!_ttsReady || _disposed || _isListening || epoch != _speakEpoch) return;

    try {
      await _speaker.stop();
      if (_disposed || _isListening || epoch != _speakEpoch) return;
      _isSpeaking = true;
      _speakingMessageId = messageId;
      _notify();
      await _speaker.speak(clean);
    } catch (e) {
      debugPrint('NovaVoiceService: speak failed: $e');
      if (epoch == _speakEpoch) {
        _isSpeaking = false;
        _speakingMessageId = null;
        _notify();
      }
    }
  }

  Future<void> stopSpeaking() async {
    _speakEpoch++;
    if (_ttsReady) {
      try {
        await _tts?.stop();
      } catch (_) {
        // Best-effort stop.
      }
    }
    if (_isSpeaking || _speakingMessageId != null) {
      _isSpeaking = false;
      _speakingMessageId = null;
      _notify();
    }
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
    if (result.finalResult) {
      _finalText = words;
      _partialText = words;
      _isListening = false;
      _soundLevel = 0;
      _notify();
      if (!_sawFinalCallback && words.isNotEmpty) {
        _sawFinalCallback = true;
        final cb = _onFinalCallback;
        _onFinalCallback = null;
        cb?.call();
      }
    } else {
      _partialText = words;
      _notify();
    }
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
    if (status == 'done' || status == 'notListening') {
      final wasListening = _isListening;
      _isListening = false;
      _soundLevel = 0;
      if (wasListening) _notify();
      if (wasListening &&
          !_sawFinalCallback &&
          liveTranscript.trim().isNotEmpty) {
        _sawFinalCallback = true;
        final cb = _onFinalCallback;
        _onFinalCallback = null;
        cb?.call();
      }
    }
  }

  void _handleError(SpeechRecognitionError err) {
    _listenEpoch++;
    _isListening = false;
    _soundLevel = 0;
    _onFinalCallback = null;

    final code = err.errorMsg.toLowerCase();
    // Ignore normal silence/no-match events across Android and Web Speech API.
    if (code == 'error_no_match' ||
        code == 'error_speech_timeout' ||
        code == 'no-speech' ||
        code == 'aborted') {
      _error = null;
    } else if (code == 'error_permission' ||
        code == 'not-allowed' ||
        code == 'service-not-allowed') {
      // Allow re-initializing after the user grants permission in settings.
      _speechReady = false;
      _error =
          'Microphone permission denied. Enable it in browser or device settings.';
    } else if (code == 'audio-capture') {
      _error = 'No microphone detected on this device.';
    } else {
      _error = "Didn't catch that. Tap or hold the mic to try again.";
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _listenEpoch++;
    _speakEpoch++;
    _onFinalCallback = null;
    if (_speech != null) {
      unawaited(_speech!.cancel().catchError((_) {}));
    }
    if (_tts != null) {
      unawaited(_tts!.stop().catchError((_) {}));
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
  static final RegExp _heading = RegExp(r'^\s{0,3}#{1,6}\s*', multiLine: true);
  static final RegExp _bullet = RegExp(r'^\s*[-*•]\s+', multiLine: true);
  static final RegExp _formatting = RegExp(r'[*_~]+');
  static final RegExp _multiSpace = RegExp(r'\s{2,}');

  /// Turns a markdown assistant reply into clean, natural spoken prose so TTS
  /// never reads out pipes, asterisks, or JSON payload tags.
  static String stripMarkdownForSpeech(String text, {int maxChars = 420}) {
    final hadTable = tableRowPattern.hasMatch(text);
    final cleaned = text
        .replaceAll(machineTagsPattern, '')
        .replaceAll(_codeBlock, '')
        .replaceAll(tableRowPattern, '')
        .replaceAllMapped(_mdLink, (m) => m.group(1) ?? '')
        .replaceAllMapped(_inlineCode, (m) => m.group(1) ?? '')
        .replaceAll(_heading, '')
        .replaceAll(_bullet, '')
        .replaceAll(_formatting, '')
        .replaceAll('→', ' to ')
        .replaceAll('₹', 'rupees ')
        .replaceAll(RegExp(r'\n{2,}'), '\n')
        .replaceAll(RegExp(r'^\s+|\s+$', multiLine: true), '')
        .replaceAll(RegExp(r'\n+'), '. ')
        .replaceAll(_multiSpace, ' ')
        .replaceAll(RegExp(r'^[\s.,;:!?-]+$'), '')
        .trim();

    if (cleaned.isEmpty && hadTable) {
      return 'I put the details in a table on your screen.';
    }
    if (cleaned.length <= maxChars) return cleaned;

    final cut = cleaned.substring(0, maxChars);
    final lastSentence = cut.lastIndexOf(RegExp(r'[.!?]'));
    if (lastSentence > maxChars * 0.5) {
      return cut.substring(0, lastSentence + 1).trim();
    }
    return '${cut.trimRight()}…';
  }
}
