import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/plan_limits.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/platform_config_model.dart';

import '../helpers/plans_count.dart';

// Which plan counts, what comes after it, and what was agreed with one company.
// The rules (`planIdOf`) and the server (`_plan_id`) say the same.

void main() {
  plansCount();
  final yesterday = DateTime.now().subtract(const Duration(days: 1));
  final tomorrow = DateTime.now().add(const Duration(days: 1));

  group('a plan that is over', () {
    test('leads to the one that was chosen for afterwards', () {
      CompanyPlan plan(DateTime end) => CompanyPlan(
        planId: PlanCatalog.proId,
        trialEndsAt: end,
        afterPlanId: PlanCatalog.starterId,
      );
      expect(plan(tomorrow).isOver, isFalse);
      expect(plan(tomorrow).currentId, PlanCatalog.proId);
      expect(plan(yesterday).isOver, isTrue);
      expect(plan(yesterday).currentId, PlanCatalog.starterId);
      expect(plan(yesterday).limitFor(PlanLimitKeys.products), 250);
      expect(plan(yesterday).allowsFeature('billPhotos'), isFalse);
    });

    test('also when it was cancelled', () {
      const plan = CompanyPlan(
        status: PlanStatus.cancelled,
        afterPlanId: PlanCatalog.growthId,
      );
      expect(plan.currentId, PlanCatalog.growthId);
    });

    test('and where none was chosen, the company keeps what it has', () {
      final plan = CompanyPlan(
        planId: PlanCatalog.growthId,
        trialEndsAt: yesterday,
      );
      expect(plan.isOver, isTrue);
      expect(plan.currentId, PlanCatalog.growthId);
    });

    test('only one that leads nowhere is a question', () {
      CompanyPlan plan(DateTime end, [String after = '']) => CompanyPlan(
        planId: PlanCatalog.proId,
        trialEndsAt: end,
        afterPlanId: after,
      );
      expect(plan(yesterday).isUndecided, isTrue);
      expect(plan(yesterday, PlanCatalog.starterId).isUndecided, isFalse);
      expect(plan(tomorrow).isUndecided, isFalse);
    });

    test('settled it is the plan that counts, and not over any more', () {
      for (final plan in [
        CompanyPlan(
          planId: PlanCatalog.proId,
          trialEndsAt: yesterday,
          afterPlanId: PlanCatalog.starterId,
          note: 'Friend of Ravi',
        ),
        const CompanyPlan(
          planId: PlanCatalog.proId,
          status: PlanStatus.cancelled,
          afterPlanId: PlanCatalog.starterId,
          note: 'Friend of Ravi',
        ),
      ]) {
        final settled = plan.settled;
        expect(settled.planId, PlanCatalog.starterId);
        expect(settled.isOver, isFalse);
        expect(settled.status, PlanStatus.active);
        expect(settled.note, 'Friend of Ravi');
        // Another one chosen in its place counts.
        expect(
          settled.copyWith(planId: PlanCatalog.maxId).currentId,
          PlanCatalog.maxId,
        );
      }
      final running = CompanyPlan(
        planId: PlanCatalog.proId,
        trialEndsAt: tomorrow,
        afterPlanId: PlanCatalog.starterId,
      );
      expect(running.settled, same(running));
    });

    test('a payment that is late changes nothing by itself', () {
      const plan = CompanyPlan(
        planId: PlanCatalog.proId,
        status: PlanStatus.pastDue,
        afterPlanId: PlanCatalog.starterId,
      );
      expect(plan.isOver, isFalse);
      expect(plan.currentId, PlanCatalog.proId);
    });
  });

  group('a plan that is not in the catalog any more', () {
    tearDown(PlanCatalog.resetToSeed);

    test('is as it came with the app, and MAX when nobody knows it', () {
      PlanCatalog.hydrate(const [
        PlanDefinition(id: 'max', label: 'Everything', description: ''),
      ]);
      const plan = CompanyPlan(planId: PlanCatalog.starterId);
      expect(plan.label, 'Starter');
      expect(plan.limitFor(PlanLimitKeys.products), 250);
      expect(plan.allowsFeature('billPhotos'), isFalse);
      expect(PlanCatalog.isBuiltIn(PlanCatalog.starterId), isTrue);

      expect(PlanCatalog.byId('festival').id, PlanCatalog.maxId);
      expect(PlanCatalog.isBuiltIn('festival'), isFalse);
    });

    test('can still be chosen by whoever has it, and by nobody else', () {
      List<String> ids(String now) => [
        for (final plan in PlanCatalog.choicesWith(now)) plan.id,
      ];
      PlanCatalog.hydrate(const [
        PlanDefinition(id: 'max', label: 'Everything', description: ''),
        PlanDefinition(
          id: 'old',
          label: 'Old',
          description: '',
          archived: true,
          sortOrder: 1,
        ),
      ]);
      expect(ids('max'), ['max']);
      expect(ids(''), ['max']);
      expect(ids('old'), ['max', 'old']);
      expect(ids('starter'), ['max', 'starter']);
      expect(ids('festival'), ['max']);
    });
  });

  group('while everything is free for everyone', () {
    setUp(() => PlanCatalog.freeForAll = true);

    test('no plan locks or limits anything, whatever it says', () {
      for (final plan in [
        const CompanyPlan(planId: PlanCatalog.starterId),
        const CompanyPlan(status: PlanStatus.cancelled),
        CompanyPlan(
          planId: PlanCatalog.maxId,
          trialEndsAt: DateTime(2020),
          afterPlanId: PlanCatalog.starterId,
        ),
      ]) {
        expect(plan.effectiveLimits, isEmpty, reason: plan.label);
        expect(plan.allowsFeature('aiAssistant'), isTrue, reason: plan.label);
      }
      // What a plan says is still there to be read, for the day it counts.
      expect(PlanCatalog.starter.limitFor(PlanLimitKeys.products), 250);
    });

    test('what was said for one company alone holds', () {
      const plan = CompanyPlan(
        limitOverrides: {PlanLimitKeys.products: 7, PlanLimitKeys.users: -1},
        featureOverrides: {'aiAssistant': false},
      );
      expect(plan.effectiveLimits, {PlanLimitKeys.products: 7});
      expect(plan.allowsFeature('aiAssistant'), isFalse);
      // And speaks of the shop, because nobody has a plan now.
      expect(
        () => PlanLimits.enforce(plan, PlanLimitKeys.products, 7),
        throwsA(
          predicate(
            (e) =>
                '$e'.contains('Your shop can have 7') && !'$e'.contains('plan'),
          ),
        ),
      );
    });
  });

  group('for one company alone', () {
    const plan = CompanyPlan(
      planId: PlanCatalog.starterId,
      limitOverrides: {
        PlanLimitKeys.products: -1,
        PlanLimitKeys.users: 0,
        PlanLimitKeys.invoices: 7,
      },
      featureOverrides: {'aiAssistant': true, 'expenses': false},
    );

    test('a limit below 0 is none, and 0 lets nothing through', () {
      expect(plan.limitFor(PlanLimitKeys.products), isNull);
      expect(plan.limitFor(PlanLimitKeys.users), 0);
      expect(plan.limitFor(PlanLimitKeys.invoices), 7);
      expect(plan.limitFor(PlanLimitKeys.salesOrders), 100);
    });

    test('a feature is open or locked, whatever the plan says', () {
      expect(plan.allowsFeature('aiAssistant'), isTrue);
      expect(plan.allowsFeature('expenses'), isFalse);
      expect(plan.allowsFeature('billPhotos'), isFalse);
      expect(plan.allowsFeature('quotations'), isTrue);
    });

    test('all of it is saved and read again', () {
      final saved = CompanyPlan(
        planId: PlanCatalog.proId,
        status: PlanStatus.cancelled,
        startedAt: DateTime(2026, 12),
        trialEndsAt: DateTime(2027),
        afterPlanId: PlanCatalog.starterId,
        limitOverrides: const {PlanLimitKeys.products: 0},
        featureOverrides: const {'boms': true},
        aiRupees: 250,
        note: 'Friend of Ravi',
      );
      final read = CompanyPlan.fromMap(saved.toMap());
      expect('${read.toMap()}', '${saved.toMap()}');
      expect(read.aiRupees, 250);
      expect(read.featureOverrides, {'boms': true});
    });

    test('what is no yes and no no is not taken for one', () {
      final read = CompanyPlan.fromMap({
        'planId': 'starter',
        'featureOverrides': {'boms': 'yes', 'serials': true, 7: true},
        'aiRupees': 'many',
      });
      expect(read.featureOverrides, {'serials': true});
      expect(read.aiRupees, isNull);
    });
  });

  group('what a new company starts with', () {
    final today = DateTime(2026, 12, 26, 10);

    test('MAX without an end, while the platform says nothing', () {
      final plan = PlatformConfig.fromMap(null).startingPlan(now: today);
      expect(plan.planId, PlanCatalog.maxId);
      expect(plan.trialEndsAt, isNull);
    });

    test('else what it says, for as many days', () {
      final config = PlatformConfig.fromMap({
        'newCompany': {
          'planId': 'pro',
          'trialDays': 14,
          'afterPlanId': 'starter',
        },
      });
      final plan = config.startingPlan(now: today, note: 'Offer');
      expect(plan.planId, 'pro');
      expect(plan.trialEndsAt, DateTime(2027, 1, 9, 10));
      expect(plan.afterPlanId, 'starter');
      expect(plan.note, 'Offer');
      expect(
        '${PlatformConfig.fromMap(config.toMap()).toMap()}',
        '${config.toMap()}',
      );
    });

    test('nonsense in the record is as if it were not there', () {
      final config = PlatformConfig.fromMap({
        'signups': 'no',
        'newCompany': {'trialDays': -5},
        'pause': true,
        'app': {'oldestBuild': 'new'},
        'support': {'email': '  '},
      });
      expect(config.signupsOpen, isTrue);
      expect(config.trialDays, 0);
      expect(config.paused, isFalse);
      expect(config.oldestBuild, 0);
      expect(config.supportEmail, PlatformConfig.usualEmail);
    });
  });
}
