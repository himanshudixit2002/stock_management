import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/providers/notification_provider.dart';
import 'package:stock_management/providers/role_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/screens/settings/settings_screen.dart';

import '../../helpers/firebase_test_setup.dart';
import '../inside/make_test_app.dart' show MakeTestApp;
import '../inside/people_test_app.dart';

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    PackageInfo.setMockInitialValues(
      appName: 'SmartShelfKart',
      packageName: 'app',
      version: '1.0.47',
      buildNumber: '52',
      buildSignature: '',
    );
  });

  // The card of the shop stood above the field and went away with the first
  // letter. The field was built again without the cursor, and "dark" became "d".
  for (final (name, size) in [
    ('a small phone', const Size(360, 640)),
    ('a phone', const Size(390, 844)),
    ('a tablet', const Size(820, 1180)),
  ]) {
    testWidgets('the search takes a whole word on $name', (tester) async {
      final shop = PeopleShop();
      await MakeTestApp().pump(
        tester,
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<RoleProvider>.value(value: shop.roles),
            ChangeNotifierProvider<NotificationProvider>.value(
              value: shop.alerts,
            ),
          ],
          child: const SettingsScreen(),
        ),
        size: size,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      for (final typed in ['d', 'da', 'dar', 'dark']) {
        expect(
          tester.testTextInput.hasAnyClients,
          isTrue,
          reason: 'the keyboard is still open before "$typed"',
        );
        tester.testTextInput.enterText(typed);
        await tester.pumpAndSettle();
      }
      expect(find.text('dark'), findsOneWidget);
      expect(find.text('Theme'), findsOneWidget);

      // Letter by letter back to nothing, and the page is as it was.
      for (final typed in ['dar', '']) {
        expect(tester.testTextInput.hasAnyClients, isTrue);
        tester.testTextInput.enterText(typed);
        await tester.pumpAndSettle();
      }
      expect(tester.testTextInput.hasAnyClients, isTrue);
      expect(find.text('Theme'), findsNothing);
    });
  }
}
