import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/screens/super_admin/console_scope.dart';
import 'package:stock_management/services/platform_api.dart';

import 'console_app.dart';

// What lies between the pages: a link that is there only once, forms that wait,
// answers that do not come, and the ways in and out.

void main() {
  const offline = PlatformException(
    'The server did not answer. Try again in a minute.',
    code: 'offline',
  );

  /// The form for a new company, filled in as far as it has to be.
  Future<void> fillCompany(WidgetTester tester, String name) async {
    await tester.enterText(field('Name of the company'), name);
    await tester.enterText(field('Email of its owner'), 'new@owner.test');
    await tester.pump();
  }

  group('how a new owner gets in', () {
    testWidgets('is said at once, also for the very first company', (
      tester,
    ) async {
      final platform = await openConsole(tester, filled: false);
      await tap(tester, find.text('Open the first company'));
      await fillCompany(tester, 'Nayi Dukaan');
      // What the console wants to know after it takes its time.
      platform.api.slowAccounts = Completer<void>().future;
      await tap(tester, yes('Open it'));
      // The first company took the place away that this was opened from.
      expect(find.text('Open the first company'), findsNothing);
      expect(find.text('Nayi Dukaan is open'), findsOneWidget);
      expect(find.text('https://link.test/first'), findsOneWidget);
      expect(
        find.textContaining('It works once, and for about an hour.'),
        findsOneWidget,
      );

      // It is there only now, so nothing closes it but the button.
      await goBack(tester);
      expect(find.text('https://link.test/first'), findsOneWidget);
      await tap(tester, yes('Done'));
      expect(find.text('https://link.test/first'), findsNothing);
      expect(find.text('Overview'), findsOneWidget);
    });

    for (final (was, link, words) in [
      (AccountWas.known, '', 'had an account already, and signs in as before.'),
      (AccountWas.fresh, '', 'but the link could not be made.'),
      (AccountWas.unproved, 'L', 'so the old password is gone.'),
    ]) {
      testWidgets('is said for an account that was ${was.name}, link "$link"', (
        tester,
      ) async {
        await openConsole(
          tester,
          size: const Size(1440, 1400),
          before: (platform) async => platform.api
            ..was = was
            ..link = link,
        );
        shell(tester).go(ConsolePage.companies);
        await settle(tester);
        await tap(tester, find.text('New company'));
        await fillCompany(tester, 'Nayi Dukaan');
        await tap(tester, yes('Open it'));
        expect(find.textContaining(words), findsOneWidget);
        final shown = link.isEmpty ? findsNothing : findsOneWidget;
        expect(find.text('Copy'), shown);
        expect(find.textContaining('about an hour'), shown);
        await tap(tester, yes('Done'));
        expect(find.text('Overview'), findsOneWidget);
      });
    }

    testWidgets('and sent once more it is the same company', (tester) async {
      final platform = await openConsole(tester, size: const Size(1440, 1400));
      shell(tester).go(ConsolePage.companies);
      await settle(tester);
      await tap(tester, find.text('New company'));
      await fillCompany(tester, 'Nayi Dukaan');
      platform.api.refuse = offline;
      await tap(tester, yes('Open it'));
      expect(find.text(offline.message), findsOneWidget);
      platform.api.refuse = null;
      await tap(tester, yes('Open it'));
      expect(find.text('Nayi Dukaan is open'), findsOneWidget);
      expect(platform.api.ids, hasLength(2));
      expect(platform.api.ids.first, platform.api.ids.last);
      expect(platform.api.ids.first, matches(RegExp(r'^[A-Za-z0-9]{20}$')));

      // The next one is another.
      await tap(tester, yes('Done'));
      shell(tester).go(ConsolePage.companies);
      await settle(tester);
      await tap(tester, find.text('New company'));
      await fillCompany(tester, 'Doosri Dukaan');
      await tap(tester, yes('Open it'));
      expect(platform.api.ids.last, isNot(platform.api.ids.first));
    });
  });

  group('a form', () {
    testWidgets('does not throw away what was typed without a question', (
      tester,
    ) async {
      await openConsole(tester, size: const Size(1440, 1400));
      shell(tester).go(ConsolePage.companies);
      await settle(tester);
      await tap(tester, find.text('New company'));
      // Nothing in it yet, so nothing is lost.
      await goBack(tester);
      expect(field('Name of the company'), findsNothing);

      await tap(tester, find.text('New company'));
      await fillCompany(tester, 'Nayi Dukaan');
      await goBack(tester);
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tap(tester, find.text('Cancel').last);
      expect(find.text('Nayi Dukaan'), findsOneWidget);

      await goBack(tester);
      await tap(tester, sure('Leave'));
      expect(field('Name of the company'), findsNothing);
      // Still on the page it was opened from.
      expect(find.text('New company'), findsOneWidget);
    });

    testWidgets('goes with Escape, wherever somebody is in it', (tester) async {
      await openConsole(tester, size: const Size(1440, 1400));
      shell(tester).go(ConsolePage.companies);
      await settle(tester);
      Future<void> escape() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(tester, 3);
      }

      await tap(tester, find.text('New company'));
      await escape();
      expect(field('Name of the company'), findsNothing);
      expect(find.text('New company'), findsOneWidget);

      await tap(tester, find.text('New company'));
      await fillCompany(tester, 'Nayi Dukaan');
      await escape();
      expect(find.text('Leave without saving?'), findsOneWidget);
      // The question first, and the form is still there.
      await escape();
      expect(find.text('Leave without saving?'), findsNothing);
      expect(find.text('Nayi Dukaan'), findsOneWidget);
    });

    testWidgets('nor what was chosen', (tester) async {
      await openConsole(
        tester,
        size: const Size(1440, 1400),
        before: (platform) => platform.plansCount(),
      );
      shell(tester).openCompany('c1', tab: CompanyTab.features);
      await settle(tester);
      await tap(tester, find.widgetWithText(TextButton, 'Change'));
      await tap(tester, find.widgetWithText(RadioListTile<String>, 'Starter'));
      await goBack(tester);
      expect(find.text('Leave without saving?'), findsOneWidget);
    });

    testWidgets('waits while it is being saved', (tester) async {
      final platform = await openConsole(tester, size: const Size(1440, 1400));
      shell(tester).openCompany('c5');
      await settle(tester);
      await tap(tester, find.text('Delete forever'));
      await tester.enterText(field('Write the name to go on'), 'Old Shop');
      await tester.pump();
      final answer = Completer<void>();
      platform.api.slow = answer.future;
      await tap(tester, yes('Delete forever'));
      expect(find.textContaining('12 records deleted so far.'), findsOneWidget);
      expect(find.textContaining('Leave this page open'), findsOneWidget);
      await goBack(tester);
      expect(find.text('Leave without saving?'), findsNothing);
      expect(find.textContaining('12 records deleted so far.'), findsOneWidget);
      answer.complete();
      await settle(tester);
      expect(find.text('Old Shop is deleted forever'), findsOneWidget);
    });

    testWidgets('takes no more than the server does', (tester) async {
      await openConsole(
        tester,
        size: const Size(1440, 1400),
        before: (platform) => platform.plansCount(),
      );
      shell(tester).go(ConsolePage.companies);
      await settle(tester);
      await tap(tester, find.text('New company'));
      String typed(String label) =>
          tester.widget<TextField>(field(label)).controller!.text;

      await tester.enterText(field('Name of the company'), 'A' * 130);
      await tester.pump();
      expect(typed('Name of the company'), 'A' * PlatformLengths.name);
      expect(find.text('120 of 120'), findsOneWidget);
      // One letter for whoever reads it, and three signs for the server.
      const letter = 'क्ष';
      expect(letter.runes, hasLength(3));
      await tester.enterText(field('Name of the company'), letter * 50);
      await tester.pump();
      expect(typed('Name of the company').runes, hasLength(120));
      await tester.enterText(field('Name of the company'), 'Nayi Dukaan');
      await tester.pump();
      expect(find.textContaining(' of 120'), findsNothing);

      await tester.enterText(field('Trial, in days'), '3650');
      await tester.enterText(field('Trial, in days'), '36500');
      await tester.pump();
      expect(typed('Trial, in days'), '3650');
    });
  });

  group('without an answer', () {
    testWidgets('the console is free again, and it can be done once more', (
      tester,
    ) async {
      final platform = await openConsole(tester, size: const Size(1440, 1700));
      shell(tester).openCompany('c1');
      await settle(tester);
      await tap(tester, find.text('Stop'));
      await tester.enterText(field('Why. They read this.'), 'Call us first.');
      platform.db.silent = true;
      await tap(tester, yes('Stop'));
      expect(find.text('One moment'), findsOneWidget);
      await tester.pump(const Duration(seconds: 25));
      await settle(tester);
      expect(find.text('One moment'), findsNothing);
      expect(find.textContaining('Check the internet.'), findsOneWidget);
      expect((await platform.company('c1'))['status'], isNull);

      // With all that was typed for it, and from wherever somebody is by then.
      platform.db.silent = false;
      shell(tester).go(ConsolePage.people);
      await settle(tester);
      await tap(tester, find.text('RETRY'));
      expect(find.text('Gupta General Store stopped'), findsOneWidget);
      final stored = await platform.company('c1');
      expect(stored['status'], 'suspended');
      expect(stored['statusNote'], 'Call us first.');
    });

    testWidgets('of the server too, but not after a no', (tester) async {
      final platform = await openConsole(tester, size: const Size(1440, 1300));
      shell(tester).openPerson('u1');
      await settle(tester);
      Future<void> signOut() async {
        await tap(tester, find.text('Sign out everywhere'));
        await tap(tester, sure('Sign out'));
      }

      platform.api.refuse = offline;
      await signOut();
      expect(find.text('RETRY'), findsOneWidget);
      platform.api.refuse = null;
      await tap(tester, find.text('RETRY'));
      expect(platform.api.asked, ['sign out u1', 'sign out u1']);
      // One word goes away before the next one comes.
      await settle(tester, 30);

      platform.api.refuse = const PlatformException('They are gone.');
      await signOut();
      expect(find.text('They are gone.'), findsOneWidget);
      expect(find.text('RETRY'), findsNothing);
    });
  });

  group('the list of companies', () {
    testWidgets('did not fail because an email was refused', (tester) async {
      final platform = await openConsole(tester, filled: false);
      shell(tester).go(ConsolePage.settings);
      await settle(tester);
      platform.api.refuse = const PlatformException('Nobody has this email.');
      await tap(tester, find.text('Add somebody'));
      await tester.enterText(field('Email they sign in with'), 'x@y.test');
      await tap(tester, yes('Add'));
      expect(find.text('Nobody has this email.'), findsOneWidget);
      for (final page in [ConsolePage.home, ConsolePage.companies]) {
        shell(tester).go(page);
        await settle(tester);
        expect(find.text('This did not load'), findsNothing, reason: page.name);
      }
      expect(find.text('No companies yet'), findsOneWidget);
    });

    testWidgets('that failed is not an empty one, whatever is saved since', (
      tester,
    ) async {
      final platform = await openConsole(
        tester,
        filled: false,
        before: (platform) async =>
            platform.service.noCompanies = Exception('No internet.'),
      );
      expect(find.text('This did not load'), findsOneWidget);
      shell(tester).go(ConsolePage.settings);
      await settle(tester);
      await tap(tester, find.widgetWithText(TextButton, 'Change').at(0));
      await tester.enterText(field('Phone, for calls and WhatsApp'), '1');
      await tap(tester, yes('Save'));
      shell(tester).go(ConsolePage.home);
      await settle(tester);
      expect(find.text('This did not load'), findsOneWidget);
      expect(find.text('Start here'), findsNothing);

      platform.service.noCompanies = null;
      await tap(tester, find.text('Try again'));
      expect(find.text('Start here'), findsOneWidget);
    });
  });

  testWidgets('the console shuts when super admin is taken away', (
    tester,
  ) async {
    final platform = await openConsole(tester, size: const Size(1440, 1400));
    shell(tester).openCompany('c1');
    await settle(tester);
    await tap(tester, find.text('Rename'));
    expect(field('Name'), findsOneWidget);
    await platform.db.doc('superAdmins/$root').delete();
    await settle(tester);
    expect(field('Name'), findsNothing, reason: 'The form closes with it.');
    expect(find.text('Not available'), findsOneWidget);
    expect(find.text('Gupta General Store'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('and offers no more than looking when that is all that is left', (
    tester,
  ) async {
    final platform = await openConsole(tester, size: const Size(1440, 1700));
    shell(tester).openCompany('c1');
    await settle(tester);
    expect(find.text('Rename'), findsOneWidget);
    await platform.db.doc('superAdmins/$root').update({'level': 'look'});
    await settle(tester);
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Look inside'), findsOneWidget);
  });

  testWidgets('whoever becomes a super admin here sees everything at once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(PlanCatalog.resetToSeed);
    screenOf(tester, const Size(1440, 900));
    final platform = Platform();
    await tester.runAsync(() async {
      await platform.fill();
      await platform.admin.resolveSuperAdmin(root);
    });
    platform.api
      ..now = const PlatformStanding(claim: PlatformClaim.ready)
      ..claims = () =>
          platform.db.doc('superAdmins/$root').set({'level': 'full'});
    await tester.pumpWidget(platform.app());
    await settle(tester);
    expect(find.text('Not available'), findsOneWidget);

    await tap(tester, find.text('Open super admin'));
    await settle(tester, 8);
    expect(find.text('Your platform'), findsOneWidget);
    expect(find.text('Waiting for an answer'), findsOneWidget);
    shell(tester).go(ConsolePage.people);
    await settle(tester);
    expect(find.text('8 people'), findsOneWidget);
  });

  testWidgets('a phone finds the search on the first page and under More', (
    tester,
  ) async {
    await openConsole(tester, size: const Size(390, 844));
    final box = find.widgetWithText(TextField, 'A company, a person, a page');
    await tap(tester, find.byTooltip('Search'));
    expect(box, findsOneWidget);
    await tester.enterText(box, 'asha');
    await tester.pump();
    await tap(tester, find.text('Asha Gupta').last);
    expect(find.text('Sign out everywhere'), findsOneWidget);

    await tap(tester, find.text('More'));
    await tap(tester, find.text('Search'));
    expect(box, findsOneWidget);
  });

  testWidgets('a computer has it in the menu, and not twice', (tester) async {
    await openConsole(tester);
    expect(find.byTooltip('Search'), findsNothing);
    expect(find.text('Search'), findsOneWidget);
  });
}
