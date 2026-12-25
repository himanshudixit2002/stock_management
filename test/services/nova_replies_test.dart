import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/chat_message.dart';
import 'package:stock_management/models/nova_step.dart';
import 'package:stock_management/screens/ai/actions/nova_actions.dart';
import 'package:stock_management/screens/ai/actions/nova_open.dart';
import 'package:stock_management/screens/ai/ai_chat_screen.dart';
import 'package:stock_management/screens/ai/widgets/chat_action_card.dart';
import 'package:stock_management/screens/ai/widgets/chat_payload_cards.dart';
import 'package:stock_management/screens/ai/widgets/chat_visuals.dart';
import 'package:stock_management/services/rag_api_service.dart';

/// The app, given what the server really sends.
///
/// `rag_backend/replies_for_app.json` holds a reply of every kind, written by
/// `rag_backend/tools/record_replies.py`. The server's own tests fail when it
/// would send something else, and these fail when the app cannot use it.
void main() {
  final sent =
      jsonDecode(File('rag_backend/replies_for_app.json').readAsStringSync())
          as Map<String, dynamic>;
  final replies = {
    for (final MapEntry(:key, :value) in sent.entries)
      key: RagResponse.fromJson(value as Map<String, dynamic>),
  };

  Map<String, dynamic> raw(String name) => sent[name] as Map<String, dynamic>;

  test('every field of a reply is read', () {
    // What the server sends for the apps that came before this one.
    const notForUs = {'intent'};
    final service = File(
      'lib/services/rag_api_service.dart',
    ).readAsStringSync();
    for (final key in {
      for (final reply in sent.values) ...(reply as Map).keys,
    }) {
      if (notForUs.contains(key)) continue;
      expect(service, contains("'$key'"), reason: 'nobody reads "$key"');
    }
  });

  for (final MapEntry(key: name, value: reply) in replies.entries) {
    test('$name: nothing gets lost', () {
      expect(reply.text, raw(name)['answer']);
      expect(reply.text, isNotEmpty);
      expect(reply.speech?.text, isNotEmpty);
      expect(reply.pendingAction, raw(name)['pending_action']);
      expect(reply.visual, raw(name)['visual']);
      expect(reply.expectsReply, raw(name)['expects_reply']);
      // Every step it reports is one the app can show.
      final steps = reply.trace ?? const [];
      expect(NovaStep.listFrom(steps), hasLength(steps.length));
      expect(steps, isNotEmpty);
      final kept = ChatMessage.fromJson(reply.toMessage().toJson());
      expect(kept.text, reply.text);
      expect(kept.pendingAction, reply.pendingAction);
      expect(kept.visual, reply.visual);
    });

    test('$name: every button leads somewhere', () {
      for (final step in reply.actions ?? const <Map<String, dynamic>>[]) {
        final page = step['open'];
        page == null
            ? expect(step['prompt'], isNotEmpty)
            : expect(NovaOpen.byId('$page'), isNotNull, reason: 'page $page');
      }
      for (final chip in reply.suggestions ?? const <Map<String, dynamic>>[]) {
        expect(chip['label'], isNotEmpty);
        expect(chip['prompt'], isNotEmpty);
      }
      for (final one
          in reply.clarificationOptions ?? const <Map<String, dynamic>>[]) {
        expect(one['name'], isNotEmpty);
      }
    });

    testWidgets('$name: is drawn, on a small phone and a wide screen', (
      tester,
    ) async {
      for (final size in const [Size(320, 640), Size(1280, 900)]) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(size),
            theme: AppTheme.lightTheme,
            home: AiChatScreen(
              contextBuilder: (_) async => '',
              initialMessages: [
                ChatMessage(text: name, role: ChatRole.user),
                reply.toMessage(),
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull, reason: '$name at $size');
      }
      final sections = reply.sections ?? const <Map<String, dynamic>>[];
      for (final visual in [
        reply.visual,
        for (final s in sections) s['visual'],
      ]) {
        if (visual == null) continue;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ChatVisualCard(visual: visual as Map<String, dynamic>),
              ),
            ),
          ),
        );
        expect(
          tester.getSize(find.byType(ChatVisualCard)).height,
          greaterThan(40),
          reason: 'no picture for "${visual['type']}"',
        );
      }
    });
  }

  test('a card is one the app can show and carry out', () {
    final cards = [for (final reply in replies.values) ?reply.pendingAction];
    expect(cards, hasLength(greaterThanOrEqualTo(4)));
    for (final card in cards) {
      expect(card['action_id'], isNotEmpty);
      expect(card['title'], isNotEmpty);
      if (card['tool'] == '__bulk__') {
        expect(card['targets'], isNotEmpty);
        continue;
      }
      expect(ChatActionCard.fits(card), isTrue, reason: '${card['tool']}');
      if (card['runs'] == 'app') {
        expect(NovaActionRunner.permissions, contains(card['tool']));
      }
    }
  });

  testWidgets('two products next to each other', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ChatVisualCard(visual: replies['side by side']!.visual!),
        ),
      ),
    );
    expect(find.byType(ChatComparisonCard), findsOneWidget);
    expect(find.text('Maggi 2-Minute Noodles 70g'), findsOneWidget);
    expect(find.text('Parle-G Biscuit 800g'), findsOneWidget);
  });

  testWidgets('a list becomes rows to tap', (tester) async {
    final reply = replies['a list']!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChatItemListCard(
              items: reply.items!,
              kind: reply.responseKind,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Fortune Sunflower Oil 1L'), findsOneWidget);
  });
}
