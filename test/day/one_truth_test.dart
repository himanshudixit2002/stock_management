import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/app_notification_model.dart';
import 'package:stock_management/models/budget_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/services/budget_variance_service.dart';
import 'package:stock_management/services/day_book_service.dart';
import 'package:stock_management/services/day_sales.dart';
import 'package:stock_management/services/dead_stock_service.dart';
import 'package:stock_management/services/register_tally_service.dart';
import 'package:stock_management/services/report_files.dart';
import 'package:stock_management/services/shop_report.dart';
import 'package:stock_management/services/tax_summary_service.dart';
import 'package:stock_management/utils/goods_count.dart';
import 'package:stock_management/utils/report_message.dart';
import 'package:stock_management/utils/report_range.dart';
import 'package:stock_management/utils/shop_bills.dart';

/// The numbers of a day that used to say different things on different pages.
final _now = DateTime(2026, 12, 25, 21);
DateTime _ago(int days, [int hour = 11]) =>
    DateTime(_now.year, _now.month, _now.day - days, hour);

ProductModel _item(
  String id, {
  int left = 10,
  double cost = 8,
  double price = 10,
  String unit = 'pcs',
  int age = 200,
}) => ProductModel(
  id: id,
  name: id,
  categoryId: 'c',
  categoryName: 'Kirana',
  quantity: left,
  costPrice: cost,
  sellingPrice: price,
  baseUnit: unit,
  createdAt: _ago(age),
  updatedAt: _now,
);

InvoiceModel _bill(
  String id, {
  int ago = 0,
  double amount = 100,
  double? paid,
  String way = 'cash',
  String product = 'soap',
  int count = 1,
  double cost = 0,
  InvoiceType type = InvoiceType.sales,
}) {
  final at = _ago(ago);
  final got = paid ?? amount;
  return InvoiceModel(
    id: id,
    invoiceNumber: id,
    invoiceType: type,
    customerId: '',
    status: got >= amount ? InvoiceStatus.paid : InvoiceStatus.sent,
    items: [
      InvoiceItem(
        productId: product,
        productName: product,
        quantity: count,
        unitPrice: amount / count,
        unitCostAtSale: cost,
      ),
    ],
    subtotal: amount,
    grandTotal: amount,
    amountPaid: got,
    amountDue: amount - got,
    payments: [
      if (got > 0) PaymentRecord(id: 'p', amount: got, date: at, method: way),
    ],
    invoiceDate: at,
    dueDate: at,
    createdAt: at,
    updatedAt: at,
  );
}

StockTransactionModel _move(
  String id,
  int ago, {
  String product = 'soap',
  TransactionType type = TransactionType.stockOut,
  int count = 1,
  String reason = '',
}) => StockTransactionModel(
  id: id,
  productId: product,
  productName: product,
  type: type,
  quantity: count,
  reason: reason,
  userId: 'u',
  date: _ago(ago),
  unitCostAtSale: 8,
);

ShopReport _report(
  List<InvoiceModel> bills, {
  ReportPreset days = ReportPreset.today,
  List<StockTransactionModel> moves = const [],
  List<ProductModel> products = const [],
}) => ShopReport.of(
  range: ReportRange.of(days, now: _now),
  invoices: bills,
  transactions: moves,
  products: products,
);

void main() {
  group('Stock not selling', () {
    DeadStockReport judge({
      List<InvoiceModel> bills = const [],
      List<StockTransactionModel> moves = const [],
      DateTime? knownFrom,
    }) => DeadStockService.analyse(
      products: [_item('soap')],
      transactions: moves,
      bills: bills,
      knownFrom: knownFrom,
      asOf: _now,
    );
    // The newest 2,000 changes are eight days in a busy shop.
    final known = _ago(8);
    final others = [_move('m', 1, product: 'tea')];

    test('a bill of ten days ago is a sale, also when its stock change is not '
        'loaded any more', () {
      final report = judge(
        bills: [_bill('1', ago: 10)],
        moves: others,
        knownFrom: known,
      );
      final entry = report.entries.single;
      expect(entry.band, MovementBand.fresh);
      expect(entry.daysSinceLastSale, 10);
      expect(report.deadValue, 0);
    });

    test('without bills, nobody can say what was before, and it is not in the '
        'sum', () {
      final report = judge(moves: others, knownFrom: known);
      expect(report.entries.single.band, MovementBand.notKnown);
      expect(report.knownFrom, known);
      expect(report.deadValue + report.staleValue, 0);
      expect(report.countOf(MovementBand.neverSold), 0);
    });

    test('not sold in all the days that are known is long enough, when those '
        'are many', () {
      expect(
        judge(moves: others, knownFrom: _ago(70)).entries.single.band,
        MovementBand.stale,
      );
      expect(
        judge(moves: others, knownFrom: _ago(130)).entries.single.band,
        MovementBand.dead,
      );
    });

    test('a shop that makes bills knows what it never sold', () {
      final report = judge(
        bills: [_bill('1', ago: 90, product: 'tea')],
        moves: others,
        knownFrom: known,
      );
      expect(report.entries.single.band, MovementBand.neverSold);
      expect(report.knownFrom, isNull);
      expect(report.deadValue, 80);
    });

    test('a draft and a cancelled bill sold nothing', () {
      final report = judge(
        bills: [
          _bill('1', ago: 3).copyWith(status: InvoiceStatus.draft),
          _bill('2', ago: 3).copyWith(status: InvoiceStatus.cancelled),
          _bill('3', ago: 3, type: InvoiceType.purchase),
        ],
        moves: others,
      );
      expect(report.entries.single.band, MovementBand.neverSold);
    });
  });

  group('a month in a busy shop', () {
    test('damage from before the newest changes is taken off too', () {
      final newest = [_move('new', 1, type: TransactionType.damage)];
      final all = StockProvider.joinPast(newest, const [], [
        ...newest,
        _move('old', 20, type: TransactionType.damage, count: 3),
      ]);
      expect(all.map((t) => t.id), ['new', 'old']);
      final report = _report(const [], days: ReportPreset.last30, moves: all);
      expect(report.damageLoss, 32);
      expect(report.damagePieces, 4);
    });

    test('older changes are joined once, and undone ones not at all', () {
      final newest = [_move('a', 1), _move('b', 2)];
      final all = StockProvider.joinPast(newest, [
        _move('b', 2),
        _move('undo', 9, type: TransactionType.stockIn, reason: 'Undo'),
        _move('wrong', 9),
        _move('c', 10, count: 4),
      ], const []);
      expect(all.map((t) => t.id), ['a', 'b', 'c']);
    });
  });

  group('what may be seen', () {
    final report = _report([_bill('1', cost: 60)]);
    List<String> names({bool costs = true, bool expenses = true}) => [
      for (final (name, _, strong: _) in ReportFiles.summary(
        report,
        costs: costs,
        expenses: expenses,
      ))
        name,
    ];

    test('a file for a helper stops at the sale', () {
      expect(names(costs: false), [
        'Sold, tax included',
        'Tax inside',
        'Sales without tax',
      ]);
      final file = String.fromCharCodes(
        ReportFiles.excel(report, shop: 'S', costs: false).bytes,
      );
      expect(file, isNot(contains('Earned')));
    });

    test('without the expenses nothing is "kept in the end"', () {
      expect(names(expenses: false).last, 'Earned on goods');
      expect(names().last, 'Kept in the end');
    });
  });

  group('made without internet', () {
    WaitingSale waiting(InvoiceModel bill) =>
        WaitingSale(id: bill.id, invoice: bill, reference: 'OFF', error: '');

    test('a waiting bill is sold, and counted once while it arrives', () {
      final sent = [_bill('a', amount: 200)];
      final wait = [waiting(_bill('b', amount: 50)), waiting(_bill('a'))];
      final all = withWaiting(sent, wait);
      expect(all.map((b) => b.id), ['b', 'a']);
      expect(DaySales.of(all, now: _now).sold, 250);
      expect(DaySales.of(all, now: _now).bills, 2);
      expect(identical(withWaiting(sent, wait), all), isTrue);
      expect(identical(withWaiting(sent, const []), sent), isTrue);
    });
  });

  group('kilos and pieces', () {
    test('are told in words a shop uses', () {
      expect(goodsCount('g', 12500), '12.5 kg');
      expect(goodsCount('g', 1000), '1 kg');
      expect(goodsCount('g', 250), '250 g');
      expect(goodsCount('g', 1250), '1.25 kg');
      expect(goodsCount('ml', 2500), '2.5 litre');
      expect(goodsCount('pcs', 63), '63');
      expect(goodsCount('pcs', 1, pieces: true), '1 piece');
      expect(goodsCount('', 5, pieces: true), '5 pieces');
      expect(goodsCount('box', 4), '4 box');
      expect(fairCount('GM', 500), 0.5);
      expect(fairCount('kg', 3), 3);
      expect(roundCount(0.25), 1);
      expect(roundCount(0), 0);
    });

    final products = [_item('sugar', unit: 'g'), _item('soap')];
    final bills = [
      _bill('1', product: 'sugar', count: 12500, amount: 560),
      _bill('2', count: 40, amount: 400),
    ];

    test('a sack of sugar is not the best seller', () {
      final text = reportMessage(
        _report(bills, products: products),
        shop: '',
        symbol: '₹',
        received: const [],
      );
      expect(text, contains('1. soap (40)\n2. sugar (12.5 kg)'));
    });

    test('and does not make a kind of goods look like thousands of pieces', () {
      final kind = _report(bills, products: products).kinds.single;
      expect(kind.pieces, 52.5);
      expect(kind.amount, '53');
    });
  });

  group('money given back', () {
    final back = _bill(
      'cn',
      amount: 30,
      type: InvoiceType.creditNote,
      way: 'upi',
    );

    test('is off the message as it is off the page', () {
      final report = _report([
        _bill('1', amount: 200, way: 'upi'),
        _bill('2', amount: 100),
        back,
      ]);
      expect(report.moneyIn, {'upi': 170, 'cash': 100});
      expect(
        report.moneyIn.values.reduce((a, b) => a + b),
        report.receivedTotal - report.givenBackTotal,
      );
    });

    test('is off what a budget calls sales', () {
      final month = DateTime(2026, 12);
      expect(
        BudgetVarianceService.analyse(
          budget: BudgetModel(
            id: 'b',
            name: 'b',
            period: BudgetPeriod.month,
            periodStart: month,
            lines: const [
              BudgetLine(type: BudgetLineType.revenue, amount: 1000),
            ],
            createdAt: month,
            updatedAt: month,
          ),
          invoices: [_bill('1', amount: 200), back],
          purchaseOrders: const [],
          expenses: const [],
        ).revenueActual,
        170,
      );
    });

    test('is no bill of the shift', () {
      final tally = RegisterTallyService.tally(
        session: RegisterSessionModel(
          id: 's',
          registerName: 'Main',
          openedAt: _ago(0, 9),
        ),
        invoices: [
          _bill('1').copyWith(registerSessionId: 's'),
          back.copyWith(registerSessionId: 's'),
        ],
      );
      expect(tally.invoiceCount, 1);
    });
  });

  test('the Day book message says what it leaves out', () {
    final report = DayBookService.build(
      date: _now,
      invoices: [
        for (var i = 1; i <= 11; i++)
          _bill('PUR-$i', amount: 10, type: InvoiceType.purchase),
      ],
      expenses: const [],
    );
    final text = DayBookService.message(report, shop: 'Gupta', symbol: '₹');
    expect(text, contains('Money out: ₹110'));
    expect('  Supplier bill'.allMatches(text), hasLength(8));
    expect(text, contains('  and 3 more, ₹30'));
  });

  test('how an expense was paid is read the way people write it', () {
    for (final (words, account) in const [
      ('PhonePe', 'upi'),
      ('GPay', 'upi'),
      ('Google Pay', 'upi'),
      ('paytm', 'upi'),
      ('online', 'upi'),
      ('UPI', 'upi'),
      ('Bank Transfer', 'bank'),
      ('NEFT', 'bank'),
      ('credit card', 'card'),
      ('cheque', 'cheque'),
      ('Cash', 'cash'),
      ('', 'cash'),
      ('from the box', 'cash'),
    ]) {
      expect(DayBookService.normalizeAccount(words), account, reason: words);
    }
  });

  test('each counter has a lock of its own, in every script', () {
    String lock(String name) =>
        RegisterSessionModel.lockIdFor(RegisterSessionModel.keyFor(name));
    expect(lock('दुकान'), isNot(lock('गोदाम')));
    expect(lock('दुकान'), lock(' दुकान '));
    // As it was: a shift can be open under it.
    expect(lock('Counter 1'), 'lock_counter_1');
    expect(lock('Main'), 'lock_main');
    expect(lock(''), 'lock_main');
    expect(lock('A/B'), isNot(contains('/')));
    expect(lock('दुकान/1'), isNot(contains('/')));
  });

  test('three months are called by their names', () {
    expect(TaxPeriod.quarter(DateTime(2026, 12, 25)).label, 'Oct to Dec 2026');
    expect(TaxPeriod.quarter(DateTime(2027, 1, 2)).label, 'Jan to Mar 2027');
  });

  test('an alert is read by one person at a time', () {
    final alert = AppNotificationModel.fromMap({
      'title': 'Low',
      'readBy': ['helper'],
    }, 'n');
    expect(alert.seenBy('helper').isRead, isTrue);
    expect(alert.seenBy('owner').isRead, isFalse);
    // From before: read is read, for everybody.
    final old = AppNotificationModel.fromMap({'isRead': true}, 'o');
    expect(old.seenBy('owner').isRead, isTrue);
  });
}
