import 'dart:math' as math;

import '../models/expense_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/bill_words.dart';
import '../utils/date_formats.dart';
import '../utils/gone_without_bill.dart';
import '../utils/goods_count.dart';
import '../utils/invoice_search.dart';
import '../utils/invoice_tax_split.dart';
import '../utils/report_range.dart';
import 'expense_summary_service.dart';
import 'order_goods_billed.dart';
import 'profit_loss_summary.dart';
import 'shop_money.dart';

/// What one thing in a list came to: an item, a customer, a helper, an hour.
class ReportRow {
  ReportRow(this.id, this.name);

  final String id;
  String name;

  /// How many of its own unit, which can be grams. For adding up and comparing
  /// there is [pieces].
  int count = 0;

  /// What an item is counted in. Empty for a customer, a helper or a bill.
  String unit = '';

  /// How much went, with a kilo or a litre as one piece.
  double pieces = 0;

  /// The same in words: `63`, or `12.5 kg` for an item that is weighed.
  String get amount =>
      unit.isEmpty ? '${roundCount(pieces)}' : goodsCount(unit, count);

  /// What customers paid, tax included, less what they got back.
  double sold = 0;
  double profit = 0;

  /// Some of it has no buying price, so [profit] is not the whole story.
  bool costMissing = false;
  final Set<String> _bills = {};
  int get bills => _bills.length;

  void _add(SaleLine line, double fair) {
    count += line.quantity;
    pieces += fair;
    sold += line.paid;
    profit += line.profit;
    if (line.cost == null || (line.cost == 0 && line.productId.isNotEmpty)) {
      costMissing = true;
    }
    final document = line.document;
    if (document != null && document.isSales) _bills.add(document.id);
  }
}

/// One bar: an hour, a day, a week or a month.
class ReportPoint {
  ReportPoint(this.start, this.label, this.name);

  final DateTime start;

  /// Under the bar, and the same in full.
  final String label;
  final String name;
  double sold = 0;
  double profit = 0;
  int bills = 0;

  /// Went out without a bill, at the selling price.
  double withoutBill = 0;
}

/// Something worth knowing, in one sentence.
class ReportNote {
  const ReportNote(this.kind, this.text, {this.productId = ''});

  final ReportNoteKind kind;
  final String text;
  final String productId;
}

enum ReportNoteKind { up, down, best, clock, loss, credit, damage, missing }

/// Everything the reports say about a stretch of days, worked out once.
///
/// Each page used to do its own sums: stock taken out times today's price here,
/// bills there. For the same three months one said the shop had earned 16,999
/// and another 4,522. There is one answer now, and it comes from the bills.
class ShopReport {
  ShopReport._({
    required this.range,
    required this.sold,
    required this.returned,
    required this.bills,
    required this.discount,
    required this.tax,
    required this.taxByRate,
    required this.revenue,
    required this.cost,
    required this.damageLoss,
    required this.damagePieces,
    required this.letGo,
    required this.expenses,
    required this.salesWithoutCost,
    required this.oldLines,
    required this.withoutBill,
    required this.onCredit,
    required this.received,
    required this.givenBack,
    required this.products,
    required this.kinds,
    required this.brands,
    required this.customers,
    required this.helpers,
    required this.byBill,
    required this.points,
    required this.hours,
    required this.weekdays,
    required this.isEmpty,
  });

  factory ShopReport.of({
    required ReportRange range,
    required Iterable<InvoiceModel> invoices,
    Iterable<StockTransactionModel> transactions = const [],
    Iterable<ProductModel> products = const [],
    List<ExpenseModel> expenses = const [],
    Iterable<ReceiptModel> slips = const [],
    bool costsIncludeTax = false,
  }) {
    final productsById = {for (final p in products) p.id: p};
    final sales = <InvoiceModel>[];
    final notes = <InvoiceModel>[];
    final billsById = <String, InvoiceModel>{};
    final billNumbers = <String>{};
    final received = <String, double>{};
    final givenBack = <String, double>{};
    var sold = 0.0, returned = 0.0, discount = 0.0, tax = 0.0, onCredit = 0.0;

    for (final i in invoices) {
      if (i.isSales) {
        billsById[i.id] = i;
        final number = i.invoiceNumber.trim().toLowerCase();
        if (number.isNotEmpty) billNumbers.add(number);
      }
      if (i.isDraft || i.isCancelled) continue;
      if (!i.isSales && !i.isCreditNote) continue;
      if (!range.contains(i.invoiceDate)) continue;
      if (i.isSales) {
        sales.add(i);
        sold += i.grandTotal;
        discount += i.totalDiscount;
        tax += i.totalTax;
        onCredit += i.outstanding;
      } else {
        notes.add(i);
        returned += i.grandTotal;
        tax -= i.totalTax;
      }
    }

    // Money counts on the day it changed hands, not the day of the bill: old
    // credit paid today is today's money.
    for (final m in shopMoney(
      bills: invoices,
      slips: slips,
      when: range.contains,
    )) {
      if (m.what == MoneyFor.supplier) continue;
      final into = m.amount > 0 ? received : givenBack;
      into[m.way] = (into[m.way] ?? 0) + m.amount.abs();
    }
    var letGo = 0.0;
    for (final slip in slips) {
      if (!slip.stands || !range.contains(slip.date)) continue;
      // What a supplier lets go is less to pay for the shop.
      letGo += slip.side == KhataSide.customer ? slip.letGo : -slip.letGo;
    }

    final stockOuts = <StockTransactionModel>[];
    final history = transactions.toList();
    final onABill = countedWithTheirBill(history, invoices);
    var damageLoss = 0.0;
    var damaged = 0.0;
    for (final t in history) {
      if (!range.contains(t.date)) continue;
      if (t.type == TransactionType.stockOut) {
        if (!mayBeASale(t)) continue;
        final left = t.quantity - (onABill[t] ?? 0);
        if (left > 0) {
          stockOuts.add(left == t.quantity ? t : t.copyWith(quantity: left));
        }
      } else if (t.type == TransactionType.damage) {
        damaged += fairCount(
          productsById[t.productId]?.baseUnit ?? '',
          t.quantity,
        );
        damageLoss +=
            t.quantity *
            (t.unitCostAtSale ?? productsById[t.productId]?.costPrice ?? 0);
      }
    }

    final rows = <String, Map<String, ReportRow>>{};
    ReportRow row(String list, String id, String name) =>
        (rows[list] ??= {}).putIfAbsent(id, () => ReportRow(id, name));

    final first =
        range.from ??
        _earliest([
          for (final s in sales) s.invoiceDate,
          for (final t in stockOuts) t.date,
        ]) ??
        range.lastDay;
    final points = _pointsFor(first, range.to);
    ReportPoint? pointAt(DateTime at) {
      for (var i = points.length - 1; i >= 0; i--) {
        if (!at.isBefore(points[i].start)) return points[i];
      }
      return null;
    }

    final hours = List<double>.filled(24, 0);
    final weekdays = List<double>.filled(7, 0);
    void when(DateTime at, double amount) {
      weekdays[at.weekday - 1] += amount;
      // A bill typed in later carries a date and no time of day.
      if (at.hour + at.minute + at.second > 0) hours[at.hour] += amount;
    }

    for (final s in sales) {
      final p = pointAt(s.invoiceDate);
      p?.sold += s.grandTotal;
      p?.bills++;
      when(s.invoiceDate, s.grandTotal);
    }
    for (final n in notes) {
      pointAt(n.invoiceDate)?.sold -= n.grandTotal;
    }

    var withoutBill = 0.0;
    final linked = <String>{};
    for (final t in stockOuts) {
      final number = invoiceNumberFromStockReason(t.reason);
      if (number != null) linked.add(number.trim().toLowerCase());
    }

    final summary = computeProfitLossSummary(
      invoicesInRange: sales,
      creditNotesInRange: notes,
      stockOutsInRange: stockOuts,
      knownSalesInvoiceNumbers: billNumbers,
      productsById: productsById,
      salesInvoicesById: billsById,
      costsIncludeTax: costsIncludeTax,
      onLine: (line) {
        final product = productsById[line.productId];
        final document = line.document;
        final name = product?.name ?? line.productName;
        final unit = product?.baseUnit ?? '';
        final fair = fairCount(unit, line.quantity);
        row('products', line.productId.isEmpty ? name : line.productId, name)
          ..unit = unit
          .._add(line, fair);
        final kind = product?.kindLabel ?? 'No category';
        row('kinds', kind, kind)._add(line, fair);
        final brand = (product?.company ?? '').trim();
        // "Tata", "TATA" and "tata" are one maker.
        row(
          'brands',
          brand.toLowerCase(),
          brand.isEmpty ? 'No company' : brand,
        )._add(line, fair);
        pointAt(line.date)?.profit += line.profit;
        if (document == null) {
          withoutBill += line.paid;
          pointAt(line.date)?.withoutBill += line.paid;
          return;
        }
        final bill = document.isSales
            ? document
            : billsById[document.creditedInvoiceId] ?? document;
        final known = bill.customerId.isNotEmpty;
        row(
          'customers',
          bill.customerId,
          known ? bill.customerName : walkInName,
        )._add(line, fair);
        final helper = bill.createdByName.trim();
        row(
          'helpers',
          bill.createdBy,
          helper.isEmpty ? 'Not known' : helper,
        )._add(line, fair);
        if (document.isSales) {
          row('bills', document.id, document.invoiceNumber)._add(line, fair);
        }
      },
    );

    // Bills come to what was paid for them, rounding off included.
    for (final s in sales) {
      final r = rows['bills']?[s.id];
      if (r != null) r.sold = s.grandTotal;
    }

    List<ReportRow> sorted(String list) =>
        [...?rows[list]?.values]..sort((a, b) {
          final by = b.sold.compareTo(a.sold);
          return by != 0 ? by : a.name.compareTo(b.name);
        });

    return ShopReport._(
      range: range,
      sold: sold - returned,
      returned: returned,
      bills: sales.length,
      discount: discount,
      tax: tax,
      taxByRate: _taxByRate([...sales, ...notes]),
      revenue: summary.revenue,
      cost: summary.cost,
      damageLoss: damageLoss,
      damagePieces: roundCount(damaged),
      letGo: letGo,
      expenses: ExpenseSummaryService.summarise(
        expenses,
        from: range.from,
        to: range.to,
      ),
      salesWithoutCost: summary.salesWithoutCost,
      oldLines: summary.excludedLegacyLines,
      withoutBill: withoutBill,
      onCredit: onCredit,
      received: received,
      givenBack: givenBack,
      products: sorted('products'),
      kinds: sorted('kinds'),
      brands: sorted('brands'),
      customers: sorted('customers'),
      helpers: sorted('helpers'),
      byBill: sorted('bills'),
      points: points,
      hours: hours,
      weekdays: weekdays,
      isEmpty: !summary.hasActivity,
    );
  }

  final ReportRange range;

  /// What customers paid or owe for these days, tax included, less returns.
  final double sold;
  final double returned;
  final int bills;
  final double discount;
  final double tax;

  /// Tax charged at each rate, less what credit notes took back.
  final Map<double, double> taxByRate;

  /// Sales without tax. With [cost] and [grossProfit] it also counts goods that
  /// went out without a bill.
  final double revenue;
  final double cost;
  final double damageLoss;
  final int damagePieces;

  /// What the shop let go: "leave it, the last 50". The bills were sold for
  /// their full price, so it is lost on the day it was let go. Below 0 when
  /// suppliers let go more.
  final double letGo;
  final ExpenseSummary expenses;

  /// How much of [revenue] has no buying price saved.
  final double salesWithoutCost;

  /// Lines of old bills that never recorded what the goods cost.
  final int oldLines;

  /// Goods taken out of stock with no bill, at the selling price.
  final double withoutBill;

  /// How much of these bills is still to be paid.
  final double onCredit;

  /// Money that came in, by how it was paid, whichever day the bill was from.
  final Map<String, double> received;
  final Map<String, double> givenBack;

  final List<ReportRow> products;
  final List<ReportRow> kinds;
  final List<ReportRow> brands;
  final List<ReportRow> customers;
  final List<ReportRow> helpers;
  final List<ReportRow> byBill;
  final List<ReportPoint> points;

  /// Sales by hour of the day, and by day of the week from Monday.
  final List<double> hours;
  final List<double> weekdays;

  /// Nothing went out at all.
  final bool isEmpty;

  /// A shop that makes no bills and only takes stock out. Its sale is then what
  /// went out, at the selling price.
  bool get countsStock => bills == 0 && returned == 0 && withoutBill > 0;
  double get total => countsStock ? withoutBill : sold;
  double totalOf(ReportPoint p) => countsStock ? p.withoutBill : p.sold;

  double get grossProfit => revenue - cost;
  double get netProfit => grossProfit - damageLoss - letGo - expenses.netCost;
  double get averageBill => bills == 0 ? 0 : sold / bills;
  double get margin => revenue <= 0 ? 0 : grossProfit / revenue * 100;
  double get receivedTotal => received.values.fold(0, (a, b) => a + b);
  double get givenBackTotal => givenBack.values.fold(0, (a, b) => a + b);

  /// [received], less what was given back the same way: the parts of the one
  /// figure the pages call "Money received".
  Map<String, double> get moneyIn => {
    for (final method in {...received.keys, ...givenBack.keys})
      if ((received[method] ?? 0) - (givenBack[method] ?? 0) case final v
          when v.abs() > 0.005)
        method: v,
  };

  /// Profit is only as good as the buying prices.
  bool get profitIsRough => salesWithoutCost > 0.5 || oldLines > 0;

  /// The three hours in a row that sold the most, or null without enough bills
  /// to say.
  int? get busiestFrom {
    final total = hours.fold(0.0, (a, b) => a + b);
    if (bills < 15 || total <= 0) return null;
    var best = 0;
    var most = 0.0;
    for (var h = 0; h <= 21; h++) {
      final sum = hours[h] + hours[h + 1] + hours[h + 2];
      if (sum > most) {
        most = sum;
        best = h;
      }
    }
    return best;
  }

  /// What this is up or down on [before], in percent. Null when there is
  /// nothing to hold it against: any sale is "100% more" than none.
  double? changeFrom(ShopReport? before) => before == null || before.total <= 0
      ? null
      : (total - before.total) / before.total * 100;

  /// The few things worth knowing, most useful first.
  List<ReportNote> notes({
    required ShopReport? before,
    required String Function(num) money,
  }) {
    if (isEmpty) return const [];
    final out = <ReportNote>[];
    final change = changeFrom(before);
    if (change != null && change.abs() >= 1) {
      final by = money((total - before!.total).abs().round());
      out.add(
        ReportNote(
          change > 0 ? ReportNoteKind.up : ReportNoteKind.down,
          'You sold $by ${change > 0 ? 'more' : 'less'} ${range.beforeLabel}.',
        ),
      );
    }

    final losing = [
      for (final p in products)
        if (!p.costMissing && p.count > 0 && p.profit < -0.5) p,
    ]..sort((a, b) => a.profit.compareTo(b.profit));
    if (losing.isNotEmpty) {
      final worst = losing.first;
      out.add(
        ReportNote(
          ReportNoteKind.loss,
          losing.length == 1
              ? '${worst.name} sold for less than it cost. You lost '
                    '${money(-worst.profit.round())} on it.'
              : '${losing.length} items sold for less than they cost. The most '
                    'was ${money(-worst.profit.round())} on ${worst.name}.',
          productId: worst.id,
        ),
      );
    }

    if (before != null && before.products.isNotEmpty) {
      final was = {for (final p in before.products) p.id: p};
      final now = {for (final p in products) p.id: p};
      ReportRow? riser;
      ReportRow? faller;
      var most = 0.0, least = 0.0;
      // Items that did not sell at all now are only in the list before.
      for (final id in {...now.keys, ...was.keys}) {
        final change = (now[id]?.pieces ?? 0) - (was[id]?.pieces ?? 0);
        if (change > most) (riser, most) = (now[id], change);
        if (change < least) (faller, least) = (now[id] ?? was[id], change);
      }
      if (riser != null && most >= 5) {
        out.add(
          ReportNote(
            ReportNoteKind.up,
            '${riser.name} is going faster: ${riser.amount} sold, '
            '${was[riser.id]?.amount ?? 'none'} before.',
            productId: riser.id,
          ),
        );
      }
      if (faller != null && least <= -5) {
        final left = now[faller.id];
        out.add(
          ReportNote(
            ReportNoteKind.down,
            '${faller.name} is going slower: '
            '${left == null || left.count <= 0 ? 'none' : left.amount} '
            'sold, ${was[faller.id]!.amount} before.',
            productId: faller.id,
          ),
        );
      }
    }

    final days = [
      for (final p in points)
        if (totalOf(p) > 0) p,
    ];
    if (!range.isOneDay && days.length >= 3) {
      final best = days.reduce((a, b) => totalOf(b) > totalOf(a) ? b : a);
      out.add(
        ReportNote(
          ReportNoteKind.best,
          '${best.name} was the best: ${money(totalOf(best).round())}.',
        ),
      );
    }
    if (busiestFrom case final from?) {
      out.add(
        ReportNote(
          ReportNoteKind.clock,
          'Most sales come between ${hourName(from)} and ${hourName(from + 3)}.',
        ),
      );
    }
    if (onCredit > 0.5) {
      out.add(
        ReportNote(
          ReportNoteKind.credit,
          '${money(onCredit.round())} from these bills is still to be paid.',
        ),
      );
    }
    if (damageLoss > 0.5) {
      out.add(
        ReportNote(
          ReportNoteKind.damage,
          '${money(damageLoss.round())} of stock was damaged or spoiled.',
        ),
      );
    }
    return out;
  }

  /// `8 am`, `12 noon`, `6 pm`.
  static String hourName(int hour) => switch (hour % 24) {
    0 => '12 at night',
    12 => '12 noon',
    final h => '${h > 12 ? h - 12 : h} ${h >= 12 ? 'pm' : 'am'}',
  };

  /// A line knows nothing of a discount on the whole bill, while the bill's tax
  /// was scaled down by it. The bill's own total settles how much each line
  /// bears, so these always add up to what the bills say.
  static Map<double, double> _taxByRate(List<InvoiceModel> documents) {
    final out = <double, double>{};
    for (final d in documents) {
      double raw(InvoiceItem i) =>
          d.beforeTax(i, i.lineTaxable) * i.taxRate / 100;
      final all = d.items.fold(0.0, (sum, i) => sum + raw(i));
      if (all <= 0) continue;
      final share = d.totalTax / all * (d.isCreditNote ? -1 : 1);
      for (final i in d.items) {
        if (i.taxRate <= 0) continue;
        out[i.taxRate] = (out[i.taxRate] ?? 0) + raw(i) * share;
      }
    }
    out.removeWhere((_, v) => v.abs() < 0.005);
    return out;
  }

  static DateTime? _earliest(List<DateTime> dates) =>
      dates.isEmpty ? null : dates.reduce((a, b) => a.isBefore(b) ? a : b);

  /// Hours for one day, days for up to a month, weeks for up to four months,
  /// and months for longer: always few enough to tell apart on a phone.
  static List<ReportPoint> _pointsFor(DateTime from, DateTime to) {
    final first = DateTime(from.year, from.month, from.day);
    final days = ReportRange.daysBetween(first, to);
    if (days <= 1) {
      return [
        for (var h = 0; h < 24; h++)
          ReportPoint(
            DateTime(first.year, first.month, first.day, h),
            hourName(h).split(' ').first,
            '${hourName(h)} to ${hourName(h + 1)}',
          ),
      ];
    }
    final full = AppDates.of('EEEE, d MMM');
    final short = AppDates.of('d MMM');
    if (days <= 31) {
      return [
        for (var i = 0; i < days; i++)
          if (DateTime(first.year, first.month, first.day + i) case final d)
            ReportPoint(
              d,
              days <= 7
                  ? AppDates.of('EEE').format(d)
                  : AppDates.of('d').format(d),
              full.format(d),
            ),
      ];
    }
    if (days <= 124) {
      // Weeks end on the last day, so the newest bar is a full week.
      final weeks = (days / 7).ceil();
      return [
        for (var i = weeks; i > 0; i--)
          if (DateTime(to.year, to.month, to.day - 7 * i) case final d)
            ReportPoint(
              i == weeks ? first : d,
              short.format(i == weeks ? first : d),
              '${short.format(i == weeks ? first : d)} to '
              '${short.format(DateTime(d.year, d.month, d.day + 6))}',
            ),
      ];
    }
    final months = math.max(
      1,
      (to.year - first.year) * 12 + to.month - first.month + 1,
    );
    return [
      for (var i = 0; i < months; i++)
        if (DateTime(first.year, first.month + i) case final d
            when d.isBefore(to))
          ReportPoint(
            d,
            AppDates.of('MMM').format(d),
            AppDates.of('MMMM yyyy').format(d),
          ),
    ];
  }
}
