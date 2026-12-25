import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/ai/ai_chat_screen.dart';
import 'package:stock_management/widgets/ai/autonomous_dashboard_widget.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/tips_shop.dart';

/// Alone in its file: the chat is a part of the app that is loaded when it is
/// needed, and an earlier test that began to load one leaves it half done.
void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('a tap on a tip asks Nova, in words a person would use', (
    tester,
  ) async {
    final shop = TipsShop([
      TipsShop.product('Salt 1kg', at: {'Main Store': 6}),
    ])..sold = TipsShop.sells('Salt 1kg', 3);
    await tester.pumpWidget(
      shop.around(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: AutonomousDashboardWidget()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Salt 1kg'));

    final chat = find.byType(AiChatScreen, skipOffstage: false);
    for (var i = 0; i < 400 && chat.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(
      tester.widget<AiChatScreen>(chat).initialPrompt,
      matches(r'^Order \d+ Salt 1kg$'),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
