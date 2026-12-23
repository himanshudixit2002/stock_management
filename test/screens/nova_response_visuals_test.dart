import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/chat_message.dart';
import 'package:stock_management/screens/ai/widgets/chat_payload_cards.dart';
import 'package:stock_management/screens/ai/widgets/chat_status.dart';
import 'package:stock_management/screens/ai/widgets/chat_visuals.dart';

Widget _wrap(
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 360,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: brightness == Brightness.dark
        ? AppTheme.darkTheme
        : AppTheme.lightTheme,
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 900),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: SizedBox(width: width - 24, child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('ChatThoughtTrace', () {
    testWidgets('renders nothing when trace is empty', (tester) async {
      await tester.pumpWidget(_wrap(const ChatThoughtTrace(trace: [])));
      expect(find.byType(InkWell), findsNothing);
    });

    testWidgets('expands to show real backend steps and latency', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const ChatThoughtTrace(
            answeredBy: 'deterministic',
            latencyMs: 18,
            trace: [
              {
                'step': 'Loaded live inventory',
                'detail': '24 SKUs',
                'kind': 'data',
              },
              {
                'step': 'Routed to Analytics',
                'detail': 'via regex',
                'kind': 'route',
              },
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Instant · 18ms · 2 steps'), findsOneWidget);
      expect(find.text('Loaded live inventory'), findsNothing);

      await tester.tap(find.text('Instant · 18ms · 2 steps'));
      await tester.pumpAndSettle();

      expect(find.text('Loaded live inventory'), findsOneWidget);
      expect(find.text('24 SKUs'), findsOneWidget);
      expect(find.text('Routed to Analytics'), findsOneWidget);
    });
  });

  group('ChatVisualCard', () {
    const barVisual = {
      'type': 'bar_chart',
      'title': 'Top products by stock level',
      'unit': 'units',
      'format': 'number',
      'items': [
        {
          'label': 'Personalized Watch Classic',
          'value': 80,
          'secondary': 'Watches',
          'tone': 'primary',
        },
        {
          'label': 'Leather Strap Belt',
          'value': 45,
          'secondary': 'Accessories',
          'tone': 'warning',
        },
      ],
    };

    testWidgets('uses BarChart on desktop and horizontal bars on mobile', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const ChatVisualCard(visual: barVisual), width: 720),
      );
      await tester.pump();
      expect(find.byType(BarChart), findsOneWidget);

      await tester.pumpWidget(
        _wrap(
          const ChatVisualCard(visual: barVisual),
          width: 340,
          textScale: 1.4,
          brightness: Brightness.dark,
        ),
      );
      await tester.pump();
      expect(find.byType(BarChart), findsNothing);
      expect(find.text('Personalized Watch Classic'), findsOneWidget);
      expect(find.text('80 units'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders metrics grid across light/dark and 320px width', (
      tester,
    ) async {
      const metricsVisual = {
        'type': 'metrics',
        'title': 'Valuation & risk',
        'subtitle': '20 SKUs',
        'metrics': [
          {
            'label': 'Retail value',
            'value': 125000,
            'format': 'currency',
            'tone': 'primary',
          },
          {
            'label': 'Cost basis',
            'value': 80000,
            'format': 'currency',
            'tone': 'neutral',
          },
          {
            'label': 'Needs reorder',
            'value': 3,
            'format': 'count',
            'tone': 'warning',
          },
        ],
      };

      for (final b in Brightness.values) {
        await tester.pumpWidget(
          _wrap(
            const ChatVisualCard(visual: metricsVisual),
            brightness: b,
            width: 320,
            textScale: 1.4,
          ),
        );
        await tester.pump();
        expect(find.text('Valuation & risk'), findsOneWidget);
        expect(find.text('Needs reorder'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('renders product spotlight card at 320px without overflow', (
      tester,
    ) async {
      const productVisual = {
        'type': 'product_card',
        'name': 'Personalized Watch',
        'barcode': 'SKU-104',
        'stock': 8,
        'threshold': 15,
        'unit': 'pcs',
        'selling_price': 1499,
        'cost_price': 800,
        'margin_pct': 46.6,
        'health': 'at_risk',
        'status_label': 'At Risk',
        'days_of_cover': 4.0,
        'suggested_reorder_qty': 25,
        'location': 'Rack A',
        'stock_value': 11992,
      };

      await tester.pumpWidget(
        _wrap(
          const ChatVisualCard(visual: productVisual),
          width: 320,
          textScale: 1.4,
        ),
      );
      await tester.pump();
      expect(find.text('Personalized Watch'), findsOneWidget);
      expect(find.text('At Risk'), findsOneWidget);
      expect(find.text('+25 reorder'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Chat payload cards upgrades', () {
    testWidgets('ChatStatsCard uses Reorder label when reorder key exists', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const ChatStatsCard(
            stats: {'total': 10, 'low': 2, 'out': 1, 'reorder': 4},
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Reorder'), findsOneWidget);
      expect(find.text('Pending'), findsNothing);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('ChatItemListCard renders expiry and reorder pills', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const ChatItemListCard(
            items: [
              {
                'name': 'Milk 1L',
                'stock': 3,
                'threshold': 10,
                'suggested_reorder_qty': 12,
                'expiry_days': 5,
              },
              {
                'name': 'Old Yogurt',
                'stock': 2,
                'threshold': 5,
                'expiry_days': -2,
              },
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('+12 order'), findsOneWidget);
      expect(find.text('Expires in 5d'), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);
    });

    testWidgets('ChatConfirmCard displays delta pill and Confirmed receipt', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          ChatConfirmCard(
            action: const {
              'product_name': 'Milk 1L',
              'args': {'qty_change': 20},
              'preview': {'before': 5, 'after': 25, 'unit': 'pcs'},
            },
            onDecision: (_) {},
          ),
        ),
      );
      await tester.pump();
      expect(find.text('5 → 25 pcs'), findsOneWidget);
      expect(find.text('+20 pcs'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(
          ChatConfirmCard(
            action: const {'product_name': 'Milk 1L'},
            decision: true,
            onDecision: (_) {},
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Confirmed'), findsOneWidget);
    });

    test('ChatMessage persists visual, trace, latencyMs, and intent', () {
      final msg = ChatMessage(
        text: 'Top items',
        role: ChatRole.assistant,
        intent: 'ANALYTICS',
        latencyMs: 42,
        visual: const {'type': 'metrics', 'title': 'KPIs'},
        trace: const [
          {'step': 'Loaded live inventory', 'kind': 'data'},
        ],
      );
      final restored = ChatMessage.fromJson(msg.toJson());
      expect(restored.intent, 'ANALYTICS');
      expect(restored.latencyMs, 42);
      expect(restored.visual?['type'], 'metrics');
      expect(restored.trace?.first['step'], 'Loaded live inventory');
    });
  });
}
