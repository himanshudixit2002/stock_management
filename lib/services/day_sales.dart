import '../models/invoice_model.dart';

/// What a shop sold today, from its bills.
///
/// The number an owner opens the app for. It counts what was billed, tax
/// included, because that is what came over the counter, and takes off what was
/// given back today. What was earned with it is for the reports to say: worked
/// out a second time here, it was another number.
class DaySales {
  const DaySales({
    required this.sold,
    required this.bills,
    required this.onCredit,
    required this.week,
    required this.everSold,
    this.first,
  });

  /// With [by], only the bills that person made: somebody who may not see the
  /// reports sees what they sold themselves, and not what the shop earns.
  factory DaySales.of(
    Iterable<InvoiceModel> invoices, {
    required DateTime now,
    String? by,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    // By the calendar, not by 24 hours: a clock change must not move a sale
    // into another day.
    final days = [
      for (var i = 6; i >= 0; i--)
        DateTime(today.year, today.month, today.day - i),
    ];
    final week = List<double>.filled(7, 0);
    var bills = 0;
    var onCredit = 0.0;
    var everSold = false;
    DateTime? first;
    for (final invoice in invoices) {
      if (invoice.isDraft || invoice.isCancelled) continue;
      if (!invoice.isSales && !invoice.isCreditNote) continue;
      if (by != null && invoice.createdBy != by) continue;
      if (invoice.isSales) everSold = true;
      final at = invoice.invoiceDate;
      final index = days.indexOf(DateTime(at.year, at.month, at.day));
      if (index < 0) continue;
      week[index] += invoice.isSales ? invoice.grandTotal : -invoice.grandTotal;
      if (index != 6 || !invoice.isSales) continue;
      bills++;
      onCredit += invoice.outstanding;
      if (first == null || at.isBefore(first)) first = at;
    }
    return DaySales(
      sold: week.last,
      bills: bills,
      onCredit: onCredit,
      week: week,
      everSold: everSold,
      first: first,
    );
  }

  final double sold;
  final int bills;

  /// How much of today's bills is still to be paid.
  final double onCredit;

  /// The last seven days, today last.
  final List<double> week;

  /// Whether this shop has made any bill at all.
  final bool everSold;

  /// When the first bill of today was made.
  final DateTime? first;

  double get yesterday => week[5];

  /// The best of the last seven days, and a real one: more than any other.
  bool get isBestOfWeek =>
      sold > 0 &&
      week.take(6).any((d) => d > 0) &&
      week.take(6).every((d) => sold > d);
}
