import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/screens/super_admin/company/company_actions.dart';
import 'package:stock_management/screens/super_admin/company/company_forms.dart';
import 'package:stock_management/screens/super_admin/console_scope.dart';
import 'package:stock_management/screens/super_admin/person/person_actions.dart';
import 'package:stock_management/services/platform_api.dart';

import 'console_app.dart';

// Every page of the console, on every kind of screen, by day and by night, with
// big letters. Whatever does not fit makes a test fail.

const _phone = Size(360, 740);
const _smallPhone = Size(320, 568);
const _tablet = Size(820, 1180);
const _laptop = Size(1280, 800);
const _desk = Size(1920, 1080);
const _wall = Size(2560, 1440);

void main() {
  /// Nothing stuck out of the page.
  void fits(WidgetTester tester, String what) {
    final trouble = tester.takeException();
    expect(
      trouble,
      isNull,
      reason: '$what ${trouble is FlutterError ? trouble.toStringDeep() : ''}',
    );
  }

  for (final (name, size, letters, night) in [
    ('a phone', _phone, 1.0, false),
    ('a small phone with big letters', _smallPhone, 1.6, true),
    ('a small phone with the biggest letters', _smallPhone, 2.0, false),
    ('a tablet', _tablet, 1.0, false),
    ('a laptop', _laptop, 1.0, true),
    ('a big screen', _desk, 1.0, false),
    ('a big screen with big letters', _desk, 1.5, false),
    ('the widest screen', _wall, 1.0, true),
  ]) {
    testWidgets('every page of the menu fits on $name', (tester) async {
      await openConsole(tester, size: size, letters: letters, night: night);
      fits(tester, 'home');
      for (final page in ConsolePage.values) {
        shell(tester).go(page);
        await settle(tester);
        fits(tester, page.name);
      }
    });

    testWidgets('a company and a person fit on $name', (tester) async {
      await openConsole(tester, size: size, letters: letters, night: night);
      for (final id in ['c1', 'c2', 'c3', 'c4', 'c5']) {
        for (final tab in CompanyTab.values) {
          // All parts of the first two, and how the others begin.
          if (id != 'c1' && id != 'c2' && tab != CompanyTab.overview) continue;
          shell(tester).openCompany(id, tab: tab);
          await settle(tester);
          fits(tester, '$id ${tab.name}');
        }
      }
      for (final uid in ['u1', 'u2', 'u3', 'u4', 'k1', 'lost', root]) {
        shell(tester).openPerson(uid);
        await settle(tester);
        fits(tester, uid);
      }
    });
  }

  /// As much as can be out of the ordinary at once.
  Future<void> unusual(Platform platform) async {
    final db = platform.db;
    await db.doc('companies/c5').update({'erasing': true});
    await db.doc('companies/c1').update({
      'plan': {
        'planId': 'pro',
        'status': 'cancelled',
        'afterPlanId': 'starter',
      },
    });
    await db.doc('users/u1').update({
      'email': 'somebody.else.with.a.long.address@example-company.test',
    });
    await db.doc('users/u3').update({
      'companyMemberships': [
        {'companyId': 'c2', 'companyName': 'x', 'roleId': 'owner'},
      ],
    });
    await db.collection('announcements').add({
      'title': 'Please call us about the plan of your shop',
      'companyId': 'c4',
      'live': true,
      'createdAt': Timestamp.now(),
      'createdBy': 'u2',
    });
    platform.api
      ..owners = {'u3'}
      ..now = const PlatformStanding(
        admin: true,
        level: 'look',
        claim: PlatformClaim.verify,
      );
  }

  // A page is only drawn as far as the screen goes, so this one is very tall.
  for (final (width, letters) in [
    (320.0, 1.0),
    (320.0, 2.0),
    (700.0, 2.0),
    (1100.0, 1.4),
    (2560.0, 2.0),
  ]) {
    testWidgets('all of a page fits, $width wide with letters x$letters', (
      tester,
    ) async {
      await openConsole(
        tester,
        size: Size(width, 5000),
        letters: letters,
        before: unusual,
      );
      fits(tester, 'home');
      for (final page in ConsolePage.values) {
        shell(tester).go(page);
        await settle(tester);
        fits(tester, page.name);
      }
      for (final id in ['c1', 'c2', 'c5']) {
        for (final tab in CompanyTab.values) {
          shell(tester).openCompany(id, tab: tab);
          await settle(tester);
          fits(tester, '$id ${tab.name}');
        }
      }
      for (final uid in ['u1', 'u3', root]) {
        shell(tester).openPerson(uid);
        await settle(tester);
        fits(tester, uid);
      }
    });
  }

  for (final (name, size, letters, night) in [
    ('a small phone with the biggest letters', _smallPhone, 2.0, true),
    ('a tablet', _tablet, 1.0, false),
    ('the widest screen', _wall, 1.0, false),
  ]) {
    testWidgets('what is out of the ordinary fits on $name', (tester) async {
      for (final level in ['full', 'look']) {
        final platform = await openConsole(
          tester,
          size: size,
          letters: letters,
          night: night,
          level: level,
          before: unusual,
        );
        fits(tester, 'home, $level');
        for (final id in ['c1', 'c5']) {
          shell(tester).openCompany(id);
          await settle(tester);
          fits(tester, '$id, $level');
        }
        for (final uid in ['u1', 'u3', root]) {
          shell(tester).openPerson(uid);
          await settle(tester);
          fits(tester, '$uid, $level');
        }
        shell(tester).go(ConsolePage.messages, ask: 'shops');
        await settle(tester);
        fits(tester, 'messages, $level');
        // The server does not answer any more.
        platform.api.refuse = const PlatformException(
          'The server did not answer. Try again in a minute.',
        );
        for (final page in [ConsolePage.ai, ConsolePage.home]) {
          shell(tester).go(page);
          await settle(tester);
          await tap(
            tester,
            find
                    .byTooltip(
                      page == ConsolePage.ai ? 'Look again' : 'Count again',
                    )
                    .evaluate()
                    .isEmpty
                ? find.text('Count again')
                : find.byTooltip(
                    page == ConsolePage.ai ? 'Look again' : 'Count again',
                  ),
          );
          fits(tester, '${page.name} without the server, $level');
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('the forms and what they hand over fit on $name', (
      tester,
    ) async {
      final platform = await openConsole(
        tester,
        size: size,
        letters: letters,
        night: night,
        before: unusual,
      );
      final context = shell(tester).inside!;
      Future<void> look(String what, Future<void> Function() open) async {
        unawaited(open());
        await settle(tester);
        fits(tester, what);
        // Back, and past the question about what was typed.
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .popUntil((route) => route.isFirst);
        await settle(tester);
      }

      final admin = platform.admin;
      await look('new company', () => showNewCompany(context));
      await look(
        'the plan after one that is over',
        () => showPlanEditor(context, admin.companyById('c1')!),
      );
      await look(
        'deleting forever',
        () => eraseCompanyForever(context, admin.companyById('c5')!),
      );
      await look('new person', () => showNewPerson(context));
      for (final was in AccountWas.values) {
        for (final link in ['', 'https://link.test/${'long' * 40}']) {
          await look(
            'handing over: ${was.name}',
            () => handOver(
              shell(tester),
              NewAccount(uid: 'u1', link: link, was: was),
              title: '$longCompanyName is open',
              who: 'Its owner',
              phone: '',
              message: '',
            ),
          );
        }
      }
    });
  }

  testWidgets('an empty platform shows where to begin', (tester) async {
    for (final size in [_phone, _laptop]) {
      await openConsole(tester, size: size, filled: false);
      expect(find.text('Start here'), findsOneWidget);
      expect(find.text('Open the first company'), findsOneWidget);
      for (final page in ConsolePage.values) {
        shell(tester).go(page);
        await settle(tester);
        fits(tester, page.name);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
