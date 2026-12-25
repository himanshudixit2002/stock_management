import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_scan_words.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/chat_message.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/screens/ai/ai_chat_screen.dart';
import 'package:stock_management/screens/ai/ask_ai_launcher.dart';
import 'package:stock_management/screens/ai/nova_voice_sheet.dart';
import 'package:stock_management/screens/ai/widgets/chat_payload_cards.dart';
import 'package:stock_management/screens/ai/widgets/nova_bot_button.dart';
import 'package:stock_management/screens/ai/widgets/nova_orb.dart';
import 'package:stock_management/screens/ai/widgets/nova_stage.dart';
import 'package:stock_management/screens/shop_scan/widgets/scan_talk_panel.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/services/nova_voices.dart';
import 'package:stock_management/services/voice/voice_piece.dart';
import 'package:stock_management/services/rag_api_service.dart';
import 'package:stock_management/widgets/ai/autonomous_dashboard_widget.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/tips_shop.dart';

/// In-memory fake voice engine so widget tests exercise full voice/hold UX
/// without touching Android platform channels.
class _FakeVoiceService extends NovaVoiceService {
  bool fakeListening = false;
  bool fakeSpeaking = false;
  double fakeLevel = 0.0;
  String fakeTranscript = '';
  String? fakeError;
  String? lastSpoken;
  bool cancelled = false;
  int startCalls = 0;

  @override
  bool get isListening => fakeListening;

  @override
  bool get isSpeaking => fakeSpeaking;

  @override
  double get soundLevel => fakeLevel;

  @override
  String get liveTranscript => fakeTranscript;

  @override
  String? get error => fakeError;

  @override
  Future<bool> startListening({
    VoidCallback? onFinalResult,
    Duration listenFor = const Duration(seconds: 30),
    Duration pauseFor = const Duration(seconds: 5),
    bool hold = false,
  }) async {
    startCalls++;
    cancelled = false;
    fakeListening = true;
    notifyListeners();
    return true;
  }

  @override
  Future<String> stopListening() async {
    fakeListening = false;
    fakeLevel = 0;
    notifyListeners();
    return fakeTranscript.trim();
  }

  @override
  Future<void> cancelListening() async {
    cancelled = true;
    fakeListening = false;
    fakeTranscript = '';
    fakeLevel = 0;
    notifyListeners();
  }

  @override
  Future<void> speak(
    String rawText, {
    String? messageId,
    NovaSpeech? speech,
  }) async {
    lastSpoken = NovaVoiceService.spokenSummary(rawText);
    lastLang = speech?.lang;
    timesSpoken++;
    fakeSpeaking = true;
    notifyListeners();
  }

  int timesSpoken = 0;
  String? lastLang;
  final List<String> bridges = [];
  VoiceQuiet? fakeQuiet;

  @override
  VoiceQuiet? get quiet => fakeQuiet;

  @override
  void getReady(Iterable<NovaSpeech> lines) {}

  @override
  Future<void> bridge(NovaSpeech line) async => bridges.add(line.text);

  @override
  Future<void> stopSpeaking() async {
    fakeSpeaking = false;
    notifyListeners();
  }

  @override
  void clearError() {
    fakeError = null;
    notifyListeners();
  }
}

void main() {
  group('NovaVoiceService.spokenSummary', () {
    test('strips tags, tables and code blocks', () {
      const raw = '''
**Low stock** alert: ₹500 → ₹750.
[STATS: {"total": 10}]
```dart
print("hidden");
```
| Item | Qty |
| --- | --- |
| Apples | 2 |
''';
      final spoken = NovaVoiceService.spokenSummary(raw);
      expect(spoken, contains('Low stock alert: ₹500 → ₹750.'));
      expect(spoken, isNot(contains('[STATS')));
      expect(spoken, isNot(contains('print')));
      expect(spoken, isNot(contains('|')));
      expect(spoken, isNot(contains('**')));
    });

    test('gives a calm cue when the reply is only a markdown table', () {
      const raw = '| Item | Qty |\n| --- | --- |\n| Rice | 4 |';
      expect(
        NovaVoiceService.spokenSummary(raw),
        'I put the details in a table on your screen.',
      );
    });
  });

  group('NovaBotButton', () {
    testWidgets('tap opens chat and hold activates then releases voice', (
      tester,
    ) async {
      var chatTaps = 0;
      NovaHoldSession? session;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: NovaBotButton(
                isWide: false,
                onTapChat: () => chatTaps++,
                onHoldVoice: (s) => session = s,
              ),
            ),
          ),
        ),
      );
      addTearDown(() => session?.dispose());
      await tester.pump(const Duration(milliseconds: 260));

      final hitTarget = find.descendant(
        of: find.byType(NovaBotButton),
        matching: find.byType(GestureDetector),
      );
      await tester.tap(hitTarget);
      await tester.pump();
      expect(chatTaps, 1);

      final gesture = await tester.startGesture(tester.getCenter(hitTarget));
      await tester.pump(const Duration(milliseconds: 650));
      expect(session?.holdActive.value, isTrue);
      expect(session?.cancelOnRelease.value, isFalse);

      await gesture.up();
      await tester.pump();
      expect(session?.holdActive.value, isFalse);
      expect(session?.cancelOnRelease.value, isFalse);
    });

    testWidgets('sliding left during hold flags cancelOnRelease', (
      tester,
    ) async {
      NovaHoldSession? session;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: NovaBotButton(
                isWide: true,
                onTapChat: () {},
                onHoldVoice: (s) => session = s,
              ),
            ),
          ),
        ),
      );
      addTearDown(() => session?.dispose());
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(NovaBotButton)),
      );
      await tester.pump(const Duration(milliseconds: 650));
      await gesture.moveBy(const Offset(-90, 0));
      await tester.pump();
      expect(session?.cancelOnRelease.value, isTrue);

      await gesture.up();
      await tester.pump();
    });
  });

  group('NovaVoiceSheet', () {
    testWidgets('release sends transcript, speaks reply, and hands off to chat', (
      tester,
    ) async {
      final voice = _FakeVoiceService();
      addTearDown(voice.dispose);
      List<ChatMessage>? handedOff;
      String? askedQuestion;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: NovaVoiceSheet(
              startListening: false,
              voiceService: voice,
              contextBuilder: (_) async => '',
              askStream:
                  (
                    q, {
                    String context = '',
                    List<Map<String, String>> history = const [],
                    String? actionId,
                  }) async* {
                    askedQuestion = q;
                    yield {
                      'type': 'done',
                      'response': const RagResponse(
                        '**Apples** are running low with 4 left.\n\n'
                        '| Product | Stock |\n| --- | --- |\n| Apples | 4 |\n\n'
                        '> **Heads-up:** 3 batches expire soon.',
                      ),
                    };
                  },
              onOpenChat: (turns) => handedOff = turns,
            ),
          ),
        ),
      );
      await tester.pump();
      // Holding the orb itself works, as its label has always said.
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(NovaOrb)),
      );
      await tester.pump(const Duration(milliseconds: 260));
      expect(voice.isListening, isTrue);

      voice.fakeTranscript = 'what is running low';
      await finger.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(askedQuestion, 'what is running low');
      // What is read out is what is on screen, with its table below it and
      // the unrelated note left for the chat.
      expect(voice.lastSpoken, 'Apples are running low with 4 left.');
      expect(find.text(voice.lastSpoken!), findsOneWidget);
      expect(find.text('Stock'), findsOneWidget);
      expect(find.textContaining('Heads-up'), findsNothing);

      // Asking again fades the old answer without taking it away.
      double answerOpacity() => tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.text(voice.lastSpoken!),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity;
      expect(answerOpacity(), 1);
      final again = await tester.startGesture(
        tester.getCenter(find.byType(NovaOrb)),
      );
      await tester.pump(const Duration(milliseconds: 260));
      expect(answerOpacity(), lessThan(0.5));
      await again.moveBy(const Offset(-100, 0));
      await again.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(voice.cancelled, isTrue);
      expect(answerOpacity(), 1);

      await tester.tap(find.text('Open chat'));
      await tester.pump();
      expect(handedOff, hasLength(2));
      expect(handedOff!.first.text, 'what is running low');

      // Drain happy timer so no pending timers remain.
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('barcodes only show where names are the same', (tester) async {
      Future<void> show(List<Map<String, dynamic>> options) =>
          tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: ChatClarificationChips(
                  options: options,
                  onSelected: (_) {},
                ),
              ),
            ),
          );
      await show([
        {'name': 'Milk', 'barcode': '111', 'stock': 6},
        {'name': 'Curd', 'barcode': '222', 'stock': 9},
      ]);
      expect(find.text('Milk · 6 in stock'), findsOneWidget);
      await show([
        {'name': 'Milk', 'barcode': '111', 'stock': 6},
        {'name': 'Milk', 'barcode': '222', 'stock': 9},
      ]);
      expect(find.text('Milk · 111 · 6 in stock'), findsOneWidget);
      expect(find.text('Milk · 222 · 9 in stock'), findsOneWidget);
    });

    testWidgets('a question from Nova opens the mic for the answer', (
      tester,
    ) async {
      final voice = _FakeVoiceService();
      addTearDown(voice.dispose);
      final asked = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: NovaVoiceSheet(
              startListening: false,
              question: 'milk kitna hai',
              voiceService: voice,
              contextBuilder: (_) async => '',
              askStream:
                  (
                    q, {
                    String context = '',
                    List<Map<String, String>> history = const [],
                    String? actionId,
                  }) async* {
                    asked.add(q);
                    yield {
                      'type': 'done',
                      'response': asked.length == 1
                          ? const RagResponse(
                              '**Milk** ke **6** hain. **40** mangwa loon?',
                              expectsReply: true,
                              speech: NovaSpeech('Milk के 6 हैं।', 'hi-IN'),
                            )
                          : const RagResponse('Ho gaya!'),
                    };
                  },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Haan, karo'), findsOneWidget);
      expect(voice.isListening, isFalse, reason: 'she is still talking');

      await voice.stopSpeaking();
      await tester.pump(const Duration(milliseconds: 300));
      expect(voice.isListening, isTrue);

      voice.fakeTranscript = 'haan';
      await tester.tap(find.byType(NovaOrb));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(asked, ['milk kitna hai', 'haan']);

      await voice.stopSpeaking();
      await tester.pump(const Duration(milliseconds: 600));
      expect(voice.isListening, isFalse, reason: 'nothing was asked');
      await tester.pump(const Duration(seconds: 2));
    });

    /// What a screen reader was given to say.
    List<String> told(WidgetTester tester) => [
      for (final news in tester.takeAnnouncements()) news.message,
    ];

    /// The sheet, with an answer that comes when [answer] says so.
    Future<_FakeVoiceService> ask(
      WidgetTester tester,
      Future<RagResponse> answer, {
      String question = 'what did I sell today',
    }) async {
      final voice = _FakeVoiceService();
      addTearDown(voice.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: NovaVoiceSheet(
              startListening: false,
              question: question,
              voiceService: voice,
              contextBuilder: (_) async => '',
              askStream:
                  (
                    q, {
                    String context = '',
                    List<Map<String, String>> history = const [],
                    String? actionId,
                  }) async* {
                    yield {'type': 'done', 'response': await answer};
                  },
            ),
          ),
        ),
      );
      await tester.pump();
      return voice;
    }

    testWidgets('over a long wait she says once that she is looking', (
      tester,
    ) async {
      final answer = Completer<RagResponse>();
      final voice = await ask(tester, answer.future);
      await tester.pump(const Duration(milliseconds: 1900));
      expect(voice.bridges, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      expect(voice.bridges, ['Let me look.']);
      await tester.pump(const Duration(seconds: 9));
      expect(voice.bridges, hasLength(1));
      answer.complete(const RagResponse('You sold **₹500** today.'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(voice.lastSpoken, 'You sold ₹500 today.');
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('in the language of the question', (tester) async {
      for (final question in ['aaj kitna bika', 'आज कितना बिका']) {
        final answer = Completer<RagResponse>();
        final voice = await ask(tester, answer.future, question: question);
        await tester.pump(const Duration(milliseconds: 2100));
        expect(voice.bridges, ['देख रही हूँ।']);
        answer.complete(const RagResponse('Aaj **₹500** ki bikri hui.'));
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpWidget(const SizedBox());
      }
    });

    for (final (question, no, said, lang) in const [
      (
        'sharma ne 500 diye',
        'nahi',
        'Theek hai, chhod diya. Kuch nahi badla.',
        'hi-IN',
      ),
      ('sharma paid 500', 'no', 'Cancelled. Nothing was changed.', 'en-IN'),
    ]) {
      testWidgets('what the app does itself is told in $lang, too', (
        tester,
      ) async {
        final voice = await ask(
          tester,
          Future.value(
            RagResponse(
              'Likh doon?',
              pendingAction: const {
                'tool': 'record_payment',
                'runs': 'app',
                'title': 'Payment',
              },
              speech: NovaSpeech('लिख दूँ?', lang),
            ),
          ),
          question: question,
        );
        await tester.pump(const Duration(milliseconds: 300));
        await voice.stopSpeaking();
        await tester.tap(find.byType(NovaOrb));
        await tester.pump();
        voice.fakeTranscript = no;
        await tester.tap(find.byType(NovaOrb));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(voice.lastSpoken, said);
        expect(voice.lastLang, lang);
        expect(find.text(said), findsOneWidget);
        expect(told(tester), isEmpty, reason: 'that would be two voices');
        await tester.pump(const Duration(seconds: 2));
      });
    }

    testWidgets('a screen reader says what she cannot', (tester) async {
      final answer = Completer<RagResponse>();
      final voice = await ask(tester, answer.future);
      voice.fakeQuiet = VoiceQuiet.offline;
      answer.complete(const RagResponse('You sold **₹500** today.'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(told(tester), ['You sold ₹500 today.']);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('and never reads out what she is saying', (tester) async {
      final semantics = tester.ensureSemantics();
      final voice = _FakeVoiceService()..fakeSpeaking = true;
      addTearDown(voice.dispose);
      Future<bool> isRead(String text, Widget child) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: child),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final node = tester.getSemantics(find.text(text));
        return node.flagsCollection.isLiveRegion;
      }

      Widget stage({required bool speaking}) =>
          NovaStageStatus(label: 'Tap to stop', speaking: speaking);
      Widget panel() => ScanTalkPanel(
        key: UniqueKey(),
        voice: voice,
        words: const ShopScanWords(ScanLanguage.english),
        asked: 'What is the price?',
        heard: '',
        isHearing: false,
      );

      expect(await isRead('Tap to stop', stage(speaking: true)), isFalse);
      expect(await isRead('Tap to stop', stage(speaking: false)), isTrue);
      expect(await isRead('What is the price?', panel()), isFalse);
      // The mic is open now, and would hear the screen reader.
      voice.fakeSpeaking = false;
      expect(await isRead('What is the price?', panel()), isFalse);
      voice.fakeQuiet = VoiceQuiet.offline;
      expect(await isRead('What is the price?', panel()), isTrue);
      semantics.dispose();
    });

    testWidgets('a quick answer needs no such words, and a mute one none', (
      tester,
    ) async {
      final quick = await ask(
        tester,
        Future.value(const RagResponse('You sold **₹500** today.')),
      );
      await tester.pump(const Duration(seconds: 4));
      expect(quick.bridges, isEmpty);

      await tester.pumpWidget(const SizedBox());
      final answer = Completer<RagResponse>();
      final muted = await ask(tester, answer.future);
      await tester.tap(find.text('Voice on'));
      await tester.pump(const Duration(seconds: 4));
      expect(muted.bridges, isEmpty);
      answer.complete(const RagResponse('You sold **₹500** today.'));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('an answer can be heard again', (tester) async {
      final voice = await ask(
        tester,
        Future.value(const RagResponse('You sold **₹500** today.')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(voice.timesSpoken, 1);
      await voice.stopSpeaking();
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.byKey(const Key('nova-hear-again')));
      await tester.pump();
      expect(voice.timesSpoken, 2);
      expect(voice.lastSpoken, 'You sold ₹500 today.');
      expect(voice.isListening, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the mic is open as soon as her question is over', (
      tester,
    ) async {
      final voice = await ask(
        tester,
        Future.value(
          const RagResponse('**Milk** ke 6 hain. 40 loon?', expectsReply: true),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(voice.isListening, isFalse);
      await voice.stopSpeaking();
      await tester.pump(const Duration(milliseconds: 100));
      expect(voice.isListening, isTrue);
      expect(voice.careful, isFalse);
      expect(voice.wholeAnswer!('haan'), isTrue);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('where she cannot speak, the page says so', (tester) async {
      final voice = await ask(
        tester,
        Future.value(const RagResponse('You sold **₹500** today.')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      voice.fakeQuiet = VoiceQuiet.offline;
      await voice.stopSpeaking();
      await tester.pump(const Duration(seconds: 2));
      expect(find.text(VoiceQuiet.offline.words), findsOneWidget);
      expect(find.textContaining('₹500'), findsOneWidget);
    });

    testWidgets('a change that is said waits for a yes on a card', (
      tester,
    ) async {
      final voice = _FakeVoiceService();
      addTearDown(voice.dispose);
      final asked = <(String, String?)>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: NovaVoiceSheet(
              startListening: false,
              question: 'add 20 apples',
              voiceService: voice,
              contextBuilder: (_) async => '',
              askStream:
                  (
                    q, {
                    String context = '',
                    List<Map<String, String>> history = const [],
                    String? actionId,
                  }) async* {
                    asked.add((q, actionId));
                    yield {
                      'type': 'done',
                      'response': actionId == null
                          ? const RagResponse(
                              'Shall I add **20** Apples?',
                              pendingAction: {
                                'action_id': 'a1',
                                'tool': 'update_stock',
                                'product_name': 'Apples',
                                'args': {'qty_change': 20},
                                'preview': {
                                  'before': 4,
                                  'after': 24,
                                  'unit': 'pcs',
                                },
                              },
                            )
                          : const RagResponse('Done.'),
                    };
                  },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(asked, [('add 20 apples', null)]);
      // A yes would change the stock now, so it is heard to the end.
      await voice.stopSpeaking();
      await tester.tap(find.byType(NovaOrb));
      await tester.pump();
      expect(voice.careful, isTrue);
      await voice.cancelListening();
      await tester.pump(const Duration(milliseconds: 300));
      final card = find.byType(ChatConfirmCard);
      expect(card, findsOneWidget);

      await tester.tap(
        find.descendant(of: card, matching: find.byType(FilledButton)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(asked.last, ('confirm', 'a1'));
      expect(card, findsNothing);
      await tester.pump(const Duration(seconds: 2));
    });

    for (final brightness in Brightness.values) {
      testWidgets('fits a 360dp phone in ${brightness.name} mode', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final voice = _FakeVoiceService();
        addTearDown(voice.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: brightness == Brightness.dark
                ? AppTheme.darkTheme
                : AppTheme.lightTheme,
            home: Scaffold(
              body: NovaVoiceSheet(startListening: false, voiceService: voice),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(NovaOrb), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('AiChatScreen voice integration', () {
    testWidgets('has Voice mode button and hold-to-talk sends captured text', (
      tester,
    ) async {
      final voice = _FakeVoiceService();
      addTearDown(voice.dispose);
      String? sent;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AiChatScreen(
            voiceService: voice,
            contextBuilder: (_) async => '',
            askStream:
                (
                  q, {
                  String context = '',
                  List<Map<String, String>> history = const [],
                }) async* {
                  sent = q;
                  yield {
                    'type': 'done',
                    'response': const RagResponse('Stock looks good.'),
                  };
                },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byTooltip('Voice mode'), findsOneWidget);

      final mic = find.byTooltip('Tap or hold to speak');
      final gesture = await tester.startGesture(tester.getCenter(mic));
      await tester.pump(const Duration(milliseconds: 650));
      expect(voice.isListening, isTrue);

      voice.fakeTranscript = 'stock snapshot';
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(sent, 'stock snapshot');
      expect(find.text('Stock looks good.'), findsOneWidget);
      expect(voice.lastSpoken, 'Stock looks good.');
      expect(tester.takeAnnouncements(), isEmpty, reason: 'she says it');

      await tester.pump(const Duration(seconds: 2));
    });
  });

  for (final (question, said, lang) in const [
    ('customers kholo', 'Customers khol diya.', 'hi-IN'),
    ('open customers', 'Opened Customers.', 'en-IN'),
  ]) {
    testWidgets('the chat, too, says aloud that it did "$question"', (
      tester,
    ) async {
      final voice = _FakeVoiceService()..fakeTranscript = question;
      addTearDown(voice.dispose);
      final opened = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AiChatScreen(
            voiceService: voice,
            contextBuilder: (_) async => '',
            openScreen: (_, screen) {
              opened.add(screen.label);
              return 'Opened **${screen.label}**.';
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byTooltip('Tap or hold to speak')),
      );
      await tester.pump(const Duration(milliseconds: 650));
      voice.fakeTranscript = question;
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(opened, ['Customers']);
      expect((voice.lastSpoken, voice.lastLang), (said, lang));
      expect(find.text(said), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });
  }

  group('AutonomousDashboardWidget', () {
    setUpAll(setupFirebaseForTests);

    Future<void> show(
      WidgetTester tester,
      TipsShop shop, {
      bool onTop = true,
      ThemeData? theme,
    }) => tester.pumpWidget(
      shop.around(
        MaterialApp(
          theme: theme ?? AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: TickerMode(
                enabled: onTop,
                child: const AutonomousDashboardWidget(),
              ),
            ),
          ),
        ),
      ),
    );

    /// Lets it slide in, so that no timer is left.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    TipsShop twoThings() =>
        TipsShop([
            TipsShop.product('Maggi', at: {'Main Store': 0}),
            TipsShop.product('Salt 1kg', at: {'Main Store': 6}),
            TipsShop.product('Rice 5kg', at: {'Main Store': 900}),
          ])
          ..sold = [
            ...TipsShop.sells('Maggi', 3),
            ...TipsShop.sells('Salt 1kg', 3),
            ...TipsShop.sells('Rice 5kg', 3),
          ];

    testWidgets('says in words what to look at, the worst first', (
      tester,
    ) async {
      final shop =
          TipsShop([
              TipsShop.product('Milk 1L', at: {'Main Store': 0}),
              TipsShop.product('Sugar 1kg', at: {'Main Store': 0}, price: 2),
              for (final (left, name) in [
                (3, 'Rice 5kg'),
                (7, 'Salt 1kg'),
                (12, 'Tea 250g'),
              ])
                TipsShop.product(name, at: {'Main Store': left}),
            ])
            ..sold = [
              for (final name in [
                'Milk 1L',
                'Sugar 1kg',
                'Rice 5kg',
                'Salt 1kg',
                'Tea 250g',
              ])
                ...TipsShop.sells(name, 3),
            ];
      await show(tester, shop, theme: AppTheme.darkTheme);
      await settle(tester);

      expect(find.text('5 things to look at'), findsOneWidget);
      expect(find.text('Finished. You sell about 3 a day.'), findsNWidgets(2));
      expect(find.text('3 left. You sell about 3 a day.'), findsOneWidget);
      expect(find.textContaining('Buy '), findsNWidgets(4));
      // One of each kind before the second of any.
      final milk = tester.getTopLeft(find.text('Milk 1L')).dy;
      final rice = tester.getTopLeft(find.text('Rice 5kg')).dy;
      final sugar = tester.getTopLeft(find.text('Sugar 1kg')).dy;
      expect(milk < rice && rice < sugar, isTrue);
      expect(find.text('Tea 250g'), findsNothing);

      await tester.tap(find.text('Show all 5'));
      await tester.pump();
      expect(find.text('Tea 250g'), findsOneWidget);
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets('is there in the first frame, and changes with the stock', (
      tester,
    ) async {
      final shop = twoThings();
      await show(tester, shop);
      expect(find.text('2 things to look at'), findsOneWidget);
      expect(find.byKey(const ValueKey('all-clear')), findsNothing);

      shop
        ..products = [
          for (final p in shop.products)
            TipsShop.product(p.name, at: {'Main Store': 900}),
        ]
        ..tell();
      await tester.pump();
      expect(find.text('All good'), findsOneWidget);
      expect(find.byKey(const ValueKey('all-clear')), findsOneWidget);
      expect(shop.loads, isEmpty, reason: 'nothing had to be asked for');
      await settle(tester);
    });

    testWidgets('does not say all is good when nobody wrote down a sale', (
      tester,
    ) async {
      for (final products in [
        <ProductModel>[],
        [TipsShop.product('Maggi')],
      ]) {
        await show(tester, TipsShop(products));
        await settle(tester);
        expect(find.text('Nothing to look at yet'), findsOneWidget);
        expect(find.byKey(const ValueKey('all-clear')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('is looking only while the list is on its way', (tester) async {
      final all = twoThings();
      final shop = TipsShop([])
        ..loading = true
        ..letGo = true;
      await show(tester, shop);
      expect(find.text('Nova is looking at your stock…'), findsOneWidget);

      // The first part of a big shop is enough to begin with.
      shop
        ..products = [...all.products.take(1)]
        ..sold = all.sold
        ..tell();
      await tester.pump();
      expect(find.text('1 thing to look at'), findsOneWidget);

      shop
        ..products = all.products
        ..loading = false
        ..letGo = false
        ..tell();
      await tester.pump();
      expect(find.text('2 things to look at'), findsOneWidget);
      await settle(tester);
    });

    testWidgets('reads the list again when asked, and keeps what it said', (
      tester,
    ) async {
      final shop = twoThings();
      await show(tester, shop);
      await settle(tester);
      await tester.tap(find.byTooltip('Look again'));
      await tester.pump();
      expect(shop.loads, [true]);
      expect(find.text('2 things to look at'), findsOneWidget);
      expect(find.text('Nova is looking at your stock…'), findsNothing);
      // Once is enough.
      await tester.tap(find.byTooltip('Look again'));
      await tester.pump();
      expect(shop.loads, hasLength(1));
    });

    testWidgets('does not go by an old list after goods came in', (
      tester,
    ) async {
      final order = PurchaseOrderModel(
        id: 'o',
        vendorId: 'v',
        status: POStatus.sent,
        items: [POItem(productId: 'Maggi', quantity: 200)],
        expectedDate: TipsShop.day(0),
        createdAt: TipsShop.day(-3),
        updatedAt: TipsShop.day(-3),
      );
      final shop = twoThings()..orders = [order];
      await show(tester, shop);
      expect(find.text('Finished. 200 are on the way.'), findsOneWidget);

      // Received: the order is done at once, the list of products was dropped
      // and still says there are none.
      shop
        ..orders = [order.copyWith(status: POStatus.received)]
        ..letGo = true
        ..tell();
      await tester.pump();
      await tester.pump();
      expect(shop.loads, [false], reason: 'somebody has to read it again');
      expect(find.text('Finished. 200 are on the way.'), findsOneWidget);

      shop
        ..products = [
          TipsShop.product('Maggi', at: {'Main Store': 200}),
          ...shop.products.skip(1),
        ]
        ..letGo = false
        ..loading = false
        ..tell();
      await tester.pump();
      expect(find.text('1 thing to look at'), findsOneWidget);
      expect(find.text('Maggi'), findsNothing);
      await settle(tester);
    });

    testWidgets('waits while another page lies over it', (tester) async {
      final shop = twoThings();
      await show(tester, shop);
      await show(tester, shop, onTop: false);
      shop
        ..products = [...shop.products.skip(1)]
        ..tell();
      await tester.pump();
      expect(find.text('2 things to look at'), findsOneWidget);
      await show(tester, shop);
      expect(find.text('1 thing to look at'), findsOneWidget);
      await settle(tester);
    });
  });
}
