import '../config/permissions.dart';
import '../models/user_model.dart';

/// Any of these lets somebody write goods in and out in the stock history: the
/// same as `transactions` has in firestore.rules, where a test compares the two.
const stockRights = [
  AppPermissions.stockIn,
  AppPermissions.stockOut,
  AppPermissions.damage,
  AppPermissions.transfer,
  AppPermissions.adjustStock,
  AppPermissions.bulkStockIn,
  AppPermissions.holdStock,
  AppPermissions.releaseStock,
  AppPermissions.confirmSalesOrders,
  AppPermissions.dispatchSalesOrders,
  AppPermissions.cancelSalesOrders,
  AppPermissions.importData,
  AppPermissions.processReturns,
];

/// Whether [user] may write to the stock history. Without that the database
/// refuses the goods of a bill, so ask here first and say so, before anything is
/// saved.
bool mayMoveStock(UserModel? user) =>
    user?.hasAnyPermission(stockRights) ?? false;

/// Any of these opens "Goods came in". Each had a page of its own once: one thing,
/// a whole van, and what an order brought.
const goodsInRights = [
  AppPermissions.stockIn,
  AppPermissions.bulkStockIn,
  AppPermissions.receivePurchaseOrders,
];

bool mayTakeGoodsIn(UserModel? user) =>
    user?.hasAnyPermission(goodsInRights) ?? false;

/// Any of these lets somebody write on the pile that waits for a supplier's van:
/// what they lay there, and what the van took. The same as `movesGoods` in
/// firestore.rules, where a test compares the two.
const pileRights = [
  AppPermissions.stockIn,
  AppPermissions.stockOut,
  AppPermissions.damage,
  AppPermissions.transfer,
  AppPermissions.adjustStock,
  AppPermissions.bulkStockIn,
  AppPermissions.receivePurchaseOrders,
  AppPermissions.processReturns,
];

/// Whether [user] may take goods of a bill back. The credit note, the money and the
/// goods are written in one step, so it takes a right for each of them.
bool mayTakeBack(UserModel? user) =>
    (user?.hasPermission(AppPermissions.processReturns) ?? false) &&
    mayGiveMoneyBack(user);

/// Whether [user] may take something off a bill that was made, without any goods.
bool mayGiveMoneyBack(UserModel? user) =>
    (user?.hasPermission(AppPermissions.createInvoices) ?? false) &&
    user!.hasAnyPermission(const [
      AppPermissions.recordPayments,
      AppPermissions.editInvoices,
    ]);

/// Whether [user] may keep goods aside. firestore.rules asks for one of these
/// before something is written down as kept.
bool mayKeepAside(UserModel? user) =>
    user?.hasAnyPermission(const [
      AppPermissions.holdStock,
      AppPermissions.confirmSalesOrders,
    ]) ??
    false;

/// Whether [user] may make the bill of a sales order. The order changes with it,
/// and firestore.rules lets nobody else do that.
bool mayBillOrders(UserModel? user) =>
    (user?.hasPermission(AppPermissions.createInvoices) ?? false) &&
    user!.hasAnyPermission(const [
      AppPermissions.editSalesOrders,
      AppPermissions.confirmSalesOrders,
      AppPermissions.dispatchSalesOrders,
      AppPermissions.deliverSalesOrders,
      AppPermissions.cancelSalesOrders,
    ]);
