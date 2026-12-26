import '../models/invoice_model.dart';

/// The three things a new shop does once: goods on the shelf, a bill, and an
/// evening with the drawer counted.
enum FirstThing { product, bill, evening }

/// How far a new shop has come. Null in [FirstDay.of] for one that is running.
///
/// Each thing is there because it was really done. Nothing is counted, nothing is
/// asked for, and after the second day it goes away by itself, whether or not the
/// third was done.
class FirstDay {
  const FirstDay(this.done, {this.closesDays = true});

  final Set<FirstThing> done;

  /// False while "Close the day" is switched off in super admin. Then there is no evening
  /// to come to.
  final bool closesDays;

  List<FirstThing> get things => [
    for (final thing in FirstThing.values)
      if (thing != FirstThing.evening || closesDays) thing,
  ];

  static FirstDay? of({
    required bool hasProducts,
    required Iterable<InvoiceModel> bills,
    required bool everClosed,
    required DateTime now,
    bool closesDays = true,
  }) {
    DateTime? first;
    for (final bill in bills) {
      if (!bill.isSales || bill.isDraft || bill.isCancelled) continue;
      final at = bill.invoiceDate;
      if (first == null || at.isBefore(first)) first = at;
    }
    if (first != null) {
      // By the calendar: the shop's second day begins at midnight.
      final days = DateTime.utc(
        now.year,
        now.month,
        now.day,
      ).difference(DateTime.utc(first.year, first.month, first.day)).inDays;
      if (days > 1 || (days == 1 && (everClosed || !closesDays))) return null;
    }
    return FirstDay({
      if (hasProducts) FirstThing.product,
      if (first != null) FirstThing.bill,
      if (first != null && everClosed) FirstThing.evening,
    }, closesDays: closesDays);
  }

  bool has(FirstThing thing) => done.contains(thing);

  /// What comes next. Null when all three are done.
  FirstThing? get next => things.where((thing) => !has(thing)).firstOrNull;
}
