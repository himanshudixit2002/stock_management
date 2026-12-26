import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/need_guides.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/router.dart';
import 'package:stock_management/config/settings_catalog.dart';
import 'package:stock_management/guide/guide.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/guide_words.dart';
import 'package:stock_management/guide/guides.dart';

void main() {
  final owner = {for (final key in AppPermissions.allKeys) key: true};
  FeatureVisibility vis({
    Map<String, bool>? permissions,
    FeatureGateState gates = const FeatureGateState(billing: true),
  }) => FeatureVisibility(permissions: permissions ?? owner, gates: gates);

  test('there is a topic for every page and every setting', () {
    final ids = {for (final t in GuideBook.all) t.id};
    expect(ids.length, GuideBook.all.length, reason: 'an id is there twice');
    expect(
      {
        for (final e in [...FeatureMap.all, ...FeatureMap.parts])
          if (e.id != 'aiAssistant') e.id,
      }.difference(ids),
      isEmpty,
    );
    for (final leaf in SettingsCatalog.leaves) {
      expect(GuideBook.ofSetting(leaf.id), isNotNull, reason: leaf.id);
    }
    expect(ids, containsAll(answers.keys));
  });

  test('each is told in two languages, in at most twelve easy words', () {
    final unsaid = {...aboutPages.keys, ...answers.keys};
    for (final topic in GuideBook.all) {
      unsaid.remove(topic.id);
      final lines = [if (topic.isPage) topic.what, ...topic.answer];
      expect(lines, isNotEmpty, reason: topic.id);
      for (final line in lines) {
        for (final tongue in GuideTongue.values) {
          final said = line.of(tongue);
          expect(said.trim(), isNotEmpty, reason: '${topic.id} in $tongue');
          expect(
            said.split(' ').length,
            lessThanOrEqualTo(12),
            reason: '${topic.id}: $said',
          );
          expect(said, matches(RegExp(r'[.?!"]$')), reason: said);
          expect(said, isNot(contains('—')), reason: said);
        }
        expect(line.en, isNot(line.hi), reason: topic.id);
      }
    }
    expect(unsaid, isEmpty, reason: 'sentences for pages that are not there');
  });

  test('the steps of a job are said in easy words, in both languages', () {
    for (final MapEntry(key: id, value: guide) in guides.entries) {
      expect(GuideBook.byId(id)?.guide, same(guide), reason: id);
      final said = [
        for (final step in guide.steps)
          for (final way in step.ways) way.say,
        ?guide.said,
      ];
      for (final say in said) {
        expect(say.en, isNot(say.hi), reason: id);
        for (final words in [say.en, say.hi]) {
          expect(words, matches(RegExp(r'[.?!]$')), reason: '$id: $words');
          expect(words, isNot(contains('—')), reason: '$id: $words');
          for (final sentence in words.split(RegExp(r'[.?!]'))) {
            expect(
              sentence.trim().split(' ').length,
              lessThanOrEqualTo(12),
              reason: '$id: $sentence',
            );
          }
          // More than two lines of a bubble nobody reads.
          expect(words.length, lessThanOrEqualTo(64), reason: '$id: $words');
        }
      }
      // On a phone and on a computer there is something to do.
      for (final desk in [true, false]) {
        expect(guide.stepsFor(desk: desk), isNotEmpty, reason: id);
      }
    }
  });

  test('what has a picture has three steps in both languages', () {
    expect(needSteps.keys.toSet(), NeedGuide.all.keys.toSet());
    for (final MapEntry(key: id, value: steps) in needSteps.entries) {
      expect(steps.length, NeedGuide.of(id).steps.length, reason: id);
    }
    for (final need in BusinessNeeds.all) {
      final topic = GuideBook.byId(NeedGuide.of(need.id).opens)!;
      expect(topic.needId, need.id, reason: need.id);
      expect(topic.steps, isNotEmpty);
    }
  });

  test('a moving picture is only shown for the page it is about', () {
    for (final topic in GuideBook.all) {
      final id = topic.needId;
      // "Billing" and "New bill" are both about making one.
      if (id == null || topic.id == 'createInvoice' || topic.on != null) {
        continue;
      }
      expect(NeedGuide.of(id).opens, topic.id);
    }
    // They go with billing in the shop's settings. The picture is about a bill.
    for (final id in ['customers', 'closeDay']) {
      expect(GuideBook.byId(id)!.hasPicture, isFalse, reason: id);
    }
  });

  test('every job he leads through has a picture first', () {
    for (final id in guides.keys) {
      expect(GuideBook.byId(id)!.hasPicture, isTrue, reason: id);
    }
  });

  testWidgets('every page opens', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    for (final topic in GuideBook.all.where((t) => t.isPage && t.tab == null)) {
      final route = onGenerateRoute(
        RouteSettings(name: topic.route, arguments: topic.arguments),
        context,
      );
      expect(route, isNotNull, reason: '${topic.id} ${topic.route}');
    }
  });

  test('a job and a question have a Hindi name, a page has one name', () {
    for (final topic in GuideBook.all) {
      final hindi = topic.called(GuideTongue.hindi);
      expect(topic.called(GuideTongue.english), topic.name);
      final isPage = topic.isPage && topic.on == null;
      if (isPage || smallTalk.contains(topic.id)) {
        expect(hindi, topic.name, reason: topic.id);
      } else {
        expect(hindi, isNot(topic.name), reason: topic.id);
        expect(hindi.split(' ').length, lessThanOrEqualTo(9));
        expect(hindi.contains('?'), topic.name.contains('?'));
      }
    }
    for (final id in hindiNames.keys) {
      expect(GuideBook.byId(id), isNotNull, reason: id);
    }
  });

  test('a job that shares its page: where it is, who may, and the way', () {
    final jobs = GuideBook.all.where((t) => t.on != null).toList();
    expect(jobs, hasLength(8));
    for (final job in jobs) {
      final page = job.on!;
      expect((job.route, job.tab), (page.route, page.tab), reason: job.id);
      expect(job.pageName, page.name, reason: job.id);
      expect(job.name, isNot(page.name), reason: job.id);
      // With steps of its own: "What is this page for?" does not do the job.
      expect(job.guide, isNotNull, reason: job.id);
      expect(job.guide, isNot(same(page.guide)), reason: job.id);
      // Nobody gets to the page by another name.
      const nothing = <String, bool>{};
      expect(GuideBook.whyNot(job, vis(permissions: nothing)), isNotNull);
    }
    // Who may look at it, but not take money.
    final looks = {...owner, AppPermissions.recordPayments: false};
    final take = GuideBook.byId('takeMoney')!;
    expect(
      GuideBook.whyNot(take, vis(permissions: looks))!.say.en,
      contains('Only the owner'),
    );
    expect(GuideBook.whyNot(take.on!, vis(permissions: looks)), isNull);
    // The page has its name in the menu, and a line in Settings its own.
    expect(
      take.nextTime(GuideTongue.english, onDesk: true),
      'Next time: Who owes, in the menu on the left.',
    );
    expect(
      GuideBook.byId('billAddress')!.wayByHand(onDesk: false).last,
      'Address',
    );
    expect(
      GuideBook.byId('billing.businessProfile')!.wayByHand(onDesk: false).last,
      'Shop name',
    );
  });

  test(
    'somebody turned bills off: he shows the switch, or says who did it',
    () {
      const noBills = FeatureGateState(billing: false);
      final line = GuideBook.byId('billing.taxId')!;
      final forOwner = GuideBook.whyNot(line, vis(gates: noBills))!;
      expect(forOwner.say.en, contains('off in your shop'));
      expect(forOwner.instead!.name, BusinessNeeds.byId('billing')!.title);
      // The switch is somewhere else than the page.
      expect(forOwner.instead!.wayByHand(onDesk: false), [
        'Settings',
        'Everything the app can do',
        BusinessNeeds.byId('billing')!.title,
      ]);

      final helper = {...owner, AppPermissions.manageCompanySettings: false};
      final due = GuideBook.whyNot(
        GuideBook.byId('sellOnCredit')!,
        vis(gates: noBills, permissions: helper),
      )!;
      expect(due.say.en, 'The owner has switched this off.');
      expect(due.instead, isNull);
    },
  );

  test('he says why a page stays shut, and where the switch is', () {
    final returns = GuideBook.byId('returns')!;
    expect(GuideBook.whyNot(returns, vis()), isNull);

    final helper = {...owner, AppPermissions.viewReturns: false};
    final shut = GuideBook.whyNot(returns, vis(permissions: helper))!;
    expect(shut.say.en, contains('owner'));
    expect(shut.instead, isNull);

    const off = FeatureGateState(billing: true, hiddenFeatures: {'quotations'});
    final quotes = GuideBook.byId('quotations')!;
    final forOwner = GuideBook.whyNot(quotes, vis(gates: off))!;
    expect(forOwner.say.en, contains('off'));
    expect(forOwner.instead!.name, BusinessNeeds.byId('quotes')!.title);

    // Also for a page that has no picture of its own.
    final noBills = GuideBook.whyNot(
      returns,
      vis(
        gates: const FeatureGateState(
          billing: false,
          hiddenFeatures: {'returns'},
        ),
      ),
    )!;
    expect(noBills.instead!.name, BusinessNeeds.byId('billing')!.title);

    final mayNot = {...owner, AppPermissions.manageCompanySettings: false};
    final forHelper = GuideBook.whyNot(
      quotes,
      vis(gates: off, permissions: mayNot),
    )!;
    expect(forHelper.instead, isNull);
  });

  test('nobody is sent to a page the plan does not have', () {
    final boms = GuideBook.byId('boms')!;
    // A helper without a right, a shop without the switch: whichever it is, a
    // page he may not open is never "allowed".
    for (final topic in GuideBook.all.where((t) => t.isPage)) {
      const nothing = <String, bool>{};
      final why = GuideBook.whyNot(topic, vis(permissions: nothing));
      final entry = topic.feature;
      if (entry != null && entry.permissionKey != null) {
        expect(why, isNotNull, reason: topic.id);
      }
    }
    expect(GuideBook.whyNot(boms, vis()), isNull);
  });

  test('next time: the way by hand', () {
    final came = GuideBook.byId('stockIn')!;
    expect(
      came.nextTime(GuideTongue.english, onDesk: false, onHome: {'stockIn'}),
      'Next time: Home, then Goods came in.',
    );
    expect(
      came.nextTime(GuideTongue.hindi, onDesk: false),
      'Agli baar: Home, phir All features, phir Goods came in.',
    );
    expect(
      came.nextTime(GuideTongue.english, onDesk: true),
      'Next time: Goods came in, in the menu on the left.',
    );
  });
}
