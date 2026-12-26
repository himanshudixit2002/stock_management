import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/company_plan_model.dart';

/// For tests about plans: they lock and limit, as they do once the platform is not
/// free for everyone any more. Call it first in `main` or in a group.
void plansCount() {
  setUp(() => PlanCatalog.freeForAll = false);
  tearDown(() => PlanCatalog.freeForAll = true);
}
