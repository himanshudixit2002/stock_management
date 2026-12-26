import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/screens/super_admin/console_scope.dart';

import 'console_app.dart';

// What shops can use: a switch for all of them, and another word for one. The apps
// listen to the same record, so what is written here is what they show a moment later.

void main() {
  Future<Platform> page(
    WidgetTester tester, {
    String level = 'full',
    Size size = const Size(1440, 5000),
    Future<void> Function(Platform platform)? before,
  }) async {
    final platform = await openConsole(
      tester,
      size: size,
      level: level,
      before: before,
    );
    shell(tester).go(ConsolePage.features);
    await settle(tester);
    return platform;
  }

  Finder row(String id) => find.byKey(ValueKey('feature-$id'));
  Finder switchOf(String id) =>
      find.descendant(of: row(id), matching: find.byType(Switch));
  bool isOn(WidgetTester tester, String id) =>
      tester.widget<Switch>(switchOf(id)).value;
  Future<Map<String, dynamic>> stored(Platform platform) async =>
      Map<String, dynamic>.from(
        (await platform.doc('publicConfig/platform'))['features'] as Map? ??
            const {},
      );

  testWidgets('every feature has a switch, and all are on', (tester) async {
    await page(tester);
    final all = FeatureMap.lockable;
    expect(find.text('All ${all.length} are on for all shops'), findsOneWidget);
    for (final feature in all) {
      expect(row(feature.id), findsOneWidget, reason: feature.id);
      expect(isOn(tester, feature.id), isTrue, reason: feature.id);
    }
  });

  testWidgets('off asks first, on does not, and both are logged', (
    tester,
  ) async {
    final platform = await page(tester);
    await tap(tester, switchOf('quotations'));
    expect(find.text('Switch off "Quotations"?'), findsOneWidget);
    expect(find.textContaining('What the shops have saved stays'), findsOne);
    await tap(tester, find.text('Cancel'));
    expect(await stored(platform), isEmpty);
    expect(isOn(tester, 'quotations'), isTrue);

    await tap(tester, switchOf('quotations'));
    await tap(tester, sure('Switch off'));
    expect(find.text('"Quotations" is off for all shops'), findsOneWidget);
    expect(await stored(platform), {'quotations': false});
    expect(isOn(tester, 'quotations'), isFalse);
    // The app in the same window goes by it at once.
    expect(const CompanyPlan().allowsFeature('quotations'), isFalse);
    expect(
      find.text(
        '1 of ${FeatureMap.lockable.length} switched off for all shops',
      ),
      findsOneWidget,
    );
    // Nothing else of the settings was touched.
    expect(
      (await platform.doc('publicConfig/platform')).keys,
      unorderedEquals(['features', 'updatedAt', 'updatedBy']),
    );

    // The next word takes the place of this one.
    await tap(tester, switchOf('quotations'));
    expect(find.text('"Quotations" is off for all shops'), findsNothing);
    expect(find.text('"Quotations" is on for all shops'), findsOneWidget);
    expect((await stored(platform))['quotations'], isNull);
    expect(const CompanyPlan().allowsFeature('quotations'), isTrue);
    shell(tester).go(ConsolePage.log);
    await settle(tester);
    expect(find.text('Switched off Quotations for all shops'), findsOneWidget);
    expect(find.text('Switched on Quotations for all shops'), findsOneWidget);
  });

  testWidgets('a page that took over another one stands for both', (
    tester,
  ) async {
    final platform = await page(tester);
    await tap(tester, switchOf('purchaseOrders'));
    await tap(tester, sure('Switch off'));
    expect(await stored(platform), {'purchaseOrders': false, 'reorder': false});
    expect(FeatureMap.isInPlan('purchaseOrders', const CompanyPlan()), isFalse);
  });

  testWidgets('the question names what goes with it', (tester) async {
    final platform = await page(tester);
    await tap(tester, switchOf('suppliers'));
    expect(
      find.textContaining('With it goes "Supplier report".'),
      findsOneWidget,
    );
    await tap(tester, sure('Switch off'));
    // Only this one is written down. The other follows by itself, and back.
    expect(await stored(platform), {'suppliers': false});
    await tap(tester, switchOf('quotations'));
    expect(find.textContaining('With it'), findsNothing);
  });

  testWidgets('what cannot do without another says so, and leads there', (
    tester,
  ) async {
    await page(
      tester,
      before: (platform) => platform.db.doc('publicConfig/platform').set({
        'features': {'suppliers': false},
      }),
    );
    const why = 'Off, because "Suppliers" is off';
    expect(
      find.descendant(
        of: row('vendorScorecard'),
        matching: find.textContaining(why),
      ),
      findsOneWidget,
    );
    // Its own switch stays as it is, for when the other one comes back.
    expect(isOn(tester, 'vendorScorecard'), isTrue);
    expect(find.textContaining('they are the app'), findsOneWidget);
    await tap(tester, find.text('Supplier report'));
    expect(find.text('$why. It cannot do without that.'), findsOneWidget);
    expect(find.text('It comes back with "Suppliers".'), findsOneWidget);
    await tap(tester, find.text('Look at it'));
    expect(find.textContaining('No shop sees it.'), findsOneWidget);
    expect(find.text('Goes with it'), findsOneWidget);
    expect(find.text('Supplier report'), findsOneWidget);
    // And on the page of one shop.
    shell(tester).openCompany('c1', tab: CompanyTab.features);
    await settle(tester);
    expect(find.text(why), findsOneWidget);
    expect(
      find.text(
        '2 of ${FeatureMap.lockable.length} switched off for all shops',
      ),
      findsNothing,
    );
  });

  testWidgets('two people switch two of them, and none is lost', (
    tester,
  ) async {
    final platform = await page(tester);
    // Somebody else, a second before this page knows of it.
    await platform.db.doc('publicConfig/platform').set({
      'features': {'budgets': false},
    }, SetOptions(merge: true));
    await tap(tester, switchOf('quotations'));
    await tap(tester, sure('Switch off'));
    expect(await stored(platform), {'budgets': false, 'quotations': false});
    expect(isOn(tester, 'budgets'), isFalse);
  });

  testWidgets('a whole part at once', (tester) async {
    final platform = await page(tester);
    await tap(tester, find.byTooltip('All of Reports at once'));
    await tap(tester, find.text('Switch all of them off'));
    expect(find.text('Switch off all of "Reports"?'), findsOneWidget);
    await tap(tester, sure('Switch off'));
    final reports = {
      for (final f in FeatureMap.lockable)
        if (f.category == FeatureCategory.reports) f.id: false,
    };
    expect(await stored(platform), reports);
    expect(find.text('All of "Reports" is off for all shops'), findsOneWidget);
  });

  testWidgets('the search and the chips find what they say', (tester) async {
    await page(
      tester,
      before: (platform) async {
        await platform.db.doc('publicConfig/platform').set({
          'features': {'boms': false},
        });
        await platform.db.doc('companies/c1').set({
          'plan': {
            'featureOverrides': {'expenses': true, 'budgets': false},
          },
        }, SetOptions(merge: true));
      },
    );
    await tap(tester, find.widgetWithText(ChoiceChip, 'Switched off'));
    expect(row('boms'), findsOneWidget);
    expect(row('expenses'), findsNothing);
    // With only some of them on the page nobody switches "all".
    expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Own settings'));
    expect(row('boms'), findsNothing);
    expect(row('expenses'), findsOneWidget);
    expect(find.textContaining('Always on in 1 shop'), findsOneWidget);
    expect(find.textContaining('Always off in 1 shop'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'All').first);
    await tester.enterText(find.byType(TextField).first, 'kept aside');
    await settle(tester);
    expect(row('stockHolds'), findsOneWidget);
    expect(row('boms'), findsNothing);
  });

  testWidgets('one shop has it another way, and goes before the others', (
    tester,
  ) async {
    final platform = await page(
      tester,
      before: (platform) => platform.db.doc('companies/c3').update({
        'settings': {
          'hiddenFeatures': ['quotations'],
        },
      }),
    );
    await tap(tester, find.text('Quotations'));
    expect(find.text('None. Every shop has it as all shops do.'), findsOne);
    expect(find.text('In 1 shop'), findsOneWidget, reason: 'by itself');
    await tap(tester, find.text('Always on for a shop'));
    await tester.enterText(find.byType(TextField).last, 'Gupta');
    await settle(tester);
    await tap(tester, find.text('Gupta General Store').last);
    expect(
      find.text('"Quotations" is always on for Gupta General Store'),
      findsOneWidget,
    );
    final plan = (await platform.company('c1'))['plan'] as Map;
    expect(plan['featureOverrides'], {'quotations': true});

    // Off for all, and this one keeps it. The question says so.
    await tap(tester, find.widgetWithText(SwitchListTile, 'On'));
    expect(find.textContaining('1 company keeps it'), findsOneWidget);
    await tap(tester, sure('Switch off'));
    expect(
      platform.admin.companyById('c1')!.plan.allowsFeature('quotations'),
      isTrue,
    );
    expect(
      platform.admin.companyById('c3')!.plan.allowsFeature('quotations'),
      isFalse,
    );

    await tap(tester, find.byKey(const ValueKey('own-c1')));
    expect(find.text('Set for this shop'), findsOneWidget);
    expect(find.text('For all shops it is off'), findsOneWidget);
  });

  testWidgets('while the AI is off, that is said where it matters', (
    tester,
  ) async {
    final platform = await page(tester);
    shell(tester).go(ConsolePage.ai);
    await settle(tester, 12);
    await tap(tester, find.widgetWithText(SwitchListTile, 'The AI is on'));
    await tap(tester, sure('Switch off'));
    // The server reads the first, and the apps the second.
    expect((await platform.doc('platformConfig/ai'))['on'], isFalse);
    expect((await platform.doc('publicConfig/platform'))['ai'], {'on': false});
    expect(const CompanyPlan().allowsFeature('aiAssistant'), isFalse);
    expect(const CompanyPlan().allowsFeature('quotations'), isTrue);
    shell(tester).go(ConsolePage.features);
    await settle(tester);
    expect(find.textContaining('The AI is off, so nobody has'), findsOneWidget);
    await tap(tester, find.text('To the AI'));
    await settle(tester, 12);
    await tap(tester, find.widgetWithText(SwitchListTile, 'The AI is off'));
    expect((await platform.doc('publicConfig/platform'))['ai'], {'on': true});
    expect(const CompanyPlan().allowsFeature('aiAssistant'), isTrue);
  });

  testWidgets('whoever only looks switches nothing', (tester) async {
    await page(tester, level: 'look');
    for (final one in tester.widgetList<Switch>(find.byType(Switch))) {
      expect(one.onChanged, isNull);
    }
    expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    await tap(tester, find.text('Quotations'));
    expect(find.text('Always on for a shop'), findsNothing);
  });

  testWidgets('the search of the console knows them too', (tester) async {
    await openConsole(tester);
    await tap(tester, find.text('Search'));
    await tester.enterText(find.byType(TextField).last, 'quotat');
    await settle(tester);
    expect(find.text('On for all shops'), findsOneWidget);
    await tap(tester, find.text('Quotations').last);
    expect(find.text('For all shops'), findsOneWidget);
  });

  // The owner of the platform does not want to read of plans while there are none. The
  // one place that speaks of them is the switch in the settings, and what lies behind it.
  testWidgets('while everything is free, no page says a word of plans', (
    tester,
  ) async {
    await openConsole(
      tester,
      size: const Size(1440, 5000),
      before: (platform) async {
        await platform.db.doc('publicConfig/platform').set({
          'features': {'boms': false},
        });
        // What somebody wrote to a shop is theirs.
        await platform.db.doc('companies/c4').update({
          'statusNote': 'Call us.',
        });
        // What was done with plans before stays in the log. Nothing new comes to it.
        final old = await platform.db
            .collection('platformAuditLogs')
            .where('action', isEqualTo: 'plan.set')
            .get();
        for (final line in old.docs) {
          await line.reference.delete();
        }
      },
    );
    final words = RegExp(
      r'\b(plans?|trials?|tier|upgrade|subscription|starter|growth|max plan|'
      r'past due)\b',
      caseSensitive: false,
    );
    void silent(String where) {
      for (final text in find.byType(RichText).evaluate()) {
        final said = (text.widget as RichText).text.toPlainText();
        if (where == 'settings' &&
            (said == 'Get the plans ready' ||
                said.startsWith('Nobody sees a price'))) {
          continue;
        }
        expect(words.hasMatch(said), isFalse, reason: '$where: "$said"');
      }
    }

    silent('home');
    for (final page in ConsolePage.values) {
      if (!page.isListed) continue;
      shell(tester).go(page);
      await settle(tester, 12);
      silent(page.name);
    }
    for (final id in ['c1', 'c2', 'c3', 'c4', 'c5']) {
      for (final tab in CompanyTab.values) {
        shell(tester).openCompany(id, tab: tab);
        await settle(tester);
        silent('$id ${tab.name}');
      }
    }
    for (final uid in ['u1', 'u2', 'u3', root]) {
      shell(tester).openPerson(uid);
      await settle(tester);
      silent(uid);
    }
    for (final (page, button) in [
      (ConsolePage.companies, 'New company'),
      (ConsolePage.messages, 'Write to shops'),
      (ConsolePage.invitations, 'Invite a shop'),
    ]) {
      shell(tester).go(page);
      await settle(tester);
      await tap(tester, find.text(button));
      silent(button);
      await goBack(tester);
    }
    shell(tester).openCompany('c2', tab: CompanyTab.features);
    await settle(tester);
    await tap(tester, find.widgetWithText(TextButton, 'Change'));
    silent('the limits of a shop');
  });
}
