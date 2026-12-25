import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/nova_clip_player.dart';
import 'package:stock_management/services/nova_voices.dart';
import 'package:stock_management/services/voice/nova_speaker.dart';
import 'package:stock_management/services/voice/voice_files.dart';
import 'package:stock_management/services/voice/voice_focus.dart';
import 'package:stock_management/services/voice/voice_piece.dart';
import 'package:stock_management/services/voice/voice_player.dart';

import '../../helpers/fake_voice.dart';

const milk = NovaSpeech('Milk के 6 पीस बचे हैं', 'hi-IN');
const shop = NovaSpeech('What is your shop called?', 'en-IN', same: true);

class _Files implements VoiceFiles {
  final Map<String, String> kept = {};
  @override
  Future<String?> read(String name) async => kept[name];
  @override
  Future<void> write(String name, String text) async => kept[name] = text;
  @override
  Future<void> clear() async => kept.clear();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PretendServer server;
  late PretendPlayer player;
  late NovaSpeaker nova;
  final page = Object(), other = Object();

  setUp(() {
    server = PretendServer();
    player = PretendPlayer();
    nova = pretendSpeaker(server, player);
  });

  /// A test at whose end she is quiet, as she is when a page is closed.
  void talk(String what, Future<void> Function(WidgetTester tester) test) =>
      testWidgets(what, (tester) async {
        await test(tester);
        await nova.hush();
      });

  /// Lets everything that waits for nothing happen. A stream that is given up
  /// says so outside the pretended time.
  Future<void> settle(WidgetTester tester) async {
    for (var n = 0; n < 4; n++) {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    await tester.pump(const Duration(milliseconds: 1));
  }

  group('one voice', () {
    talk('speaks for the page that asked, and says when it is heard', (
      tester,
    ) async {
      unawaited(nova.say(milk, by: page, id: 'a'));
      expect(nova.isSpeaking, isTrue, reason: 'with the words on the screen');
      expect((nova.by, nova.id), (page, 'a'));
      expect(nova.isAudible, isFalse);
      await settle(tester);
      expect(player.pieces, hasLength(1));
      player.onSound!();
      expect(nova.isAudible, isTrue);
      player.onDone!(true);
      expect(nova.isSpeaking, isFalse);
      expect(nova.quiet, isNull);
    });

    talk('two pages never talk over each other', (tester) async {
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      player.onSound!();
      final old = player.onDone!;
      unawaited(nova.say(shop, by: other));
      await settle(tester);
      expect(player.stopped, 1);
      expect(nova.by, other);
      old(true);
      expect(
        nova.isSpeaking,
        isTrue,
        reason: 'the end of the old line is late',
      );
    });

    talk('a page only hushes what it said itself', (tester) async {
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      await nova.hush(by: other);
      expect(nova.isSpeaking, isTrue);
      await nova.hush(by: page);
      expect(nova.isSpeaking, isFalse);
      expect(player.stopped, 1);
    });

    talk('a page that closes while it takes over is not spoken for', (
      tester,
    ) async {
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      player.onSound!();
      player.fade = Completer<void>();
      unawaited(nova.say(shop, by: other));
      expect(nova.by, other, reason: 'from now on it is about this page');
      await settle(tester);
      unawaited(nova.hush(by: other));
      player.fade!.complete();
      await settle(tester);
      expect(player.begun, 1);
      expect(nova.isSpeaking, isFalse);
    });

    talk('whoever waits for a line that was replaced waits no longer', (
      tester,
    ) async {
      var back = false;
      unawaited(nova.say(milk, by: page).then((_) => back = true));
      await settle(tester);
      expect(back, isFalse, reason: 'nothing was heard yet');
      unawaited(nova.say(shop, by: page));
      await settle(tester);
      expect(back, isTrue);
    });
  });

  group('when she cannot be heard, nobody else speaks', () {
    for (final (what, rows, why) in [
      ('no internet', null, VoiceQuiet.offline),
      (
        'the month is used up',
        [
          {'voice': 'Sulafat-1'},
          {'quiet': 'resting'},
        ],
        VoiceQuiet.resting,
      ),
      (
        'turned off',
        [
          {'quiet': 'off'},
        ],
        VoiceQuiet.off,
      ),
    ]) {
      talk(what, (tester) async {
        server.rows = (_) =>
            rows == null ? Stream.error('no route') : Stream.fromIterable(rows);
        var back = false;
        unawaited(nova.say(milk, by: page).then((_) => back = true));
        await settle(tester);
        expect(nova.isSpeaking, isFalse);
        expect(nova.quiet, why);
        expect(why.words, contains('.'));
        expect(player.pieces, isEmpty);
        expect(back, isTrue);
        // The next line is a new try.
        server.rows = null;
        unawaited(nova.say(milk, by: page));
        await settle(tester);
        expect(player.pieces, hasLength(1));
      });
    }

    talk('a server that never answers is not waited for for ever', (
      tester,
    ) async {
      server.rows = (_) => StreamController<Map<String, dynamic>>().stream;
      unawaited(nova.say(milk, by: page));
      await tester.pump(const Duration(seconds: 11));
      expect(nova.isSpeaking, isTrue, reason: 'it may only have to wake up');
      await tester.pump(const Duration(seconds: 5));
      expect(nova.isSpeaking, isFalse);
      expect(nova.quiet, VoiceQuiet.offline);
    });

    talk('what comes after she was given up on is not played', (tester) async {
      final rows = StreamController<Map<String, dynamic>>();
      server.rows = (_) => rows.stream;
      unawaited(nova.say(milk, by: page));
      await tester.pump(const Duration(milliseconds: 14100));
      expect(nova.isSpeaking, isFalse);
      rows.add(pieceRow(0, 6));
      await settle(tester);
      expect(player.pieces, isEmpty, reason: 'nobody could stop it');
      await rows.close();
    });

    talk('half a line is said as far as it goes', (tester) async {
      server.rows = (_) => Stream.fromIterable([
        pieceRow(0, 3),
        {'quiet': 'trouble'},
      ]);
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      expect(player.pieces, hasLength(1));
      expect(player.closed, isTrue);
      player.onSound!();
      player.onDone!(true);
      expect(nova.quiet, VoiceQuiet.trouble);
    });

    talk('a device that will not play it', (tester) async {
      final rows = StreamController<Map<String, dynamic>>();
      server.rows = (_) => rows.stream;
      unawaited(nova.say(milk, by: page));
      rows.add(pieceRow(0, 3));
      await settle(tester);
      player.onDone!(false);
      expect(nova.isSpeaking, isFalse);
      expect(nova.quiet, VoiceQuiet.trouble);
      // She has said that she cannot. The rest of the line may not prove her wrong.
      rows.add(pieceRow(0, 3));
      await settle(tester);
      expect(player.pieces, hasLength(1));
      await rows.close();
    });
  });

  group('in time', () {
    talk('she begins with the first piece while the rest is made', (
      tester,
    ) async {
      final rows = StreamController<Map<String, dynamic>>();
      server.rows = (_) => rows.stream;
      unawaited(nova.say(milk, by: page));
      rows.add(pieceRow(0, 2));
      await settle(tester);
      expect(player.pieces, hasLength(1));
      expect(player.closed, isFalse);
      rows
        ..add(pieceRow(0, 4))
        ..add({'line': 0, 'end': true});
      await settle(tester);
      expect(player.pieces, hasLength(2));
      expect(player.closed, isTrue);
      await rows.close();
    });

    talk('the words light up as she says them, a little ahead', (tester) async {
      server.rows = (_) => Stream.fromIterable([
        pieceRow(0, 2),
        pieceRow(0, 4),
        {'line': 0, 'end': true},
      ]);
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      player.onSound!();
      player.onAt!(0, 0);
      expect(nova.said.value, closeTo(1 / 6, .01), reason: '0.3 s ahead');
      expect(nova.level.value, 1);
      player.onAt!(0, 400);
      expect(nova.said.value, closeTo(2 / 6, .01));
      player.onAt!(1, 300);
      expect(nova.said.value, closeTo(5 / 6, .01));
      player.onAt!(1, 5000);
      expect(nova.said.value, 1);
    });

    talk('the last words light up, too, when nobody knows their time', (
      tester,
    ) async {
      // A line of six words, of which the server tells the end of four.
      server.rows = (_) => Stream.fromIterable([
        pieceRow(0, 4),
        {'line': 0, 'end': true},
      ]);
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      player.onSound!();
      player.onAt!(0, 100);
      expect(nova.said.value, closeTo(2 / 6, .01));
      player.onAt!(0, 700);
      expect(nova.said.value, 1);
    });

    talk('several lines are one talk, with a breath between them', (
      tester,
    ) async {
      final all = NovaSpeech.all(const [NovaSpeech('Parle G.', 'en-IN'), shop]);
      expect(all.text, 'Parle G. What is your shop called?');
      unawaited(nova.say(all, by: page));
      await settle(tester);
      expect(player.breaths, [false, true]);
      player.onSound!();
      player.onAt!(1, 0);
      expect(nova.said.value, closeTo(3 / 7, .01));
    });

    talk('"let me look" is let finish before the answer', (tester) async {
      const look = NovaSpeech('देख रही हूँ।', 'hi-IN', same: true);
      unawaited(nova.say(look, by: page, bridge: true));
      await settle(tester);
      player.onSound!();
      final over = player.onDone!;
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      expect(player.begun, 1, reason: 'half a sentence sounds like a mistake');
      over(true);
      await settle(tester);
      expect(player.begun, 2);
      expect(player.stopped, 0);
    });

    talk('another page does not wait for it', (tester) async {
      const look = NovaSpeech('देख रही हूँ।', 'hi-IN', same: true);
      unawaited(nova.say(look, by: page, bridge: true));
      await settle(tester);
      player.onSound!();
      unawaited(nova.say(milk, by: other));
      await settle(tester);
      expect((player.begun, nova.by), (2, other));
    });

    talk('one that was not heard yet gives way at once', (tester) async {
      const look = NovaSpeech('देख रही हूँ।', 'hi-IN', same: true);
      unawaited(nova.say(look, by: page, bridge: true));
      await settle(tester);
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      expect(player.begun, 2);
    });
  });

  group('lines', () {
    talk('one that was said before is not asked for again', (tester) async {
      nova.getReady([milk]);
      await settle(tester);
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      await nova.hush();
      unawaited(nova.say(milk, by: other));
      await settle(tester);
      expect(server.asked, hasLength(1));
    });

    talk('only what every shop hears stays on the device', (tester) async {
      final files = _Files();
      nova = pretendSpeaker(server, player, files: files);
      nova.getReady([milk, shop]);
      await settle(tester);
      expect(files.kept, hasLength(2), reason: 'the voice, and one line');
      expect(files.kept.values.join(), isNot(contains('Milk')));

      // Another day, without internet.
      server.rows = (_) => Stream.error('no route');
      final later = PretendPlayer();
      final again = pretendSpeaker(server, later, files: files);
      unawaited(again.say(shop, by: page));
      await settle(tester);
      expect(later.pieces, hasLength(1));
      await again.hush();
    });

    talk('of another voice nothing is played any more', (tester) async {
      final files = _Files();
      nova = pretendSpeaker(server, player, files: files);
      nova.getReady([shop]);
      await settle(tester);
      server.rows = (lines) => Stream.fromIterable([
        {'voice': 'Aoede-1'},
        pieceRow(0, 6),
        {'line': 0, 'end': true},
      ]);
      final asked = server.asked.length;
      nova.getReady([milk]);
      await settle(tester);
      nova.getReady([shop]);
      await settle(tester);
      expect(server.asked.length, asked + 2, reason: 'made anew');
    });

    talk('a long list is asked for in parts', (tester) async {
      nova.getReady([
        for (var n = 0; n < 30; n++) NovaSpeech('Line $n', 'en-IN'),
      ]);
      await settle(tester);
      expect([for (final lines in server.asked) lines.length], [12, 12, 6]);
    });
  });

  group('on a phone', () {
    test('what has arrived meanwhile is played in one go', () async {
      final clips = _Clips();
      final played = <(int, int)>[];
      var sounds = 0;
      bool? well;
      final player = ClipVoicePlayer(clips)
        ..begin(
          onSound: () => sounds++,
          onAt: (piece, ms) => played.add((piece, ms)),
          onDone: (ok) => well = ok,
        );
      VoicePiece piece(int bytes) =>
          VoicePiece(sound: Uint8List(bytes)..[0] = 0xFF, ms: bytes ~/ 8);
      player.add(piece(800));
      await pumpEventQueue();
      expect(clips.lengths, [800], reason: 'at once');
      player
        ..add(piece(1600))
        ..add(piece(2400))
        ..close();
      await pumpEventQueue();
      expect(clips.lengths, [800]);
      clips.end();
      await pumpEventQueue();
      expect(clips.lengths, [800, 4000]);
      clips
        ..at(100)
        ..at(250);
      expect(played, [(1, 100), (2, 50)]);
      expect(sounds, 1);
      clips.end();
      await pumpEventQueue();
      expect(well, isTrue);
    });

    test('nothing goes on after it was stopped', () async {
      final clips = _Clips();
      var done = 0;
      final player = ClipVoicePlayer(clips)
        ..begin(onSound: () {}, onAt: (_, _) {}, onDone: (_) => done++)
        ..add(VoicePiece(sound: Uint8List(8)..[0] = 0xFF, ms: 1))
        ..close();
      await pumpEventQueue();
      final end = clips.end;
      await player.stop();
      end();
      await pumpEventQueue();
      expect((clips.stops, done), (1, 0));
    });

    test('a new line waits until the old one has faded out', () async {
      final clips = _Clips()..fade = Completer<void>();
      VoicePiece piece(int bytes) =>
          VoicePiece(sound: Uint8List(bytes)..[0] = 0xFF, ms: 1);
      void begin(ClipVoicePlayer player) =>
          player.begin(onSound: () {}, onAt: (_, _) {}, onDone: (_) {});
      final player = ClipVoicePlayer(clips);
      begin(player);
      player.add(piece(8));
      await pumpEventQueue();
      // A page closes, and the next one speaks at once.
      unawaited(player.stop());
      begin(player);
      player.add(piece(16));
      await pumpEventQueue();
      expect(clips.lengths, [
        8,
      ], reason: 'it would be stopped with the old one');
      // And another one, before that was heard.
      unawaited(player.stop());
      begin(player);
      player.add(piece(24));
      clips.fade!.complete();
      await pumpEventQueue();
      expect(clips.lengths, [8, 24]);
    });

    test('a phone that will not play it is told to stop', () async {
      final clips = _Clips()..broken = true;
      final told = <bool>[];
      ClipVoicePlayer(clips)
        ..begin(onSound: () {}, onAt: (_, _) {}, onDone: told.add)
        ..add(VoicePiece(sound: Uint8List(8)..[0] = 0xFF, ms: 1))
        ..close();
      await pumpEventQueue();
      expect(told, [false]);
      expect(clips.stops, 1, reason: 'it may only be late');
    });

    talk('with the phone locked she stops, and begins nothing new', (
      tester,
    ) async {
      nova = pretendSpeaker(server, player, focus: VoiceFocus());
      void turn(List<AppLifecycleState> to) =>
          to.forEach(tester.binding.handleAppLifecycleStateChanged);
      turn([AppLifecycleState.resumed]);
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      player.onSound!();
      // The notifications are pulled down, or a question about a permission.
      turn([AppLifecycleState.inactive]);
      expect(nova.isSpeaking, isTrue);
      turn([AppLifecycleState.hidden, AppLifecycleState.paused]);
      await settle(tester);
      expect(nova.isSpeaking, isFalse, reason: 'what a customer owes');
      expect(player.stopped, 1);

      // An answer that comes only now is read, not heard.
      var back = false;
      unawaited(nova.say(milk, by: page).then((_) => back = true));
      await settle(tester);
      expect((nova.isSpeaking, back), (false, true));
      expect(nova.quiet, VoiceQuiet.away);
      expect(player.begun, 1);

      turn([
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      expect(player.begun, 2);
    });

    talk('during a call she stays quiet', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      nova = pretendSpeaker(server, player, focus: VoiceFocus());
      const channel = MethodChannel('smartshelf/voice_focus');
      final messenger = tester.binding.defaultBinaryMessenger;
      final told = <String>[];
      var free = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        told.add(call.method);
        return call.method == 'hold' ? free : null;
      });
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      expect(nova.isSpeaking, isFalse);
      expect(nova.quiet, VoiceQuiet.call);

      free = true;
      told.clear();
      unawaited(nova.say(milk, by: page));
      await settle(tester);
      player.onSound!();
      expect(told, ['hold']);
      // The headphones are pulled out.
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('lost')),
        (_) {},
      );
      await settle(tester);
      expect(nova.isSpeaking, isFalse);
      expect(told, ['hold', 'letGo']);
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}

class _Clips implements NovaClipPlayer {
  final List<int> lengths = [];
  int stops = 0;
  bool broken = false;
  Completer<void>? fade;
  VoidCallback end = () {};
  ValueChanged<int> at = (_) {};

  @override
  Future<void> play(
    Uint8List clip, {
    required VoidCallback onDone,
    required ValueChanged<int> onAt,
  }) async {
    if (broken) throw StateError('no player');
    lengths.add(clip.length);
    end = onDone;
    at = onAt;
  }

  @override
  Future<void> stop() async {
    stops++;
    await fade?.future;
  }
}
