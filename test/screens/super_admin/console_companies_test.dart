import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/screens/super_admin/console_scope.dart';
import 'package:stock_management/services/platform_api.dart';

import 'console_app.dart';

// What can be done to a company, from the button to the database. The console
// stops and deletes real businesses, so every question before it is held here.

void main() {
  Future<Platform> companyPage(
    WidgetTester tester,
    String id, {
    CompanyTab tab = CompanyTab.overview,
    String level = 'full',
    Future<void> Function(Platform platform)? before,
  }) async {
    final platform = await openConsole(
      tester,
      size: const Size(1440, 1700),
      level: level,
      before: before,
    );
    shell(tester).openCompany(id, tab: tab);
    await settle(tester);
    return platform;
  }

  testWidgets('stopping asks first, and says to its people why', (
    tester,
  ) async {
    final platform = await companyPage(tester, 'c1');
    await tap(tester, find.text('Stop'));
    expect(find.text('Stop Gupta General Store?'), findsOneWidget);

    // Nothing has happened yet, and "Cancel" leaves it so.
    await tap(tester, find.text('Cancel'));
    expect((await platform.company('c1'))['status'], isNull);

    await tap(tester, find.text('Stop'));
    await tester.enterText(field('Why. They read this.'), 'Call us first.');
    await tap(tester, yes('Stop'));
    final stored = await platform.company('c1');
    expect(stored['status'], 'suspended');
    expect(stored['statusNote'], 'Call us first.');
    expect(await platform.logged(), contains('status.suspended'));
    expect(find.textContaining('They read: Call us first.'), findsOneWidget);
  });

  testWidgets('a stopped company starts again', (tester) async {
    final platform = await companyPage(tester, 'c4');
    await tap(tester, find.text('Start again'));
    final stored = await platform.company('c4');
    expect(stored['status'], 'active');
    expect(stored['statusNote'], '');
    expect(await platform.logged(), contains('status.active'));
  });

  testWidgets('deleting keeps the data, and only then it can go forever', (
    tester,
  ) async {
    final platform = await companyPage(tester, 'c1');
    expect(find.text('Delete forever'), findsNothing);
    await tap(tester, find.text('Delete'));
    await tap(tester, yes('Delete'));
    expect((await platform.company('c1'))['status'], 'deleted');
    expect(
      (await platform.db
              .collection('companies')
              .doc('c1')
              .collection('products')
              .get())
          .docs,
      hasLength(4),
    );
    expect(find.text('Delete forever'), findsOneWidget);
    expect(find.text('Bring back'), findsOneWidget);
  });

  testWidgets('deleting forever asks for the name', (tester) async {
    final platform = await companyPage(tester, 'c5');
    await tap(tester, find.text('Delete forever'));
    FilledButton button() => tester.widget<FilledButton>(yes('Delete forever'));
    expect(button().onPressed, isNull);

    await tester.enterText(field('Write the name to go on'), 'old shop');
    await tester.pump();
    expect(button().onPressed, isNull, reason: 'It has to be the whole name.');

    await tester.enterText(field('Write the name to go on'), 'Old Shop');
    await tap(tester, find.byType(CheckboxListTile));
    await tap(tester, yes('Delete forever'));
    expect(platform.api.asked, ['erase c5 accounts=true']);
    // Back on the list.
    expect(find.text('Companies'), findsWidgets);
    expect(find.text('Delete forever'), findsNothing);
  });

  testWidgets('a company that did not go says why, and can be tried again', (
    tester,
  ) async {
    final platform = await companyPage(tester, 'c5');
    platform.api.refuse = const PlatformException('The server is busy.');
    await tap(tester, find.text('Delete forever'));
    await tester.enterText(field('Write the name to go on'), 'Old Shop');
    await tester.pump();
    await tap(tester, yes('Delete forever'));
    expect(find.textContaining('The server is busy.'), findsOneWidget);
    expect(yes('Delete forever'), findsOneWidget);
  });

  testWidgets('its name, its code and a repair go to the server', (
    tester,
  ) async {
    final platform = await companyPage(tester, 'c1');
    await tap(tester, find.text('Rename'));
    await tester.enterText(field('Name'), 'Gupta and Sons');
    await tap(tester, yes('Save'));

    await tap(tester, find.text('New shop code'));
    await tap(tester, find.widgetWithText(ElevatedButton, 'New code'));

    await tap(tester, find.text('Switch the shop code off'));
    await tap(tester, find.widgetWithText(ElevatedButton, 'Switch off'));

    await tap(tester, find.text('Repair'));
    expect(platform.api.asked, [
      'rename c1 to Gupta and Sons',
      'code of c1',
      'code of c1 off',
      'repair c1',
    ]);
  });

  testWidgets('a repair says what it put right', (tester) async {
    await companyPage(tester, 'c1');
    await tap(tester, find.text('Repair'));
    expect(find.text('Put right: 2 jobs'), findsOneWidget);
  });

  testWidgets('looking inside opens no door, working inside does', (
    tester,
  ) async {
    final platform = await companyPage(tester, 'c1');
    await tap(tester, find.text('Look inside'));
    expect(platform.auth.inside, 'c1');
    expect(platform.auth.works, isFalse);
    expect(platform.admin.isInspecting, isTrue);
    expect(platform.admin.isWorkingInside, isFalse);
    final doors = platform.db.collection('platformDoors');
    expect((await doors.get()).docs, isEmpty);
    expect(await platform.logged(), contains('inspect.enter'));

    platform.admin.leaveCompany();
    await settle(tester);
    expect(await platform.logged(), contains('inspect.exit'));

    await tap(tester, find.text('Work inside'));
    expect(find.text('Work inside Gupta General Store?'), findsOneWidget);
    await tap(tester, find.widgetWithText(ElevatedButton, 'Go inside'));
    expect(platform.auth.works, isTrue);
    expect(platform.admin.isWorkingInside, isTrue);
    final door = (await doors.doc(root).get()).data()!;
    expect(door['companyId'], 'c1');
    final until = (door['until'] as Timestamp).toDate();
    expect(until.isAfter(DateTime.now()), isTrue);
    // The rules allow twelve hours, and no more.
    expect(
      until.isBefore(DateTime.now().add(const Duration(hours: 12))),
      isTrue,
    );

    platform.admin.leaveCompany();
    await settle(tester);
    expect((await doors.get()).docs, isEmpty);
    expect(await platform.logged(), contains('work.exit'));
  });

  testWidgets('whoever comes back from inside is on the page of that company', (
    tester,
  ) async {
    final platform = await companyPage(tester, 'c1');
    await tap(tester, find.text('Look inside'));
    platform.admin.leaveCompany();
    // The app stood in the place of the console meanwhile.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(platform.app());
    await settle(tester);
    expect(find.text('Owner: Asha Gupta'), findsOneWidget);
    // And behind it is the first page.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Your platform'), findsOneWidget);
  });

  testWidgets('a plan, with limits and AI of its own', (tester) async {
    final platform = await companyPage(
      tester,
      'c1',
      tab: CompanyTab.features,
      before: (platform) => platform.plansCount(),
    );
    await tap(tester, find.widgetWithText(TextButton, 'Change'));
    await tap(tester, find.widgetWithText(RadioListTile<String>, 'Starter'));
    await tester.ensureVisible(field('Products'));
    await tester.enterText(field('Products'), '-1');
    await tester.enterText(field('People'), '0');
    await tester.ensureVisible(field('AI for this company, rupees a month'));
    await tester.enterText(field('AI for this company, rupees a month'), '250');
    await tap(tester, yes('Save plan'));
    final plan = (await platform.company('c1'))['plan'] as Map;
    expect(plan['planId'], 'starter');
    // -1 is no limit, and 0 is none at all. An empty field is neither.
    expect(plan['limitOverrides'], {'products': -1, 'users': 0});
    expect(plan['aiRupees'], 250);
    expect(await platform.logged(), contains('plan.set'));
    expect(find.text('People no limit, Products 0'), findsNothing);
    expect(find.textContaining('Products no limit'), findsOneWidget);
  });

  testWidgets('limits of its own, while no plan counts', (tester) async {
    final platform = await companyPage(
      tester,
      'c3',
      tab: CompanyTab.features,
      before: (platform) => platform.db.doc('companies/c3').update({
        'plan.note': 'From the first days',
      }),
    );
    final was = (await platform.company('c3'))['plan'] as Map;
    final logged = (await platform.logged()).length;
    expect(find.textContaining('None. This shop can add'), findsOneWidget);
    await tap(tester, find.widgetWithText(TextButton, 'Change'));
    expect(find.text('Limits of Rangoli Textiles'), findsOneWidget);
    expect(find.byType(RadioListTile<String>), findsNothing);
    // A note was read on the page of the plan, one day it would be again.
    expect(field('Note: why this changed'), findsNothing);
    await tester.enterText(field('Products'), '40');
    await tester.enterText(field('Bills'), '0');
    await tap(tester, yes('Save'));
    expect(find.text('Limits changed'), findsOneWidget);
    final plan = (await platform.company('c3'))['plan'] as Map;
    expect(plan['limitOverrides'], {'products': 40, 'invoices': 0});
    // What it has for later is not touched, also not a trial that is over.
    expect({...plan}..remove('limitOverrides'), was);
    expect((await platform.logged()).skip(logged), ['company.limits']);
    expect(find.text('At most 40'), findsOneWidget);
    expect(find.text('None at all'), findsOneWidget);
  });

  testWidgets('while everything is free, no plan locks a feature', (
    tester,
  ) async {
    await companyPage(tester, 'c2', tab: CompanyTab.features);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Off now'));
    expect(
      find.text('Nothing is off. This shop can use everything.'),
      findsOneWidget,
    );
  });

  testWidgets('one feature, for one company', (tester) async {
    final platform = await companyPage(
      tester,
      'c2',
      tab: CompanyTab.features,
      before: (platform) => platform.plansCount(),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Find a feature'),
      'Nova, the',
    );
    await settle(tester);
    expect(find.text('Not in its plan'), findsOneWidget);
    await tap(tester, find.text('Off'));
    await tap(tester, find.text('Always on').last);
    final plan = (await platform.company('c2'))['plan'] as Map;
    expect(plan['featureOverrides'], {'aiAssistant': true});
    // The rest of the plan is as it was.
    expect(plan['planId'], 'starter');
    expect(plan['limitOverrides'], {'products': 5});
    expect(await platform.logged(), contains('company.features'));
    expect(find.text('Always on'), findsOneWidget);

    // The pretend database adds to a map where the real one replaces it, so what
    // is left of the plan after this is checked against the real one
    // (`scripts/ui_harness`), and here only that it was asked for.
    await tap(tester, find.text('All as for all shops'));
    final lines = await platform.db
        .collection('platformAuditLogs')
        .where('action', isEqualTo: 'company.features')
        .get();
    expect(
      [for (final line in lines.docs) line.data()['after']],
      [
        {'aiAssistant': 'on'},
        {'aiAssistant': 'as for all shops'},
      ],
    );
  });

  testWidgets('a switch in its settings, and only that', (tester) async {
    final platform = await companyPage(tester, 'c1', tab: CompanyTab.settings);
    await tap(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('billing.billingEnabled')),
        matching: find.byType(Switch),
      ),
    );
    final stored = await platform.company('c1');
    final billing = (stored['settings'] as Map)['billing'] as Map;
    expect(billing['billingEnabled'], isFalse);
    expect(billing['businessName'], 'Gupta General Store');
    // By this an app that is open knows that it has to read them again.
    expect(stored['settingsChangedAt'], isNotNull);
    expect(await platform.logged(), contains('company.settings'));
    expect(find.text('Only stock, no bills'), findsOneWidget);
  });

  testWidgets('what stands on its bills: only what was changed is saved', (
    tester,
  ) async {
    final platform = await companyPage(tester, 'c1', tab: CompanyTab.settings);
    await tap(tester, find.widgetWithText(TextButton, 'Change'));
    // Somebody in the shop changes the name at this moment.
    await platform.db.collection('companies').doc('c1').update({
      'settings.billing.businessName': 'Gupta & Co',
    });
    await tester.enterText(field('GST number'), '27AAAAA0000A1Z5');
    await tap(tester, yes('Save'));
    final billing =
        ((await platform.company('c1'))['settings'] as Map)['billing'] as Map;
    expect(billing['taxId'], '27AAAAA0000A1Z5');
    expect(billing['businessName'], 'Gupta & Co');
  });

  testWidgets('its records, kind by kind', (tester) async {
    await companyPage(tester, 'c1', tab: CompanyTab.records);
    await tap(tester, find.text('Invoices'));
    expect(find.text('INV-0'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search invoices'),
      'INV-2',
    );
    await settle(tester);
    expect(find.text('INV-0'), findsNothing);
    expect(find.text('INV-2'), findsWidgets);
  });

  testWidgets('many at once', (tester) async {
    final platform = await openConsole(tester);
    shell(tester).go(ConsolePage.companies);
    await settle(tester);
    await tap(tester, find.text('Choose several'));
    await tap(tester, find.text('Gupta General Store'));
    await tap(tester, find.text('Rangoli Textiles'));
    expect(find.text('2 chosen'), findsOneWidget);
    await tap(tester, find.widgetWithText(TextButton, 'Stop'));
    expect(find.text('Stop 2 companies?'), findsOneWidget);
    await tap(tester, yes('Stop'));
    expect((await platform.company('c1'))['status'], 'suspended');
    expect((await platform.company('c3'))['status'], 'suspended');
    expect((await platform.company('c2'))['status'], isNull);
  });

  testWidgets('the filters of the list find what they say', (tester) async {
    await openConsole(
      tester,
      size: const Size(1920, 1080),
      before: (platform) async {
        await platform.plansCount();
        await platform.db.doc('companies/c3').update({
          'plan.afterPlanId': FieldValue.delete(),
        });
      },
    );
    shell(tester).go(ConsolePage.companies);
    await settle(tester);
    for (final (chip, name) in [
      ('Trial is over', 'Rangoli Textiles'),
      ('At a limit', longCompanyName),
      ('Own settings', longCompanyName),
      ('No owner', 'Rangoli Textiles'),
      ('Deleted', 'Old Shop'),
    ]) {
      await tap(tester, find.widgetWithText(ChoiceChip, chip));
      expect(find.text(name), findsOneWidget, reason: chip);
      expect(find.text('1 of 5 companies'), findsOneWidget, reason: chip);
    }
  });

  testWidgets('a new company, and how its owner gets in', (tester) async {
    final platform = await openConsole(
      tester,
      size: const Size(1440, 1400),
      before: (platform) => platform.plansCount(),
    );
    shell(tester).go(ConsolePage.companies);
    await settle(tester);
    await tap(tester, find.text('New company'));
    await tap(tester, yes('Open it'));
    expect(find.text('Give the company a name.'), findsOneWidget);

    await tester.enterText(field('Name of the company'), 'Nayi Dukaan');
    await tester.enterText(field('Email of its owner'), 'new@owner.test');
    await tester.enterText(field('Trial, in days'), '14');
    await tap(tester, yes('Open it'));
    expect(platform.api.asked, [
      'new company Nayi Dukaan for new@owner.test, max, 14 days, then the same',
    ]);
    expect(find.text('Nayi Dukaan is open'), findsOneWidget);
    expect(find.text('https://link.test/first'), findsOneWidget);
    await tap(tester, yes('Done'));
    // On its page.
    expect(find.text('Overview'), findsOneWidget);
  });

  testWidgets('whoever may only look finds nothing to change', (tester) async {
    for (final tab in CompanyTab.values) {
      await companyPage(tester, 'c1', tab: tab, level: 'look');
      expect(find.text('Work inside'), findsNothing, reason: tab.name);
      for (final words in [
        'Stop',
        'Delete',
        'Rename',
        'Change',
        'Add a person',
        'New shop code',
      ]) {
        expect(find.text(words), findsNothing, reason: '${tab.name}: $words');
      }
      expect(find.byType(PopupMenuButton<VoidCallback>), findsNothing);
      for (final one in tester.widgetList<Switch>(find.byType(Switch))) {
        expect(one.onChanged, isNull, reason: tab.name);
      }
      expect(find.text('Look inside'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  // --- A plan that is over --------------------------------------------------

  testWidgets('another plan after a trial that is over counts at once', (
    tester,
  ) async {
    final platform = await companyPage(
      tester,
      'c3',
      tab: CompanyTab.features,
      before: (platform) => platform.plansCount(),
    );
    await tap(tester, find.widgetWithText(TextButton, 'Change'));
    expect(find.textContaining('The trial of Pro ended on'), findsOneWidget);
    expect(find.textContaining('They have Starter now.'), findsOneWidget);
    await tap(tester, find.widgetWithText(RadioListTile<String>, 'MAX plan'));
    await tap(tester, yes('Save plan'));
    expect(find.text('Plan changed'), findsOneWidget);
    final plan = (await platform.company('c3'))['plan'] as Map;
    expect(plan['planId'], 'max');
    expect(plan, isNot(contains('trialEndsAt')));
    expect(plan, isNot(contains('afterPlanId')));
    expect(platform.admin.companyById('c3')!.plan.label, 'MAX plan');
  });

  testWidgets('and after one that was cancelled', (tester) async {
    final platform = await companyPage(
      tester,
      'c1',
      tab: CompanyTab.features,
      before: (platform) async {
        await platform.plansCount();
        await platform.db.doc('companies/c1').update({
          'plan': {
            'planId': 'pro',
            'status': 'cancelled',
            'afterPlanId': 'starter',
          },
        });
      },
    );
    // What it says of it, and that is not "not paid".
    shell(tester).openCompany('c1');
    await settle(tester);
    expect(
      find.text('The plan was cancelled. It has Starter now.'),
      findsOneWidget,
    );
    expect(find.textContaining('not paid'), findsNothing);
    await goBack(tester);

    await tap(tester, find.widgetWithText(TextButton, 'Change'));
    expect(find.textContaining('Pro was cancelled.'), findsOneWidget);
    await tap(tester, find.widgetWithText(RadioListTile<String>, 'MAX plan'));
    await tap(tester, yes('Save plan'));
    final plan = (await platform.company('c1'))['plan'] as Map;
    expect((plan['planId'], plan['status']), ('max', 'active'));
    expect(platform.admin.companyById('c1')!.plan.label, 'MAX plan');
  });

  // --- A file of everything -------------------------------------------------

  testWidgets('a download is logged, and says whether there is a file', (
    tester,
  ) async {
    final platform = await companyPage(tester, 'c1');
    final picker = _Picker();
    final before = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = before);

    Future<void> download() async {
      await tap(tester, find.text('Download everything'));
      await settle(tester, 12);
    }

    await download();
    expect(find.text('Nothing was saved.'), findsOneWidget);
    expect(find.textContaining('is saved'), findsNothing);
    expect(picker.name, startsWith('Gupta General Store'));

    picker.answer = () => Uri.file('/a/file');
    await download();
    expect(find.text('The file is saved'), findsOneWidget);

    picker.answer = () => throw Exception('The disk is full.');
    await download();
    expect(
      find.text('The file could not be saved. Try again.'),
      findsOneWidget,
    );
    expect(
      (await platform.logged()).where((one) => one == 'company.download'),
      hasLength(3),
    );
  });

  testWidgets('no download without its line in the log', (tester) async {
    final platform = await companyPage(tester, 'c1');
    final picker = _Picker()..answer = () => Uri.file('/a/file');
    final before = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = before);
    platform.db.silent = true;
    await tap(tester, find.text('Download everything'));
    await tester.pump(const Duration(seconds: 25));
    await settle(tester);
    expect(find.textContaining('Check the internet'), findsOneWidget);
    expect(picker.name, isEmpty);
  });

  // --- Half deleted ---------------------------------------------------------

  testWidgets('a company that is half deleted can only be deleted further', (
    tester,
  ) async {
    final platform = await companyPage(
      tester,
      'c5',
      before: (platform) =>
          platform.db.doc('companies/c5').update({'erasing': true}),
    );
    expect(find.textContaining('Half deleted.'), findsWidgets);
    expect(find.textContaining('still here'), findsNothing);
    for (final words in [
      'Bring back',
      'Look inside',
      'Download everything',
      'Rename',
      'Repair',
    ]) {
      expect(find.text(words), findsNothing, reason: words);
    }
    await tap(tester, find.text('Delete forever'));
    expect(find.textContaining('half gone already'), findsOneWidget);
    // What happens to the accounts was said the first time.
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.enterText(field('Write the name to go on'), 'Old Shop');
    await tester.pump();
    await tap(tester, yes('Delete forever'));
    expect(platform.api.asked, ['erase c5 accounts=false']);
    expect(find.text('Old Shop is deleted forever'), findsOneWidget);
  });

  testWidgets('nobody is put into a deleted company', (tester) async {
    await companyPage(tester, 'c5', tab: CompanyTab.people);
    expect(find.text('Old Owner'), findsOneWidget);
    expect(find.text('Add a person'), findsNothing);
    shell(tester).openCompany('c1', tab: CompanyTab.people);
    await settle(tester);
    expect(find.text('Add a person'), findsOneWidget);
  });

  // --- Its settings ---------------------------------------------------------

  testWidgets('the next bill is the one the app gives', (tester) async {
    Finder next(String number) => find.text(number);
    final platform = await companyPage(
      tester,
      'c1',
      tab: CompanyTab.settings,
      before: (platform) async {
        await platform.db.doc('companies/c1').update({
          'settings.billing.nextInvoiceNumber': 7,
        });
      },
    );
    // It has made none yet, so the settings say where it begins.
    expect(next('INV-0007'), findsOneWidget);
    await platform.db.doc('companies/c1/billingSequences/default').set({
      'nextInvoiceNumber': 43,
    });
    await settle(tester);
    expect(next('INV-0043'), findsOneWidget);
    expect(next('INV-0007'), findsNothing);
  });

  testWidgets('a phone that is emptied is gone', (tester) async {
    final platform = await companyPage(
      tester,
      'c1',
      tab: CompanyTab.settings,
      before: (platform) =>
          platform.db.doc('companies/c1').update({'phone': '98765 43210'}),
    );
    await tap(tester, find.widgetWithText(TextButton, 'Change'));
    await tester.enterText(field('Phone'), '');
    await tap(tester, yes('Save'));
    expect((await platform.company('c1'))['phone'], '');
    final line = (await platform.db.collection('platformAuditLogs').get()).docs
        .map((doc) => doc.data())
        .firstWhere((line) => line['action'] == 'company.settings');
    expect(line['before'], {'phone': '98765 43210'});
    expect(line['after'], {'phone': ''});
  });

  // --- What is not known ----------------------------------------------------

  testWidgets('an owner nobody knows yet is not nobody', (tester) async {
    final platform = await companyPage(
      tester,
      'c1',
      before: (platform) async {
        await platform.db.doc('users/u1').delete();
        platform.api.refuse = const PlatformException('The server sleeps.');
      },
    );
    expect(find.text('Nobody'), findsNothing);
    expect(find.text('Never'), findsNothing);
    expect(find.text('Not known yet'), findsNWidgets(2));
    expect(find.textContaining('Nobody owns it'), findsNothing);

    platform.api
      ..refuse = null
      ..people = [
        for (final one in platform.api.people)
          if (one.uid != 'u1') one,
      ];
    await tester.runAsync(platform.admin.api.accounts);
    shell(tester).go(ConsolePage.home);
    await settle(tester);
    await tap(tester, find.text('Count again'));
    shell(tester).openCompany('c1');
    await settle(tester);
    expect(find.text('Nobody'), findsOneWidget);
    expect(find.textContaining('Nobody owns it'), findsOneWidget);
  });

  // --- Many at once ---------------------------------------------------------

  testWidgets('starting many again asks first, and only starts the shut ones', (
    tester,
  ) async {
    final platform = await openConsole(tester);
    shell(tester).go(ConsolePage.companies);
    await settle(tester);
    await tap(tester, find.text('Choose several'));
    await tap(tester, find.widgetWithText(TextButton, 'All in this list'));
    expect(find.text('5 chosen'), findsOneWidget);
    await tap(tester, find.widgetWithText(TextButton, 'Start again'));
    expect(find.text('Start 2 companies again?'), findsOneWidget);
    expect(find.textContaining('1 of them is deleted now'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect((await platform.company('c4'))['status'], 'suspended');

    await tap(tester, find.widgetWithText(TextButton, 'Start again'));
    await tap(tester, sure('Start again'));
    expect((await platform.company('c4'))['status'], 'active');
    expect((await platform.company('c5'))['status'], 'active');
    expect((await platform.company('c1'))['status'], isNull);
    expect(await platform.logged(), containsAllInOrder(['status.active']));
    expect(
      (await platform.logged()).where((one) => one == 'status.active'),
      hasLength(2),
    );
  });

  testWidgets('where nothing would change, nothing is asked or done', (
    tester,
  ) async {
    final platform = await openConsole(tester);
    shell(tester).go(ConsolePage.companies);
    await settle(tester);
    await tap(tester, find.text('Choose several'));
    await tap(tester, find.text('Gupta General Store'));
    await tap(tester, find.widgetWithText(TextButton, 'Start again'));
    expect(find.text('All of them are open already.'), findsOneWidget);
    expect(await platform.logged(), isNot(contains('status.active')));
  });

  testWidgets('a new plan for many ends their trials, and says so', (
    tester,
  ) async {
    final platform = await openConsole(
      tester,
      size: const Size(1440, 1200),
      before: (platform) => platform.plansCount(),
    );
    shell(tester).go(ConsolePage.companies);
    await settle(tester);
    await tap(tester, find.text('Choose several'));
    await tap(tester, find.text('Rangoli Textiles'));
    await tap(tester, find.text('Gupta General Store'));
    await tap(tester, find.widgetWithText(TextButton, 'Change plan'));
    expect(find.textContaining('A trial ends with it.'), findsOneWidget);
    await tap(tester, find.widgetWithText(RadioListTile<String>, 'MAX plan'));
    await tap(tester, yes('Change plan'));
    // The other one has it already.
    expect(find.text('Rangoli Textiles has another plan now'), findsOneWidget);
    final plan = (await platform.company('c3'))['plan'] as Map;
    expect(plan, isNot(contains('trialEndsAt')));
    expect(platform.admin.companyById('c3')!.plan.label, 'MAX plan');
    expect((await platform.company('c1'))['plan'], isNull);
  });

  testWidgets('one feature for many, and a new company without a plan', (
    tester,
  ) async {
    final platform = await openConsole(tester, size: const Size(1440, 1200));
    shell(tester).go(ConsolePage.companies);
    await settle(tester);
    await tap(tester, find.text('Choose several'));
    expect(find.text('Change plan'), findsNothing);
    await tap(tester, find.text('Rangoli Textiles'));
    await tap(tester, find.text('Gupta General Store'));
    await tap(tester, find.widgetWithText(TextButton, 'A feature'));
    await tester.enterText(find.byType(TextField).last, 'quotat');
    await settle(tester);
    await tap(tester, find.text('Quotations').last);
    expect(find.text('Quotations for 2 companies'), findsOneWidget);
    await tap(tester, find.text('Always off'));
    await tap(tester, yes('Save'));
    expect(
      find.text('"Quotations" is always off for 2 companies'),
      findsOneWidget,
    );
    for (final id in ['c1', 'c3']) {
      final plan = (await platform.company(id))['plan'] as Map;
      expect(plan['featureOverrides'], {'quotations': false}, reason: id);
    }

    await tap(tester, find.text('New company'));
    expect(field('Trial, in days'), findsNothing);
    await tester.enterText(field('Name of the company'), 'Nayi Dukaan');
    await tester.enterText(field('Email of its owner'), 'new@owner.test');
    await tap(tester, yes('Open it'));
    // What it has on the day the plans count is what the settings say.
    expect(platform.api.asked, [
      'new company Nayi Dukaan for new@owner.test, max, 0 days, then the same',
    ]);
  });
}

/// The window of the computer that asks where to save a file.
class _Picker extends FilePickerPlatform {
  /// Null is "Cancel".
  Uri? Function() answer = () => null;
  String name = '';

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    name = fileName;
    return answer();
  }
}
