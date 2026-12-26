import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/unit_conversion_rule.dart';
import 'package:stock_management/providers/notification_provider.dart';
import 'package:stock_management/providers/role_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/screens/about/about_screen.dart';
import 'package:stock_management/screens/company/company_switcher_screen.dart';
import 'package:stock_management/screens/features/all_features_screen.dart';
import 'package:stock_management/screens/help/help_screen.dart';
import 'package:stock_management/screens/legal/data_deletion_screen.dart';
import 'package:stock_management/screens/legal/privacy_policy_screen.dart';
import 'package:stock_management/screens/legal/support_screen.dart';
import 'package:stock_management/screens/legal/terms_screen.dart';
import 'package:stock_management/screens/notifications/notification_settings_screen.dart';
import 'package:stock_management/screens/notifications/notifications_screen.dart';
import 'package:stock_management/screens/profile/profile_screen.dart';
import 'package:stock_management/screens/settings/data_health_screen.dart';
import 'package:stock_management/screens/settings/home_customization_screen.dart';
import 'package:stock_management/screens/settings/plan_features_screen.dart';
import 'package:stock_management/screens/settings/settings_appearance_screen.dart';
import 'package:stock_management/screens/settings/settings_catalog_screen.dart';
import 'package:stock_management/screens/settings/settings_features_screen.dart';
import 'package:stock_management/screens/settings/settings_leaf_page.dart';
import 'package:stock_management/screens/settings/settings_screen.dart';
import 'package:stock_management/screens/settings/unit_conversions_screen.dart';
import 'package:stock_management/screens/users/job_screen.dart';
import 'package:stock_management/screens/users/jobs_screen.dart';
import 'package:stock_management/screens/users/people_screen.dart';
import 'package:stock_management/screens/users/person_screen.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/brand/shop_house.dart';
import 'package:stock_management/widgets/desk/record_pane.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/make_test_app.dart' show MakeTestApp;
import '../inside/people_test_app.dart';

/// A window of 1100, a laptop and a big screen, less the menu.
const _widths = [1028.0, 1216.0, 1696.0];

/// Puts [page] beside the menu, with room for a record beside it.
Widget _desk(Widget page) => DeskScope(
  menu: true,
  child: RecordPaneHost(
    wholePage: (route) => route == AppRoutes.roleEditor,
    routeFor: (settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => switch (settings.name) {
        AppRoutes.profile => const ProfileScreen(),
        AppRoutes.staffPermissions => PersonScreen(
          uid: settings.arguments as String,
        ),
        AppRoutes.settingsFeatures => const SettingsFeaturesScreen(),
        AppRoutes.settingsCatalog => const SettingsCatalogScreen(),
        AppRoutes.settingsAppearance => const SettingsAppearanceScreen(),
        final name => Scaffold(body: Text('page $name ${settings.arguments}')),
      },
    ),
    child: page,
  ),
);

/// [page] in the pretend shop that has settings, with the rest they look at.
Future<MakeTestApp> _showSettings(
  WidgetTester tester,
  Widget page, {
  double width = 1216,
  double letters = 1,
}) async {
  final shop = PeopleShop();
  final app = MakeTestApp();
  app.settings.rules = [
    const UnitConversionRule(
      id: 'r1',
      categoryId: 'bev',
      packUnit: 'box',
      unitsPerPack: 24,
      baseUnit: 'pcs',
    ),
    const UnitConversionRule(
      id: 'r2',
      company: 'Acme',
      packUnit: 'carton',
      unitsPerPack: 6,
      baseUnit: 'pcs',
    ),
  ];
  await app.pump(
    tester,
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider<RoleProvider>.value(value: shop.roles),
        ChangeNotifierProvider<NotificationProvider>.value(value: shop.alerts),
      ],
      child: _desk(page),
    ),
    size: Size(width, 900),
    letters: letters,
  );
  return app;
}

Future<void> _toEnd(WidgetTester tester) async {
  for (final list in find.byType(Scrollable).evaluate().toList()) {
    // Scrolling the last one can take this one off the page.
    if (!list.mounted) continue;
    final at = (list as StatefulElement).state as ScrollableState;
    if (!at.mounted || at.position.axis == Axis.horizontal) continue;
    while (at.mounted && at.position.extentAfter > 0) {
      at.position.jumpTo(at.position.pixels + 500);
      await tester.pumpAndSettle();
    }
  }
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what.first);
  await tester.pumpAndSettle();
  await tester.tap(what.first);
  await tester.pumpAndSettle();
}

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text).first).dy;

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    PackageInfo.setMockInitialValues(
      appName: 'SmartShelfKart',
      packageName: 'app',
      version: '1.0.41',
      buildNumber: '46',
      buildSignature: '',
    );
  });

  group('every page fits a computer:', () {
    final people = <String, (Widget Function(PeopleShop), List<String>)>{
      'people': (
        (_) => const PeopleScreen(),
        ['Name', 'Rooms', 'They can', 'Give a key', 'What people do'],
      ),
      'a person': (
        (_) => const PersonScreen(uid: 'u2'),
        ['Counter', 'Godown', 'Your cupboard', 'Every switch', 'Save'],
      ),
      'what people do': (
        (_) => const JobsScreen(),
        ['At the counter', 'Runs the shop', 'Second owner', 'New job'],
      ),
      'a new job': (
        (_) => const JobScreen(),
        ['What is it called?', 'Make this job', 'Every switch'],
      ),
      'a job': (
        (shop) => JobScreen(role: shop.roles.list.last),
        ['Save', 'Nobody has this job now.'],
      ),
      'the job of a second owner': (
        (shop) => JobScreen(role: shop.roles.getRoleById('admin')),
        ['This one cannot be changed', 'Second owner'],
      ),
      'alerts': (
        (_) => const NotificationsScreen(),
        ['What', 'When', 'Today', 'Unread only', 'Mark all read'],
      ),
      'alert settings': (
        (_) => const NotificationSettingsScreen(),
        ['Alert me about', 'How early to warn about expiry'],
      ),
      'company': (
        (_) => const CompanySwitcherScreen(),
        ['DEMO42', 'Open one more shop', 'Join another shop'],
      ),
      'profile': (
        (_) => const ProfileScreen(),
        ['About you', 'Change password', 'Delete account', 'Log out'],
      ),
      'help': (
        // Chiku is not here. `ask_chiku_test.dart` has his part of the page.
        (_) => const HelpScreen(),
        ['Write to us', 'Contact support', 'Send feedback'],
      ),
      'about': (
        (_) => const AboutScreen(),
        ['Version 1.0.41, build 46', 'Rate us', 'Licences', 'Ask for help'],
      ),
      'support': (
        (_) => const SupportScreen(),
        ['Write an email', 'What people ask'],
      ),
      'privacy': ((_) => const PrivacyPolicyScreen(), ['1. Introduction']),
      'terms': ((_) => const TermsScreen(), ['1. Acceptance of Terms']),
      'data deletion': (
        (_) => const DataDeletionScreen(),
        ['How to Delete Your Data'],
      ),
      'all features': (
        (_) => const AllFeaturesScreen(),
        ['See each one, with pictures', 'Set up with me', 'Move stock'],
      ),
    };
    for (final MapEntry(key: name, value: (page, words)) in people.entries) {
      testWidgets(name, (tester) async {
        for (final (width, text) in [
          for (final width in _widths) (width, 1.0),
          (1216.0, 1.4),
          // As narrow as beside a list.
          (480.0, 1.0),
        ]) {
          final shop = PeopleShop();
          await shop.show(
            tester,
            _desk(page(shop)),
            width: width,
            height: 900,
            text: text,
          );
          if (width > 480) {
            for (final word in words) {
              expect(find.text(word), findsWidgets, reason: '$word at $width');
            }
          }
          expect(tester.takeException(), isNull, reason: '$width x$text');
          await _toEnd(tester);
          expect(tester.takeException(), isNull, reason: 'end, $width x$text');
        }
      });
    }

    final settings = <String, (Widget, List<String>)>{
      'look': (
        const SettingsAppearanceScreen(),
        ['Theme', 'Size of the words', 'Hide amounts', 'Change Home'],
      ),
      'what the app shows': (
        const SettingsFeaturesScreen(),
        ['Selling', 'Money and reports', 'Show prices', 'One by one'],
      ),
      'product lists': (
        const SettingsCatalogScreen(),
        ['Your shelves', 'Categories', 'Places', 'Unit conversions'],
      ),
      'unit conversions': (
        const UnitConversionsScreen(),
        ['Conversion', 'For', 'Products', '1 box = 24 pcs', 'Add conversion'],
      ),
      'customers and suppliers': (
        const SettingsTeamScreen(),
        ['Suppliers', 'Customers'],
      ),
      'data page': (const SettingsDataScreen(), ['Bring your list']),
      'help page': (const SettingsHelpScreen(), ['About this app']),
      'change home': (
        const HomeCustomizationScreen(),
        ['What Home shows', 'Your shortcuts', 'More shortcuts', 'Reset'],
      ),
      'plan': (const PlanFeaturesScreen(), ['What you can use']),
      'data health': (const DataHealthScreen(), ['What was checked']),
    };
    for (final MapEntry(key: name, value: (page, words)) in settings.entries) {
      testWidgets(name, (tester) async {
        for (final (width, text) in [
          for (final width in _widths) (width, 1.0),
          // Beside the list of settings on a laptop.
          (876.0, 1.0),
          (1216.0, 1.4),
          (480.0, 1.0),
        ]) {
          await _showSettings(tester, page, width: width, letters: text);
          if (width > 480) {
            for (final word in words) {
              expect(find.text(word), findsWidgets, reason: '$word at $width');
            }
          }
          await _toEnd(tester);
          expect(tester.takeException(), isNull, reason: 'end, $width x$text');
        }
      });
    }
  });

  group('settings', () {
    testWidgets('begin with a page beside the list', (tester) async {
      await _showSettings(tester, const SettingsScreen());
      expect(find.text('Settings'), findsOneWidget);
      expect(
        find.text('page ${AppRoutes.billingSettings} null'),
        findsOneWidget,
      );
      expect(find.text('Log out'), findsOneWidget);

      await _tap(tester, find.text('What the app shows'));
      expect(find.text('Selling'), findsOneWidget);

      await _tap(tester, find.text('Look and home screen'));
      expect(find.text('Size of the words'), findsOneWidget);
      expect(find.text('Selling'), findsNothing);

      // The open one again: from its beginning, not closed.
      await _tap(tester, find.text('Look and home screen'));
      expect(find.text('Size of the words'), findsOneWidget);
    });

    testWidgets('go through the list with the arrow keys', (tester) async {
      await _showSettings(tester, const SettingsScreen());
      for (final (key, words) in [
        (LogicalKeyboardKey.arrowDown, 'Selling'),
        (LogicalKeyboardKey.arrowDown, 'Your shelves'),
        (LogicalKeyboardKey.arrowUp, 'Selling'),
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(find.text(words), findsOneWidget);
      }
    });

    testWidgets('open what was found beside the list, with Enter too', (
      tester,
    ) async {
      await _showSettings(tester, const SettingsScreen());
      await tester.enterText(find.byType(TextField), 'theme');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Size of the words'), findsOneWidget);
      // The list still shows what was found.
      expect(find.textContaining('Look and home screen ·'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('keep a page beside them: no cross, and Esc does nothing', (
      tester,
    ) async {
      await _showSettings(
        tester,
        const Scaffold(body: SettingsScreen(isTab: true)),
      );
      await _tap(tester, find.text('What the app shows'));
      expect(find.byTooltip('Close (Esc)'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Selling'), findsWidgets);
      expect(find.text('Product lists'), findsOneWidget);
    });

    testWidgets('open pages over them where there is no room', (tester) async {
      final app = await _showSettings(
        tester,
        const SettingsScreen(),
        width: 1028,
      );
      expect(app.opened, isEmpty);
      await _tap(tester, find.text('Product lists'));
      expect(app.opened, [(AppRoutes.settingsCatalog, null)]);
    });
  });

  testWidgets('people are sorted by a click on a heading', (tester) async {
    await PeopleShop().show(tester, _desk(const PeopleScreen()), width: 1216);
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    expect(_top(tester, 'Ravi Menon'), lessThan(_top(tester, longName)));
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    expect(_top(tester, 'Ravi Menon'), greaterThan(_top(tester, longName)));
  });

  testWidgets('a person opens beside the people', (tester) async {
    final shop = PeopleShop();
    await shop.show(
      tester,
      _desk(const PeopleScreen()),
      width: 1216,
      height: 900,
    );
    await tester.tap(find.text('Ravi Menon'));
    await tester.pumpAndSettle();
    expect(find.byType(ShopHouse), findsOneWidget);

    await _tap(tester, find.text('Khata'));
    await tester.tap(find.widgetWithText(ShimmerButton, 'Save'));
    await tester.pumpAndSettle();
    // Only what was switched, so that what another owner changes stays.
    expect(shop.auth.calls, [
      'rights u2 {canEditCustomers: true, canViewCreditControl: true, '
          'canManageCreditLimits: true}',
    ]);
    // It stays open for the next change.
    expect(find.byType(ShopHouse), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    // Oneself.
    await tester.tap(find.textContaining('You · '));
    await tester.pumpAndSettle();
    expect(find.text('About you'), findsOneWidget);
  });

  testWidgets('changes for a person are not lost without a word', (
    tester,
  ) async {
    final shop = PeopleShop();
    await shop.show(
      tester,
      _desk(const PeopleScreen()),
      width: 1216,
      height: 900,
    );
    await tester.tap(find.text('Ravi Menon'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Khata'));
    await tester.tap(find.text(longName).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(shop.auth.calls, isEmpty);
  });

  testWidgets('a job shows every switch in columns, and the button beside', (
    tester,
  ) async {
    final shop = PeopleShop();
    await shop.show(tester, _desk(const JobScreen()), width: 1216, height: 900);
    final button = find.widgetWithText(ShimmerButton, 'Make this job');
    expect(tester.getBottomLeft(button).dy, lessThan(400));
    expect(find.byType(Switch), findsNothing, reason: 'folded away');
    await _tap(tester, find.text('Every switch'));
    expect(find.byType(Switch).evaluate().length, greaterThan(50));

    await _tap(tester, find.text('See the reports'));
    // The reports are worked out from the bills.
    expect(find.text('Also on: See bills.'), findsOneWidget);
    await _tap(tester, button);
    expect(find.text('Give it a name first'), findsOneWidget);
    expect(shop.roles.made, isEmpty);
    await tester.enterText(find.byType(TextField), 'Cashier');
    await _tap(tester, button);
    final made = shop.roles.made.single;
    expect(made.name, 'Cashier');
    expect([
      for (final e in made.permissions.entries)
        if (e.value) e.key,
    ], unorderedEquals(['canViewReports', 'canViewInvoices']));
  });

  testWidgets('what an alert is about opens beside the alerts', (tester) async {
    final shop = PeopleShop();
    await shop.show(
      tester,
      _desk(const NotificationsScreen()),
      width: 1216,
      height: 900,
    );
    expect(find.text('Put on the list'), findsNWidgets(2));
    expect(find.text('Remind on WhatsApp'), findsOneWidget);

    await tester.tap(find.text('INV-0003 is 12 days late'));
    await tester.pumpAndSettle();
    expect(find.text('page ${AppRoutes.invoiceDetail} 0003'), findsOneWidget);
    expect(shop.alerts.read, ['n3']);
    expect(shop.opened, isEmpty);
    // The button has no room for its words now.
    expect(find.byTooltip('Put on the list'), findsNWidgets(2));

    await tester.tap(find.byTooltip('More').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(shop.alerts.deleted, ['n4']);
  });
}
