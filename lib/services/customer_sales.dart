import '../models/invoice_model.dart';
import '../models/sales_order_model.dart';

/// How much one customer bought, worked out from their bills.
///
/// `CustomerModel.totalOrders` and `totalSpent` were made for this, but nothing
/// ever wrote them. Every customer had "No orders yet", with the bills just
/// below, and sorting by what they spent did nothing.
class CustomerSales {
  const CustomerSales(this.times, this.bought);

  static const none = CustomerSales(0, 0);

  /// How often: bills, or orders in a shop that makes no bills.
  final int times;

  /// Worth of it, less what came back on credit notes.
  final double bought;

  /// Drafts and cancelled bills are no sales, and neither are challans and
  /// proformas: the bill for those goods follows, or does not.
  static Map<String, CustomerSales> fromBills(Iterable<InvoiceModel> bills) {
    final all = <String, CustomerSales>{};
    for (final bill in bills) {
      if (bill.customerId.isEmpty || bill.isDraft || bill.isCancelled) continue;
      if (!bill.isSales && !bill.isCreditNote) continue;
      final so = all[bill.customerId] ?? none;
      all[bill.customerId] = bill.isSales
          ? CustomerSales(so.times + 1, so.bought + bill.grandTotal)
          : CustomerSales(so.times, so.bought - bill.grandTotal);
    }
    return all;
  }

  static bool _counts(InvoiceModel bill, String customerId) =>
      bill.customerId == customerId &&
      bill.isSales &&
      !bill.isDraft &&
      !bill.isCancelled;

  /// The goods that are on most of their bills, at most [most]. One bill says
  /// nothing about a habit.
  static List<String> usualGoods(
    Iterable<InvoiceModel> bills,
    String customerId, {
    int most = 3,
  }) {
    final times = <String, int>{};
    var count = 0;
    for (final bill in bills) {
      if (!_counts(bill, customerId)) continue;
      count++;
      for (final name in {for (final i in bill.items) i.productName.trim()}) {
        if (name.isNotEmpty) times[name] = (times[name] ?? 0) + 1;
      }
    }
    if (count < 2) return const [];
    final names = [
      for (final entry in times.entries)
        if (entry.value > 1) entry.key,
    ]..sort((a, b) => times[b]!.compareTo(times[a]!));
    return names.take(most).toList();
  }

  /// Whom they sent for the goods before, the last one first.
  static List<String> sentBefore(
    Iterable<InvoiceModel> bills,
    String customerId,
  ) {
    if (customerId.isEmpty) return const [];
    final sent = [
      for (final bill in bills)
        if (bill.collectedBy.isNotEmpty && _counts(bill, customerId)) bill,
    ]..sort((a, b) => b.invoiceDate.compareTo(a.invoiceDate));
    return {for (final bill in sent) bill.collectedBy}.toList();
  }

  /// The day of their last bill.
  static DateTime? lastDay(Iterable<InvoiceModel> bills, String customerId) {
    DateTime? last;
    for (final bill in bills) {
      if (!_counts(bill, customerId)) continue;
      if (last == null || bill.invoiceDate.isAfter(last)) {
        last = bill.invoiceDate;
      }
    }
    return last;
  }

  static Map<String, CustomerSales> fromOrders(
    Iterable<SalesOrderModel> orders,
  ) {
    final all = <String, CustomerSales>{};
    for (final order in orders) {
      if (order.customerId.isEmpty) continue;
      if (order.status == SOStatus.draft ||
          order.status == SOStatus.cancelled) {
        continue;
      }
      final so = all[order.customerId] ?? none;
      all[order.customerId] = CustomerSales(
        so.times + 1,
        so.bought + order.totalAmount,
      );
    }
    return all;
  }
}
