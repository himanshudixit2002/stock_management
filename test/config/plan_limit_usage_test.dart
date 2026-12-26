import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/plan_limits.dart';
import 'package:stock_management/models/company_plan_model.dart';

import '../helpers/plans_count.dart';

void main() {
  plansCount();
  test(
    'adding several records is refused when the batch would cross the cap',
    () {
      const starter = CompanyPlan(planId: PlanCatalog.starterId);
      // 248 on hand, adding 3 would land on 251 against a 250 cap.
      expect(
        () => PlanLimits.enforce(starter, PlanLimitKeys.products, 248 + 3 - 1),
        throwsA(isA<PlanLimitException>()),
      );
    },
  );

  test('adding several records is allowed when the batch still fits', () {
    const starter = CompanyPlan(planId: PlanCatalog.starterId);
    expect(
      () => PlanLimits.enforce(starter, PlanLimitKeys.products, 247 + 3 - 1),
      returnsNormally,
    );
  });
}
