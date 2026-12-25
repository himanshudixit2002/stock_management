import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../config/theme.dart';
import '../models/product_model.dart';
import '../providers/product_provider.dart';
import '../providers/purchase_order_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stock_provider.dart';
import '../providers/vendor_provider.dart';
import '../services/buy_lists.dart';
import '../services/stock_plan.dart';

/// The [StockPlan] of this shop, from everything the app holds.
///
/// Whoever says how fast something goes, how long it lasts or what to buy asks
/// here. A page that put its own together left something out, such as what is on
/// its way, and then said something else than the next page.
///
/// Pass `listen: false` from a button.
StockPlan shopPlan(BuildContext context, {bool listen = true}) =>
    _planOf(context, null, listen);

/// The same for one product. It may be further down the list than what has
/// loaded, and is then worked out by itself, with the same numbers.
ProductPlan productPlan(
  BuildContext context,
  ProductModel product, {
  bool listen = true,
}) =>
    shopPlan(context, listen: listen)[product.id] ??
    _planOf(context, [product], listen).lines.single;

/// What to buy, as one slip for each supplier, and what is on its way. From the
/// same plan as everything else that says what runs low.
BuyLists shopBuyLists(BuildContext context, {bool listen = true}) {
  T from<T>() => Provider.of<T>(context, listen: listen);
  return BuyLists.of(
    plan: shopPlan(context, listen: listen),
    orders: from<PurchaseOrderProvider>().orders,
    vendors: from<VendorProvider>().vendors,
    history: from<StockProvider>().allTransactions,
  );
}

extension PlanColor on ProductPlan {
  /// Red for what finishes this week, amber for this month. The same on every
  /// page that says how long something lasts.
  Color color(BuildContext context) => switch (daysLeft) {
    null || > 30 => AppTheme.success(context),
    <= 7 => AppTheme.danger(context),
    _ => AppTheme.warning(context),
  };
}

StockPlan _planOf(
  BuildContext context,
  List<ProductModel>? products,
  bool listen,
) {
  T from<T>() => Provider.of<T>(context, listen: listen);
  final stock = from<StockProvider>();
  return StockPlan.of(
    products ?? from<ProductProvider>().analyticsProducts,
    stock.allTransactions,
    vendors: from<VendorProvider>().vendors,
    purchaseOrders: from<PurchaseOrderProvider>().orders,
    usualLimit: from<SettingsProvider>().lowStockDefault,
    historyIsCut: stock.transactionsTruncated,
  );
}
