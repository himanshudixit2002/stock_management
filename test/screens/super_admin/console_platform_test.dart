import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' hide PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/platform_config_model.dart';
import 'package:stock_management/screens/super_admin/console_scope.dart';
import 'package:stock_management/screens/super_admin/pages/people_page.dart';
import 'package:stock_management/services/platform_api.dart';
import 'package:stock_management/utils/date_formats.dart';
import 'package:stock_management/utils/person_key.dart';
import 'package:stock_management/widgets/show_sheet.dart' show SheetInMiddle;

import 'console_app.dart';

// The pages that are about all shops at once: messages, plans, the AI, health,
// the log and the settings. And the ways between them.

void main() {
  Future<Platform> page(
    WidgetTester tester,
    ConsolePage page, {
    Object? ask,
    bool filled = true,
    String level = 'full',
    Size size = const Size(1440, 1300),
    Future<void> Function(Platform platform)? before,
  }) async {
    final platform = await openConsole(
      tester,
      size: size,
      filled: filled,
      level: level,
      before: before,
    );
    shell(tester).go(page, ask: ask);
    await settle(tester);
    return platform;
  }

  /// The pretend database does not say when something changes in a collection
  /// that lies under many companies. The real one does.
  Future<void> again(WidgetTester tester, Platform platform) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(platform.app());
    await settle(tester);
    shell(tester).go(ConsolePage.messages);
    await settle(tester);
  }

  /// The trial of Rangoli is over, and nobody said what comes after it.
  Future<void> undecided(Platform platform) => platform.db
      .doc('companies/c3')
      .update({'plan.afterPlanId': FieldValue.delete()});

  group('messages', () {
    testWidgets('an answer reaches the letter it belongs to', (tester) async {
      final platform = await page(tester, ConsolePage.messages);
      expect(find.text('Waiting (1)'), findsOneWidget);
      await tap(
        tester,
        find.text('The printer cuts the last line of every bill.'),
      );
      expect(
        tester.widget<FilledButton>(yes('Send the answer')).onPressed,
        isNull,
      );
      await tester.enterText(field('Your answer'), 'Fixed in 1.0.48.');
      await tester.pump();
      await tap(tester, yes('Send the answer'));
      final letter = await platform.doc('companies/c1/feedback/f1');
      expect(letter['reply'], 'Fixed in 1.0.48.');
      expect(letter['state'], 'done');
      expect(letter['repliedBy'], root);
      // What the shop wrote is as it was.
      expect(letter['message'], startsWith('The printer cuts'));
      expect(await platform.logged(), contains('feedback.reply'));
      await again(tester, platform);
      expect(find.text('Waiting (0)'), findsOneWidget);
    });

    testWidgets('done without an answer, and open again', (tester) async {
      final platform = await page(tester, ConsolePage.messages);
      await tap(
        tester,
        find.text('The printer cuts the last line of every bill.'),
      );
      await tap(tester, find.text('Done, without an answer'));
      var letter = await platform.doc('companies/c1/feedback/f1');
      expect(letter['state'], 'done');
      expect(letter['reply'], isNull);

      await again(tester, platform);
      await tap(tester, find.text('Done (2)'));
      await tap(
        tester,
        find.text('The printer cuts the last line of every bill.'),
      );
      await tap(tester, find.text('Open it again'));
      letter = await platform.doc('companies/c1/feedback/f1');
      expect(letter['state'], 'open');
    });

    testWidgets('a message to shops on one plan', (tester) async {
      final platform = await page(
        tester,
        ConsolePage.messages,
        before: (platform) => platform.plansCount(),
      );
      await tap(tester, find.text('Write to shops'));
      await tap(tester, yes('Send'));
      expect(find.text('Write what it is about.'), findsOneWidget);
      await tester.enterText(field('What it is about'), 'Closed on Sunday');
      await tap(tester, find.text('Shops on some plans'));
      await tap(tester, yes('Send'));
      expect(find.text('Choose a plan.'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilterChip, 'Starter'));
      await tap(tester, yes('Send'));

      final all = await platform.db
          .collection('announcements')
          .where('title', isEqualTo: 'Closed on Sunday')
          .get();
      final said = all.docs.single.data();
      expect(said['planIds'], ['starter']);
      expect(said['everyone'], isTrue);
      expect(said['live'], isTrue);
      // The shops can read this, so it is no email.
      expect(said['createdBy'], root);
      expect(await platform.logged(), contains('announce.new'));
      expect(
        find.textContaining('Shops on Starter'),
        findsOneWidget,
        reason: 'It is on the list that opened.',
      );
    });

    testWidgets('a message is taken back, and deleted after a question', (
      tester,
    ) async {
      final platform = await page(tester, ConsolePage.messages, ask: 'shops');
      expect(find.text('A new page for buying'), findsOneWidget);
      await tap(tester, find.text('Take back'));
      expect((await platform.doc('announcements/m1'))['live'], isFalse);
      expect(find.text('Taken back'), findsOneWidget);
      await tap(tester, find.byTooltip('Delete'));
      await tap(tester, sure('Delete'));
      expect(await platform.doc('announcements/m1'), isEmpty);
      expect(
        await platform.logged(),
        containsAll(['announce.end', 'announce.delete']),
      );
    });

    testWidgets('it says who wrote a message, by their account', (
      tester,
    ) async {
      await page(tester, ConsolePage.messages, ask: 'shops');
      expect(find.textContaining('All shops'), findsOneWidget);
      expect(find.textContaining('by Meera Root'), findsOneWidget);
    });

    testWidgets('one whose last day is over needs another day first', (
      tester,
    ) async {
      final platform = await page(
        tester,
        ConsolePage.messages,
        ask: 'shops',
        before: (platform) => platform.db.doc('announcements/m1').update({
          'live': false,
          'until': Timestamp.fromDate(
            platform.today.subtract(const Duration(days: 3)),
          ),
        }),
      );
      expect(find.text('Show again'), findsNothing);
      await tap(tester, find.byTooltip('Change'));
      await tap(tester, find.widgetWithText(TextButton, 'No last day'));
      await tap(tester, yes('Save'));
      expect(find.text('Taken back'), findsOneWidget);
      // "Saved" goes away before the next word comes.
      await tester.pump(const Duration(seconds: 5));
      await tap(tester, find.text('Show again'));
      expect(find.text('They see it again'), findsOneWidget);
      expect((await platform.doc('announcements/m1'))['live'], isTrue);
    });

    testWidgets('its last day can be moved from one that is over', (
      tester,
    ) async {
      await page(
        tester,
        ConsolePage.messages,
        ask: 'shops',
        before: (platform) => platform.db.doc('announcements/m1').update({
          'until': Timestamp.fromDate(
            platform.today.subtract(const Duration(days: 3)),
          ),
        }),
      );
      expect(find.text('Over'), findsOneWidget);
      await tap(tester, find.byTooltip('Change'));
      await tap(tester, find.widgetWithText(TextButton, 'Change'));
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
    });

    testWidgets('a company that is shut sees nothing now, and that is said', (
      tester,
    ) async {
      final platform = await openConsole(tester, size: const Size(1440, 1300));
      shell(tester).openCompany('c4');
      await settle(tester);
      expect(find.text('Its people see it on their Home page'), findsNothing);
      await tap(tester, find.text('Send a message'));
      await tester.enterText(field('What it is about'), 'Please call us');
      await tap(tester, yes('Send'));
      expect(
        find.text('Saved. They see it once the company is open again.'),
        findsOneWidget,
      );
      expect(find.text('They see it now'), findsNothing);
      shell(tester).go(ConsolePage.messages, ask: 'shops');
      await settle(tester);
      expect(find.text('The company is stopped'), findsOneWidget);
      expect(await platform.logged(), contains('announce.new'));
    });
  });

  group('plans', () {
    testWidgets('they are published before one can be changed', (tester) async {
      final platform = await page(tester, ConsolePage.plans, filled: false);
      expect(find.text('New plan'), findsNothing);
      // Only what a new shop gets can be changed.
      expect(find.text('Change'), findsOneWidget);
      await tap(tester, yes('Publish'));
      final plans = await platform.db.collection('plans').get();
      expect([
        for (final d in plans.docs) d.id,
      ], unorderedEquals(['starter', 'growth', 'pro', 'max']));
      expect(await platform.logged(), ['catalog.publish']);
      expect(find.text('New plan'), findsOneWidget);
    });

    testWidgets('a new plan gets its id from its name', (tester) async {
      final platform = await page(tester, ConsolePage.plans);
      await tap(tester, find.text('New plan'));
      await tester.enterText(field('Name'), 'Starter');
      await tap(tester, yes('Make plan'));
      expect(
        find.text('There is a plan with this name already.'),
        findsOneWidget,
      );
      await tester.enterText(field('Name'), 'Small shop +');
      await tester.enterText(field('Price a month'), '499');
      await tester.enterText(field('Products'), '0');
      await tap(tester, find.widgetWithText(FilterChip, 'Returns'));
      await tap(tester, yes('Make plan'));
      final plan = await platform.doc('plans/small-shop');
      expect(plan['label'], 'Small shop +');
      expect(plan['nominalPrice'], 499);
      // 0 is a limit. An empty field is none.
      expect(plan['limits'], {'products': 0});
      expect(plan['lockedFeatures'], ['returns']);
      expect(await platform.logged(), contains('catalog.new'));
    });

    testWidgets('deleting says who is on it, and MAX stays', (tester) async {
      final platform = await page(tester, ConsolePage.plans);
      // Starter and Pro. A company without a plan of its own gets MAX.
      expect(find.byTooltip('Delete plan'), findsNWidgets(2));
      await tap(tester, find.byTooltip('Delete plan').first);
      // One was given it, and one came onto it when its trial was over.
      expect(
        find.textContaining('2 companies are on this plan.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('they keep it as it was in the beginning'),
        findsOneWidget,
      );
      await tap(tester, sure('Delete plan'));
      expect(await platform.doc('plans/starter'), isEmpty);
      expect(await platform.logged(), contains('catalog.delete'));
      // It goes on for them as the one that came with the app.
      final plan = platform.admin.companyById('c3')!.plan.definition;
      expect((plan.label, plan.limitFor('products')), ('Starter', 250));
    });

    testWidgets('and who would get it later', (tester) async {
      await page(
        tester,
        ConsolePage.plans,
        before: (platform) async {
          await platform.plansCount();
          final soon = Timestamp.fromDate(
            platform.today.add(const Duration(days: 9)),
          );
          await platform.db.doc('plans/festival').set({
            'label': 'Festival',
            'sortOrder': 9,
          });
          await platform.db.doc('companies/c1').update({
            'plan': {
              'planId': 'pro',
              'trialEndsAt': soon,
              'afterPlanId': 'festival',
            },
          });
          await platform.db.doc('publicConfig/platform').update({
            'newCompany': {
              'planId': 'festival',
              'trialDays': 30,
              'afterPlanId': 'festival',
            },
          });
        },
      );
      expect(find.text('0 companies'), findsOneWidget);
      await tap(tester, find.byTooltip('Delete plan').last);
      for (final words in [
        'No company is on this plan now.',
        '1 company gets it after its trial.',
        'New shops start with it.',
        'New shops get it after their trial.',
        'Without it they get MAX plan, and nobody is told.',
      ]) {
        expect(find.textContaining(words), findsOneWidget, reason: words);
      }
    });

    testWidgets('while the companies are not known, none is deleted', (
      tester,
    ) async {
      final platform = await page(
        tester,
        ConsolePage.plans,
        before: (platform) async {
          await platform.plansCount();
          platform.service.noCompanies = Exception('No internet.');
        },
      );
      expect(find.text('Not known yet'), findsNWidgets(3));
      expect(find.byTooltip('Delete plan'), findsNothing);

      platform.service.noCompanies = null;
      platform.admin.startWatching();
      await settle(tester);
      expect(find.text('Not known yet'), findsNothing);
      expect(find.byTooltip('Delete plan'), findsNWidgets(2));
    });

    testWidgets('what a new shop gets', (tester) async {
      final platform = await page(tester, ConsolePage.plans, filled: false);
      await tap(tester, find.widgetWithText(TextButton, 'Change'));
      await tester.enterText(field('Trial, in days'), '30');
      await tester.pump();
      await tap(tester, find.byType(DropdownButtonFormField<String>).last);
      await tap(tester, find.text('Starter').last);
      await tap(tester, yes('Save'));
      final config = await platform.doc('publicConfig/platform');
      // The plan was not touched, so it is not written.
      expect(config['newCompany'], {'trialDays': 30, 'afterPlanId': 'starter'});
      expect(config, isNot(contains('pause')));
    });

    testWidgets('one that is deleted can still stand there', (tester) async {
      final platform = await page(
        tester,
        ConsolePage.plans,
        before: (platform) async {
          await platform.db.doc('publicConfig/platform').set({
            'newCompany': {'planId': 'growth', 'trialDays': 9},
          });
        },
      );
      // Growth is not in the catalog. It is the one that came with the app.
      expect(find.text('Growth'), findsOneWidget);
      await tap(tester, find.widgetWithText(TextButton, 'Change').last);
      expect(tester.takeException(), isNull);
      await tester.enterText(field('Trial, in days'), '12');
      await tap(tester, yes('Save'));
      final config = await platform.doc('publicConfig/platform');
      expect(config['newCompany'], {'planId': 'growth', 'trialDays': 12});
    });

    testWidgets('that they wait while everything is free is said', (
      tester,
    ) async {
      final platform = await page(tester, ConsolePage.plans);
      final waits = find.textContaining('Everything is free for everyone now');
      expect(waits, findsOneWidget);
      expect(find.text('Shops with an invitation'), findsOneWidget);
      await platform.db.doc('publicConfig/platform').set({'freeForAll': false});
      await settle(tester);
      expect(waits, findsNothing);
    });
  });

  group('invitations', () {
    testWidgets('one is made, sent and used by a shop', (tester) async {
      final platform = await page(tester, ConsolePage.invitations);
      await tap(tester, find.text('Invite a shop'));
      await tester.enterText(field('For whom'), 'Verma Stores');
      await tap(tester, yes('Make it'));
      final made = (await platform.db.collection('invitations').get()).docs
          .firstWhere((d) => d.data()['name'] == 'Verma Stores');
      expect(InvitationCode.read(made.id), made.id);
      expect(made.data()['places'], 1);
      expect(made.data()['used'], 0);
      expect(made.data()['stopped'], isFalse);
      final until = (made.data()['until'] as Timestamp).toDate();
      expect(AppDates.daysUntil(until, now: DateTime.now()), 30);
      expect(await platform.logged(), contains('invitation.new'));

      // And there it is, to be sent.
      expect(find.text(InvitationCode.shown(made.id)), findsWidgets);
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add('${(call.arguments as Map)['text']}');
          }
          return null;
        },
      );
      await tap(tester, find.text('Copy the message'));
      expect(copied.single, contains('invite=${made.id}'));
      expect(copied.single, contains(InvitationCode.shown(made.id)));
      expect(copied.single, contains('free for everyone'));

      await platform.db.doc('companies/c3').update({'invitation': made.id});
      await made.reference.update({'used': 1});
      await settle(tester);
      expect(find.text('Came with it'), findsOneWidget);
      expect(find.text('Copy the message'), findsNothing);
      await tap(tester, find.text('Rangoli Textiles').last);
      expect(
        find.text(
          'Invitation ${InvitationCode.shown(made.id)}, for Verma Stores',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the list tells them apart', (tester) async {
      await page(tester, ConsolePage.invitations);
      for (final words in [
        'All (5)',
        'Open (2)',
        'Used (1)',
        'Over or taken back (2)',
        'Gupta General Store',
        '12 of 50',
      ]) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
      await tap(tester, find.text('Used (1)'));
      expect(find.text('Asha from the market'), findsOneWidget);
      expect(find.text('Old friend'), findsNothing);
    });

    testWidgets('one is taken back, and counts again', (tester) async {
      final platform = await page(tester, ConsolePage.invitations);
      Future<Object?> stopped() async =>
          (await platform.doc('invitations/PEN2AAAA'))['stopped'];
      await tap(tester, find.text('PEN2 AAAA'));
      await tap(tester, find.text('Take back'));
      await tap(tester, sure('Take it back'));
      expect(await stopped(), isTrue);
      await tap(tester, find.text('Let it count again'));
      expect(await stopped(), isFalse);
      expect(
        await platform.logged(),
        containsAll(['invitation.stop', 'invitation.start']),
      );
    });

    testWidgets('one gets more places and another day', (tester) async {
      final platform = await page(tester, ConsolePage.invitations);
      await tap(tester, find.text('GR9U PABC'));
      await tap(tester, find.widgetWithText(TextButton, 'Change'));
      await tester.enterText(field('How many shops can open with it'), '0');
      await tester.pump();
      expect(tester.widget<FilledButton>(yes('Save')).onPressed, isNull);
      await tester.enterText(field('How many shops can open with it'), '80');
      await tap(tester, find.text('7 days'));
      await tap(tester, yes('Save'));
      final now = await platform.doc('invitations/GR9UPABC');
      expect(now['places'], 80);
      expect(now['until'], isA<Timestamp>());
      // How often it was used is not touched.
      expect(now['used'], 12);
    });

    testWidgets('whoever only looks makes none', (tester) async {
      await page(tester, ConsolePage.invitations, level: 'look');
      expect(find.text('Invite a shop'), findsNothing);
      await tap(tester, find.text('PEN2 AAAA'));
      expect(find.text('Take back'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Change'), findsNothing);
    });

    testWidgets('where nobody needs one, that is said', (tester) async {
      final platform = await page(
        tester,
        ConsolePage.invitations,
        filled: false,
      );
      expect(find.text('No invitation yet'), findsOneWidget);
      expect(find.textContaining('nobody needs an invitation'), findsNothing);
      await platform.db.doc('publicConfig/platform').set({
        'signups': {'byInvitation': false},
      });
      await settle(tester);
      expect(find.textContaining('nobody needs an invitation'), findsOneWidget);
    });
  });

  group('AI', () {
    testWidgets('it is switched off after a question', (tester) async {
      final platform = await page(tester, ConsolePage.ai);
      await tap(tester, find.text('The AI is on'));
      expect(await platform.doc('platformConfig/ai'), isEmpty);
      await tap(tester, sure('Switch off'));
      expect((await platform.doc('platformConfig/ai'))['on'], isFalse);
      expect(find.text('The AI is off'), findsWidgets);
      expect(await platform.logged(), contains('platform.ai'));
    });

    testWidgets('limits: empty is as usual, 0 is none, -1 is no limit', (
      tester,
    ) async {
      final platform = await page(tester, ConsolePage.ai);
      await tap(tester, find.widgetWithText(TextButton, 'Change'));
      await tester.enterText(field('For one device'), '0');
      await tester.enterText(field('For one company'), '-1');
      await tap(tester, yes('Save'));
      final limits = await platform.doc('platformConfig/ai');
      expect(limits['deviceRupees'], 0);
      expect(limits['personRupees'], isNull);
      expect(limits['companyRupees'], -1);
      expect(find.text('None at all'), findsOneWidget);
      expect(find.text('₹300 a month, as usual'), findsOneWidget);
    });
  });

  group('AI that did not load again', () {
    testWidgets('says so, and what is there stays', (tester) async {
      final platform = await page(tester, ConsolePage.ai);
      platform.api.refuse = const PlatformException('The server sleeps.');
      await tap(tester, find.byTooltip('Look again'));
      expect(
        find.textContaining('The server sleeps. These are the numbers from'),
        findsOneWidget,
      );
      expect(find.text('Gupta General Store, 400 answers'), findsOneWidget);
      platform.api.refuse = null;
      await tap(tester, find.text('Try again'));
      expect(find.textContaining('The server sleeps.'), findsNothing);
    });

    testWidgets('the month is the one of the answer', (tester) async {
      await page(
        tester,
        ConsolePage.ai,
        before: (platform) async =>
            platform.api.month = const AiMonth(month: '202511', total: 3),
      );
      expect(find.text('November 2025'), findsOneWidget);
    });
  });

  group('health', () {
    testWidgets('it repairs what it found, and asks before it deletes', (
      tester,
    ) async {
      final platform = await page(tester, ConsolePage.health);
      expect(find.text('2 things to put right'), findsOneWidget);
      expect(find.text('Every shop code is there once'), findsOneWidget);
      await tap(tester, yes('Write records'));
      expect(platform.api.asked, ['repair account_without_record: lost']);

      await tap(tester, find.widgetWithText(TextButton, 'Delete the accounts'));
      expect(platform.api.asked, hasLength(1));
      await tap(tester, sure('Delete the accounts'));
      expect(
        platform.api.asked.last,
        'repair account_without_record.delete: lost',
      );
    });

    testWidgets('what takes long says how far it is, and how much went', (
      tester,
    ) async {
      final platform = await page(
        tester,
        ConsolePage.health,
        before: (platform) async => platform.api
          ..found = const PlatformCheckup(
            found: [
              PlatformCheck(
                id: 'half_erased',
                count: 1,
                items: [PlatformCheckItem(id: 'c5', name: 'Old Shop')],
              ),
            ],
          )
          ..rounds = [
            (done: 0, records: 400, left: ['c5']),
            (done: 0, records: 800, left: ['c5']),
            (done: 1, records: 1207, left: const []),
          ],
      );
      await tap(tester, yes('Finish deleting'));
      await tester.tap(sure('Finish deleting'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump(const Duration(milliseconds: 10));
      expect(
        find.text('Finish deleting. 400 records so far. Leave this page open'),
        findsOneWidget,
      );
      await settle(tester);
      expect(
        find.text('They are gone (1), 1,207 records deleted'),
        findsOneWidget,
      );
      expect(find.textContaining('Nothing was changed'), findsNothing);
      expect(platform.api.asked, ['repair half_erased: c5']);
    });

    testWidgets('and what is left when it does not go on', (tester) async {
      await page(
        tester,
        ConsolePage.health,
        before: (platform) async => platform.api.rounds = [
          (done: 0, records: 0, left: ['lost']),
        ],
      );
      await tap(tester, yes('Write records'));
      expect(
        find.text('Nothing was changed. Look at them one by one.'),
        findsOneWidget,
      );
    });

    testWidgets('what needs a person leads to its page', (tester) async {
      await page(tester, ConsolePage.health);
      await tap(tester, find.text('Rangoli Textiles'));
      expect(find.text('Add a person'), findsOneWidget);
    });
  });

  group('the log', () {
    testWidgets('it says what was and what is, and what broke off', (
      tester,
    ) async {
      await page(
        tester,
        ConsolePage.log,
        before: (platform) => platform.plansCount(),
      );
      expect(find.text('Plan: MAX plan → Starter'), findsOneWidget);
      expect(find.text('Did not work'), findsOneWidget);
      await tap(tester, find.widgetWithText(ChoiceChip, 'People'));
      expect(find.text('Plan: MAX plan → Starter'), findsNothing);
      expect(find.text('Deleted the account of Somebody Gone'), findsOneWidget);
    });

    /// So many lines that they do not all come at once, and an old one behind.
    Future<void> longLog(Platform platform) async {
      Timestamp ago(Duration time) =>
          Timestamp.fromDate(platform.today.subtract(time));
      final log = platform.db.collection('platformAuditLogs');
      for (var i = 0; i < 310; i++) {
        await log.add({
          'actorUid': root,
          'action': 'person.edit',
          'targetName': 'Person $i',
          'timestamp': ago(Duration(days: 3, minutes: i)),
        });
      }
      await log.add({
        'actorUid': root,
        'action': 'company.rename',
        'targetName': 'Very Old Shop',
        'timestamp': ago(const Duration(days: 40)),
      });
    }

    testWidgets('a search goes on in the older lines', (tester) async {
      await page(tester, ConsolePage.log, before: longLog);
      final box = find.widgetWithText(TextField, 'A name, an email, a word');
      await tester.enterText(box, 'very old');
      await settle(tester);
      expect(find.text('Nothing found'), findsOneWidget);
      expect(find.textContaining('the newest 300 lines'), findsOneWidget);
      await tap(tester, find.text('Older ones'));
      expect(find.text('Renamed Very Old Shop'), findsOneWidget);
      expect(tester.widget<TextField>(box).controller?.text, 'very old');
    });

    testWidgets('older lines come under the others', (tester) async {
      await page(tester, ConsolePage.log, before: longLog);
      final list = find.byType(CustomScrollView);
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      final at = position.pixels;
      await tester.tap(find.text('Older ones'));
      await settle(tester);
      expect(position.pixels, at);
      expect(position.maxScrollExtent, greaterThan(at));
      expect(find.text('Older ones'), findsNothing);
    });

    for (final size in [const Size(1440, 900), const Size(320, 700)]) {
      testWidgets('one company, however long its name, at ${size.width}', (
        tester,
      ) async {
        await page(tester, ConsolePage.log, size: size);
        await tap(tester, find.text('One company'));
        await tester.enterText(find.byType(TextField).last, 'Venkat');
        await settle(tester);
        await tester.tap(find.text(longCompanyName).last);
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(InputChip), findsOneWidget);
        expect(
          tester.getSize(find.byType(InputChip)).width,
          lessThanOrEqualTo(size.width - 32),
        );
        await tap(tester, find.byTooltip('All companies'));
        expect(find.text('One company'), findsOneWidget);
      });
    }

    testWidgets('who did it is said by their account, also in a copy', (
      tester,
    ) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add('${(call.arguments as Map)['text']}');
          }
          return null;
        },
      );
      await page(
        tester,
        ConsolePage.log,
        before: (platform) => platform.db.collection('platformAuditLogs').add({
          'actorUid': 'u1',
          'actorEmail': 'root@platform.test',
          'action': 'company.rename',
          'targetName': 'Some Shop',
          'timestamp': Timestamp.now(),
        }),
      );
      expect(find.text('Asha Gupta'), findsOneWidget);
      await tap(tester, find.text('Copy this list'));
      final lines = copied.single.split('\n');
      expect(
        lines.firstWhere((line) => line.contains('Renamed Some Shop')),
        contains('Asha Gupta'),
      );
      expect(copied.single, isNot(contains('root@platform.test')));
    });
  });

  group('settings', () {
    testWidgets('who can open a shop: with an invitation, anybody, nobody', (
      tester,
    ) async {
      final platform = await page(tester, ConsolePage.settings);
      Finder choice(String words) =>
          find.widgetWithText(RadioListTile<NewShops>, words);
      NewShops? now() => tester
          .widget<RadioGroup<NewShops>>(find.byType(RadioGroup<NewShops>))
          .groupValue;
      Future<Object?> signups() async =>
          (await platform.doc('publicConfig/platform'))['signups'];

      // Before anybody has said anything.
      expect(now(), NewShops.byInvitation);

      // Letting everybody in asks first.
      await tap(tester, choice('Anybody'));
      await tap(tester, find.text('Cancel'));
      expect(await platform.doc('publicConfig/platform'), isEmpty);
      await tap(tester, choice('Anybody'));
      await tap(tester, sure('Let everybody in'));
      expect(await signups(), {'open': true, 'byInvitation': false});
      expect(now(), NewShops.anybody);

      await tap(tester, choice('Nobody'));
      await tester.enterText(field('What new people read'), 'Back in May');
      await tap(tester, yes('Close'));
      expect(await signups(), {
        'open': false,
        'byInvitation': false,
        'note': 'Back in May',
      });
      expect(find.text('They read: Back in May'), findsOneWidget);

      await tap(tester, choice('Shops with an invitation'));
      // An older app does not know invitations, and says that nobody can come.
      expect(await signups(), {
        'open': false,
        'byInvitation': true,
        'note': 'Back in May',
      });
      expect(await platform.logged(), contains('platform.settings'));
    });

    testWidgets('free for everyone ends only after a yes', (tester) async {
      final platform = await page(tester, ConsolePage.settings);
      await tap(
        tester,
        find.widgetWithText(SwitchListTile, 'Free for everyone'),
      );
      // Two shops are on Starter, and one of them came there by its trial.
      expect(
        find.textContaining('2 companies are on a plan with limits'),
        findsOneWidget,
      );
      await tap(tester, find.text('Cancel'));
      expect(await platform.doc('publicConfig/platform'), isEmpty);
      await tap(
        tester,
        find.widgetWithText(SwitchListTile, 'Free for everyone'),
      );
      await tap(tester, sure('Let them count'));
      expect(
        (await platform.doc('publicConfig/platform'))['freeForAll'],
        isFalse,
      );
      expect(PlanCatalog.freeForAll, isFalse);
      await tap(
        tester,
        find.widgetWithText(SwitchListTile, 'Each shop has its plan'),
      );
      expect(
        (await platform.doc('publicConfig/platform'))['freeForAll'],
        isTrue,
      );
      expect(PlanCatalog.freeForAll, isTrue);
    });

    testWidgets('the break for everybody asks first', (tester) async {
      final platform = await page(tester, ConsolePage.settings);
      await tap(tester, find.text('The app is open'));
      await tap(tester, find.text('Cancel'));
      expect(await platform.doc('publicConfig/platform'), isEmpty);
      await tap(tester, find.text('The app is open'));
      await tap(tester, yes('Close for everybody'));
      final config = await platform.doc('publicConfig/platform');
      expect((config['pause'] as Map)['on'], isTrue);
      expect(find.text('The app is closed'), findsOneWidget);
    });

    testWidgets('how shops reach support', (tester) async {
      final platform = await page(tester, ConsolePage.settings);
      await platform.db.doc('publicConfig/platform').set({
        'newCompany': {'trialDays': 30},
      });
      await settle(tester);
      await tap(tester, find.widgetWithText(TextButton, 'Change').at(0));
      await tester.enterText(
        field('Phone, for calls and WhatsApp'),
        '+91 90000 00000',
      );
      await tap(tester, yes('Save'));
      final config = await platform.doc('publicConfig/platform');
      expect((config['support'] as Map)['phone'], '+91 90000 00000');
      // What was set before is still there, and nothing else was written.
      expect((config['newCompany'] as Map)['trialDays'], 30);
      expect(config, isNot(contains('pause')));
      expect(config, isNot(contains('features')));
    });

    testWidgets('the way to the plans is here, also while none counts', (
      tester,
    ) async {
      await page(tester, ConsolePage.settings);
      expect(find.byKey(const ValueKey('console-plans')), findsNothing);
      await tap(tester, find.text('Get the plans ready'));
      expect(find.textContaining('Nobody but you sees these'), findsOneWidget);
      // And the way back leads to the settings.
      await goBack(tester);
      expect(find.text('What it costs'), findsOneWidget);
    });

    testWidgets('the oldest app says whom it shuts out', (tester) async {
      final platform = await page(tester, ConsolePage.settings);
      await tap(tester, find.widgetWithText(TextButton, 'Change').at(1));
      await tester.enterText(field('Number of the version'), '53');
      await tester.pump();
      expect(find.textContaining('1 person has to update'), findsOneWidget);
      await tap(tester, yes('Save'));
      final config = await platform.doc('publicConfig/platform');
      expect((config['app'] as Map)['oldestBuild'], 53);
    });

    testWidgets('super admins come and go, and never oneself', (tester) async {
      final platform = await page(tester, ConsolePage.settings);
      expect(find.text('Meera Root (you)'), findsOneWidget);
      expect(find.byTooltip('More'), findsOneWidget, reason: 'Only the other.');
      await tap(tester, find.text('Add somebody'));
      expect(
        find.textContaining('The digits of keys stay hidden.'),
        findsOneWidget,
      );
      await tester.enterText(
        field('Email they sign in with'),
        'new@platform.test',
      );
      await tap(tester, yes('Add'));
      // Whoever adds one and thinks no further has given the smaller right.
      expect(platform.api.asked, ['admin new@platform.test full=false']);

      await tap(tester, find.byTooltip('More'));
      await tap(tester, find.text('Do everything').last);
      await tap(tester, sure('Yes'));
      expect(platform.api.asked.last, 'level helper full=true');

      await tap(tester, find.byTooltip('More'));
      await tap(tester, find.text('Take away'));
      await tap(tester, sure('Take away'));
      expect(platform.api.asked.last, 'no admin helper');
    });

    testWidgets('and whom the platform belongs to stays', (tester) async {
      await page(
        tester,
        ConsolePage.settings,
        before: (platform) async => platform.api.owners = {'helper'},
      );
      expect(find.textContaining('The platform belongs to'), findsOneWidget);
      expect(find.byTooltip('More'), findsNothing);
    });

    testWidgets('what older apps do not know is said', (tester) async {
      await page(tester, ConsolePage.settings);
      await tap(tester, find.text('The app is open'));
      expect(
        find.textContaining('older than 1.0.48 does not know the break'),
        findsOneWidget,
      );
      await tap(tester, find.text('Cancel'));
      await tap(tester, find.widgetWithText(TextButton, 'Change').at(1));
      expect(
        find.textContaining('older than 1.0.48 does not know this rule'),
        findsOneWidget,
      );
    });
  });

  group('the first page', () {
    testWidgets('counts the people as the page of the people does', (
      tester,
    ) async {
      await openConsole(tester);
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('people'),
            matching: find.byType(MergeSemantics),
          ),
          matching: find.text('8'),
        ),
        findsOneWidget,
      );
      shell(tester).go(ConsolePage.people);
      await settle(tester);
      expect(find.text('8 people'), findsOneWidget);
    });

    testWidgets('a trial that went on by itself is no question', (
      tester,
    ) async {
      await openConsole(tester, before: (platform) => platform.plansCount());
      expect(find.text('Trial is over'), findsNothing);
      expect(find.text('Without an owner'), findsOneWidget);
    });

    testWidgets('while everything is free, no plan is a trouble', (
      tester,
    ) async {
      await openConsole(
        tester,
        before: (platform) async {
          await undecided(platform);
          await platform.db.doc('companies/c1').update({
            'plan': {'planId': 'max', 'status': 'pastDue'},
          });
        },
      );
      expect(find.text('Plan not paid'), findsNothing);
      expect(find.text('Trial is over'), findsNothing);
      // What has nothing to do with a price is as it was.
      expect(find.text('Without an owner'), findsOneWidget);
      // So is a limit that was set for one company alone.
      expect(find.text('At a limit'), findsOneWidget);
    });

    testWidgets('names every kind of trouble, but of a deleted one no more', (
      tester,
    ) async {
      await openConsole(
        tester,
        size: const Size(1440, 1800),
        before: (platform) async {
          await platform.plansCount();
          await undecided(platform);
          await platform.db.doc('companies/c1').update({
            'plan': {'planId': 'max', 'status': 'pastDue'},
          });
          await platform.db.doc('companies/c5').update({
            'plan': {'planId': 'max', 'status': 'cancelled'},
          });
        },
      );
      for (final words in [
        'Waiting for an answer',
        'At a limit',
        'Plan not paid',
        'Without an owner',
        'Trial is over',
        'Stopped',
        'Deleted, but the data is still here',
        'Empty',
      ]) {
        expect(find.text(words), findsWidgets, reason: words);
      }
      expect(find.text('Plan cancelled'), findsNothing);
    });

    /// One shop in which all is well.
    Future<void> allWell(Platform platform) async {
      for (final id in ['c2', 'c3', 'c4', 'c5']) {
        await platform.db.doc('companies/$id').delete();
      }
      await platform.db.doc('companies/c1/feedback/f1').update({
        'state': 'done',
      });
    }

    testWidgets('that nothing needs anybody is only said when it is known', (
      tester,
    ) async {
      final platform = await openConsole(
        tester,
        before: (platform) async {
          await allWell(platform);
          platform.service.noLetters = Exception('No internet.');
        },
      );
      expect(find.textContaining('Nothing needs you'), findsNothing);
      expect(
        find.text(
          'Nothing found so far. The messages of the shops did not load.',
        ),
        findsOneWidget,
      );
      platform.service.noLetters = null;
      platform.api.refuse = const PlatformException('The server sleeps.');
      await tap(tester, find.text('Try again'));
      expect(
        find.text('Nothing found so far. It is not known who used the app.'),
        findsOneWidget,
      );
      platform.api.refuse = null;
      await tap(tester, find.text('Try again'));
      expect(find.textContaining('Nothing needs you'), findsOneWidget);
    });

    testWidgets('one who owns the platform and may only look can change that', (
      tester,
    ) async {
      final platform = await openConsole(
        tester,
        level: 'look',
        before: (platform) async => platform.api.now = const PlatformStanding(
          admin: true,
          level: 'look',
          claim: PlatformClaim.ready,
        ),
      );
      expect(find.text('This platform belongs to you'), findsOneWidget);
      expect(platform.admin.mayChange, isFalse);
      await tap(tester, find.text('Take all rights back'));
      expect(platform.api.asked, ['claim']);
      expect(platform.admin.mayChange, isTrue);
      expect(find.text('This platform belongs to you'), findsNothing);
    });

    testWidgets('whoever only looks is offered no first company', (
      tester,
    ) async {
      await openConsole(tester, filled: false, level: 'look');
      expect(find.text('Start here'), findsOneWidget);
      expect(find.text('Open the first company'), findsNothing);
      expect(find.text('This platform belongs to you'), findsNothing);
    });
  });

  group('ways', () {
    testWidgets('Ctrl K finds a company, a person and a page', (tester) async {
      await openConsole(tester);
      for (final (words, found) in [
        ('gupta gen', 'Owner: Asha Gupta'),
        ('ravi', 'ravi@sai.test'),
        ('sign up', 'They count for every shop at once'),
      ]) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settle(tester);
        await tester.enterText(find.byType(TextField).last, words);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await settle(tester);
        expect(find.text(found), findsWidgets, reason: words);
      }
    });

    for (final (size, window) in const [
      (Size(1440, 900), true),
      (Size(390, 844), false),
    ]) {
      testWidgets('search on ${window ? 'a computer' : 'a phone'}', (
        tester,
      ) async {
        await page(tester, ConsolePage.companies, size: size);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
        await settle(tester, 3);
        final box = tester.getSize(
          find
              .ancestor(
                of: find.widgetWithText(
                  TextField,
                  'A company, a person, a page',
                ),
                matching: find.byType(window ? SheetInMiddle : Scaffold),
              )
              .first,
        );
        expect(box.width, window ? 720 : size.width);
        // With the arrow the next one, and Enter goes there.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await settle(tester);
        expect(find.byType(PeoplePage), findsOneWidget);
      });
    }

    testWidgets('back goes page by page, and never out', (tester) async {
      await openConsole(tester);
      await tap(tester, find.text('People').first);
      await tap(tester, find.text('Asha Gupta'));
      expect(find.text('Sign out everywhere'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('8 people'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Your platform'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Your platform'), findsOneWidget);
    });

    testWidgets('a screen reader finds the menu beside every page', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      for (final size in [const Size(1440, 900), const Size(390, 844)]) {
        await openConsole(tester, size: size);
        shell(tester).openCompany('c1');
        await settle(tester);
        for (final page in [ConsolePage.companies, ConsolePage.people]) {
          expect(
            find.bySemanticsLabel(page.label),
            findsWidgets,
            reason: '${page.label} at ${size.width}',
          );
        }
        expect(find.bySemanticsLabel(RegExp('^Messages, 1')), findsOneWidget);
        expect(find.bySemanticsLabel('Gupta General Store'), findsWidgets);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      semantics.dispose();
    });

    testWidgets('on a phone the other pages are under More', (tester) async {
      await openConsole(tester, size: const Size(390, 844));
      expect(find.text('Health'), findsNothing);
      await tap(tester, find.text('More'));
      await tap(tester, find.text('Health'));
      expect(find.text('2 things to put right'), findsOneWidget);
    });

    testWidgets('what needs somebody leads to the ones it is about', (
      tester,
    ) async {
      await openConsole(
        tester,
        before: (platform) async {
          await platform.plansCount();
          await undecided(platform);
        },
      );
      await tap(tester, find.text('Trial is over'));
      expect(find.text('1 of 5 companies'), findsOneWidget);
      expect(find.text('Rangoli Textiles'), findsOneWidget);
    });

    testWidgets('who does not run the platform sees nothing of it', (
      tester,
    ) async {
      final platform = Platform();
      await platform.fill();
      await platform.admin.resolveSuperAdmin('somebody');
      screenOf(tester, const Size(1440, 900));
      await tester.pumpWidget(platform.app());
      await settle(tester);
      expect(find.text('Not available'), findsOneWidget);
      expect(find.text('Companies'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  test('a door never stays open longer than the rules allow', () async {
    final platform = Platform();
    await platform.fill();
    await platform.open();
    platform.admin.startWatching();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final company = platform.admin.companyById('c1')!;
    await platform.admin.enterCompany(company, work: true);
    final door = await platform.doc('platformDoors/$root');
    final until = (door['until'] as Timestamp).toDate();
    expect(
      until.difference(DateTime.now()),
      lessThan(const Duration(hours: 12)),
    );
  });
}
