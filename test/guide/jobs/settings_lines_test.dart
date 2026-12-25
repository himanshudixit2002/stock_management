import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/settings_catalog.dart';
import 'package:stock_management/guide/guide.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/guide_runner.dart';
import 'package:stock_management/providers/place_work.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/screens/billing/billing_settings_screen.dart';
import 'package:stock_management/screens/notifications/notification_settings_screen.dart';
import 'package:stock_management/screens/profile/profile_screen.dart';
import 'package:stock_management/screens/settings/settings_appearance_screen.dart';
import 'package:stock_management/screens/settings/settings_catalog_screen.dart';
import 'package:stock_management/screens/settings/settings_features_screen.dart';
import 'package:stock_management/screens/shelves/shelves_screen.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../../screens/inside/make_test_app.dart' show MakeTestApp;
import '../../screens/inside/people_test_app.dart' show PeopleShop;
import '../../screens/reports/report_test_app.dart' show ReportShop;
import 'newcomer.dart';

/// A setting is one line on a long page. He goes to that very line.
void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  final app = MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ChangeNotifierProvider(
        create: (context) => PlaceWork(
          settings: context.read<SettingsProvider>(),
          products: context.read<ProductProvider>(),
        ),
      ),
    ],
    child: JobApp(
      pages: (route) {
        final line = route.arguments as String?;
        return switch (route.name) {
          AppRoutes.billingSettings => const BillingSettingsScreen(),
          AppRoutes.settingsAppearance => SettingsAppearanceScreen(
            focusId: line,
          ),
          AppRoutes.settingsFeatures => SettingsFeaturesScreen(focusId: line),
          AppRoutes.settingsCatalog => SettingsCatalogScreen(focusId: line),
          AppRoutes.notificationSettings => NotificationSettingsScreen(
            focusId: line,
          ),
          AppRoutes.profile => const ProfileScreen(),
          AppRoutes.categories => ShelvesScreen(view: ShelvesView.named(line)),
          _ => null,
        };
      },
    ),
  );

  // Those that are a page of their own are told as a page.
  final lines = [
    for (final leaf in SettingsCatalog.leaves)
      if (leaf.destination
          case InlineTarget() || SheetTarget() || RouteTarget(anchor: String()))
        if (leaf.visibility.platform != SettingsPlatform.nativeOnly)
          GuideBook.ofSetting(leaf.id)!,
  ];

  for (final size in const [phone, computer]) {
    testWidgets('every line is found, ${size.width.round()} wide', (
      tester,
    ) async {
      final lost = <String>[];
      for (final topic in lines) {
        // Each page in a pretend shop that has what it looks at.
        await switch (topic.route) {
          AppRoutes.billingSettings => ReportShop().pump(
            tester,
            app,
            size: size,
            app: app,
          ),
          AppRoutes.profile => PeopleShop().show(
            tester,
            app,
            width: size.width,
            height: size.height,
            app: app,
            settles: false,
          ),
          _ => MakeTestApp().pump(tester, app, size: size, app: app),
        };
        // Without the steps of a whole job: only where it is.
        final somebody = Newcomer.about(
          tester,
          Topic(
            id: 'line ${topic.id}',
            name: topic.name,
            what: topic.what,
            route: topic.route,
            arguments: topic.arguments,
            setting: topic.setting,
            shows: topic.shows,
          ),
        );
        await somebody.reads();
        final spot = somebody.runner.spot;
        if (spot == null) lost.add('${topic.id} "${topic.name}"');
        expect(somebody.runner.at, GuideAt.tells, reason: topic.id);
        expect(
          find.textContaining(
            topic.what.of(GuideTongue.english).split('.').first,
            findRichText: true,
          ),
          findsWidgets,
          reason: topic.id,
        );
        await somebody.close();
      }
      expect(lost, isEmpty, reason: 'he does not find these lines');
    });
  }
}
