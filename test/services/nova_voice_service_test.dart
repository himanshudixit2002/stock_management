import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:stock_management/screens/ai/actions/nova_yes_no.dart';
import 'package:stock_management/services/nova_clip_player.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/services/nova_voices.dart';

/// Behaves like the plugin on Android: one object for the whole app that only
/// takes callbacks from the first `initialize`, and says it has stopped before
/// the last words are in.
class _Recogniser implements SpeechToText {
  bool ready = false;
  bool active = false;
  int sessions = 0;
  int cancels = 0;
  SpeechListenOptions? options;
  Duration? pause;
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

  void fail(String code) =>
      errorListener?.call(SpeechRecognitionError(code, true));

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

  /// Whether the session has really started, which takes a moment.
  bool opened = true;

  @override
  void changePauseFor(Duration pauseFor) {
    if (!opened) throw ListenNotStartedException();
    pause = pauseFor;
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

class _Speaker implements FlutterTts {
  final List<String> said = [];
  final List<String> voicesUsed = [];
  List<Object?> voices = const [];
  ErrorHandler? failed;
  VoidCallback? started;
  double? rate;
  int stops = 0;
  VoidCallback? complete;
  VoidCallback? cancelled;
  ProgressHandler? progress;

  @override
  Future<dynamic> speak(String text, {bool focus = false}) async =>
      said.add(text);
  @override
  Future<dynamic> stop() async {
    stops++;
    cancelled?.call();
  }

  @override
  Future<dynamic> get getVoices async => voices;
  @override
  Future<dynamic> setVoice(Map<String, String> voice) async =>
      voicesUsed.add(voice['name']!);
  @override
  void setErrorHandler(ErrorHandler handler) => failed = handler;
  @override
  void setStartHandler(VoidCallback callback) => started = callback;

  @override
  Future<dynamic> setSpeechRate(double value) async => rate = value;
  @override
  void setCompletionHandler(VoidCallback callback) => complete = callback;
  @override
  void setCancelHandler(VoidCallback callback) => cancelled = callback;
  @override
  void setProgressHandler(ProgressHandler callback) => progress = callback;

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.isSetter) return null;
    return Future<dynamic>.value();
  }
}

class _Clips implements NovaClipPlayer {
  int played = 0;
  int stopped = 0;

  /// What starting a clip does, when it does not simply work.
  Future<void> Function()? refuse;
  VoidCallback? done;

  @override
  Future<void> play(
    Uint8List mp3, {
    required VoidCallback onDone,
    required ValueChanged<double> onProgress,
  }) async {
    played++;
    if (refuse case final refuse?) return refuse();
    done = onDone;
    onProgress(0.5);
  }

  @override
  Future<void> stop() async => stopped++;
}

/// What a typical Android phone in India reports.
const _phoneVoices = [
  {'name': 'en-us-x-iol-local', 'locale': 'en-US'},
  {'name': 'en-in-x-ene-network', 'locale': 'en-IN'},
  {'name': 'en-in-x-ena-local', 'locale': 'en-IN'},
  {'name': 'en-in-x-ena-network', 'locale': 'en-IN'},
  {'name': 'hi-in-x-hid-network', 'locale': 'hi-IN'},
  {'name': 'hi-in-x-hia-local', 'locale': 'hi-IN'},
  {'name': 'hi-in-x-hia-network', 'locale': 'hi-IN'},
];

void main() {
  late _Recogniser mic;
  late _Speaker speaker;
  late NovaVoiceService voice;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NovaEar.resetForTest();
    mic = _Recogniser();
    speaker = _Speaker();
    voice = NovaVoiceService(speech: mic, tts: speaker);
  });

  group('holding the mic', () {
    testWidgets('keeps the words that arrive after letting go', (tester) async {
      await voice.startListening(hold: true);
      String? heard;
      unawaited(voice.stopListening().then((words) => heard = words));
      await tester.pump(const Duration(milliseconds: 400));
      expect(heard, isNull, reason: 'still waiting for the recogniser');

      mic.hear('low stock', isFinal: true);
      await tester.pump();
      expect(heard, 'low stock');
      voice.dispose();
    });

    testWidgets('sends what it has when the last words never come', (
      tester,
    ) async {
      await voice.startListening(hold: true);
      mic.hear('what should I order');
      String? heard;
      unawaited(voice.stopListening().then((words) => heard = words));
      await tester.pump(const Duration(milliseconds: 700));
      expect(heard, 'what should I order');
      voice.dispose();
    });

    testWidgets('carries on through a pause and joins both halves', (
      tester,
    ) async {
      await voice.startListening(hold: true);
      mic.hear('how much milk', isFinal: true);
      await tester.pump(const Duration(milliseconds: 10));
      expect(voice.isListening, isTrue, reason: 'the button is still held');
      expect(mic.sessions, 2);

      mic.hear('do I have');
      unawaited(voice.stopListening());
      expect(voice.liveTranscript, 'how much milk do I have');
      await tester.pump(const Duration(milliseconds: 700));
      expect(voice.finalText, 'how much milk do I have');
      voice.dispose();
    });

    testWidgets('silence does not end it', (tester) async {
      await voice.startListening(hold: true);
      mic.fail('error_no_match');
      await tester.pump(const Duration(milliseconds: 200));
      expect(voice.isListening, isTrue);
      expect(voice.error, isNull);
      await voice.cancelListening();
      voice.dispose();
    });

    testWidgets('gives up on a recogniser that dies every time', (
      tester,
    ) async {
      await voice.startListening(hold: true);
      for (var i = 0; i < 6; i++) {
        mic.fail('error_client');
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(voice.isListening, isFalse);
      expect(voice.error, isNotNull);
      voice.dispose();
    });

    testWidgets('says so when nothing was heard', (tester) async {
      await voice.startListening(hold: true);
      String? heard;
      unawaited(voice.stopListening().then((words) => heard = words));
      await tester.pump(const Duration(milliseconds: 1400));
      expect(heard, isEmpty);
      expect(voice.error, NovaVoiceService.nothingHeard);
      voice.dispose();
    });

    testWidgets('calling it off throws the words away', (tester) async {
      await voice.startListening(hold: true);
      mic.hear('never mind');
      await voice.cancelListening();
      expect(voice.liveTranscript, isEmpty);
      expect(voice.isListening, isFalse);
      expect(voice.error, isNull);
      voice.dispose();
    });
  });

  testWidgets('a tapped question ends soon after the last word', (
    tester,
  ) async {
    var ended = 0;
    await voice.startListening(onFinalResult: () => ended++);
    expect(mic.options!.pauseFor, const Duration(seconds: 5));
    mic.hear('low');
    expect(mic.pause, lessThan(const Duration(seconds: 2)));
    mic.hear('low stock', isFinal: true);
    expect(ended, 1);
    expect(await voice.stopListening(), 'low stock');
    voice.dispose();
  });

  testWidgets('a plain yes ends sooner, unless there is more to it', (
    tester,
  ) async {
    voice.wholeAnswer = novaSaidYes;
    await voice.startListening();
    mic.hear('haan');
    expect(mic.pause, const Duration(milliseconds: 500));
    mic.hear('haan lekin 20');
    expect(mic.pause, const Duration(milliseconds: 1300));
    await voice.cancelListening();

    // With a card waiting, a yes changes stock and is heard to the end.
    voice.wholeAnswer = null;
    await voice.startListening();
    mic.hear('haan');
    expect(mic.pause, const Duration(milliseconds: 1300));
    await voice.cancelListening();
    voice.dispose();
  });

  testWidgets('holding while the mic is already open takes it over', (
    tester,
  ) async {
    // Nova asked something and opened the mic; the person presses anyway.
    var ended = 0;
    await voice.startListening(onFinalResult: () => ended++);
    mic.hear('mango');
    expect(await voice.startListening(hold: true), isTrue);
    expect(mic.sessions, 1, reason: 'the same session goes on');
    expect(voice.error, isNull);
    expect(mic.pause!.inSeconds, greaterThan(60), reason: 'no pause ends it');
    mic.hear('mango drink kitna hai');
    String? heard;
    unawaited(voice.stopListening().then((words) => heard = words));
    await tester.pump();
    mic.hear('mango drink kitna hai', isFinal: true);
    await tester.pump(const Duration(milliseconds: 700));
    expect(heard, 'mango drink kitna hai');
    expect(ended, 0, reason: 'the finger ends a hold, not the pause');
    voice.dispose();
  });

  testWidgets('a press over before the mic is on keeps that mic', (
    tester,
  ) async {
    mic.opened = false;
    await voice.startListening(hold: true);
    expect(await voice.startListening(onFinalResult: () {}), isTrue);
    expect(mic.sessions, 1);
    expect(mic.cancels, 0);
    expect(mic.pause, isNull);
    mic
      ..opened = true
      ..statusListener!('listening');
    expect(mic.pause, const Duration(seconds: 5), reason: 'silence ends it');
    await voice.cancelListening();
    voice.dispose();
  });

  testWidgets('two screens never have the mic open at once', (tester) async {
    await voice.startListening();
    final other = NovaVoiceService(speech: mic, tts: speaker);
    expect(await other.startListening(hold: true), isTrue);
    expect(mic.sessions, 2);
    expect(mic.cancels, 1, reason: 'the first was closed before the second');
    expect(other.error, isNull);
    other.dispose();
    voice.dispose();
  });

  testWidgets('is only audible once there is sound', (tester) async {
    await voice.speak('Mango Drink khatam hai.');
    expect(voice.isSpeaking, isTrue);
    expect(voice.isAudible, isFalse);
    speaker.started!();
    expect(voice.isAudible, isTrue);
    await voice.stopSpeaking();
    expect(voice.isAudible, isFalse);

    // An engine that never says so is taken to have started.
    await voice.speak('Theek hai.');
    await tester.pump(const Duration(milliseconds: 750));
    expect(voice.isAudible, isTrue);
    await voice.stopSpeaking();
    voice.dispose();
  });

  testWidgets('the second voice session still hears errors', (tester) async {
    await voice.startListening();
    await voice.cancelListening();
    voice.dispose();

    final second = NovaVoiceService(speech: mic, tts: speaker);
    await second.startListening();
    mic.fail('error_network');
    expect(second.isListening, isFalse);
    expect(second.error, contains('internet'));
    second.dispose();
  });

  group('speaking', () {
    testWidgets('is quicker than normal and reports where it is', (
      tester,
    ) async {
      unawaited(voice.speak('Milk is low. Order 34.', messageId: 'a'));
      expect(voice.isSpeaking, isTrue, reason: 'starts with the text');
      await tester.pump();
      expect(speaker.said, ['Milk is low. Order 34.']);
      expect(speaker.rate, greaterThan(0.5));

      speaker.progress!('Milk is low. Order 34.', 0, 11, 'low');
      expect(voice.spokenFraction.value, closeTo(0.5, 0.01));
      speaker.complete!();
      expect(voice.isSpeaking, isFalse);
      voice.dispose();
    });

    testWidgets('a new answer replaces the one being read', (tester) async {
      await voice.speak('First answer.', messageId: 'a');
      await voice.speak('Second answer.', messageId: 'b');
      expect(speaker.stops, 1);
      expect(speaker.said, ['First answer.', 'Second answer.']);
      expect(voice.speakingMessageId, 'b');
      await voice.stopSpeaking();
      voice.dispose();
    });

    testWidgets('an engine that never finishes does not stay speaking', (
      tester,
    ) async {
      await voice.speak('Hello.', messageId: 'a');
      await tester.pump(const Duration(seconds: 6));
      expect(voice.isSpeaking, isFalse);
      voice.dispose();
    });
  });

  group('an Indian voice', () {
    test('is a woman, in the right language, and the best on the phone', () {
      final names = [
        for (final v in indianVoices(_phoneVoices, 'hi-IN')) v['name'],
      ];
      expect(names.take(2), ['hi-in-x-hia-network', 'hi-in-x-hia-local']);
      expect(
        indianVoices(_phoneVoices, 'en-IN').first['name'],
        'en-in-x-ena-network',
      );
      expect(names, isNot(contains('hi-in-x-hid-network')));
      expect(names, isNot(contains('en-us-x-iol-local')));
    });

    test('a Hindi voice reads English before an American one does', () {
      const chrome = [
        {'name': 'Google US English', 'locale': 'en-US'},
        {'name': 'Google हिन्दी', 'locale': 'hi-IN'},
      ];
      expect(indianVoices(chrome, 'en-IN').single['name'], 'Google हिन्दी');
      expect(indianVoices(const [], 'en-IN'), isEmpty);
    });

    testWidgets('speaks Hindi in Hindi', (tester) async {
      speaker.voices = _phoneVoices;
      await voice.speak(
        'Milk ke 6 hain.',
        speech: const NovaSpeech('Milk के 6 हैं।', 'hi-IN'),
      );
      expect(speaker.said, ['Milk के 6 हैं।']);
      expect(speaker.voicesUsed, ['hi-in-x-hia-network']);
      await voice.stopSpeaking();
      voice.dispose();
    });

    testWidgets('falls back to the next when the network voice fails', (
      tester,
    ) async {
      speaker.voices = _phoneVoices;
      await voice.speak('Hello there.', messageId: 'a');
      expect(speaker.voicesUsed, ['en-in-x-ena-network']);
      speaker.failed!('network');
      await tester.pump(const Duration(milliseconds: 300));
      expect(speaker.voicesUsed.last, 'en-in-x-ena-local');
      expect(speaker.said, ['Hello there.', 'Hello there.']);
      expect(voice.isSpeaking, isTrue);
      await voice.stopSpeaking();
      voice.dispose();
    });
  });

  group('the natural voice', () {
    testWidgets('is played when there is one, and can be interrupted', (
      tester,
    ) async {
      final clips = _Clips();
      final natural = NovaVoiceService(
        speech: mic,
        tts: speaker,
        clips: clips,
        clipFor: (_) async => Uint8List.fromList([1, 2, 3]),
      );
      await natural.speak('Namaste ji.');
      expect(clips.played, 1);
      expect(speaker.said, isEmpty);
      expect(natural.spokenFraction.value, 0.5);
      await natural.startListening(hold: true);
      expect(clips.stopped, 1);
      expect(natural.isSpeaking, isFalse);
      await natural.cancelListening();
      natural.dispose();
    });

    for (final (how, refuse) in [
      ('says no', () async => throw StateError('NotAllowedError')),
      ('never answers', () => Completer<void>().future),
    ]) {
      testWidgets('the phone speaks when the browser $how', (tester) async {
        final clips = _Clips()..refuse = refuse;
        var paidFor = 0;
        final natural = NovaVoiceService(
          speech: mic,
          tts: speaker,
          clips: clips,
          clipFor: (_) async {
            paidFor++;
            return Uint8List.fromList([1, 2, 3]);
          },
        );
        for (var i = 1; i <= 3; i++) {
          unawaited(natural.speak('Namaste ji.'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1600));
          await tester.pump(const Duration(milliseconds: 300));
          expect(speaker.said, List.filled(i, 'Namaste ji.'));
          expect(natural.isSpeaking, isTrue);
          await natural.stopSpeaking();
        }
        expect(paidFor, 2, reason: 'no third clip for a deaf browser');
        natural.dispose();
      });
    }

    testWidgets('gives way to the phone when there is none', (tester) async {
      final clips = _Clips();
      final natural = NovaVoiceService(
        speech: mic,
        tts: speaker,
        clips: clips,
        clipFor: (_) async => null,
      );
      await natural.speak('Namaste ji.');
      expect(clips.played, 0);
      expect(speaker.said, ['Namaste ji.']);
      await natural.stopSpeaking();
      natural.dispose();
    });
  });

  group('the ear', () {
    testWidgets('passes on what else it might have heard', (tester) async {
      await voice.startListening(hold: true);
      unawaited(voice.stopListening());
      mic.hear(
        'add 20 maggie not',
        isFinal: true,
        orMaybe: ['add 20 maggi noodles', ' '],
      );
      await tester.pump();
      expect(voice.alternatives, ['add 20 maggi noodles']);
      voice.dispose();
    });

    testWidgets('follows the language of the conversation until told', (
      tester,
    ) async {
      expect(voice.activeLocaleId, 'en_IN');
      await voice.speak('x', speech: const NovaSpeech('ठीक है', 'hi-IN'));
      expect(NovaEar.current, NovaEar.hindi);
      NovaEar.follow('en-IN');
      expect(NovaEar.current, NovaEar.hindi, reason: 'one English line');
      NovaEar.follow('en-IN');
      NovaEar.follow('en-IN');
      expect(NovaEar.current, NovaEar.english);
      NovaEar.follow('hi-IN');
      expect(NovaEar.current, NovaEar.hindi);
      await NovaEar.choose(NovaEar.english);
      await voice.speak('x', speech: const NovaSpeech('ठीक है', 'hi-IN'));
      expect(NovaEar.current, NovaEar.english);
      await voice.stopSpeaking();
      voice.dispose();
    });
  });

  test('yes and no, the way people say them', () {
    for (final said in [
      'haan',
      'Haan ji!',
      'ok kar do',
      'theek hai kar do',
      'yes yes',
      'हाँ कर दो',
      'ठीक है',
      'go ahead',
    ]) {
      expect(novaSaidYes(said), isTrue, reason: said);
      expect(novaSaidNo(said), isFalse, reason: said);
    }
    for (final said in [
      'nahi',
      'arre nahi',
      'nahi chahiye',
      'रहने दो',
      'no, cancel that',
    ]) {
      expect(novaSaidNo(said), isTrue, reason: said);
      expect(novaSaidYes(said), isFalse, reason: said);
    }
    for (final said in [
      'tees kar do',
      'haan lekin 20',
      'nahi 30',
      'maggi',
      '',
      // They ask. They do not say yes.
      'sahi hai?',
      'ok?',
      'ok 👎',
      'haan ❌',
    ]) {
      expect(novaSaidYes(said), isFalse, reason: said);
      expect(novaSaidNo(said), isFalse, reason: said);
    }
    expect(novaSaidNo('👎🏽'), isTrue);
  });

  test('a word people say to any answer is only half a yes', () {
    for (final said in ['accha', 'ok', 'theek hai', 'ठीक है', 'ok thanks']) {
      expect(novaSaidMaybe(said), isTrue, reason: said);
    }
    for (final said in ['haan', 'ok kar do', 'yes', 'हाँ', 'nahi', 'maggi']) {
      expect(novaSaidMaybe(said), isFalse, reason: said);
    }
  });

  group('spokenSummary', () {
    test('is the opening answer, not the evidence under it', () {
      const answer = '''
**4 products** need reordering, including **Butter** and **Milk**. Order **34 Milk** first.

| Product | Stock |
| :--- | :--- |
| Butter | 0 |

> **Heads-up:** 2 batches expire within 30 days.''';
      expect(
        NovaVoiceService.spokenSummary(answer),
        '4 products need reordering, including Butter and Milk. '
        'Order 34 Milk first.',
      );
    });

    test('skips headings and list details', () {
      expect(
        NovaVoiceService.spokenSummary(
          '### Confirm this change\n\nAdd **20 units** to **Milk**. Go ahead?',
        ),
        'Add 20 units to Milk. Go ahead?',
      );
      expect(
        NovaVoiceService.spokenSummary(
          '**Record payment**\n- Customer: Sharma\n- Amount: ₹500',
        ),
        'Record payment.',
      );
    });

    test('a long explanation is cut at a sentence', () {
      final long = List.filled(12, 'This sentence goes on for a while.');
      final said = NovaVoiceService.spokenSummary(long.join(' '));
      expect(said.length, lessThan(200));
      expect(said, endsWith('.'));
    });

    test('keeps names with underscores and decimal prices whole', () {
      expect(
        NovaVoiceService.spokenSummary('SKU_12 sells for ₹12.50 each.'),
        'SKU_12 sells for ₹12.50 each.',
      );
    });

    test('is pronounced the way people say it', () {
      expect(
        NovaVoiceService.stripMarkdownForSpeech('You are owed **₹12,500.00**.'),
        'You are owed 12,500 rupees.',
      );
    });
  });
}
