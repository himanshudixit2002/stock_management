import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/promo_config_model.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/screens/super_admin/sections/plans_section.dart';

import 'super_admin_platform.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// A server that refuses every change of a plan.
class _Refuses extends PretendPlatform {
  @override
  Future<void> setPlan({
    required String companyId,
    required String planId,
    PlanStatus status = PlanStatus.active,
    DateTime? trialEndsAt,
    Map<String, int> limitOverrides = const {},
    String note = '',
    dynamic actor,
    CompanyPlan? previous,
    String? companyName,
  }) => throw Exception('permission-denied');
}

/// Writes down the plan it is asked to save.
class _Catalog extends PretendCatalog {
  final List<PlanDefinition> saved = [];

  @override
  Future<void> savePlan(PlanDefinition plan) async => saved.add(plan);
}

void main() {
  late _Catalog catalog;
  late PretendPromo promo;
  late PretendPlatform platform;

  Future<SuperAdminProvider> openPlans(
    WidgetTester tester, {
    PretendPlatform? on,
  }) async {
    screenOf(tester, const Size(520, 5000));
    platform = on ?? PretendPlatform();
    catalog = _Catalog();
    promo = PretendPromo();
    final provider = await platformAdmin(platform);
    await tester.pumpWidget(
      consoleApp(
        provider,
        const Scaffold(body: PlansSection()),
        catalog: catalog,
        promo: promo,
      ),
    );
    await _settle(tester);
    return provider;
  }

  Finder field(String label) => find.descendant(
    of: find.byType(Dialog),
    matching: find.widgetWithText(TextField, label),
  );

  Finder limit(String key) => field(PlanLimitKeys.labelOf(key));

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text(label)),
    );
    await _settle(tester);
  }

  group('the plan of a company', () {
    Future<void> open(WidgetTester tester) async {
      // The last list has every company; the first in it is Gupta.
      await tester.tap(find.byTooltip('Change the plan').at(2));
      await _settle(tester);
      expect(find.text('Plan of Gupta General Store'), findsOneWidget);
    }

    testWidgets('is saved with its state, its own limits and the note', (
      tester,
    ) async {
      await openPlans(tester);
      await open(tester);
      // What the company has already.
      expect(find.text('Trial ends 12 Jan 2036'), findsOneWidget);
      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('Growth')),
      );
      await tester.enterText(limit(PlanLimitKeys.users), '');
      await tester.enterText(limit(PlanLimitKeys.products), '700');
      await tester.enterText(field('Note: why this changed'), ' Paid today ');
      await press(tester, 'Clear');
      expect(find.text('No trial'), findsOneWidget);
      await press(tester, 'Save plan');
      // An empty field is no limit of its own, and -1 takes a limit away.
      expect(platform.asked, [
        'plan growth c1 {products: 700, invoices: -1} (Paid today)',
      ]);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Plan changed'), findsOneWidget);
    });

    testWidgets('changes nothing when it is called off', (tester) async {
      await openPlans(tester);
      await open(tester);
      await tester.enterText(limit(PlanLimitKeys.products), '700');
      await press(tester, 'Cancel');
      expect(platform.asked, isEmpty);
    });

    testWidgets('says inside the dialog that it was not saved', (tester) async {
      await openPlans(tester, on: _Refuses());
      await open(tester);
      await press(tester, 'Save plan');
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byIcon(Icons.error_outline_rounded),
        ),
        findsOneWidget,
      );
      expect(find.text('Plan changed'), findsNothing);
    });
  });

  group('a plan', () {
    testWidgets('needs an id and a name, and is saved as typed', (
      tester,
    ) async {
      await openPlans(tester);
      await tester.tap(find.text('New plan'));
      await _settle(tester);
      await press(tester, 'Make plan');
      expect(find.text('Give the plan an id.'), findsOneWidget);
      await tester.enterText(field('Plan id'), '  Big Shops & Co ');
      await press(tester, 'Make plan');
      expect(find.text('Give the plan a name.'), findsOneWidget);
      expect(catalog.saved, isEmpty);

      await tester.enterText(field('Name'), 'Big shops');
      await tester.enterText(field('What it is for'), 'More than one shop');
      await tester.enterText(field('Price a month'), '1,499');
      await tester.enterText(field('Price now'), '499');
      await tester.enterText(limit(PlanLimitKeys.products), '5000');
      await tester.enterText(field('Place in the list'), '7');
      await press(tester, FeatureMap.getById('serials')!.label);
      expect(find.text('Locked features (1)'), findsOneWidget);
      await press(tester, 'Make plan');

      final plan = catalog.saved.single;
      expect(plan.id, 'big-shops-co');
      expect(plan.label, 'Big shops');
      expect(plan.description, 'More than one shop');
      expect(plan.nominalPrice, 1499);
      expect(plan.promotionalPrice, 499);
      // An empty limit is no limit, and not a limit of nothing.
      expect(plan.limits, {PlanLimitKeys.products: 5000});
      expect(plan.lockedFeatures, {'serials'});
      expect(plan.sortOrder, 7);
      expect(plan.archived, isFalse);
      expect(find.text('Plan made'), findsOneWidget);
    });

    testWidgets('is edited from its card, and keeps its id', (tester) async {
      await openPlans(tester);
      await tester.tap(
        find.text(
          'For a single location finding its feet. Core stock control.',
        ),
      );
      await _settle(tester);
      expect(find.text('Edit Starter'), findsOneWidget);
      expect(find.text('Plan id: starter'), findsOneWidget);
      expect(find.textContaining('1 company is on this plan'), findsOneWidget);
      // Opens a feature again, and archives the plan.
      await press(tester, FeatureMap.getById('jobWork')!.label);
      await press(tester, 'Archived');
      await press(tester, 'Save');
      final plan = catalog.saved.single;
      expect(plan.id, PlanCatalog.starterId);
      expect(plan.archived, isTrue);
      expect(plan.limits, PlanCatalog.starter.limits);
      expect(
        plan.lockedFeatures,
        PlanCatalog.starter.lockedFeatures.difference({'jobWork'}),
      );
    });

    testWidgets('that every company falls back to cannot be archived', (
      tester,
    ) async {
      await openPlans(tester);
      await tester.tap(find.byTooltip('More').at(3));
      await _settle(tester);
      // Nor deleted. The menu says why.
      final delete = find.textContaining('This plan cannot be deleted.');
      expect(delete, findsOneWidget);
      await tester.tap(delete, warnIfMissed: false);
      await _settle(tester);
      expect(find.text('Delete plan'), findsNothing);
      await tester.tap(find.text('Edit plan'));
      await _settle(tester);
      expect(find.text('Edit MAX plan'), findsOneWidget);
      await press(tester, 'Archived');
      await press(tester, 'Save');
      expect(
        find.textContaining('You cannot archive the default plan'),
        findsOneWidget,
      );
      expect(catalog.saved, isEmpty);
    });

    testWidgets('is deleted only after a question that says who loses it', (
      tester,
    ) async {
      await openPlans(tester);
      Future<void> ask() async {
        await tester.tap(find.byTooltip('More').at(1));
        await _settle(tester);
        await tester.tap(find.text('Delete plan'));
        await _settle(tester);
      }

      await ask();
      expect(find.text('Delete Growth?'), findsOneWidget);
      expect(
        find.textContaining('1 company is still on this plan'),
        findsOneWidget,
      );
      await press(tester, 'Cancel');
      expect(catalog.asked, isEmpty);
      await ask();
      await press(tester, 'Delete plan');
      expect(catalog.asked, ['delete growth']);
    });

    testWidgets('of the app can be published from here', (tester) async {
      await openPlans(tester);
      await tester.tap(find.text('Publish'));
      await _settle(tester);
      expect(catalog.asked, ['seed']);
      expect(find.textContaining('are published'), findsOneWidget);
    });
  });

  testWidgets('the sign-up offer is saved as typed', (tester) async {
    await openPlans(tester);
    await tester.tap(find.byTooltip('Edit the offer'));
    await _settle(tester);
    await press(tester, 'Show it to new people');
    await tester.enterText(field('Headline'), 'First come, first served');
    await tester.enterText(field('Headline then'), 'All taken');
    await tester.enterText(field('All places'), '50');
    // One company is one sign-up.
    await press(tester, 'Take the number of companies');
    await press(tester, 'Save offer');
    final PromoConfig saved = promo.saved!;
    expect(saved.enabled, isFalse);
    expect(saved.headline, 'First come, first served');
    expect(saved.fullHeadline, 'All taken');
    expect(saved.capCount, 50);
    expect(saved.claimedCount, 5);
    expect(saved.subtext, const PromoConfig().subtext);
    // The page behind it follows.
    expect(find.text('5 of 50'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
  });
}
