import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/chat_message.dart';
import 'package:stock_management/screens/ai/ai_chat_screen.dart';
import 'package:stock_management/screens/ai/nova_voice_sheet.dart';
import 'package:stock_management/screens/ai/widgets/nova_bot_button.dart';
import 'package:stock_management/screens/ai/widgets/nova_orb.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/services/nova_voices.dart';
import 'package:stock_management/widgets/ai/autonomous_dashboard_widget.dart';

class _StubVoiceService extends NovaVoiceService {
  _StubVoiceService({
    this.listening = false,
    this.level = 0.0,
    this.transcript = '',
  });

  final bool listening;
  final double level;
  final String transcript;

  @override
  bool get isListening => listening;
  @override
  double get soundLevel => level;
  @override
  String get liveTranscript => transcript;

  @override
  Future<bool> startListening({
    VoidCallback? onFinalResult,
    Duration listenFor = const Duration(seconds: 30),
    Duration pauseFor = const Duration(seconds: 5),
    bool hold = false,
  }) async => true;

  @override
  Future<String> stopListening() async => transcript;

  @override
  Future<void> cancelListening() async {}

  @override
  Future<void> speak(
    String rawText, {
    String? messageId,
    NovaSpeech? speech,
  }) async {}

  @override
  Future<void> stopSpeaking() async {}
}

const _viewports = <(String, Size)>[
  ('tiny-320', Size(320, 640)),
  ('mobile-360', Size(360, 720)),
  ('pixel-412', Size(412, 915)),
  ('tablet-768', Size(768, 1024)),
  ('desktop-1280', Size(1280, 800)),
];

List<ChatMessage> _richMessages() => [
  ChatMessage(
    text: 'Show me stock health and reorder plan',
    role: ChatRole.user,
  ),
  ChatMessage(
    text:
        'Here is your live summary:\n\n'
        '| Product | Stock | Reorder |\n'
        '| :--- | ---: | ---: |\n'
        '| Fresh Organic Apples (1kg box) | 4 | 30 |\n'
        '| Whole Milk Tetra Pack 1L | 0 | 48 |\n',
    role: ChatRole.assistant,
    statsPayload: const {'total': 42, 'low': 7, 'out': 2, 'pending': 4},
    itemsPayload: const [
      {'name': 'Fresh Organic Apples (1kg box)', 'stock': 4, 'threshold': 15},
      {'name': 'Whole Milk Tetra Pack 1L', 'stock': 0, 'threshold': 20},
    ],
    pendingAction: const {
      'action_id': 'act-1',
      'tool': 'update_stock',
      'product_name': 'Fresh Organic Apples (1kg box)',
      'args': {'qty_change': 30},
      'preview': {'before': 4, 'after': 34, 'unit': 'boxes'},
    },
    suggestions: const [
      {'label': 'What expires soon?', 'prompt': 'What expires in 30 days?'},
      {'label': 'Who owes me?', 'prompt': 'Who has overdue payments?'},
    ],
  ),
  ChatMessage(
    text: "Couldn't reach the assistant right now.",
    role: ChatRole.assistant,
    status: ChatStatus.failed,
  ),
];

NovaInsightsData _richInsights() => const NovaInsightsData(
  anomalies: [
    {
      'product_name': 'Milk Tetra Pack 1L (Premium)',
      'description':
          'Unexpected stock drop of 24 units compared with 14-day trend',
      'severity': 'CRITICAL',
    },
  ],
  reorders: [
    {
      'product_name': 'Basmati Rice 5kg Family Bag',
      'current_stock': 3,
      'weekly_sales_velocity': 14,
      'suggested_reorder_qty': 30,
    },
  ],
  transfers: [
    {
      'product_name': 'Cold Pressed Mustard Oil 1L',
      'suggested_transfer_qty': 12,
      'from_location': 'Main Warehouse',
      'to_location': 'Front Counter Store',
    },
  ],
  forecasts: [
    {
      'product_name': 'Cooking Butter 500g',
      'projected_30d_demand': 88,
      'daily_sales_rate': 2.9,
      'days_until_stockout': 4,
    },
  ],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (label, size) in _viewports) {
    for (final brightness in Brightness.values) {
      for (final textScale in [1.0, 1.4]) {
        testWidgets(
          'AiChatScreen empty + rich fits $label ${brightness.name} scale $textScale',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final voice = _StubVoiceService();
            addTearDown(voice.dispose);

            // Empty state
            await tester.pumpWidget(
              MaterialApp(
                theme: brightness == Brightness.dark
                    ? AppTheme.darkTheme
                    : AppTheme.lightTheme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(textScale),
                    disableAnimations: true,
                  ),
                  child: AiChatScreen(
                    voiceService: voice,
                    contextBuilder: (_) async => '',
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(
              tester.takeException(),
              isNull,
              reason: 'empty $label ${brightness.name} $textScale',
            );

            // Rich transcript state
            await tester.pumpWidget(
              MaterialApp(
                theme: brightness == Brightness.dark
                    ? AppTheme.darkTheme
                    : AppTheme.lightTheme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(textScale),
                    disableAnimations: true,
                  ),
                  child: AiChatScreen(
                    key: ValueKey('rich-$label-${brightness.name}-$textScale'),
                    voiceService: voice,
                    contextBuilder: (_) async => '',
                    initialMessages: _richMessages(),
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(
              tester.takeException(),
              isNull,
              reason: 'rich $label ${brightness.name} $textScale',
            );
          },
        );

        testWidgets(
          'NovaVoiceSheet fits $label ${brightness.name} scale $textScale',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final voice = _StubVoiceService(
              listening: true,
              level: 0.72,
              transcript: 'What items are running low in my main store today?',
            );
            addTearDown(voice.dispose);

            await tester.pumpWidget(
              MaterialApp(
                theme: brightness == Brightness.dark
                    ? AppTheme.darkTheme
                    : AppTheme.lightTheme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(textScale),
                    disableAnimations: true,
                  ),
                  child: Scaffold(
                    body: Align(
                      alignment: Alignment.bottomCenter,
                      child: NovaVoiceSheet(
                        startListening: false,
                        canUseQuickCommand: true,
                        voiceService: voice,
                        seedMessages: [
                          ChatMessage(
                            text: '2 items are low right now.',
                            role: ChatRole.assistant,
                            pendingAction: const {
                              'action_id': 'v1',
                              'tool': 'update_stock',
                              'product_name': 'Milk Tetra Pack 1L',
                              'args': {'qty_change': 20},
                              'preview': {
                                'before': 2,
                                'after': 22,
                                'unit': 'pcs',
                              },
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(
              tester.takeException(),
              isNull,
              reason: 'voice $label ${brightness.name} $textScale',
            );
          },
        );

        testWidgets(
          'AutonomousDashboardWidget fits $label ${brightness.name} scale $textScale',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              MaterialApp(
                theme: brightness == Brightness.dark
                    ? AppTheme.darkTheme
                    : AppTheme.lightTheme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(textScale),
                    disableAnimations: true,
                  ),
                  child: Scaffold(
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: AutonomousDashboardWidget(
                        loader: () async => _richInsights(),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 250));
            expect(
              tester.takeException(),
              isNull,
              reason: 'hub $label ${brightness.name} $textScale',
            );
          },
        );
      }
    }
  }

  testWidgets(
    'NovaOrb and NovaBotButton render across all moods with reduceMotion',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final mood in NovaMood.values)
                    NovaOrb(size: 56, mood: mood, soundLevel: 0.6),
                  for (final mood in NovaMood.values)
                    NovaOrb(size: 20, mood: mood, showAura: false),
                  NovaBotButton(
                    isWide: false,
                    onTapChat: () {},
                    onHoldVoice: (_) {},
                  ),
                  NovaBotButton(
                    isWide: true,
                    onTapChat: () {},
                    onHoldVoice: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
