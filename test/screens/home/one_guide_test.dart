import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/guide_runner.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/screens/home/home_tab.dart';
import 'package:stock_management/widgets/chiku/chiku_door.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/guide/ask_chiku.dart';
import 'package:stock_management/widgets/guide/chiku_hello.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/guide/guide_say.dart';

import '../../day/day_test_app.dart';
import '../../guide/jobs/newcomer.dart' show JobApp;
import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';

/// There were eight guides in the app. Now Chiku is the only one, and only when
/// somebody asks him.
void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  testWidgets('Home of a new shop explains nothing by itself', (tester) async {
    for (final size in const [Size(360, 760), Size(1366, 768)]) {
      final shop = DayShop()
        ..products = []
        ..bills = [];
      await shop.show(tester, const Scaffold(body: HomeTab()), size: size);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.byType(HomeTab), findsOneWidget);
      for (final old in [
        'Get your shop going',
        'Make this app fit your shop',
        'Set it up for me',
        'New for you',
        'steps left',
        'short questions left',
        'New here?',
        'Got it',
      ]) {
        expect(find.textContaining(old), findsNothing, reason: '$old, $size');
      }
      expect(shop.opened, isEmpty, reason: 'nothing opens by itself');
      await shoot(tester, 'home_new_${size.width.toInt()}');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the first minutes: one hello, and then nothing by itself', (
    tester,
  ) async {
    for (final size in const [Size(360, 760), Size(1366, 768)]) {
      final shop = DayShop()
        ..products = []
        ..bills = [];
      final pages = <String?>[];
      await shop.show(
        tester,
        const SizedBox(),
        size: size,
        app: JobApp(
          home: const Scaffold(body: HomeTab()),
          somebody: 'new-owner',
          pages: (route) {
            pages.add(route.name);
            return null;
          },
        ),
      );
      Future<void> pass(double seconds) async {
        for (var i = 0; i < seconds * 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await pass(8);
      expect(find.byType(ChikuHello), findsOneWidget, reason: '$size');
      expect(find.text('Need any help? Just ask me.'), findsOneWidget);
      await tester.tap(find.text('Okay'));
      await pass(2);
      expect(find.byType(ChikuHello), findsNothing);
      final layer = tester.state<GuideLayerState>(find.byType(GuideLayer));
      for (var tenSeconds = 0; tenSeconds < 18; tenSeconds++) {
        await pass(10);
        expect(DeskNav.instance.page, isNull);
        expect(DeskNav.instance.cover, isNull);
        expect(layer.runner.at, GuideAt.home);
        expect(find.byType(ChikuHello), findsNothing);
        expect(find.byType(AskChiku), findsNothing);
        expect(find.byType(GuideSay), findsNothing);
      }
      expect(pages, isEmpty, reason: 'no page was opened, also not setup');
      expect(find.byType(ChikuDoor).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }
  });

  test('what the old guides offered, he has', () {
    // "Get your shop going", "Make this app fit your shop", "New for you" and the
    // tips of the day, each by the page it led to.
    for (final id in [
      'firstProducts',
      'fastPos',
      'createInvoice',
      'billing.businessProfile',
      'userManagement',
      'features.setup',
      'answer.names',
      'answer.nova',
      'shopScan',
      'barcodeScanner',
      'lowStock',
      'excelExport',
      'transfer',
      'dashboard',
      'damage',
      'purchaseOrders',
      'batchTracking',
      'abcAnalysis',
      'auditLog',
      'profitLoss',
      'search',
      'allFeatures',
    ]) {
      expect(GuideBook.byId(id), isNotNull, reason: id);
    }
  });

  test('a phone that hid the old list still knows what it hid', () async {
    // The names of the sections are kept on the phone. One that is gone is
    // passed over.
    expect(
      HomeSection.values.map((s) => s.name),
      isNot(contains('gettingStarted')),
    );
  });
}
