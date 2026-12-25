import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:stock_management/screens/ai/actions/nova_yes_no.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/services/nova_voices.dart';
import 'package:stock_management/services/voice/nova_speaker.dart';
import 'package:stock_management/services/voice/voice_piece.dart';

import '../helpers/fake_voice.dart';

void main() {
  late PretendMic mic;
  late PretendServer server;
  late PretendPlayer player;
  late NovaSpeaker nova;
  late NovaVoiceService voice;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NovaEar.resetForTest();
    mic = PretendMic();
    server = PretendServer();
    player = PretendPlayer();
    nova = pretendSpeaker(server, player);
    voice = NovaVoiceService(speech: mic, speaker: nova);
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

  group('a tapped question', () {
    /// Lets [ms] pass and says whether the mic is still open.
    Future<bool> openAfter(WidgetTester tester, int ms) async {
      await tester.pump(Duration(milliseconds: ms));
      return mic.active;
    }

    testWidgets('leaves time to think, and then ends with the last word', (
      tester,
    ) async {
      var ended = 0;
      await voice.startListening(onFinalResult: () => ended++);
      expect(await openAfter(tester, 4500), isTrue);
      mic.hear('kya khatam ho raha hai');
      expect(await openAfter(tester, 700), isTrue);
      expect(await openAfter(tester, 100), isFalse);
      expect(ended, 1);
      unawaited(voice.stopListening());
      mic.hear('kya khatam ho raha hai', isFinal: true);
      await tester.pump();
      expect(voice.finalText, 'kya khatam ho raha hai');
      voice.dispose();
    });

    testWidgets('is heard to its end, however long it is', (tester) async {
      // The recogniser's own pause got shorter every time it was looked at.
      // Whoever spoke steadily was cut off after twelve words.
      await voice.startListening(onFinalResult: () {});
      expect(mic.options!.listenFor, isNull);
      var said = '';
      for (var n = 1; n <= 60; n++) {
        said = '$said word$n';
        mic.hear(said);
        expect(await openAfter(tester, 400), isTrue, reason: '$n words');
      }
      expect(await openAfter(tester, 1000), isFalse);
      voice.dispose();
    });

    testWidgets('does not end after "aur"', (tester) async {
      await voice.startListening(onFinalResult: () {});
      mic.hear('maggi aur');
      expect(await openAfter(tester, 2000), isTrue);
      mic.hear('maggi aur parle g dikhao');
      expect(await openAfter(tester, 700), isTrue);
      expect(await openAfter(tester, 100), isFalse);
      voice.dispose();
    });

    testWidgets('a phone is told to leave the end to us', (tester) async {
      await voice.startListening();
      expect(mic.options!.pauseFor!.inMilliseconds, greaterThan(2350));
      // The plugin's clock runs faster and faster, so it gets nothing to do.
      expect(mic.allowed!.inMinutes, greaterThan(1));
      await voice.cancelListening();
      await voice.startListening(hold: true);
      expect(mic.options!.pauseFor, isNull, reason: 'the finger ends it');
      await voice.cancelListening();
    });

    testWidgets('goes on where a phone ends it in the middle', (tester) async {
      var ended = 0;
      await voice.startListening(onFinalResult: () => ended++);
      mic.hear('20 maggi aur');
      await tester.pump(const Duration(milliseconds: 900));
      mic.hear('20 maggi aur', isFinal: true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(ended, 0);
      expect(mic.sessions, 2);
      expect(voice.isListening, isTrue);
      mic.hear('10 pepsi add karo');
      expect(voice.liveTranscript, '20 maggi aur 10 pepsi add karo');
      await tester.pump(const Duration(milliseconds: 900));
      expect(ended, 1);
      final heard = voice.stopListening();
      await tester.pump(const Duration(seconds: 2));
      expect(await heard, '20 maggi aur 10 pepsi add karo');
    });

    testWidgets('but not for ever', (tester) async {
      for (final timeout in [false, true]) {
        var ended = 0;
        mic.sessions = 0;
        await voice.startListening(onFinalResult: () => ended++);
        mic.hear('20 maggi aur', isFinal: true);
        await tester.pump(const Duration(milliseconds: 100));
        expect((ended, mic.sessions), (0, 2));
        if (timeout) mic.fail('error_speech_timeout');
        await tester.pump(const Duration(milliseconds: 2500));
        expect((ended, mic.sessions), (1, 2), reason: '$timeout');
        final heard = voice.stopListening();
        await tester.pump(const Duration(seconds: 2));
        expect(await heard, '20 maggi aur');
        expect(voice.error, isNull);
      }
    });

    // The pretended mic does what we ask of it. The plugin has ideas of its own.
    for (final late in [false, true]) {
      testWidgets('nor by the real plugin, on a phone that is '
          '${late ? 'late' : 'quick'} to say it listens', (tester) async {
        const channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
        final phone = tester.binding.defaultBinaryMessenger;
        Future<void> tell(String method, String what) =>
            phone.handlePlatformMessage(
              channel.name,
              channel.codec.encodeMethodCall(MethodCall(method, what)),
              (_) {},
            );
        final told = <String>[];
        phone.setMockMethodCallHandler(channel, (call) async {
          told.add(call.method);
          if (call.method == 'listen' && !late) {
            await tell('notifyStatus', 'listening');
          }
          return call.method == 'locales' ? <String>[] : true;
        });
        voice = NovaVoiceService(
          speech: SpeechToText.withMethodChannel(),
          speaker: nova,
        );
        expect(await voice.startListening(onFinalResult: () {}), isTrue);
        if (late) await tell('notifyStatus', 'listening');
        // Time to think, and then a very long sentence.
        await tester.pump(const Duration(seconds: 4));
        expect(told, isNot(contains('stop')));
        var said = '';
        for (var n = 1; n <= 90; n++) {
          said = '$said word$n';
          await tell(
            'textRecognition',
            jsonEncode({
              'alternates': [
                {'recognizedWords': said, 'confidence': 0.9},
              ],
              'resultType': 0,
            }),
          );
          await tester.pump(const Duration(milliseconds: 400));
          expect(told, isNot(contains('stop')), reason: '$n words');
        }
        await tester.pump(const Duration(seconds: 1));
        expect(told, contains('stop'));
        voice.dispose();
        await tester.pump(const Duration(minutes: 6));
        phone.setMockMethodCallHandler(channel, null);
      });
    }

    testWidgets('a whole sentence is over when the phone says so', (
      tester,
    ) async {
      var ended = 0;
      await voice.startListening(onFinalResult: () => ended++);
      mic.hear('maggi kitna hai', isFinal: true);
      expect((ended, mic.sessions), (1, 1));
      await voice.cancelListening();
    });

    testWidgets('ends though the same words come again and again', (
      tester,
    ) async {
      await voice.startListening(onFinalResult: () {});
      for (var n = 0; n < 4; n++) {
        mic.hear('aaj kitna bika');
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(mic.active, isFalse);
      voice.dispose();
    });

    testWidgets('a plain yes ends sooner, unless there is more to it', (
      tester,
    ) async {
      voice.wholeAnswer = novaSaidYes;
      await voice.startListening();
      mic.hear('haan');
      expect(await openAfter(tester, 450), isTrue);
      expect(await openAfter(tester, 100), isFalse);

      // With a card waiting, a yes changes stock and is heard to the end.
      voice
        ..wholeAnswer = null
        ..careful = true;
      await voice.startListening();
      mic.hear('haan');
      expect(await openAfter(tester, 1400), isTrue);
      mic.hear('haan lekin 20');
      expect(await openAfter(tester, 1400), isTrue);
      await voice.cancelListening();
      voice.dispose();
    });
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
    await tester.pump(const Duration(seconds: 20));
    expect(mic.active, isTrue, reason: 'no pause ends it');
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

  testWidgets('a press that was meant as a tap keeps the mic it opened', (
    tester,
  ) async {
    await voice.startListening(hold: true);
    expect(await voice.startListening(onFinalResult: () {}), isTrue);
    expect(mic.sessions, 1);
    expect(mic.cancels, 0);
    await tester.pump(const Duration(milliseconds: 4900));
    expect(mic.active, isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    expect(mic.active, isFalse, reason: 'silence ends it');
    voice.dispose();
  });

  testWidgets('it does not open while the phone is locked', (tester) async {
    void turn(List<AppLifecycleState> to) =>
        to.forEach(tester.binding.handleAppLifecycleStateChanged);
    turn([
      AppLifecycleState.resumed,
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    // Nova asked something, and opens the mic for the reply.
    expect(await voice.startListening(), isFalse);
    expect(mic.sessions, 0);
    expect((voice.isListening, voice.isPreparing), (false, false));
    expect(voice.error, isNull);
    turn([
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(await voice.startListening(), isTrue);
    await voice.cancelListening();
  });

  testWidgets('two screens never have the mic open at once', (tester) async {
    await voice.startListening();
    final other = NovaVoiceService(speech: mic, speaker: nova);
    expect(await other.startListening(hold: true), isTrue);
    expect(mic.sessions, 2);
    expect(mic.cancels, 1, reason: 'the first was closed before the second');
    expect(other.error, isNull);
    other.dispose();
    voice.dispose();
  });

  testWidgets('the second voice session still hears errors', (tester) async {
    await voice.startListening();
    await voice.cancelListening();
    voice.dispose();

    final second = NovaVoiceService(speech: mic, speaker: nova);
    await second.startListening();
    mic.fail('error_network');
    expect(second.isListening, isFalse);
    expect(second.error, contains('internet'));
    second.dispose();
  });

  group('speaking', () {
    Future<void> settle(WidgetTester tester) async {
      for (var n = 0; n < 5; n++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
    }

    testWidgets('starts with the words, and is heard a moment later', (
      tester,
    ) async {
      unawaited(voice.speak('Milk is low. Order 34.', messageId: 'a'));
      expect(voice.isSpeaking, isTrue);
      expect(voice.isAudible, isFalse);
      expect(voice.speakingMessageId, 'a');
      await settle(tester);
      expect(server.texts, ['Milk is low. Order 34.']);
      player.onSound!();
      expect(voice.isAudible, isTrue);
      player.onAt!(0, 700);
      expect(voice.spokenFraction.value, 1);
      expect(voice.mouth.value, 1);
      player.onDone!(true);
      expect(voice.isSpeaking, isFalse);
      expect(voice.speakingMessageId, isNull);
      voice.dispose();
    });

    testWidgets('a page is told nothing about the voice of another', (
      tester,
    ) async {
      final other = NovaVoiceService(speech: mic, speaker: nova);
      var news = 0;
      other.addListener(() => news++);
      unawaited(voice.speak('First answer.', messageId: 'a'));
      await settle(tester);
      player.onSound!();
      expect(other.isSpeaking, isFalse);
      expect(news, 0);

      // It speaks itself: then the first page is told that it does not any more.
      unawaited(other.speak('Second answer.', messageId: 'b'));
      await settle(tester);
      expect(voice.isSpeaking, isFalse);
      expect(other.isSpeaking, isTrue);
      expect(player.stopped, 1);
      voice.dispose();
      expect(
        other.isSpeaking,
        isTrue,
        reason: 'closing one hushes only itself',
      );
      other.dispose();
      expect(nova.isSpeaking, isFalse);
    });

    testWidgets('the mic does not open while anybody speaks', (tester) async {
      final other = NovaVoiceService(speech: mic, speaker: nova);
      unawaited(other.speak('A long story.'));
      await settle(tester);
      expect(await voice.startListening(hold: true), isTrue);
      expect(nova.isSpeaking, isFalse);
      await voice.speak('Not now.');
      expect(nova.isSpeaking, isFalse, reason: 'she does not talk over people');
      await voice.cancelListening();
      other.dispose();
      voice.dispose();
    });

    testWidgets('says why it was not heard', (tester) async {
      server.rows = (_) => Stream.fromIterable([
        {'quiet': 'resting'},
      ]);
      unawaited(voice.speak('Milk is low.'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await settle(tester);
      expect(voice.isSpeaking, isFalse);
      expect(voice.quiet, VoiceQuiet.resting);
      server.rows = null;
      unawaited(voice.speak('Milk is low.'));
      expect(voice.quiet, isNull);
      await voice.stopSpeaking();
      voice.dispose();
    });

    testWidgets('Hindi is spoken in Hindi', (tester) async {
      unawaited(
        voice.speak(
          'Milk ke 6 hain.',
          speech: const NovaSpeech('Milk के 6 हैं।', 'hi-IN'),
        ),
      );
      await settle(tester);
      expect(server.asked.single.single.text, 'Milk के 6 हैं।');
      expect(server.asked.single.single.lang, 'hi-IN');
      await voice.stopSpeaking();
      voice.dispose();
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
      unawaited(voice.speak('x', speech: const NovaSpeech('ठीक है', 'hi-IN')));
      expect(NovaEar.current, NovaEar.hindi);
      // The English of a page that reads itself out says nothing about people.
      for (var n = 0; n < 4; n++) {
        unawaited(
          voice.speak(
            'x',
            speech: NovaSpeech.all(const [NovaSpeech('Your shop.', 'en-IN')]),
          ),
        );
      }
      expect(NovaEar.current, NovaEar.hindi);
      NovaEar.follow('en-IN');
      expect(NovaEar.current, NovaEar.hindi, reason: 'one English line');
      NovaEar.follow('en-IN');
      NovaEar.follow('en-IN');
      expect(NovaEar.current, NovaEar.english);
      NovaEar.follow('hi-IN');
      expect(NovaEar.current, NovaEar.hindi);
      await NovaEar.choose(NovaEar.english);
      unawaited(voice.speak('x', speech: const NovaSpeech('ठीक है', 'hi-IN')));
      expect(NovaEar.current, NovaEar.english);
      await voice.stopSpeaking();
      voice.dispose();
    });
  });

  test('Hindi is known by its words, in either script', () {
    for (final said in [
      'aaj kitna bika',
      'Sharma ka hisaab',
      'maggi khatam hai',
      'आज कितना बिका',
      'low stock dikhao',
      'maggi add kar do',
      'bill bana do',
      'rate badal do',
      'reports kholo',
      'Kal ka hisaab',
    ]) {
      expect(isHindi(said), isTrue, reason: said);
    }
    for (final said in [
      'what did I sell today',
      'show me the low stock',
      'add 20 Maggi to the shop',
      'who has to pay me',
      'remind Abhi to pay',
      'orders from Gaya',
      'add 5 iPhone SE',
      'ya show me',
      '',
    ]) {
      expect(isHindi(said), isFalse, reason: said);
    }
  });

  test('the server goes by the same words', () {
    final list = RegExp(
      r'_MARKERS = frozenset\(\{(.*?)\}\)',
      dotAll: true,
    ).firstMatch(File('rag_backend/language.py').readAsStringSync())!.group(1)!;
    final words = [
      for (final word in RegExp('"([a-z]+)"').allMatches(list)) word.group(1)!,
    ];
    expect(words.length, greaterThan(100));
    expect(words.toSet().difference(onlyInHindi), isEmpty);
    expect(onlyInHindi.difference(words.toSet()), isEmpty);
  });

  test('a word that could be either keeps the language of the talk', () {
    for (final before in [true, false]) {
      expect(answersInHindi('reports kholo', before: before), isTrue);
      expect(answersInHindi('open the reports', before: before), isFalse);
      expect(answersInHindi('Maggi 70g', before: before), before);
      expect(answersInHindi('reports', before: before), before);
      expect(answersInHindi(null, before: before), before);
    }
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

    test('keeps sums as they are written, and the server says them', () {
      // Word for word the same as on the screen, so that they can light up.
      expect(
        NovaVoiceService.spokenSummary('You are owed **₹12,500.00**.'),
        'You are owed ₹12,500.00.',
      );
    });
  });
}
