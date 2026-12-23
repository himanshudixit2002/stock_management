import 'dart:async';

import '../../services/nova_voice_service.dart';
import '../../services/nova_voices.dart';

/// Asks something aloud and waits for the answer, on the phone's own voice and
/// recogniser. Both are free and work for the short sentences used here.
class ScanTalk {
  ScanTalk(this.voice);

  final NovaVoiceService voice;

  /// Says [line] and completes once it has been said.
  Future<void> say(NovaSpeech line) async {
    await voice.speak(line.text, speech: line);
    await _until(
      () => !voice.isSpeaking,
      Duration(seconds: 6 + line.text.length ~/ 8),
    );
  }

  /// What was said in [language] (`hi-IN` or `en-IN`), best guess first;
  /// empty when nothing was.
  Future<List<String>> hear(String language) async {
    NovaEar.follow(language);
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final started = await voice.startListening(
      onFinalResult: finish,
      listenFor: const Duration(seconds: 12),
      pauseFor: const Duration(seconds: 4),
    );
    if (!started) return const [];
    // Ends with the last word, or when the recogniser gives up by itself.
    var opened = voice.isListening;
    void watch() {
      if (voice.isListening) opened = true;
      if (opened && !voice.isListening && !voice.isPreparing) finish();
    }

    voice.addListener(watch);
    try {
      await done.future.timeout(
        const Duration(seconds: 14),
        onTimeout: () => voice.cancelListening(),
      );
    } finally {
      voice.removeListener(watch);
    }
    return [
      for (final said in {voice.liveTranscript, ...voice.alternatives})
        if (said.trim().isNotEmpty) said.trim(),
    ];
  }

  Future<void> stop() => voice.stopAll();

  Future<void> _until(bool Function() met, Duration limit) async {
    if (met()) return;
    final done = Completer<void>();
    void watch() {
      if (met() && !done.isCompleted) done.complete();
    }

    voice.addListener(watch);
    try {
      await done.future.timeout(limit, onTimeout: () {});
    } finally {
      voice.removeListener(watch);
    }
  }
}
