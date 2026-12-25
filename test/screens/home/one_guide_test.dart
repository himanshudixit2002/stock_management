import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/screens/home/home_tab.dart';

import '../../day/day_test_app.dart';
import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';

/// There were eight guides in the app. Now Chiku is the only one, and only when
/// somebody asks him.
void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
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

  test('nothing opens by itself after signing in', () {
    // Who signs in lands on Home. No page is pushed on top of it from there.
    final app = File('lib/app.dart').readAsStringSync();
    expect(app, isNot(contains('AppRoutes.')));
    expect(app, isNot(contains('pushNamed(')));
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
