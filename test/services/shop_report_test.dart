import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/expense_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/shop_report.dart';
import 'package:stock_management/utils/report_message.dart';
import 'package:stock_management/utils/report_range.dart';

final now = DateTime(2026, 12, 24, 20);

ProductModel item(
  String id, {
  double cost = 8.5,
  double price = 10,
  String kind = 'Snacks',
}) => ProductModel(
  id: id,
  name: 'Item $id',
  categoryId: kind,
  categoryName: kind,
  quantity: 10,
  costPrice: cost,
  sellingPrice: price,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

InvoiceItem line(
  String id,
  int quantity, {
  double price = 10,
  double? cost = 8.5,
  double tax = 0,
  double off = 0,
}) => InvoiceItem(
  productId: id,
  productName: 'Item $id',
  quantity: quantity,
  unitPrice: price,
  unitCostAtSale: cost,
  taxRate: tax,
  discountPercent: off,
);

InvoiceModel bill(
  String id,
  List<InvoiceItem> items, {
  DateTime? at,
  double tax = 0,
  double off = 0,
  double? paid,
  String method = 'cash',
  DateTime? paidOn,
  bool inclusive = true,
  InvoiceType type = InvoiceType.sales,
  InvoiceStatus status = InvoiceStatus.paid,
  String customer = '',
  String credits = '',
  String helper = 'Asha',
}) {
  final when = at ?? DateTime(2026, 12, 24, 10);
  final gross = items.fold(0.0, (a, i) => a + i.lineTaxable) - off;
  final total = inclusive ? gross : gross + tax;
  final got = paid ?? total;
  return InvoiceModel(
    id: id,
    invoiceNumber: 'INV-$id',
    invoiceType: type,
    customerId: customer,
    customerName: customer,
    status: status,
    items: items,
    subtotal: items.fold(0.0, (a, i) => a + i.lineSubtotal),
    totalDiscount: items.fold(0.0, (a, i) => a + i.lineDiscount) + off,
    invoiceDiscount: off,
    totalTax: tax,
    taxInclusive: inclusive,
    grandTotal: total,
    amountPaid: got,
    amountDue: total - got,
    payments: got <= 0
        ? const []
        : [
            PaymentRecord(
              id: 'p$id',
              amount: got,
              date: paidOn ?? when,
              method: method,
            ),
          ],
    linkedSalesOrderId: credits,
    createdBy: helper,
    createdByName: helper,
    invoiceDate: when,
    dueDate: when,
    createdAt: when,
    updatedAt: when,
  );
}

StockTransactionModel out(
  String id,
  int quantity, {
  String reason = '',
  TransactionType type = TransactionType.stockOut,
  double? cost = 8.5,
  DateTime? at,
}) => StockTransactionModel(
  id: 't$id$reason$quantity',
  productId: id,
  productName: 'Item $id',
  type: type,
  quantity: quantity,
  reason: reason,
  userId: 'u',
  unitCostAtSale: cost,
  date: at ?? DateTime(2026, 12, 24, 12),
);

ShopReport report(
  List<InvoiceModel> bills, {
  ReportRange? range,
  List<StockTransactionModel> stock = const [],
  List<ProductModel>? products,
  List<ExpenseModel> expenses = const [],
  bool gstInside = false,
}) => ShopReport.of(
  range: range ?? ReportRange.of(ReportPreset.last7, now: now),
  invoices: bills,
  transactions: stock,
  products: products ?? [item('a'), item('b', kind: 'Drinks')],
  expenses: expenses,
  costsIncludeTax: gstInside,
);

void main() {
  test('goods that went back, into a hamper or a repair were not sold', () {
    // Ten cups called off with the supplier stood here as a sale of 100.
    final r = report(
      [
        bill('0007', [line('a', 5)]),
      ],
      stock: [
        out('a', 5, reason: 'INV #INV-0007'),
        out('a', 10, reason: 'Cancelled PO #a1b2c3'),
        out('a', 4, reason: 'Assembly build — Gift hamper'),
        out('a', 1, reason: 'Service job SJ-12'),
        out('a', 2, reason: 'Used in the shop'),
        out('b', 3, reason: 'Sold'),
      ],
    );
    expect(r.withoutBill, 30);
    expect(r.sold, 50);
  });

  test('goods kept aside for a bill are not counted again as unbilled', () {
    final sale = bill('0007', [line('a', 5)]);
    final r = report(
      [sale],
      stock: [
        out('a', 3, reason: 'INV #INV-0007: kept-aside stock used'),
        out('a', 2, reason: 'INV #INV-0007'),
      ],
    );
    expect(r.sold, 50);
    expect(r.withoutBill, 0);

    // What really left without a bill still shows.
    final gift = report([sale], stock: [out('a', 1, reason: 'Gift')]);
    expect(gift.withoutBill, 10);
  });

  test('adds up to what was billed, however it is looked at', () {
    // Worked out here line by line, without any of the app's own sums.
    final r = Random(7);
    final bills = <InvoiceModel>[];
    var sold = 0.0, net = 0.0, cost = 0.0;
    for (var i = 0; i < 200; i++) {
      final off = r.nextInt(5) == 0 ? 5.0 : 0.0;
      final lines = [
        for (final id in ['a', 'b'])
          line(
            id,
            1 + r.nextInt(4),
            price: 10.0 + r.nextInt(90),
            cost: 5.0 + r.nextInt(20),
            tax: [0.0, 5.0, 18.0][r.nextInt(3)],
            off: r.nextInt(6) == 0 ? 10 : 0,
          ),
      ];
      var all = 0.0;
      for (final l in lines) {
        all += l.quantity * l.unitPrice * (1 - l.discountPercent / 100);
      }
      var tax = 0.0;
      for (final l in lines) {
        final part =
            l.quantity *
            l.unitPrice *
            (1 - l.discountPercent / 100) *
            (all - off) /
            all;
        tax += part - part / (1 + l.taxRate / 100);
        net += part / (1 + l.taxRate / 100);
        cost += l.quantity * l.unitCostAtSale!;
      }
      sold += all - off;
      bills.add(
        bill(
          '$i',
          lines,
          tax: tax,
          off: off,
          at: DateTime(2026, 12, 18 + r.nextInt(7), 8 + r.nextInt(12), 5),
          customer: r.nextBool() ? 'c${r.nextInt(3)}' : '',
          helper: r.nextBool() ? 'Asha' : 'Ravi',
        ),
      );
    }
    final x = report(bills);
    expect(x.sold, closeTo(sold, 0.01));
    expect(x.revenue, closeTo(net, 0.01));
    expect(x.grossProfit, closeTo(net - cost, 0.01));
    double sum(List<ReportRow> rows) => rows.fold(0, (a, b) => a + b.sold);
    double earned(List<ReportRow> rows) => rows.fold(0, (a, b) => a + b.profit);
    for (final side in [
      x.products,
      x.kinds,
      x.brands,
      x.customers,
      x.helpers,
      x.byBill,
    ]) {
      expect(sum(side), closeTo(sold, 0.01));
      expect(earned(side), closeTo(net - cost, 0.01));
    }
    expect(x.points.fold(0.0, (a, p) => a + p.sold), closeTo(sold, 0.01));
    expect(
      x.points.fold(0.0, (a, p) => a + p.profit),
      closeTo(net - cost, 0.01),
    );
    expect(x.hours.fold(0.0, (a, b) => a + b), closeTo(sold, 0.01));
    expect(x.weekdays.fold(0.0, (a, b) => a + b), closeTo(sold, 0.01));
    expect(x.taxByRate.values.fold(0.0, (a, b) => a + b), closeTo(x.tax, 0.01));
    expect(x.bills, 200);
    expect(x.customers.fold(0, (a, b) => a + b.bills), 200);
  });

  test('GST comes out of both prices once the shop has said it is in both', () {
    // The biscuit: bought at 8.50 and sold at 10, 18% inside both.
    final bills = [
      bill('1', [line('a', 100, tax: 18)], tax: 1000 - 1000 / 1.18),
    ];
    expect(report(bills).grossProfit, closeTo(1000 / 1.18 - 850, 0.01));
    expect(report(bills).grossProfit, lessThan(0));
    final right = report(bills, gstInside: true);
    expect(right.grossProfit, closeTo(150 / 1.18, 0.01));
    // It is no use to a bill that charged no tax: that GST does not come back.
    final plain = [
      bill('1', [line('a', 100)]),
    ];
    expect(report(plain, gstInside: true).grossProfit, 150);
  });

  test('goods that came back take back the sale, the cost and the money', () {
    final x = report([
      bill('1', [line('a', 3, tax: 18)], tax: 30 - 30 / 1.18),
      bill(
        '2',
        [line('a', 1, tax: 18)],
        tax: 10 - 10 / 1.18,
        type: InvoiceType.creditNote,
        credits: '1',
      ),
    ], gstInside: true);
    expect(x.sold, 20);
    expect(x.returned, 10);
    expect(x.bills, 1);
    expect(x.grossProfit, closeTo(2 * 1.5 / 1.18, 0.001));
    expect(x.receivedTotal - x.givenBackTotal, 20);
    expect(x.products.single.count, 2);
  });

  test('a return that does not write its tax uses that of the bill', () {
    final sale = bill('1', [line('a', 1, tax: 18)], tax: 10 - 10 / 1.18);
    final back = bill(
      '2',
      [line('a', 1)],
      inclusive: false,
      type: InvoiceType.creditNote,
      credits: '1',
    );
    final x = report([sale, back], gstInside: true);
    expect(x.sold, 0);
    expect(x.grossProfit, closeTo(0, 0.001));
    expect(x.products.single.sold, closeTo(0, 0.001));
  });

  test('drafts, cancelled bills and purchases are no sales', () {
    final x = report([
      bill('1', [line('a', 1)]),
      bill('2', [line('a', 9)], status: InvoiceStatus.draft),
      bill('3', [line('a', 9)], status: InvoiceStatus.cancelled),
      bill('4', [line('a', 9)], type: InvoiceType.purchase),
    ]);
    expect(x.sold, 10);
    expect(x.bills, 1);
    expect(x.receivedTotal, 10);
  });

  test('money counts on the day it is paid, not the day of the bill', () {
    final old = bill(
      '1',
      [line('a', 5)],
      at: DateTime(2026, 11, 2, 9),
      paidOn: DateTime(2026, 12, 24, 9),
      method: 'upi',
    );
    final x = report([
      old,
    ], range: ReportRange.of(ReportPreset.today, now: now));
    expect(x.sold, 0);
    expect(x.received, {'upi': 50});
  });

  test('stock that left with a bill is not counted twice', () {
    final bills = [
      bill('1', [line('a', 2)]),
    ];
    final x = report(
      bills,
      stock: [
        out('a', 2, reason: 'INV #INV-1'),
        out('b', 3, reason: 'Home'),
      ],
    );
    expect(x.sold, 20);
    expect(x.withoutBill, 30);
    expect(x.revenue, 50);
    expect(x.countsStock, isFalse);
  });

  test('a shop that makes no bills still sees what went out', () {
    final x = report(const [], stock: [out('a', 4)]);
    expect(x.countsStock, isTrue);
    expect(x.total, 40);
    expect(x.points.fold(0.0, (a, p) => a + x.totalOf(p)), 40);
    expect(x.grossProfit, 6);
  });

  test('damage and expenses come off, and only what is in the days', () {
    final day = DateTime(2026, 12, 23);
    ExpenseModel rent(double amount, DateTime at) => ExpenseModel(
      id: 'e$amount',
      category: ExpenseCategory.rent,
      amount: amount,
      expenseDate: at,
      createdAt: at,
      updatedAt: at,
    );
    final x = report(
      [
        bill('1', [line('a', 100)]),
      ],
      stock: [
        out('a', 2, type: TransactionType.damage),
        out('a', 50, type: TransactionType.damage, at: DateTime(2026, 11, 1)),
      ],
      expenses: [rent(40, day), rent(9000, DateTime(2026, 11, 1))],
    );
    expect(x.damageLoss, 17);
    expect(x.damagePieces, 2);
    expect(x.netProfit, 150 - 17 - 40);
  });

  test('a missing buying price is said, never taken for a big profit', () {
    final x = report([
      bill('1', [line('a', 1, cost: 0), line('b', 1, cost: null)]),
    ]);
    expect(x.salesWithoutCost, 10);
    expect(x.oldLines, 1);
    expect(x.profitIsRough, isTrue);
    expect(x.products.every((p) => p.costMissing), isTrue);
  });

  test('few enough bars for a phone, whatever the days', () {
    for (final p in ReportPreset.values) {
      if (p == ReportPreset.custom) continue;
      final range = ReportRange.of(p, now: now);
      final x = report([
        bill('1', [line('a', 1)], at: DateTime(2026, 5, 2, 9)),
        bill('2', [line('a', 1)]),
      ], range: range);
      expect(x.points.length, inInclusiveRange(1, 31), reason: p.name);
      for (final (i, point) in x.points.indexed) {
        if (i > 0) expect(point.start.isAfter(x.points[i - 1].start), isTrue);
      }
    }
  });

  group('good to know', () {
    String money(num v) => 'Rs$v';

    test('says nothing went up when there was nothing before', () {
      final range = ReportRange.of(ReportPreset.last7, now: now);
      final x = report([
        bill('1', [line('a', 1)]),
      ], range: range);
      final before = report(const [], range: range.before);
      expect(x.changeFrom(before), isNull);
      expect(
        x.notes(before: before, money: money).map((n) => n.kind),
        isNot(contains(ReportNoteKind.up)),
      );
    });

    test('names what is sold for less than it cost', () {
      final x = report([
        bill('1', [line('a', 10, price: 8), line('b', 10)]),
      ]);
      final loss = x
          .notes(before: null, money: money)
          .singleWhere((n) => n.kind == ReportNoteKind.loss);
      expect(
        loss.text,
        'Item a sold for less than it cost. You lost Rs5 on it.',
      );
      expect(loss.productId, 'a');
    });

    test('names an item that stopped selling altogether', () {
      final range = ReportRange.of(ReportPreset.last7, now: now);
      final all = [
        bill('1', [line('a', 12)], at: DateTime(2026, 12, 15, 9)),
        bill('2', [line('b', 1)]),
      ];
      final x = report(all, range: range);
      final before = report(all, range: range.before);
      expect(
        x.notes(before: before, money: money).map((n) => n.text),
        contains('Item a is going slower: none sold, 12 before.'),
      );
    });

    test('is silent about busy hours with only a few bills', () {
      final x = report([
        bill('1', [line('a', 1)]),
      ]);
      expect(x.busiestFrom, isNull);
    });
  });

  test('the message for WhatsApp keeps the profit out unless asked', () {
    final x = report([
      bill('1', [line('a', 3)]),
      bill('2', [line('b', 1)], paid: 0, status: InvoiceStatus.sent),
    ], range: ReportRange.of(ReportPreset.today, now: now));
    String text({bool profit = false}) => reportMessage(
      x,
      shop: 'Verma Kirana',
      symbol: '₹',
      received: const [MapEntry('Cash', 30)],
      withProfit: profit,
    );
    expect(
      text(),
      '*Verma Kirana*\n'
      'Today, Thu, 24 Dec\n\n'
      '*Sold: ₹40* (2 bills)\n'
      'Received: Cash ₹30\n'
      'On credit: ₹10\n\n'
      'Sold the most:\n'
      '1. Item a (3)\n'
      '2. Item b (1)',
    );
    expect(text(profit: true), contains('Earned: ₹6'));
  });
}
