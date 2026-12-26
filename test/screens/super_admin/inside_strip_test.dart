import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/screens/super_admin/inspection_banner.dart';

import 'console_app.dart';

// The strip over a company somebody works in: whether what they change is saved.
// The door to it can be shut meanwhile, from another tab or by the time.

void main() {
  late Platform platform;
  final pages = GlobalKey<NavigatorState>();

  Future<void> workInside(
    WidgetTester tester, {
    Size size = const Size(1200, 800),
    double letters = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    screenOf(tester, size);
    platform = Platform();
    await tester.runAsync(() async {
      await platform.fill();
      await platform.open();
      platform.admin.startWatching();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final company = platform.admin.companyById('c1')!;
      await platform.admin.enterCompany(company, work: true);
      platform.auth.inside = 'c1';
    });
    await tester.pumpWidget(
      platform.app(
        letters: letters,
        home: InspectionBanner(
          navigatorKey: pages,
          child: Navigator(
            key: pages,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Its first page')),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('You work inside Gupta General Store'), findsOneWidget);
    expect(find.text('What you change is real.'), findsOneWidget);
    expect(find.text('Open it again'), findsNothing);
  }

  DocumentReference<Map<String, dynamic>> door() =>
      platform.db.doc('platformDoors/$root');

  Future<void> anotherTabGoesInto(WidgetTester tester, String id) async {
    await door().set({
      'companyId': id,
      'until': Timestamp.fromDate(DateTime.now().add(const Duration(hours: 1))),
    });
    await settle(tester);
  }

  testWidgets('it says so when another tab went into another company', (
    tester,
  ) async {
    await workInside(tester);
    await anotherTabGoesInto(tester, 'c2');
    expect(find.text('What you change is real.'), findsNothing);
    expect(
      find.text(
        'You went into another company in another tab. Nothing is saved here '
        'now.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Open it again'));
    await settle(tester);
    expect(find.text('What you change is real.'), findsOneWidget);
    expect((await door().get()).data()?['companyId'], 'c1');
  });

  testWidgets('and leaves the door of the other company as it is', (
    tester,
  ) async {
    await workInside(tester);
    await anotherTabGoesInto(tester, 'c2');
    await tester.tap(find.text('Back to super admin'));
    await settle(tester);
    expect((await door().get()).data()?['companyId'], 'c2');
    expect(platform.admin.isInspecting, isFalse);
    expect(platform.auth.inside, isNull);
  });

  testWidgets('it says so when another tab left it', (tester) async {
    await workInside(tester);
    await door().delete();
    await settle(tester);
    expect(find.textContaining('You left it in another tab.'), findsOneWidget);
  });

  testWidgets('and when the time is over, without a press', (tester) async {
    await workInside(tester);
    await door().update({
      'until': Timestamp.fromDate(
        DateTime.now().add(const Duration(milliseconds: 600)),
      ),
    });
    await tester.pump();
    expect(find.text('What you change is real.'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('The time is over.'), findsOneWidget);
    await tester.tap(find.text('Open it again'));
    await settle(tester);
    expect(find.text('What you change is real.'), findsOneWidget);
  });

  testWidgets('a door that does not open again says why', (tester) async {
    await workInside(tester);
    await door().delete();
    await settle(tester);
    platform.db.silent = true;
    await tester.tap(find.text('Open it again'));
    await tester.pump(const Duration(seconds: 25));
    await settle(tester);
    expect(find.textContaining('Check the internet.'), findsOneWidget);
    expect(find.textContaining('You left it in another tab.'), findsOneWidget);
  });

  testWidgets('whoever may only look by now is told, and gets no door', (
    tester,
  ) async {
    await workInside(tester);
    await platform.db.doc('superAdmins/$root').update({'level': 'look'});
    await settle(tester);
    expect(find.textContaining('You may only look now.'), findsOneWidget);
    expect(find.textContaining('Nothing is saved here now.'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Open it again'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('without super admin nobody stays inside', (tester) async {
    await workInside(tester);
    pages.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('A page of the shop')),
      ),
    );
    await settle(tester);
    await platform.db.doc('superAdmins/$root').delete();
    await settle(tester);
    expect(find.text('Back to super admin'), findsNothing);
    expect(find.text('A page of the shop'), findsNothing);
    expect(platform.auth.inside, isNull);
  });

  testWidgets('it fits a small phone with big letters', (tester) async {
    await workInside(tester, size: const Size(320, 640), letters: 2);
    await anotherTabGoesInto(tester, 'c2');
    expect(find.text('Open it again'), findsOneWidget);
    expect(find.text('Back to super admin'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
