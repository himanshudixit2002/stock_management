import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/buy_day.dart';
import 'package:stock_management/services/buy_lists.dart';
import 'package:stock_management/services/demand.dart';
import 'package:stock_management/services/stock_plan.dart';

/// A Friday.
final _now = DateTime(2026, 12, 25, 9);
DateTime _day(int ago, [int hour = 11]) =>
    DateTime(_now.year, _now.month, _now.day - ago, hour);

void main() {
  group('the day they usually come', () {
    test('is known after three visits, mostly on that day', () {
      const tuesday = DateTime.tuesday, friday = DateTime.friday;
      for (final (what, came, days) in [
        ('never', <int>[], <int>[]),
        ('once', [3], <int>[]),
        ('twice on a Tuesday', [3, 10], <int>[]),
        ('three Tuesdays', [3, 10, 17], [tuesday]),
        ('three Tuesdays and a Thursday', [3, 10, 17, 22], [tuesday]),
        ('Tuesday and Friday', [3, 7, 10, 14, 17, 21], [tuesday, friday]),
        ('any day', [1, 5, 9, 12, 18, 23, 31], <int>[]),
        // They came on Tuesdays all year and changed to Friday.
        (
          'another day since',
          [
            7, 14, 21, 28, 35, 42, 49, 56, 59, 66, 73, 80, //
          ],
          [friday],
        ),
      ]) {
        expect(
          usualVisitDays([for (final d in came) _day(d)]),
          days,
          reason: what,
        );
      }
    });

    test('counts one van once, however much was in it', () {
      expect(
        usualVisitDays([
          for (var hour = 9; hour < 15; hour++) _day(3, hour),
          _day(10),
        ]),
        isEmpty,
      );
    });

    test('is taken from the history and from orders', () {
      final visits = visitsBySupplier(
        history: [
          for (final (type, supplier) in [
            (TransactionType.stockIn, 'gupta'),
            (TransactionType.stockIn, ''),
            (TransactionType.stockOut, 'gupta'),
          ])
            StockTransactionModel(
              id: '',
              productId: 'oil',
              type: type,
              quantity: 1,
              userId: 'u',
              date: _day(3),
              vendorId: supplier,
            ),
        ],
        orders: [
          PurchaseOrderModel(
            id: 'o',
            vendorId: 'gupta',
            status: POStatus.received,
            expectedDate: _day(10),
            receivedDate: _day(10),
            createdAt: _day(12),
            updatedAt: _day(10),
          ),
        ],
      );
      expect(visits.keys, ['gupta']);
      expect(visits['gupta'], [_day(3), _day(10)]);
    });
  });

  ProductModel oil({int left = 8, DateTime? finished}) => ProductModel(
    id: 'oil',
    name: 'Oil 1 L',
    categoryId: '',
    quantity: left,
    finishedAt: finished,
    finishedByName: finished == null ? '' : 'Raju',
    createdAt: _day(200),
    updatedAt: _day(200),
  );

  BuyLists lists({
    int things = 9,
    List<PurchaseOrderModel> onTheWay = const [],
  }) => BuyLists(
    toBuy: [
      BuyList(
        supplierId: 'gupta',
        supplierName: 'Gupta Traders',
        lines: [
          for (var i = 0; i < things; i++)
            BuyLine(
              plan: ProductPlan(oil(), const Demand()),
              quantity: 1,
              reason: BuyReason.low,
            ),
        ],
      ),
    ],
    onTheWay: onTheWay,
    earlier: const [],
  );

  List<String> words(BuyLists of, {required List<int> came, DateTime? now}) => [
    for (final task in suppliersWhoCome(
      of,
      visits: {
        'gupta': [for (final d in came) _day(d)],
      },
      now: now ?? _now,
    ))
      task.text,
  ];

  test('Home hears of it the day before and on the day', () {
    const saturdays = [6, 13, 20],
        fridays = [7, 14, 21],
        tuesdays = [3, 10, 17];
    expect(words(lists(), came: saturdays), [
      'Gupta Traders usually comes tomorrow. 9 things on their list',
    ]);
    expect(words(lists(things: 1), came: fridays), [
      'Gupta Traders usually comes today. 1 thing on their list',
    ]);
    expect(words(lists(), came: tuesdays), isEmpty);
    expect(words(lists(things: 0), came: fridays), isEmpty);
    // The last day of a month, and of the year.
    expect(
      words(lists(), came: fridays, now: DateTime(2026, 12, 31, 20)),
      hasLength(1),
    );
  });

  test('and not when they were asked two days ago', () {
    PurchaseOrderModel asked(int ago) => PurchaseOrderModel(
      id: 'o',
      vendorId: 'gupta',
      status: POStatus.sent,
      sentAt: _day(ago),
      expectedDate: _day(ago - 3),
      createdAt: _day(ago),
      updatedAt: _day(ago),
    );
    const fridays = [7, 14, 21];
    expect(words(lists(onTheWay: [asked(2)]), came: fridays), isEmpty);
    expect(words(lists(onTheWay: [asked(6)]), came: fridays), hasLength(1));
  });

  test('what a helper calls finished is counted by the owner', () {
    final [task] = finishedToCount([oil(finished: _day(0, 8))], const []);
    expect(task.text, 'Raju says Oil 1 L is finished, the app counts 8');
    expect(task.route, AppRoutes.stockAdjustment);
    expect(finishedToCount([oil()], const []), isEmpty);
    expect(
      finishedToCount([oil(left: 0, finished: _day(0))], const []),
      isEmpty,
    );
  });
}
