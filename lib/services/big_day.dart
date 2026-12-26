import '../models/invoice_model.dart';
import '../utils/currency.dart';
import 'day_sales.dart';

/// The bills a shop remembers.
const _roundNumbers = {10, 50, 100, 250, 500, 1000, 2500, 5000, 10000, 25000};

/// Something big that is true today, in a few words, or null on an ordinary day.
///
/// The 100th bill of the shop, or its best month. No points and no rows of days
/// that can break: it is only said when it happened, and it cannot be lost again.
///
/// With [bill] only what this very bill did, for the moment after it was made.
/// [money] writes an amount, where amounts can be hidden.
String? bigDayWords(
  Iterable<InvoiceModel> bills, {
  required DateTime now,
  required String symbol,
  InvoiceModel? bill,
  String Function(num amount)? money,
}) {
  final today = DateTime(now.year, now.month, now.day);
  bool isToday(DateTime at) =>
      at.year == today.year && at.month == today.month && at.day == today.day;

  final sales = [
    for (final b in bills)
      if (b.isSales && !b.isDraft && !b.isCancelled) b,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  for (final (i, sale) in sales.indexed) {
    if (!_roundNumbers.contains(i + 1)) continue;
    if (bill == null ? isToday(sale.createdAt) : sale.id == bill.id) {
      return 'Bill number ${Money.number(i + 1, symbol: symbol, decimals: 0)} '
          'of your shop!';
    }
  }

  // The best month. Two others have to be over, or the second month of every shop
  // would be one.
  final months = <(int, int), double>{};
  var before = 0.0;
  for (final b in bills) {
    if (b.isDraft || b.isCancelled || !b.isSales && !b.isCreditNote) continue;
    final at = b.invoiceDate;
    if (at.isAfter(now)) continue;
    final amount = b.isSales ? b.grandTotal : -b.grandTotal;
    months.update(
      (at.year, at.month),
      (sum) => sum + amount,
      ifAbsent: () => amount,
    );
    // What the month had without today, or without this bill.
    if (at.year == now.year &&
        at.month == now.month &&
        !(bill == null ? isToday(at) : b.id == bill.id)) {
      before += amount;
    }
  }
  final month = months.remove((now.year, now.month)) ?? 0;
  final others = months.values.where((sum) => sum > 0).toList();
  if (others.length < 2) return null;
  final best = others.reduce((a, b) => a > b ? a : b);
  if (before > best || month <= best) return null;
  final sum = month.round();
  return 'Your best month so far: '
      '${money?.call(sum) ?? Money.short(symbol, sum)}!';
}

/// One line for a day: something big, or the best of the week.
String? joyOf(
  DaySales day,
  Iterable<InvoiceModel> bills, {
  required DateTime now,
  required String symbol,
  InvoiceModel? bill,
  String Function(num amount)? money,
}) =>
    bigDayWords(bills, now: now, symbol: symbol, bill: bill, money: money) ??
    (day.isBestOfWeek ? 'Best day of the week!' : null);
