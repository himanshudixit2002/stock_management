import '../models/invoice_model.dart';
import '../models/product_model.dart';
import 'profit_loss_summary.dart';

/// What a shop sold today, from its bills.
///
/// The number an owner opens the app for. It counts what was billed, tax
/// included, because that is what came over the counter, and takes off what was
/// given back today.
class DaySales {
  const DaySales({
    required this.sold,
    required this.bills,
    required this.onCredit,
    required this.week,
    required this.profit,
    required this.salesWithoutCost,
    required this.everSold,
  });

  factory DaySales.of(
    Iterable<InvoiceModel> invoices, {
    required DateTime now,
    Map<String, ProductModel> products = const {},
  }) {
    final today = DateTime(now.year, now.month, now.day);
    // By the calendar, not by 24 hours: a clock change must not move a sale
    // into another day.
    final days = [
      for (var i = 6; i >= 0; i--)
        DateTime(today.year, today.month, today.day - i),
    ];
    final week = List<double>.filled(7, 0);
    final sales = <InvoiceModel>[];
    final refunds = <InvoiceModel>[];
    var bills = 0;
    var onCredit = 0.0;
    var everSold = false;
    for (final invoice in invoices) {
      if (invoice.isDraft || invoice.isCancelled) continue;
      if (!invoice.isSales && !invoice.isCreditNote) continue;
      if (invoice.isSales) everSold = true;
      final at = invoice.invoiceDate;
      final index = days.indexOf(DateTime(at.year, at.month, at.day));
      if (index < 0) continue;
      week[index] += invoice.isSales ? invoice.grandTotal : -invoice.grandTotal;
      if (index != 6) continue;
      if (invoice.isSales) {
        bills++;
        onCredit += invoice.outstanding;
        sales.add(invoice);
      } else {
        refunds.add(invoice);
      }
    }
    final result = computeProfitLossSummary(
      invoicesInRange: sales,
      creditNotesInRange: refunds,
      stockOutsInRange: const [],
      knownSalesInvoiceNumbers: const {},
      productsById: products,
      salesInvoicesById: {
        for (final i in invoices)
          if (i.isSales) i.id: i,
      },
    );
    return DaySales(
      sold: week.last,
      bills: bills,
      onCredit: onCredit,
      week: week,
      profit: result.grossProfit,
      salesWithoutCost: result.salesWithoutCost,
      everSold: everSold,
    );
  }

  final double sold;
  final int bills;

  /// How much of today's bills is still to be paid.
  final double onCredit;

  /// The last seven days, today last.
  final List<double> week;

  /// Before rent and wages. Only as good as the buying prices: see
  /// [salesWithoutCost].
  final double profit;
  final double salesWithoutCost;

  /// Whether this shop has made any bill at all.
  final bool everSold;

  double get yesterday => week[5];

  /// The best of the last seven days, and a real one: more than any other.
  bool get isBestOfWeek =>
      sold > 0 &&
      week.take(6).any((d) => d > 0) &&
      week.take(6).every((d) => sold > d);
}
