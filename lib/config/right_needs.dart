import 'permissions.dart';

/// What a right is of no use without.
///
/// Rights are kept one by one, the work behind them is not. Somebody who may
/// make bills but not take goods out of stock was stopped at the last step,
/// with "You are not allowed to do this" after everything was typed. So a right
/// is never switched on alone: what it needs comes with it, and when one of
/// those is taken away, it goes too.
///
/// Each line was read from the page that does the work and from firestore.rules.
/// Where the rules let a right do its whole work alone (taking in an order moves
/// the stock), nothing is listed for it.
class RightNeeds {
  RightNeeds._();

  static const Map<String, List<String>> of = {
    // Products
    AppPermissions.addProducts: [AppPermissions.viewProducts],
    AppPermissions.editProducts: [AppPermissions.viewProducts],
    AppPermissions.deleteProducts: [AppPermissions.viewProducts],
    AppPermissions.manageCategories: [AppPermissions.viewProducts],
    AppPermissions.printLabels: [AppPermissions.viewProducts],
    AppPermissions.bulkEdit: [AppPermissions.viewProducts],
    // A list from Excel brings products and categories that are not there yet.
    AppPermissions.importData: [
      AppPermissions.addProducts,
      AppPermissions.manageCategories,
    ],

    // Stock
    AppPermissions.holdStock: [AppPermissions.viewStockHolds],
    AppPermissions.releaseStock: [AppPermissions.viewStockHolds],
    AppPermissions.createTransferOrders: [AppPermissions.viewTransferOrders],
    AppPermissions.dispatchTransferOrders: [AppPermissions.viewTransferOrders],
    AppPermissions.receiveTransferOrders: [AppPermissions.viewTransferOrders],
    AppPermissions.manageStockTakes: [AppPermissions.adjustStock],
    AppPermissions.manageSerials: [AppPermissions.viewSerials],

    // Buying
    AppPermissions.createPurchaseOrders: [
      AppPermissions.viewPurchaseOrders,
      AppPermissions.editPurchaseOrders,
    ],
    AppPermissions.deletePurchaseOrders: [AppPermissions.viewPurchaseOrders],
    AppPermissions.approvePurchaseOrders: [AppPermissions.viewPurchaseOrders],
    AppPermissions.receivePurchaseOrders: [AppPermissions.viewPurchaseOrders],
    // What already came goes out again.
    AppPermissions.cancelPurchaseOrders: [
      AppPermissions.viewPurchaseOrders,
      AppPermissions.stockOut,
    ],
    AppPermissions.createRequisitions: [AppPermissions.viewRequisitions],
    AppPermissions.approveRequisitions: [
      AppPermissions.viewRequisitions,
      AppPermissions.createPurchaseOrders,
    ],
    AppPermissions.viewLandedCosts: [AppPermissions.viewCosts],
    AppPermissions.manageLandedCosts: [
      AppPermissions.viewLandedCosts,
      AppPermissions.editProducts,
    ],
    AppPermissions.addVendors: [AppPermissions.viewVendors],
    AppPermissions.editVendors: [AppPermissions.viewVendors],
    AppPermissions.deleteVendors: [AppPermissions.viewVendors],

    // Selling
    AppPermissions.useFastPos: [AppPermissions.createInvoices],
    AppPermissions.createInvoices: [
      AppPermissions.viewInvoices,
      AppPermissions.stockOut,
    ],
    // Cancelling a bill puts its goods back.
    AppPermissions.editInvoices: [
      AppPermissions.viewInvoices,
      AppPermissions.stockIn,
    ],
    AppPermissions.deleteInvoices: [AppPermissions.viewInvoices],
    AppPermissions.recordPayments: [AppPermissions.viewInvoices],
    AppPermissions.manageRecurringInvoices: [
      AppPermissions.viewRecurringInvoices,
      AppPermissions.createInvoices,
    ],
    AppPermissions.managePriceLists: [AppPermissions.viewPriceLists],
    AppPermissions.manageRegisterSessions: [
      AppPermissions.viewRegisterSessions,
    ],
    AppPermissions.manageQuotations: [AppPermissions.viewQuotations],
    AppPermissions.convertQuotations: [
      AppPermissions.viewQuotations,
      AppPermissions.createSalesOrders,
    ],
    AppPermissions.createSalesOrders: [AppPermissions.viewSalesOrders],
    AppPermissions.editSalesOrders: [AppPermissions.viewSalesOrders],
    AppPermissions.deleteSalesOrders: [AppPermissions.viewSalesOrders],
    AppPermissions.deliverSalesOrders: [AppPermissions.viewSalesOrders],
    // These three look for, and free, what was kept aside for the order.
    AppPermissions.confirmSalesOrders: [
      AppPermissions.viewSalesOrders,
      AppPermissions.viewStockHolds,
    ],
    AppPermissions.dispatchSalesOrders: [
      AppPermissions.viewSalesOrders,
      AppPermissions.viewStockHolds,
    ],
    AppPermissions.cancelSalesOrders: [
      AppPermissions.viewSalesOrders,
      AppPermissions.viewStockHolds,
    ],
    AppPermissions.manageShipments: [
      AppPermissions.viewShipments,
      AppPermissions.viewSalesOrders,
    ],
    AppPermissions.dispatchShipments: [
      AppPermissions.viewShipments,
      AppPermissions.dispatchSalesOrders,
    ],

    // Returns
    AppPermissions.createReturns: [AppPermissions.viewReturns],
    AppPermissions.approveReturns: [AppPermissions.viewReturns],
    AppPermissions.rejectReturns: [AppPermissions.viewReturns],
    // The customer gets a credit note against the bill.
    AppPermissions.processReturns: [
      AppPermissions.viewReturns,
      AppPermissions.createInvoices,
      AppPermissions.recordPayments,
    ],

    // Customers and what they owe, which is worked out from the bills
    AppPermissions.addCustomers: [AppPermissions.viewCustomers],
    AppPermissions.editCustomers: [AppPermissions.viewCustomers],
    AppPermissions.deleteCustomers: [AppPermissions.viewCustomers],
    AppPermissions.viewCreditControl: [
      AppPermissions.viewCustomers,
      AppPermissions.viewInvoices,
    ],
    AppPermissions.manageCreditLimits: [AppPermissions.viewCreditControl],

    // Figures. Without the bills they would show a day without a sale.
    AppPermissions.viewReports: [AppPermissions.viewInvoices],
    AppPermissions.viewTaxReports: [AppPermissions.viewInvoices],
    AppPermissions.viewCommissions: [AppPermissions.viewInvoices],
    AppPermissions.manageCommissions: [AppPermissions.viewCommissions],
    AppPermissions.manageExpenses: [AppPermissions.viewExpenses],
    AppPermissions.viewBudgets: [
      AppPermissions.viewInvoices,
      AppPermissions.viewExpenses,
    ],
    AppPermissions.manageBudgets: [AppPermissions.viewBudgets],

    // Making and repairing
    AppPermissions.manageBoms: [AppPermissions.viewBoms],
    AppPermissions.buildAssemblies: [
      AppPermissions.viewBoms,
      AppPermissions.stockIn,
      AppPermissions.stockOut,
    ],
    AppPermissions.manageJobWork: [AppPermissions.viewJobWork],
    AppPermissions.issueJobWork: [
      AppPermissions.viewJobWork,
      AppPermissions.stockOut,
    ],
    AppPermissions.receiveJobWork: [
      AppPermissions.viewJobWork,
      AppPermissions.stockIn,
    ],
    AppPermissions.manageServiceJobs: [
      AppPermissions.viewServiceJobs,
      AppPermissions.stockOut,
    ],
    AppPermissions.closeServiceJobs: [AppPermissions.viewServiceJobs],
  };

  /// Everything [key] needs, and what that needs in turn.
  static Set<String> neededFor(String key) {
    final found = <String>{};
    void add(String of) {
      for (final need in RightNeeds.of[of] ?? const <String>[]) {
        if (found.add(need)) add(need);
      }
    }

    add(key);
    return found..remove(key);
  }

  /// Everything that is of no use any more without [key].
  static Set<String> goneWithout(String key) => {
    for (final other in of.keys)
      if (other != key && neededFor(other).contains(key)) other,
  };

  /// [rights] after [key] was switched, with what it needs, or without what
  /// needed it. Only what stands in the way changes.
  static Map<String, bool> switched(
    Map<String, bool> rights,
    String key,
    bool on,
  ) => {
    ...rights,
    key: on,
    for (final other in on ? neededFor(key) : goneWithout(key))
      if ((rights[other] ?? false) != on) other: on,
  };

  /// The rights that differ between [before] and [after].
  static Map<String, bool> changed(
    Map<String, bool> before,
    Map<String, bool> after,
  ) => {
    for (final MapEntry(:key, :value) in after.entries)
      if ((before[key] ?? false) != value) key: value,
  };
}
