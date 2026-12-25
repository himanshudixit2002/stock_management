import 'dart:math' as math;

import '../models/invoice_model.dart';
import '../models/pos_cart.dart' show roundMoney;
import '../models/return_model.dart';
import 'credit_note_builder.dart';
import 'invoice_totals.dart';

/// A line of a sold bill and how much of it can still come back.
class RefundableLine {
  const RefundableLine({
    required this.index,
    required this.item,
    required this.returned,
  });

  final int index;
  final InvoiceItem item;
  final int returned;

  int get left => math.max(0, item.quantity - returned);
}

/// What came back so far, read from the credit notes raised on [source].
///
/// Exact matches are settled first. Notes raised elsewhere in the app list a
/// product at its net price, so what remains is matched by product alone.
List<RefundableLine> refundableLines(
  InvoiceModel source,
  Iterable<InvoiceModel> creditNotes,
) {
  final returned = List.filled(source.items.length, 0);
  final loose = <String, int>{};

  int settle(int quantity, bool Function(InvoiceItem line) matches) {
    var left = quantity;
    for (final (index, line) in source.items.indexed) {
      if (left <= 0) break;
      if (!matches(line)) continue;
      final take = math.min(left, line.quantity - returned[index]);
      returned[index] += take;
      left -= take;
    }
    return left;
  }

  String keyOf(InvoiceItem item) =>
      item.productId.isEmpty ? '#${item.productName}' : item.productId;

  for (final note in creditNotes) {
    if (note.isCancelled) continue;
    for (final item in note.items) {
      final left = settle(
        item.quantity,
        (line) =>
            keyOf(line) == keyOf(item) &&
            line.location == item.location &&
            (line.unitPrice - item.unitPrice).abs() < 0.005 &&
            (line.discountPercent - item.discountPercent).abs() < 0.0001,
      );
      if (left > 0) loose[keyOf(item)] = (loose[keyOf(item)] ?? 0) + left;
    }
  }
  loose.forEach((key, quantity) => settle(quantity, (l) => keyOf(l) == key));

  return [
    for (final (index, item) in source.items.indexed)
      RefundableLine(index: index, item: item, returned: returned[index]),
  ];
}

/// The bill the goods of [asked] were sold with: one of its order, or else of this
/// customer. The newest that has all of it, or else the one that has the most. Null
/// when nobody can tell.
InvoiceModel? billOfReturn(ReturnModel asked, Iterable<InvoiceModel> all) {
  final notes = <String, List<InvoiceModel>>{};
  final bills = <InvoiceModel>[];
  for (final paper in all) {
    if (paper.isDraft || paper.isCancelled) continue;
    if (paper.isCreditNote) {
      (notes[paper.creditedInvoiceId] ??= []).add(paper);
    } else if (paper.isSales &&
        (asked.relatedOrderId.isNotEmpty
            ? paper.linkedSalesOrderId == asked.relatedOrderId
            : asked.customerId.isNotEmpty &&
                  paper.customerId == asked.customerId)) {
      bills.add(paper);
    }
  }
  bills.sort((a, b) => b.invoiceDate.compareTo(a.invoiceDate));
  final wanted = <String, int>{};
  for (final item in asked.items) {
    wanted[item.productId] = (wanted[item.productId] ?? 0) + item.quantity;
  }
  InvoiceModel? best;
  var most = 0;
  for (final bill in bills) {
    final still = <String, int>{};
    for (final line in refundableLines(bill, notes[bill.id] ?? const [])) {
      still[line.item.productId] =
          (still[line.item.productId] ?? 0) + line.left;
    }
    final has = wanted.entries.fold(
      0,
      (sum, want) => sum + math.min(want.value, still[want.key] ?? 0),
    );
    if (has > most) (best, most) = (bill, has);
  }
  return best;
}

/// The money side of taking goods back.
class RefundQuote {
  const RefundQuote({
    required this.items,
    this.indexes = const [],
    required this.subtotal,
    required this.totalDiscount,
    required this.invoiceDiscount,
    required this.totalTax,
    required this.total,
    required this.offBalance,
    this.letGoBack = 0,
    this.roundOff = 0,
  });

  final List<InvoiceItem> items;

  /// Which line of the bill each of [items] is.
  final List<int> indexes;
  final double subtotal;
  final double totalDiscount;
  final double invoiceDiscount;
  final double totalTax;

  /// Value of what came back, as charged.
  final double total;

  /// The part that only reduces what the customer owes.
  final double offBalance;

  /// What had been let go of the bill and is not any more. Nobody paid it, so
  /// nobody gets it back: of 1,000 with 50 let go, all of the goods bring 950.
  final double letGoBack;

  /// From the sums of [items] to [total], as on the bill.
  final double roundOff;

  /// The part to hand back.
  double get moneyBack => roundMoney(total - offBalance - letGoBack);
  bool get isEmpty => items.isEmpty || total <= 0;
}

/// Works out a refund for [quantities], keyed by line index.
///
/// Prices come from the bill, with its discounts and tax, so a customer gets
/// back what they paid and not today's price. Whatever is still owed on the
/// bill is settled first; only money really taken is handed back.
RefundQuote quoteRefund({
  required InvoiceModel source,
  required List<RefundableLine> lines,
  required Map<int, int> quantities,
}) {
  final chosen = <InvoiceItem>[];
  final indexes = <int>[];
  var everything = true;
  for (final line in lines) {
    final wanted = (quantities[line.index] ?? 0).clamp(0, line.left);
    if (wanted < line.left) everything = false;
    if (wanted <= 0) continue;
    chosen.add(line.item.copyWith(quantity: wanted, sentBefore: 0));
    indexes.add(line.index);
  }

  final beforeBillDiscount =
      source.subtotal - (source.totalDiscount - source.invoiceDiscount);
  final totals = calculateInvoiceTotals(
    lines: [
      for (final item in chosen)
        InvoiceTotalsLineInput(
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          lineDiscountPercent: item.discountPercent,
          lineTaxRate: item.taxRate,
        ),
    ],
    invoiceDiscountPercent: beforeBillDiscount > 0
        ? source.invoiceDiscount / beforeBillDiscount * 100
        : 0,
    taxEnabled: source.taxEnabled && source.totalTax > 0,
    taxInclusive: source.taxInclusive,
  );

  final remaining = worthLeftOn(source);
  // The last goods back take the exact remainder, so rounding on the bill
  // never leaves a few paise unreturned.
  final total = chosen.isEmpty
      ? 0.0
      : (everything ? remaining : math.min(totals.grandTotal, remaining));

  // A whole bill coming back repeats its own figures, so the two cancel in the
  // GST reports. The bill kept its discount rounded to the paisa, and working
  // the tax out again from that can land a paisa away from what it charged.
  final wholeBill =
      everything &&
      chosen.isNotEmpty &&
      source.creditedAmount - source.letGoAmount <= 0.005 &&
      lines.every((line) => line.returned == 0);

  // Money given back before, because a price was wrong, is off the worth of the
  // goods and took its GST along. Then the lines come back at what is left.
  if (!wholeBill && totals.grandTotal - total > 1) {
    return _asMoney(source, total, returned: chosen, indexes: indexes);
  }

  return RefundQuote(
    items: chosen,
    indexes: indexes,
    letGoBack: _letGoBack(source, total),
    roundOff: wholeBill
        ? source.roundOff
        : roundMoney(total - totals.grandTotal),
    subtotal: wholeBill ? source.subtotal : totals.subtotal,
    totalDiscount: wholeBill ? source.totalDiscount : totals.totalDiscount,
    invoiceDiscount: wholeBill
        ? source.invoiceDiscount
        : totals.invoiceDiscount,
    totalTax: wholeBill ? source.totalTax : totals.totalTax,
    total: total,
    offBalance: roundMoney(math.min(total, source.outstanding)),
  );
}

/// What of the bill [source] is still with the customer. Money that was let go was
/// never for goods.
double worthLeftOn(InvoiceModel source) => math.max(
  0,
  roundMoney(source.grandTotal - source.creditedAmount + source.letGoAmount),
);

/// [amount] off the bill [source] without any goods: the price was wrong. It takes
/// each rate of GST back by its own part.
RefundQuote quoteMoney({required InvoiceModel source, required double amount}) {
  final total = math.min(roundMoney(amount), worthLeftOn(source));
  return total <= 0
      ? const RefundQuote(
          items: [],
          subtotal: 0,
          totalDiscount: 0,
          invoiceDiscount: 0,
          totalTax: 0,
          total: 0,
          offBalance: 0,
        )
      : _asMoney(source, total);
}

RefundQuote _asMoney(
  InvoiceModel source,
  double total, {
  List<InvoiceItem>? returned,
  List<int> indexes = const [],
}) {
  final note = buildCreditNote(
    source: source,
    amount: total,
    returned: returned,
    number: '',
    reason: '',
    userId: '',
    userName: '',
    now: source.invoiceDate,
  );
  return RefundQuote(
    items: note.items,
    indexes: indexes,
    subtotal: note.subtotal,
    totalDiscount: note.totalDiscount,
    invoiceDiscount: note.invoiceDiscount,
    totalTax: note.totalTax,
    roundOff: note.roundOff,
    total: total,
    letGoBack: _letGoBack(source, total),
    offBalance: roundMoney(math.min(total, source.outstanding)),
  );
}

/// It stays let go as long as they keep goods for as much.
double _letGoBack(InvoiceModel source, double total) =>
    roundMoney(math.max(0, source.letGoAmount - (worthLeftOn(source) - total)));
