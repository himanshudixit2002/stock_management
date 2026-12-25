import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/shop_rooms.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/expense_provider.dart';
import 'package:stock_management/providers/favorites_provider.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/providers/register_session_provider.dart';
import 'package:stock_management/providers/shop_day_provider.dart';
import 'package:stock_management/screens/home/home_tab.dart';
import 'package:stock_management/screens/users/person_screen.dart';
import 'package:stock_management/screens/users/their_eyes_sheet.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/people_test_app.dart';

/// The app with one page, and with what the first page looks at besides the
/// people.
Widget _app({double text = 1, bool dark = false}) => MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => ExpenseProvider()),
    ChangeNotifierProvider(create: (_) => FavoritesProvider()),
    ChangeNotifierProvider(create: (_) => KhataProvider()),
    ChangeNotifierProvider(create: (_) => RegisterSessionProvider()),
    ChangeNotifierProvider(create: (_) => ShopDayProvider()),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(text), disableAnimations: true),
      child: child!,
    ),
    home: const PersonScreen(uid: 'u2'),
  ),
);

Future<void> _look(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('See what they see'),
    120,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('See what they see'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  testWidgets('the owner looks at the first page of a helper', (tester) async {
    for (final (width, height, text, dark) in const [
      (360.0, 640.0, 1.3, false),
      (390.0, 844.0, 1.0, false),
      (390.0, 844.0, 2.0, true),
      (1216.0, 800.0, 1.0, true),
    ]) {
      final shop = PeopleShop();
      shop.roles.list.add(ShopRooms.jobOf('job_godown')!.roleIn('c1')!);
      shop.auth.staff[1] = shop.auth.staff[1].copyWith(
        roleId: 'job_godown',
        permissions: const {},
      );
      await shop.show(
        tester,
        const SizedBox(),
        app: _app(text: text, dark: dark),
        width: width,
        height: height,
      );
      await _look(tester);
      expect(tester.takeException(), isNull, reason: '$width x$text');
      expect(find.text('What Ravi Menon sees'), findsOneWidget);
      final page = find.byType(HomeTab);
      expect(page, findsOneWidget);
      expect(
        find.descendant(of: page, matching: find.textContaining('Ravi')),
        findsWidgets,
      );
      // Theirs is the godown: no money, and nothing to sell with.
      expect(
        find.descendant(of: page, matching: find.textContaining('₹')),
        findsNothing,
      );
      expect(
        find.descendant(of: page, matching: find.text('Fast POS')),
        findsNothing,
      );
      expect(
        find.descendant(of: page, matching: find.text('Goods came in')),
        findsWidgets,
      );
      await shoot(tester, 'eyes_${width.toInt()}_$text');

      // Looking is all one can do.
      await tester.tap(
        find.descendant(of: page, matching: find.text('Goods came in')).first,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(shop.opened, isEmpty);
      // And the owner is still the owner.
      expect(shop.auth.currentUser!.uid, isNot('u2'));
      expect(
        tester
            .element(find.byType(TheirPhone))
            .read<AuthProvider>()
            .currentUser!
            .uid,
        shop.auth.user.uid,
      );
    }
  });

  testWidgets('also with the rooms as they are on the page, not saved yet', (
    tester,
  ) async {
    final shop = PeopleShop();
    shop.roles.list.add(ShopRooms.jobOf('job_godown')!.roleIn('c1')!);
    shop.auth.staff[1] = shop.auth.staff[1].copyWith(
      roleId: 'job_godown',
      permissions: const {},
    );
    await shop.show(tester, const SizedBox(), app: _app(), height: 1200);
    await tester.tap(find.text('Counter'));
    await tester.pumpAndSettle();
    await _look(tester);
    expect(find.text('Fast POS'), findsWidgets);
    expect(shop.auth.calls, isEmpty);
  });
}
