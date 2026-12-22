import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/ai/ask_ai_launcher.dart';
import 'package:stock_management/screens/ai/nova_voice_sheet.dart';
import 'package:stock_management/screens/ai/widgets/nova_bot_button.dart';
import 'package:stock_management/screens/ai/widgets/nova_orb.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/services/nova_voices.dart';

class _Voice extends NovaVoiceService {
  bool listening = false;
  bool held = false;
  bool disposed = false;
  String words = '';
  String? problem;

  /// What the recogniser still owes when the finger lifts.
  Future<void>? lastWords;
  int cancels = 0;
  int stops = 0;

  @override
  bool get isListening => listening;
  @override
  String get liveTranscript => words;
  @override
  String? get error => problem;

  @override
  Future<bool> startListening({
    VoidCallback? onFinalResult,
    Duration listenFor = const Duration(seconds: 30),
    Duration pauseFor = const Duration(seconds: 5),
    bool hold = false,
  }) async {
    held = hold;
    listening = true;
    notifyListeners();
    return true;
  }

  @override
  Future<String> stopListening() async {
    stops++;
    if (lastWords case final late?) await late;
    listening = false;
    if (words.isEmpty) problem = NovaVoiceService.nothingHeard;
    notifyListeners();
    return words;
  }

  @override
  Future<void> cancelListening() async {
    cancels++;
    listening = false;
    notifyListeners();
  }

  @override
  Future<void> speak(
    String rawText, {
    String? messageId,
    NovaSpeech? speech,
  }) async {}
  @override
  Future<void> stopSpeaking() async {}
  @override
  Future<void> prepare() async {}

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

void main() {
  /// The real button opening the real thing, under a real Navigator: the bug
  /// this guards against only exists between the three of them.
  Future<TestGesture> hold(WidgetTester tester, _Voice voice) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            floatingActionButton: NovaBotButton(
              isWide: false,
              onTapChat: () {},
              onHoldVoice: (session) => openNovaVoice(
                context,
                holdSession: session,
                voiceService: voice,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(NovaBotButton)),
    );
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 200));
    return finger;
  }

  testWidgets('keeps listening for as long as the button is held', (
    tester,
  ) async {
    final voice = _Voice();
    final finger = await hold(tester, voice);
    expect(voice.held, isTrue);
    expect(find.text('Listening…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(voice.listening, isTrue);
    expect(voice.cancels, 0);

    await finger.moveBy(const Offset(-100, 0));
    await finger.up();
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('letting go asks what was said', (tester) async {
    final voice = _Voice();
    final finger = await hold(tester, voice);
    voice.words = 'what is running low';
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Listening…'), findsNothing);
    expect(find.byType(NovaVoiceSheet), findsOneWidget);
    expect(find.textContaining('what is running low'), findsOneWidget);
    expect(voice.disposed, isFalse, reason: 'the sheet took it over');

    await tester.tap(find.byTooltip('Close voice assistant'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(voice.disposed, isTrue);
  });

  testWidgets('sliding away and letting go asks nothing', (tester) async {
    final voice = _Voice()..words = 'never mind';
    final finger = await hold(tester, voice);
    await finger.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(find.text('Let go to cancel'), findsOneWidget);

    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(voice.cancels, 1);
    expect(find.byType(NovaVoiceSheet), findsNothing);
    expect(find.text('Let go to cancel'), findsNothing);
    expect(voice.disposed, isTrue);
  });

  testWidgets('hearing nothing says so, with a mic to try again', (
    tester,
  ) async {
    final voice = _Voice();
    final finger = await hold(tester, voice);
    await tester.pump(const Duration(seconds: 1));
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NovaVoiceSheet), findsOneWidget);
    expect(find.text(NovaVoiceService.nothingHeard), findsOneWidget);
    expect(voice.listening, isFalse);

    // Holding again at once has to work: it used to do nothing for two seconds.
    // Anywhere on the panel will do, so not on the mic.
    final again = await tester.startGesture(
      tester.getCenter(find.text(NovaVoiceService.nothingHeard)) +
          const Offset(0, 90),
    );
    await tester.pump(const Duration(milliseconds: 260));
    expect(voice.listening, isTrue);
    await again.up();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a press too short to speak in leaves the mic open', (
    tester,
  ) async {
    final voice = _Voice();
    final finger = await hold(tester, voice);
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NovaVoiceSheet), findsOneWidget);
    expect(voice.stops, 0);
    expect(voice.listening, isTrue);
    expect(voice.held, isFalse, reason: 'a pause ends it now, not a finger');
  });

  testWidgets('nothing moves when the finger lifts', (tester) async {
    final voice = _Voice();
    final finger = await hold(tester, voice);
    await tester.pump(const Duration(milliseconds: 400));
    voice
      ..words = 'mango drink kitna'
      ..lastWords = Future.delayed(
        const Duration(milliseconds: 300),
        () => voice.words = 'mango drink kitna hai',
      );
    final face = find.byWidgetPredicate((w) => w is NovaOrb && w.size > 40);
    final before = tester.getRect(face);
    await finger.up();
    // While the last words come in, through the hand-over, and after it.
    for (var ms = 0; ms < 600; ms += 20) {
      await tester.pump(const Duration(milliseconds: 20));
      for (final e in face.evaluate()) {
        final box = e.renderObject! as RenderBox;
        final top = box.localToGlobal(Offset.zero);
        expect((top - before.topLeft).distance, lessThan(4), reason: '$ms ms');
        expect(box.size.width, before.width, reason: '$ms ms');
      }
    }
    expect(face, findsOneWidget);
    expect(find.byType(NovaVoiceSheet), findsOneWidget);
    expect(find.textContaining('mango drink kitna hai'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the button going away calls the hold off', (tester) async {
    final voice = _Voice();
    await hold(tester, voice);
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(voice.cancels, 1);
    expect(find.text('Listening…'), findsNothing);
  });
}
