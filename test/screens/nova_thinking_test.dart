import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/chat_message.dart';
import 'package:stock_management/models/nova_step.dart';
import 'package:stock_management/screens/ai/ai_chat_screen.dart';
import 'package:stock_management/screens/ai/nova_step_feed.dart';
import 'package:stock_management/screens/ai/widgets/chat_markdown.dart';
import 'package:stock_management/screens/ai/widgets/chat_payload_cards.dart';
import 'package:stock_management/screens/ai/widgets/chat_status.dart';
import 'package:stock_management/screens/ai/widgets/chat_visuals.dart';
import 'package:stock_management/services/rag_api_service.dart';

Map<String, dynamic> _step(
  String id,
  String label, {
  String? detail,
  String kind = 'filter',
  String status = 'done',
}) => {
  'type': 'step',
  'id': id,
  'step': label,
  'detail': ?detail,
  'kind': kind,
  'status': status,
};

const _table =
    '**2 Dairy products** are low on stock:\n\n'
    '| Product | Stock | Minimum |\n| :--- | :--- | :--- |\n'
    '| **Amul Milk 1L** | 6 | 20 |\n| **Amul Butter 500g** | 0 | 10 |\n\n'
    'Start with **Amul Butter 500g**.';

const _lowItems = [
  {'name': 'Amul Milk 1L', 'barcode': '1', 'stock': 6, 'threshold': 20},
  {'name': 'Amul Butter 500g', 'barcode': '2', 'stock': 0, 'threshold': 10},
];

const _comparison = {
  'type': 'comparison',
  'title': 'Tata Salt 1kg vs Parle-G 800g',
  'columns': ['Tata Salt 1kg', 'Parle-G 800g'],
  'replaces_table': true,
  'rows': [
    {
      'label': 'Margin',
      'values': [28.6, 17.6],
      'format': 'percent',
      'best': 0,
    },
    {
      'label': 'Days of cover',
      'values': [360, null],
      'format': 'days',
      'best': null,
    },
  ],
};

Widget _screen({AskStream? ask, List<ChatMessage> messages = const []}) =>
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: AiChatScreen(
        askStream: ask,
        contextBuilder: (_) async => '',
        initialMessages: messages,
      ),
    );

Widget _card(Widget child, {double width = 360, double textScale = 1}) =>
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 900),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

ChatMessage _reply(
  String text, {
  List<Map<String, dynamic>>? items,
  Map<String, dynamic>? visual,
  List<Map<String, dynamic>>? sections,
  Map<String, dynamic>? evidence,
}) => ChatMessage(
  text: text,
  role: ChatRole.assistant,
  responseKind: 'report',
  itemsPayload: items,
  visual: visual,
  sections: sections,
  evidence: evidence,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('NovaStepFeed', () {
    testWidgets('reveals a burst one by one, inside its time budget', (
      tester,
    ) async {
      final feed = NovaStepFeed();
      addTearDown(feed.dispose);
      for (var i = 0; i < 12; i++) {
        feed.add(NovaStep(id: '$i', label: 'Step $i'));
      }
      expect(feed.steps, hasLength(1));
      expect(feed.isSettled, isFalse);

      await tester.pump(const Duration(milliseconds: 120));
      expect(feed.steps.length, inInclusiveRange(2, 4));

      // The answer is never held for longer than the budget.
      await tester.pump(feed.maxHold);
      expect(feed.isSettled, isTrue);
      expect(feed.steps, hasLength(12));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('finishes a step in place and waits for nothing if instant', (
      tester,
    ) async {
      final feed = NovaStepFeed()..instant = true;
      addTearDown(feed.dispose);
      feed
        ..add(const NovaStep(id: 'a', label: 'Reading', active: true))
        ..add(const NovaStep(id: 'a', label: 'Read', detail: '12 products'));
      expect(feed.isSettled, isTrue);
      expect(feed.steps.single.label, 'Read');
      expect(feed.steps.single.active, isFalse);
    });

    test('real steps replace the lines sent for older clients', () {
      final feed = NovaStepFeed()..instant = true;
      addTearDown(feed.dispose);
      feed
        ..addStatus('Reading 12 live SKUs...')
        ..add(const NovaStep(id: 'data', label: 'Read your live inventory'))
        ..addStatus('Preparing grounded answer...');
      expect(feed.steps.map((s) => s.label), ['Read your live inventory']);
    });
  });

  group('while Nova works', () {
    testWidgets('steps show above the answer, then fold away as it arrives', (
      tester,
    ) async {
      final events = StreamController<Map<String, dynamic>>();
      addTearDown(events.close);
      await tester.pumpWidget(
        _screen(
          ask:
              (
                q, {
                String context = '',
                List<Map<String, String>> history = const [],
              }) => events.stream,
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(find.byType(TextField), 'low stock in Dairy');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(find.text('Thinking…'), findsOneWidget);

      events
        ..add(
          _step(
            's1',
            'Followed the category link to Dairy',
            detail: '3 of 12 products',
            kind: 'link',
          ),
        )
        ..add(
          _step('s2', 'Kept what is at or below its minimum', detail: '2 of 3'),
        )
        ..add({'type': 'delta', 'content': 'Two are low.'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      // The answer waits for its own reasoning to be on screen.
      expect(find.text('Followed the category link to Dairy'), findsOneWidget);
      expect(find.text('3 of 12 products'), findsOneWidget);
      expect(find.text('Two are low.'), findsNothing);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Two are low.'), findsOneWidget);
      expect(find.text('3 of 12 products'), findsNothing);
      expect(
        tester.getTopLeft(find.byType(ChatStatusIndicator)).dy,
        lessThan(tester.getTopLeft(find.text('Two are low.')).dy),
      );

      events.add({
        'type': 'done',
        'response': const RagResponse(
          'Two are low.',
          null,
          answeredBy: 'deterministic',
          latencyMs: 9,
          trace: [
            {'id': 's1', 'step': 'Followed the category link to Dairy'},
            {'id': 's2', 'step': 'Kept what is at or below its minimum'},
          ],
        ),
      });
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ChatStatusIndicator), findsNothing);
      expect(find.text('Instant · 9ms · 2 steps'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  testWidgets('a long answer is shown from its first line, not its last', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final long = [
      'The answer itself.',
      for (var i = 0; i < 40; i++) 'Detail line $i.',
    ].join('\n\n');
    Stream<Map<String, dynamic>> reply(
      String q, {
      String context = '',
      List<Map<String, String>> history = const [],
    }) async* {
      yield {'type': 'delta', 'content': long};
      yield {
        'type': 'done',
        'response': RagResponse(long, null, responseKind: 'prose'),
      };
    }

    await tester.pumpWidget(
      _screen(
        ask: reply,
        messages: [for (var i = 0; i < 6; i++) _reply('Earlier answer $i.')],
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byType(TextField), 'the question');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    final question = tester.getTopLeft(find.text('the question')).dy;
    expect(question, inInclusiveRange(56, 160));
    expect(find.text('The answer itself.').hitTestable(), findsOneWidget);
    expect(find.text('Detail line 39.').hitTestable(), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  group('one representation per fact', () {
    testWidgets('low items become cards and the duplicate table goes', (
      tester,
    ) async {
      await tester.pumpWidget(
        _screen(messages: [_reply(_table, items: _lowItems)]),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(ChatItemListCard), findsOneWidget);
      expect(find.byType(Table), findsNothing);
      expect(find.textContaining('are low on stock.'), findsOneWidget);
      expect(find.textContaining('Start with'), findsOneWidget);
    });

    testWidgets('healthy items keep the table and get no cards', (
      tester,
    ) async {
      const healthy = [
        {'name': 'Amul Milk 1L', 'barcode': '1', 'stock': 60, 'threshold': 20},
      ];
      await tester.pumpWidget(
        _screen(messages: [_reply(_table, items: healthy)]),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(ChatItemListCard), findsNothing);
      expect(find.byType(Table), findsOneWidget);
    });

    test('withoutTables closes the sentence that led into the table', () {
      expect(hasMarkdownTable(_table), isTrue);
      final prose = withoutTables(_table);
      expect(prose, isNot(contains('|')));
      expect(prose, startsWith('**2 Dairy products** are low on stock.\n'));
      expect(withoutTables('Ready at 4:30 PM'), 'Ready at 4:30 PM');
    });
  });

  testWidgets(
    'a stock chart marks each minimum, and only when cards overflow',
    (tester) async {
      List<Map<String, dynamic>> low(int n) => [
        for (var i = 0; i < n; i++)
          {'name': 'Item $i', 'barcode': '$i', 'stock': 2, 'threshold': 10},
      ];
      Map<String, dynamic> chart(int n) => {
        'type': 'bar_chart',
        'title': 'Stock against minimum',
        'unit': 'units',
        'items': [
          for (var i = 0; i < n; i++)
            {
              'label': 'Item $i',
              'value': 2,
              'target': 10,
              'secondary': 'min 10',
            },
        ],
      };
      await tester.pumpWidget(
        _screen(
          messages: [_reply(_table, items: low(3), visual: chart(3))],
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(ChatBarChartCard), findsNothing);
      expect(find.byType(ChatItemListCard), findsOneWidget);

      await tester.pumpWidget(
        _card(ChatVisualCard(visual: chart(8)), width: 820),
      );
      await tester.pump();
      expect(find.text('min 10'), findsNWidgets(8));
      final track = tester.widget<ChatTrack>(find.byType(ChatTrack).first);
      expect(track.mark, 1.0);
      expect(track.fill, closeTo(0.2, 0.001));
    },
  );

  testWidgets('each question in a message keeps its own visual', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        messages: [
          _reply(
            'both',
            visual: _comparison,
            sections: [
              {
                'title': 'Compare Tata Salt and Parle-G',
                'text': '**Tata Salt 1kg** keeps the better margin.',
                'visual': _comparison,
              },
              {'title': 'Who owes me money', 'text': 'Nobody does.'},
            ],
          ),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Compare Tata Salt and Parle-G'), findsOneWidget);
    expect(find.text('Who owes me money'), findsOneWidget);
    expect(find.byType(ChatComparisonCard), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(ChatComparisonCard)).dy,
      lessThan(tester.getTopLeft(find.text('Who owes me money')).dy),
    );
  });

  testWidgets('comparison marks the better figure and fits small phones', (
    tester,
  ) async {
    for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (820.0, 1.0)]) {
      await tester.pumpWidget(
        _card(
          const ChatVisualCard(visual: _comparison),
          width: width,
          textScale: scale,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('28.6%'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    }
  });

  testWidgets('evidence names what the answer rests on', (tester) async {
    await tester.pumpWidget(
      _card(
        ChatEvidenceLine(
          evidence: {
            'as_of': DateTime(2026, 12, 22, 20, 41).toUtc().toIso8601String(),
            'records': [
              {'kind': 'products', 'count': 1},
              {'kind': 'batches', 'count': 2},
            ],
          },
        ),
      ),
    );
    expect(
      find.text('From 1 product · 2 batches, as of 8:41 PM'),
      findsOneWidget,
    );
  });

  test('sections and evidence survive being saved', () {
    final saved = ChatMessage.fromJson(
      _reply(
        'x',
        sections: [
          {'title': 'A', 'text': 'a'},
          {'title': 'B', 'text': 'b'},
        ],
        evidence: {'as_of': '2026-12-22T15:11:00Z', 'records': <dynamic>[]},
      ).toJson(),
    );
    expect(saved.sections, hasLength(2));
    expect(saved.evidence!['as_of'], '2026-12-22T15:11:00Z');
  });
}
