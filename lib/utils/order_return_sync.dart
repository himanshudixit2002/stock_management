import '../models/purchase_order_model.dart';
import '../models/return_model.dart';
import '../models/sales_order_model.dart';

/// Increases [SOItem.returnedQuantity] from return lines (by [ReturnItem.productId]),
/// capped per line by remaining returnable quantity (preferably against [SOItem.dispatchedQuantity]).
SalesOrderModel applyCustomerReturnToSalesOrder(
  SalesOrderModel so,
  List<ReturnItem> returnItems,
  DateTime updatedAt,
) {
  if (so.status == SOStatus.cancelled) {
    return so.copyWith(updatedAt: updatedAt);
  }
  if (returnItems.isEmpty) return so.copyWith(updatedAt: updatedAt);

  final demand = <String, int>{};
  for (final r in returnItems) {
    if (r.productId.isEmpty || r.quantity <= 0) continue;
    demand[r.productId] = (demand[r.productId] ?? 0) + r.quantity;
  }
  if (demand.isEmpty) return so.copyWith(updatedAt: updatedAt);

  final newItems = so.items.map((e) => e).toList();
  for (var i = 0; i < newItems.length; i++) {
    final line = newItems[i];
    if (line.productId.isEmpty) continue;
    final need = demand[line.productId] ?? 0;
    if (need <= 0) continue;
    final maxReturnable = line.dispatchedQuantity > 0
        ? (line.dispatchedQuantity - line.returnedQuantity)
        : (line.quantity - line.returnedQuantity);
    if (maxReturnable <= 0) continue;
    final add = need < maxReturnable ? need : maxReturnable;
    newItems[i] = line.copyWith(returnedQuantity: line.returnedQuantity + add);
    demand[line.productId] = need - add;
  }

  return so.copyWith(items: newItems, updatedAt: updatedAt);
}

/// Counts what goes back to the supplier in [POItem.returnedQuantity] (by
/// [ReturnItem.productId]), and no more than came.
///
/// The order stays as it was. It used to open again for every broken piece that
/// went back: late every day, counted as on its way, and with a button that
/// took the good ones out of the stock.
PurchaseOrderModel applyVendorReturnToPurchaseOrder(
  PurchaseOrderModel po,
  List<ReturnItem> returnItems,
  DateTime updatedAt,
) {
  if (po.status == POStatus.cancelled) {
    return po.copyWith(updatedAt: updatedAt);
  }
  if (returnItems.isEmpty) return po.copyWith(updatedAt: updatedAt);

  final toRemove = <String, int>{};
  for (final r in returnItems) {
    if (r.productId.isEmpty || r.quantity <= 0) continue;
    toRemove[r.productId] = (toRemove[r.productId] ?? 0) + r.quantity;
  }
  if (toRemove.isEmpty) return po.copyWith(updatedAt: updatedAt);

  final newItems = po.items.map((e) => e).toList();
  for (var i = 0; i < newItems.length; i++) {
    final line = newItems[i];
    final rem = toRemove[line.productId] ?? 0;
    if (rem <= 0) continue;
    final sub = rem < line.kept ? rem : line.kept;
    if (sub <= 0) continue;
    newItems[i] = line.copyWith(returnedQuantity: line.returnedQuantity + sub);
    toRemove[line.productId] = rem - sub;
  }
  return po.copyWith(items: newItems, updatedAt: updatedAt);
}
