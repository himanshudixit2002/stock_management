import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/screens/auth/register_screen.dart';
import 'package:stock_management/services/day_sales.dart';
import 'package:stock_management/services/profit_loss_summary.dart';

final _now = DateTime(2026, 12, 24, 18);

InvoiceModel _bill(
  String id, {
  double amount = 100,
  double? cost = 60,
  int daysAgo = 0,
  double paid = -1,
  InvoiceType type = InvoiceType.sales,
  InvoiceStatus status = InvoiceStatus.paid,
  String product = 'p',
}) {
  final at = _now.subtract(Duration(days: daysAgo));
  final settled = paid < 0 ? amount : paid;
  return InvoiceModel(
    id: id,
    invoiceNumber: id,
    invoiceType: type,
    customerId: '',
    customerName: '',
    status: status,
    items: [
      InvoiceItem(
        productId: product,
        productName: 'Thing',
        quantity: 1,
        unitPrice: amount,
        unitCostAtSale: cost,
      ),
    ],
    subtotal: amount,
    grandTotal: amount,
    amountPaid: settled,
    amountDue: amount - settled,
    invoiceDate: at,
    dueDate: at,
    createdAt: at,
    updatedAt: at,
  );
}

StockTransactionModel _move(
  TransactionType type,
  int quantity, {
  required int minutesAgo,
  String reason = '',
  String product = 'p',
  String place = 'Shop',
}) => StockTransactionModel(
  id: '$type$minutesAgo$reason',
  productId: product,
  type: type,
  quantity: quantity,
  location: place,
  reason: reason,
  userId: 'u',
  date: _now.subtract(Duration(minutes: minutesAgo)),
);

void main() {
  group('sold today', () {
    test('counts today, and keeps the other days apart', () {
      final day = DaySales.of([
        _bill('a', amount: 48, cost: 24),
        _bill('b', amount: 100, cost: 60),
        _bill('c', amount: 500, daysAgo: 1),
        _bill('d', amount: 70, daysAgo: 6),
        _bill('e', amount: 9999, daysAgo: 7),
      ], now: _now);
      expect(day.sold, 148);
      expect(day.bills, 2);
      expect(day.yesterday, 500);
      expect(day.week, [70, 0, 0, 0, 0, 500, 148]);
      expect(day.profit, 64);
      expect(day.everSold, isTrue);
      expect(day.isBestOfWeek, isFalse);
    });

    test('drafts, cancelled bills and what was bought are not sales', () {
      final day = DaySales.of([
        _bill('draft', status: InvoiceStatus.draft),
        _bill('gone', status: InvoiceStatus.cancelled),
        _bill('bought', type: InvoiceType.purchase),
      ], now: _now);
      expect(day.sold, 0);
      expect(day.bills, 0);
      expect(day.everSold, isFalse);
    });

    test('money given back comes off, but is not a bill', () {
      final day = DaySales.of([
        _bill('a', amount: 100, cost: 60),
        _bill('back', amount: 30, cost: 18, type: InvoiceType.creditNote),
      ], now: _now);
      expect(day.sold, 70);
      expect(day.bills, 1);
      expect(day.profit, closeTo(28, 0.01));
    });

    test('says how much is still to be paid', () {
      final day = DaySales.of([
        _bill('a', amount: 100, paid: 40, status: InvoiceStatus.partiallyPaid),
      ], now: _now);
      expect(day.onCredit, 60);
    });

    test('knows when buying prices are missing', () {
      final day = DaySales.of([
        _bill('a', amount: 28, cost: 24),
        _bill('b', amount: 20, cost: 0),
      ], now: _now);
      expect(day.profit, 24);
      expect(day.salesWithoutCost, 20);
    });

    test('a best day needs another day to beat', () {
      expect(DaySales.of([_bill('a')], now: _now).isBestOfWeek, isFalse);
      expect(
        DaySales.of([
          _bill('a', amount: 200),
          _bill('b', daysAgo: 3),
        ], now: _now).isBestOfWeek,
        isTrue,
      );
    });
  });

  group('changes that were taken back', () {
    test('leave no trace in what reports add up', () {
      final kept = _move(TransactionType.stockOut, 5, minutesAgo: 40);
      final rows = [
        // Took out 3 by mistake, and undid it.
        _move(TransactionType.stockIn, 3, minutesAgo: 1, reason: 'Undo'),
        _move(TransactionType.stockOut, 3, minutesAgo: 2),
        // Added 11 by mistake, and undid it.
        _move(TransactionType.stockOut, 11, minutesAgo: 10, reason: 'Undo'),
        _move(TransactionType.stockIn, 11, minutesAgo: 11),
        kept,
      ];
      expect(StockTransactionModel.withoutUndone(rows), [kept]);
    });

    test('only the matching one goes', () {
      final rows = [
        _move(TransactionType.stockIn, 3, minutesAgo: 1, reason: 'Undo'),
        _move(TransactionType.stockOut, 3, minutesAgo: 2, product: 'other'),
        _move(TransactionType.stockOut, 3, minutesAgo: 3, place: 'Godown'),
        _move(TransactionType.stockOut, 4, minutesAgo: 4),
        _move(TransactionType.stockOut, 3, minutesAgo: 5),
        _move(TransactionType.stockOut, 3, minutesAgo: 6),
      ];
      final left = StockTransactionModel.withoutUndone(rows);
      expect(left, hasLength(4));
      expect(left.last.date, rows.last.date, reason: 'one of the two stays');
    });

    test('the words of the Stock In screen count too', () {
      final rows = [
        _move(
          TransactionType.stockOut,
          7,
          minutesAgo: 1,
          reason: 'Undo stock-in',
        ),
        _move(TransactionType.stockIn, 7, minutesAgo: 2),
      ];
      expect(StockTransactionModel.withoutUndone(rows), isEmpty);
    });

    test('nothing undone, nothing copied', () {
      final rows = [_move(TransactionType.stockOut, 3, minutesAgo: 5)];
      expect(
        identical(StockTransactionModel.withoutUndone(rows), rows),
        isTrue,
      );
    });
  });

  test('a product with no category has a name for it in the profit report', () {
    final summary = computeProfitLossSummary(
      invoicesInRange: [_bill('a')],
      creditNotesInRange: const [],
      stockOutsInRange: const [],
      knownSalesInvoiceNumbers: const {},
      productsById: {
        'p': ProductModel(
          id: 'p',
          name: 'Thing',
          categoryId: '',
          quantity: 1,
          createdAt: _now,
          updatedAt: _now,
        ),
      },
    );
    expect(summary.byCategory.keys, ['No category']);
  });

  test('a long password is a good one, also without capitals', () {
    expect(passwordStrength('12345'), 0);
    expect(passwordStrength('123456'), 1);
    expect(passwordStrength('aaaaaaaaaaaaaa'), 1);
    expect(passwordStrength('shop1234'), 2);
    expect(passwordStrength('gupta-kirana-2026'), 3);
  });
}
