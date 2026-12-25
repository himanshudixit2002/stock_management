import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/utils/finished.dart';

void main() {
  final said = DateTime(2026, 12, 25, 11);

  ProductModel oil({int left = 8, DateTime? at}) => ProductModel(
    id: 'oil',
    name: 'Oil',
    categoryId: '',
    quantity: left,
    finishedAt: at,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  StockTransactionModel row(
    TransactionType type, {
    int minutes = 30,
    String of = 'oil',
  }) => StockTransactionModel(
    id: '$type$minutes',
    productId: of,
    type: type,
    quantity: 5,
    userId: 'u',
    date: said.add(Duration(minutes: minutes)),
  );

  test('nobody said so', () {
    expect(isSaidFinished(oil(), const []), isFalse);
  });

  test('it stands until goods come in or some are counted', () {
    for (final (what, history, left, still) in [
      ('nothing since', <StockTransactionModel>[], 8, true),
      ('goods came', [row(TransactionType.stockIn)], 13, false),
      (
        'goods came before',
        [row(TransactionType.stockIn, minutes: -30)],
        8,
        true,
      ),
      (
        'another thing came',
        [row(TransactionType.stockIn, of: 'tea')],
        8,
        true,
      ),
      ('one was sold', [row(TransactionType.stockOut)], 7, true),
      (
        'counted, and there were some',
        [row(TransactionType.adjustment)],
        3,
        false,
      ),
      (
        'counted, and there were none',
        [row(TransactionType.adjustment)],
        0,
        true,
      ),
      (
        'sold, after it came',
        [
          row(TransactionType.stockOut, minutes: 90),
          row(TransactionType.stockIn),
        ],
        2,
        false,
      ),
    ]) {
      expect(
        isSaidFinished(oil(left: left, at: said), history),
        still,
        reason: what,
      );
    }
  });

  test('the edit of a product keeps the mark, and a new one has none', () {
    final marked = oil(at: said).copyWith(finishedByName: 'Raju');
    expect(marked.toEditableMap().keys, isNot(contains('finishedAt')));
    expect(ProductModel.fromMap(marked.toMap(), 'oil').finishedAt, said);
    expect(ProductModel.fromMap(marked.toMap(), 'oil').finishedByName, 'Raju');
    expect(oil().toMap().keys, isNot(contains('finishedAt')));
    expect(marked.copyWith(name: 'Oil 2 L').finishedAt, said);
  });

  group('who said it, and when', () {
    final now = DateTime(2026, 12, 25, 19);
    String words(DateTime at, {String reader = 'asha', int left = 0}) =>
        saidFinishedWords(
          oil(at: at).copyWith(
            quantity: left,
            finishedBy: 'raju',
            finishedByName: 'Raju',
          ),
          userId: reader,
          now: now,
        );

    test('with the time of today, else the day', () {
      expect(
        words(DateTime(2026, 12, 25, 16, 10)),
        'Raju said at 4:10 PM that it is finished.',
      );
      expect(
        words(DateTime(2026, 12, 24, 23, 59)),
        'Raju said yesterday that it is finished.',
      );
      expect(
        words(DateTime(2026, 12, 2)),
        'Raju said on 2 Dec that it is finished.',
      );
    });

    test('to themselves "You", and with what the app counts', () {
      expect(
        words(DateTime(2026, 12, 25, 9, 5), reader: 'raju', left: 8),
        'You said at 9:05 AM that it is finished, but the app counts 8.',
      );
    });

    test('without a name there is still a sentence', () {
      expect(
        saidFinishedWords(oil(at: DateTime(2026, 12, 24)), now: now),
        startsWith('Somebody said yesterday that it is finished'),
      );
    });
  });
}
