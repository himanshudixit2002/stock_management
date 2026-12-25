import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/ai/nova_voice_sheet.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/services/nova_voices.dart';
import 'package:stock_management/services/rag_api_service.dart';
import 'package:stock_management/services/voice/nova_speaker.dart';
import 'package:stock_management/services/voice/voice_piece.dart';

import '../helpers/fake_voice.dart';

/// A phone on which somebody is on a call.
class _OnACall extends QuietPhone {
  @override
  Future<VoiceQuiet?> hold(VoidCallback onLost) async => VoiceQuiet.call;
}

/// Talking with Nova on her page, with everything of the app that is behind it.
/// Only the server, the loudspeaker and the mic are pretended.
void main() {
  late PretendMic mic;
  late PretendServer server;
  late PretendPlayer player;
  late NovaSpeaker nova;
  late NovaVoiceService voice;

  void begin([QuietPhone? phone]) {
    SharedPreferences.setMockInitialValues({});
    NovaEar.resetForTest();
    mic = PretendMic();
    server = PretendServer();
    player = PretendPlayer();
    nova = pretendSpeaker(server, player, focus: phone);
    voice = NovaVoiceService(speech: mic, speaker: nova);
  }

  setUp(begin);

  Future<void> settle(WidgetTester tester) async {
    for (var n = 0; n < 4; n++) {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    await tester.pump(const Duration(milliseconds: 1));
  }

  /// Her page. Each question that is asked waits for its [answers].
  Future<List<String>> open(
    WidgetTester tester,
    List<Completer<RagResponse>> answers, {
    String question = 'maggi kitna hai',
  }) async {
    final asked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: NovaVoiceSheet(
            startListening: false,
            question: question,
            voiceService: voice,
            disposeVoice: true,
            contextBuilder: (_) async => '',
            askStream:
                (
                  q, {
                  String context = '',
                  List<Map<String, String>> history = const [],
                  String? actionId,
                }) async* {
                  final answer = answers[asked.length];
                  asked.add(q);
                  yield {'type': 'done', 'response': await answer.future};
                },
          ),
        ),
      ),
    );
    await settle(tester);
    return asked;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  }

  const milk = RagResponse(
    'Milk ke **6** hain. 40 mangwa loon?',
    expectsReply: true,
    speech: NovaSpeech('Milk के 6 हैं। 40 मंगवा लूँ?', 'hi-IN'),
  );

  testWidgets('after "let me look" the mic still opens for the reply', (
    tester,
  ) async {
    final answer = Completer<RagResponse>();
    await open(tester, [answer]);
    await tester.pump(const Duration(milliseconds: 2100));
    await settle(tester);
    expect(player.begun, 1, reason: 'she says that she is looking');
    player.onSound!();
    answer.complete(milk);
    await settle(tester);
    expect(player.begun, 1, reason: 'and is let finish');
    player.onDone!(true);
    await settle(tester);
    expect(player.begun, 2, reason: 'now the answer');
    player.onSound!();
    await tester.pump(const Duration(milliseconds: 300));
    expect(mic.sessions, 0, reason: 'she is still asking');
    player.onDone!(true);
    await tester.pump(const Duration(milliseconds: 60));
    await settle(tester);
    expect(mic.sessions, 1);
    await close(tester);
  });

  testWidgets('during a call the mic does not open by itself', (tester) async {
    begin(_OnACall());
    await open(tester, [Completer()..complete(milk)]);
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    expect(find.text(VoiceQuiet.call.words), findsOneWidget);
    expect(mic.sessions, 0, reason: 'a "haan" to the caller is no yes to her');
    await close(tester);
  });

  testWidgets('she stops when the next thing is asked', (tester) async {
    final second = Completer<RagResponse>();
    final asked = await open(tester, [
      Completer()..complete(
        const RagResponse(
          'Which one?',
          clarificationOptions: [
            {'name': 'Maggi 70g'},
            {'name': 'Maggi 140g'},
          ],
        ),
      ),
      second,
    ]);
    player.onSound!();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Maggi 70g'));
    await settle(tester);
    expect(asked, ['maggi kitna hai', 'Maggi 70g']);
    expect(voice.isSpeaking, isFalse, reason: 'that question is answered');
    second.complete(const RagResponse('**48** left.'));
    await settle(tester);
    expect(player.begun, 2);
    player.onDone!(true);
    await close(tester);
  });

  testWidgets('"Hear again" cannot be pressed while it is not there', (
    tester,
  ) async {
    await open(tester, [
      Completer()..complete(const RagResponse('**48** left.')),
    ]);
    player.onSound!();
    await tester.pump(const Duration(milliseconds: 300));
    final again = find.byKey(const Key('nova-hear-again'));
    await tester.tap(again, warnIfMissed: false);
    await settle(tester);
    expect(player.begun, 1, reason: 'she would begin all over');
    player.onDone!(true);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(again);
    await settle(tester);
    expect(player.begun, 2);
    player.onDone!(true);
    await close(tester);
  });
}
