import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/company_plan_model.dart';

// The plans that come with the app are the ones that were published last, which
// the website tells of. They stand in for a database with no plans in it, and
// "Publish" in super admin writes them there. When this fails after the
// website's list was fetched anew, change the plans in the app, and those in
// seo/site.mjs, to the new ones.

void main() {
  final told = {
    for (final plan
        in (jsonDecode(File('seo/assets/plans.json').readAsStringSync())
                as Map)['plans']
            as List)
      plan['id'] as String: plan as Map<String, dynamic>,
  };

  test('the app comes with the plans the website tells of', () {
    expect([for (final plan in PlanCatalog.seedDefaults) plan.id], told.keys);
    for (final plan in PlanCatalog.seedDefaults) {
      final site = told[plan.id]!;
      expect(plan.nominalPrice, site['listPrice'], reason: plan.id);
      expect(plan.promotionalPrice, site['promoPrice'], reason: plan.id);
      expect(plan.limits, site['rawLimits'], reason: plan.id);
      // Reading a bill from a photo was a part of Nova when the list was
      // fetched, and the website says it of the same plans.
      expect(
        plan.lockedFeatures.difference({'billPhotos'}),
        {...site['locked'] as List}.difference({'billPhotos'}),
        reason: plan.id,
      );
      expect(
        plan.lockedFeatures.contains('billPhotos'),
        plan.lockedFeatures.contains('aiAssistant'),
        reason: plan.id,
      );
    }
  });

  test('and so does what the website falls back on', () {
    final own = {
      for (final plan in RegExp(
        r"id: '(\w+)',[^}]*?nominalPrice: (\d+), promotionalPrice: (\d+)",
      ).allMatches(File('seo/site.mjs').readAsStringSync()))
        plan[1]: (int.parse(plan[2]!), int.parse(plan[3]!)),
    };
    expect(own, {
      for (final plan in PlanCatalog.seedDefaults)
        plan.id: (plan.nominalPrice, plan.promotionalPrice),
    });
  });
}
