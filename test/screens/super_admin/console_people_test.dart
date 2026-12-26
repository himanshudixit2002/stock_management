import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/platform_person_model.dart';
import 'package:stock_management/screens/super_admin/console_scope.dart';
import 'package:stock_management/services/platform_api.dart';

import 'console_app.dart';

// What can be done to a person, from the button to what the server is asked.

void main() {
  Future<Platform> personPage(
    WidgetTester tester,
    String uid, {
    String level = 'full',
    Future<void> Function(Platform platform)? before,
  }) async {
    final platform = await openConsole(
      tester,
      size: const Size(1440, 1300),
      level: level,
      before: before,
    );
    shell(tester).openPerson(uid);
    await settle(tester);
    return platform;
  }

  testWidgets('a new password: a link, or one to read out', (tester) async {
    final platform = await personPage(tester, 'u1');
    await tap(tester, find.text('New password'));
    await tap(tester, yes('Go on'));
    expect(platform.api.asked, ['password u1 link']);
    expect(find.text('https://link.test/again'), findsOneWidget);
    await tap(tester, yes('Done'));

    await tap(tester, find.text('New password'));
    await tap(tester, find.text('A password to read out'));
    await tap(tester, yes('Go on'));
    expect(platform.api.asked.last, 'password u1 temporary');
    expect(find.text('mango-river-42'), findsOneWidget);
  });

  testWidgets('somebody with a key gets new digits, after a question', (
    tester,
  ) async {
    final platform = await personPage(tester, 'k1');
    expect(find.text('New password'), findsNothing);
    // A key belongs to its shop, and to no other.
    expect(find.text('Put into one'), findsNothing);
    await tap(tester, find.text('New digits'));
    expect(platform.api.asked, isEmpty);
    await tap(tester, sure('Make new digits'));
    expect(platform.api.asked, ['password k1 temporary']);
  });

  testWidgets('blocking asks why, and can be taken back', (tester) async {
    final platform = await personPage(tester, 'u1');
    await tap(tester, find.text('Block'));
    await tester.enterText(find.byType(TextField).last, 'Call us');
    await tap(tester, yes('Block'));
    expect(platform.api.asked, ['block u1 true Call us']);

    shell(tester).openPerson('u4');
    await settle(tester);
    expect(find.textContaining('Asked us to'), findsOneWidget);
    await tap(tester, find.text('Let in again'));
    expect(platform.api.asked.last, 'block u4 false');
  });

  testWidgets('signing out everywhere asks first', (tester) async {
    final platform = await personPage(tester, 'u1');
    await tap(tester, find.text('Sign out everywhere'));
    await tap(tester, find.text('Cancel'));
    expect(platform.api.asked, isEmpty);
    await tap(tester, find.text('Sign out everywhere'));
    await tap(tester, sure('Sign out'));
    expect(platform.api.asked, ['sign out u1']);
  });

  testWidgets('deleting asks for the name, and leads back', (tester) async {
    final platform = await personPage(tester, 'u3');
    await tap(tester, find.text('Delete'));
    expect(tester.widget<FilledButton>(yes('Delete')).onPressed, isNull);
    await tester.enterText(
      field('Write the name to go on'),
      'nobody.in.any.company@example.test',
    );
    await tester.pump();
    await tap(tester, yes('Delete'));
    expect(platform.api.asked, ['delete u3']);
    expect(find.text('Your platform'), findsOneWidget);
  });

  testWidgets('why the server did not do it is said, and nothing else is', (
    tester,
  ) async {
    final platform = await personPage(tester, 'k1');
    platform.api.refuse = const PlatformException('Their shop is being moved.');
    await tap(tester, find.text('Delete'));
    await tester.enterText(field('Write the name to go on'), 'Raju');
    await tester.pump();
    await tap(tester, yes('Delete'));
    expect(find.textContaining('Their shop is being moved.'), findsOneWidget);
    // Still on their page.
    expect(find.text('Sign out everywhere'), findsOneWidget);
  });

  testWidgets('only what was changed is sent', (tester) async {
    final platform = await personPage(tester, 'u1');
    await tap(tester, find.widgetWithText(OutlinedButton, 'Edit'));
    await tester.enterText(field('Name'), 'Asha R Gupta');
    await tap(tester, yes('Save'));
    // Another email would have signed them out.
    expect(platform.api.asked, [
      'edit u1 name=Asha R Gupta phone=null email=null',
    ]);
  });

  testWidgets('into a company, with one of its own jobs', (tester) async {
    final platform = await personPage(tester, 'u3');
    await tap(tester, find.text('Put into one'));
    expect(tester.widget<FilledButton>(yes('Put in')).onPressed, isNull);
    await tap(tester, find.text('Choose one'));
    await tap(tester, find.text('Gupta General Store').last);
    await tap(tester, find.byType(DropdownButtonFormField<String>));
    // The owner is a step of its own.
    expect(find.text('Owner'), findsNothing);
    await tap(tester, find.text('Counter boy').last);
    await tap(tester, yes('Put in'));
    expect(platform.api.asked, ['put u3 into c1 as cashier']);
  });

  testWidgets('another job, the owner, and out again', (tester) async {
    final platform = await personPage(tester, 'u2');
    // Two shops. They own the first, and that has no menu.
    expect(find.byTooltip('More'), findsOneWidget);
    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Another job'));
    await tap(tester, find.byType(DropdownButtonFormField<String>));
    await tap(tester, find.text('Manager').last);
    await tap(tester, yes('Save'));

    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Make the owner'));
    await tap(tester, sure('Make owner'));

    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Take out'));
    await tap(tester, sure('Take out'));
    expect(platform.api.asked, [
      'job u2 in c1: manager',
      'owner of c1: u2',
      'take u2 out of c1',
    ]);
  });

  testWidgets('a new person, and how they get in', (tester) async {
    final platform = await openConsole(tester);
    shell(tester).go(ConsolePage.people);
    await settle(tester);
    await tap(tester, find.text('New person'));
    await tester.enterText(field('Name'), 'Neha');
    await tap(tester, yes('Make account'));
    expect(find.text('Write an email.'), findsOneWidget);
    await tester.enterText(field('Email'), 'neha@shop.test');
    await tap(tester, yes('Make account'));
    expect(platform.api.asked, ['new person Neha neha@shop.test   staff']);
    expect(find.text('https://link.test/first'), findsOneWidget);
  });

  testWidgets('everybody is found, also who has no record', (tester) async {
    await openConsole(tester);
    shell(tester).go(ConsolePage.people);
    await settle(tester);
    expect(find.text('8 people'), findsOneWidget);
    expect(find.text('lost@nowhere.test'), findsOneWidget);
    expect(find.text('No record'), findsOneWidget);

    // However the number of a key is typed.
    await tester.enterText(find.byType(TextField).first, 'kx7m2q');
    await settle(tester);
    expect(find.text('1 of 8 people'), findsOneWidget);
    expect(find.text('Raju'), findsOneWidget);
  });

  testWidgets('without the server, the records are still there', (
    tester,
  ) async {
    final platform = await openConsole(tester, filled: false);
    await platform.fill();
    platform.api.refuse = const PlatformException('The server did not answer.');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(platform.app());
    await settle(tester);
    shell(tester).go(ConsolePage.people);
    await settle(tester);
    expect(find.text('Asha Gupta'), findsOneWidget);
    expect(find.textContaining('The server did not answer.'), findsOneWidget);
    // Nobody is said to have no account, for nobody knows.
    expect(find.text('No account'), findsNothing);
    expect(find.text('Something is missing'), findsNothing);
  });

  testWidgets('whoever may only look finds nothing to change', (tester) async {
    await personPage(tester, 'u2', level: 'look');
    for (final words in [
      'New password',
      'Block',
      'Delete',
      'Sign out everywhere',
      'Put into one',
      'Edit',
    ]) {
      expect(find.text(words), findsNothing, reason: words);
    }
    expect(find.byTooltip('More'), findsNothing);
    expect(find.byTooltip('Write a note'), findsNothing);
  });

  testWidgets('a note is only for super admins, and is logged', (tester) async {
    final platform = await personPage(tester, 'u1');
    await tap(tester, find.byTooltip('Write a note'));
    await tester.enterText(field('Note'), 'Speaks only Marathi.');
    await tap(tester, yes('Save'));
    final note = (await platform.db.collection('platformNotes').doc('u1').get())
        .data();
    expect(note?['text'], 'Speaks only Marathi.');
    expect(await platform.logged(), contains('person.note'));
    expect(find.text('Speaks only Marathi.'), findsOneWidget);
  });

  // --- What cannot be done --------------------------------------------------

  testWidgets('only what the server does is offered, and else it says why', (
    tester,
  ) async {
    final platform = await personPage(
      tester,
      root,
      before: (platform) async {
        await platform.db.doc('users/helper').set({
          'name': 'Helping Hand',
          'email': 'helper@platform.test',
        });
        platform.api
          ..owners = {'u3'}
          ..people = [
            ...platform.api.people,
            const SignInAccount(uid: 'helper', email: 'helper@platform.test'),
          ];
      },
    );
    Future<void> offers(
      String uid,
      String why, {
      List<String> yes = const [],
      List<String> no = const [],
    }) async {
      shell(tester).openPerson(uid);
      await settle(tester);
      expect(find.textContaining(why), findsOneWidget, reason: uid);
      for (final words in yes) {
        expect(find.text(words), findsOneWidget, reason: '$uid: $words');
      }
      for (final words in no) {
        expect(find.text(words), findsNothing, reason: '$uid: $words');
      }
    }

    await offers(
      root,
      'This is you.',
      yes: ['New password', 'Sign out everywhere'],
      no: ['Block', 'Delete'],
    );
    await offers(
      'helper',
      'They run the platform with you',
      yes: ['Sign out everywhere'],
      no: ['Block', 'Delete', 'New password'],
    );
    // Not a super admin just now, and out of reach all the same.
    await offers(
      'u3',
      'The platform belongs to them.',
      yes: ['Owns the platform'],
      no: ['Block', 'Delete', 'New password'],
    );
    await tap(tester, find.widgetWithText(OutlinedButton, 'Edit'));
    expect(field('Name'), findsOneWidget);
    expect(field('Email'), findsNothing);
    await tap(tester, find.text('Cancel'));

    await offers(
      'u1',
      'They own Gupta General Store.',
      yes: ['Block', 'New password'],
      no: ['Delete'],
    );
    expect(platform.api.asked, isEmpty);
  });

  testWidgets('nor in the people of a company', (tester) async {
    final platform = await personPage(
      tester,
      'u1',
      before: (platform) async => platform.api.owners = {'u1'},
    );
    shell(tester).openCompany('c1', tab: CompanyTab.people);
    await settle(tester);
    expect(find.text('Asha Gupta'), findsOneWidget);
    // The two others. For the owner there is nothing left to do here.
    expect(find.byTooltip('More'), findsNWidgets(2));
    expect(platform.api.asked, isEmpty);
  });

  // --- What only they say ---------------------------------------------------

  /// Somebody whose own list says more than the shops do.
  Future<void> bigWords(Platform platform) async {
    await platform.db.doc('users/u3').update({
      'name': 'Vikram',
      'companyMemberships': [
        {
          'companyId': 'c1',
          'companyName': 'Gupta General Store',
          'role': 'admin',
          'roleId': 'owner',
        },
      ],
    });
    // Here the shop knows them, and says another job.
    await platform.db.doc('users/u2').update({
      'companyMemberships': [
        {'companyId': 'c2', 'companyName': 'x', 'roleId': 'owner'},
        {'companyId': 'c1', 'companyName': 'x', 'roleId': 'owner'},
      ],
    });
  }

  testWidgets('a shop that does not know them is shown apart', (tester) async {
    final platform = await personPage(tester, 'u3', before: bigWords);
    expect(
      find.text(
        'Gupta General Store is only on their own list. The shop does not '
        'know them.',
      ),
      findsOneWidget,
    );
    expect(find.text('Owner'), findsNothing);
    expect(find.byTooltip('More'), findsNothing);
    await tap(tester, find.text('Take it off the list'));
    expect(platform.api.asked, ['take u3 out of c1']);
    expect(find.text('Gupta General Store is off their list'), findsOneWidget);

    // They can still be put into it.
    await tap(tester, find.text('Put into one'));
    await tap(tester, find.text('Choose one'));
    expect(find.text('Gupta General Store'), findsWidgets);
  });

  testWidgets('one that is open for them only lost them from its list', (
    tester,
  ) async {
    final platform = await personPage(
      tester,
      'k1',
      before: (platform) => platform.db.doc('companies/c1/members/k1').delete(),
    );
    expect(
      find.textContaining('its list of people does not have them.'),
      findsOneWidget,
    );
    expect(find.text('Take it off the list'), findsNothing);
    await tap(tester, find.text('Its page'));
    expect(find.text('Repair'), findsOneWidget);
    expect(platform.api.asked, isEmpty);
  });

  testWidgets('the job is the one the shop says', (tester) async {
    await personPage(tester, 'u2', before: bigWords);
    expect(find.text('Owner, open now'), findsOneWidget);
    expect(find.text('Staff'), findsOneWidget);
  });

  testWidgets('and the lists do not take it for more than it is', (
    tester,
  ) async {
    await personPage(tester, 'u3', before: bigWords);
    shell(tester).openCompany('c1', tab: CompanyTab.people);
    await settle(tester);
    expect(find.text('Asha Gupta'), findsOneWidget);
    expect(find.text('Vikram'), findsNothing);

    shell(tester).go(ConsolePage.people);
    await settle(tester);
    expect(find.text('Vikram'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Owners'));
    expect(find.text('Asha Gupta'), findsOneWidget);
    expect(find.text('Vikram'), findsNothing);
  });

  testWidgets('the email they sign in with stands first', (tester) async {
    await personPage(
      tester,
      'u1',
      before: (platform) =>
          platform.db.doc('users/u1').update({'email': 'other@shop.test'}),
    );
    expect(find.text('asha@gupta-store.test'), findsWidgets);
    expect(find.text('other@shop.test'), findsNothing);
    expect(
      find.text(
        'They sign in with asha@gupta-store.test. Their record in the app '
        'says other@shop.test.',
      ),
      findsOneWidget,
    );
  });

  // --- What is not known yet ------------------------------------------------

  testWidgets('somebody who signs up now is not said to have no account', (
    tester,
  ) async {
    final platform = await personPage(tester, 'u1');
    final answer = Completer<void>();
    platform.api
      ..slowAccounts = answer.future
      ..people = [
        ...platform.api.people,
        SignInAccount(
          uid: 'fresh',
          email: 'naya@shop.test',
          seenAt: DateTime.now(),
        ),
      ];
    await platform.db.doc('users/fresh').set({
      'name': 'Naya',
      'email': 'naya@shop.test',
    });
    await settle(tester);
    shell(tester).openPerson('fresh');
    await settle(tester);
    expect(find.textContaining('no account'), findsNothing);
    expect(find.text('Not known yet'), findsOneWidget);
    expect(find.text('Never'), findsNothing);
    expect(find.text('New password'), findsOneWidget);

    answer.complete();
    await settle(tester);
    expect(find.text('Not known yet'), findsNothing);
    expect(find.text('Within the hour'), findsOneWidget);
  });

  testWidgets('nobody is said to be deleted before it is known', (
    tester,
  ) async {
    // They have an account and no record, and the accounts do not come.
    final platform = await personPage(
      tester,
      'lost',
      before: (platform) async => platform.api.refuse = const PlatformException(
        'The server did not answer.',
      ),
    );
    expect(find.text('Not here any more'), findsNothing);
    expect(find.text('The server did not answer.'), findsOneWidget);
    platform.api.refuse = null;
    await tap(tester, find.text('Try again'));
    expect(find.text('lost@nowhere.test'), findsWidgets);

    shell(tester).openPerson('nobody');
    await settle(tester);
    expect(find.text('Not here any more'), findsOneWidget);
  });
}
