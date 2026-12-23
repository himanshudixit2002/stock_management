import '../config/permissions.dart';
import '../models/billing_settings_model.dart';
import '../models/user_model.dart';

/// Which companion orders to write beside an invoice or bill that was not
/// raised from one.
///
/// The setting alone used to decide. The security rules let only people with
/// the matching permission create an order, so for anyone else the refused
/// order took the whole document down with it: the default Staff role could
/// not complete a single counter sale or issue an invoice.
({bool sales, bool purchase}) linkedOrdersFor(
  UserModel user,
  BillingSettings settings,
) => (
  sales:
      settings.autoCreateSalesOrderForStandaloneSales &&
      user.hasPermission(AppPermissions.createSalesOrders),
  purchase:
      settings.autoCreatePurchaseOrderForStandaloneBills &&
      user.hasPermission(AppPermissions.createPurchaseOrders),
);
