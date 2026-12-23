import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/report_analytics_service.dart';
import 'package:stock_management/services/report_period.dart';
import 'package:stock_management/utils/stock_worth.dart';

final _now = DateTime(2026, 12, 24, 12);

ProductModel _product(
  String id, {
  int quantity = 30,
  double cost = 0,
  double price = 10,
  int daysOld = 0,
}) => ProductModel(
  id: id,
  name: id,
  barcode: id,
  categoryId: 'c',
  quantity: quantity,
  costPrice: cost,
  sellingPrice: price,
  createdAt: _now.subtract(Duration(days: daysOld)),
  updatedAt: _now,
);

StockTransactionModel _sale(String id, int quantity, {int daysAgo = 0}) =>
    StockTransactionModel(
      id: 't-$id-$daysAgo',
      productId: id,
      productName: id,
      type: TransactionType.stockOut,
      quantity: quantity,
      userId: 'u',
      userName: 'U',
      date: _now.subtract(Duration(days: daysAgo)),
    );

ReportPeriod _period(
  List<StockTransactionModel> all, {
  int? lastDays,
  bool truncated = false,
}) {
  final start = lastDays == null
      ? null
      : _now.subtract(Duration(days: lastDays));
  return ReportPeriod(
    current: [
      for (final t in all)
        if (start == null || !t.date.isBefore(start)) t,
    ],
    all: all,
    start: start,
    end: start == null ? null : _now,
    truncated: truncated,
    now: _now,
  );
}

void main() {
  final reports = ReportAnalyticsService();

  group('what the stock is worth', () {
    test('is what was paid, when that is known for everything', () {
      final worth = StockWorth.of([
        _product('a', cost: 8, quantity: 10),
        _product('b', cost: 5, quantity: 2),
      ]);
      expect((worth.amount, worth.atSellingPrice), (90, false));
      expect(worth.label, 'Total stock value');
    });

    test('is at selling price, and says so, when a price paid is missing', () {
      // A shop listed by video read "₹0" with its shelves full.
      final worth = StockWorth.of([
        _product('a', price: 10, quantity: 24),
        _product('b', cost: 12, price: 14, quantity: 30),
      ]);
      expect((worth.amount, worth.atSellingPrice), (660, true));
      expect(worth.label, contains('selling price'));
    });

    test('is not upset by an empty shelf nobody priced', () {
      final worth = StockWorth.of([
        _product('a', cost: 8, quantity: 10),
        _product('gone', quantity: 0),
      ]);
      expect((worth.amount, worth.atSellingPrice), (80, false));
    });
  });

  group('stock that is not selling', () {
    List<String> alerts(List<ProductModel> products) => [
      for (final a in reports.detectAnomalies(
        transactions: const [],
        products: products,
        periodDays: 30,
        now: _now,
      ))
        a.description,
    ];

    test('does not count what was added today', () {
      expect(alerts([_product('new'), _product('week', daysOld: 7)]), isEmpty);
    });

    test('counts what has had the time to sell', () {
      expect(alerts([_product('new'), _product('old', daysOld: 60)]), [
        '1 product has more than 20 units and no sales in 30 days.',
      ]);
    });

    test('the health chart waits as well', () {
      final health = {
        for (final f in reports.computeInventoryHealthForecasts(
          transactions: const [],
          products: [_product('new'), _product('old', daysOld: 60)],
          periodDays: 30,
          now: _now,
        ))
          f.product.id: f.quadrant,
      };
      expect(health['old'], HealthQuadrant.deadStock);
      expect(health['new'], isNot(HealthQuadrant.deadStock));
    });
  });

  group('how sales are going', () {
    List<String> said(ReportPeriod period) {
      final products = {'a': _product('a')};
      return reports.generateAiExecutiveInsights(
        period: period,
        products: products.values.toList(),
        productMap: products,
      );
    }

    test('is no growth when there was nothing before', () {
      expect(
        said(_period([_sale('a', 2)], lastDays: 7)).first,
        startsWith('You have started'),
      );
      expect(
        said(_period(const [], lastDays: 7)).first,
        'No sales in these days yet.',
      );
    });

    test('is growth when there was', () {
      expect(
        said(
          _period([_sale('a', 3), _sale('a', 2, daysAgo: 10)], lastDays: 7),
        ).first,
        'Sales went up by 50.0% compared to before.',
      );
      expect(
        said(
          _period([_sale('a', 1), _sale('a', 2, daysAgo: 10)], lastDays: 7),
        ).first,
        contains('went down by 50.0%'),
      );
    });

    test('is not told for all time, which has no before', () {
      // Three months of trade were told they had "started selling".
      final all = [_sale('a', 3), _sale('a', 2, daysAgo: 40)];
      expect(said(_period(all)).first, startsWith('Choose "Last 7 Days"'));
    });

    test('is not told when the days before are not loaded', () {
      final all = [_sale('a', 3), _sale('a', 2, daysAgo: 9)];
      final period = _period(all, lastDays: 7, truncated: true);
      expect(period.before, isNull);
      expect(said(period).first, 'All your products have enough stock.');
    });
  });

  group('the sales a forecast goes by', () {
    test('all time is not taken to be thirty days', () {
      // 300 sold over ten months is one a day, not ten.
      final all = [
        for (var day = 0; day < 300; day++) _sale('a', 1, daysAgo: day),
      ];
      final period = _period(all);
      expect(period.paceDays, 30);
      expect(period.pace.length, 31);
      final forecast = reports
          .computeInventoryHealthForecasts(
            transactions: period.pace,
            products: [_product('a', quantity: 60, daysOld: 400)],
            periodDays: period.paceDays,
            now: _now,
          )
          .single;
      expect(forecast.daysOfSupply, closeTo(60, 3));
    });

    test('one day is too few, so the last month is used', () {
      final period = _period([
        _sale('a', 5),
        _sale('a', 5, daysAgo: 20),
      ], lastDays: 0);
      expect((period.pace.length, period.paceDays), (2, 30));
    });

    test('days that were chosen are kept', () {
      final period = _period([
        _sale('a', 5),
        _sale('a', 5, daysAgo: 60),
      ], lastDays: 90);
      expect((period.pace.length, period.paceDays), (2, 90));
    });

    test('a very busy shop is counted over the days that are loaded', () {
      final all = [_sale('a', 5), _sale('a', 5, daysAgo: 4)];
      final period = _period(all, truncated: true);
      expect(period.paceDays, 4);
      // Four days are too few to call anything "not selling".
      expect(
        reports.detectAnomalies(
          transactions: period.pace,
          products: [_product('old', daysOld: 60)],
          periodDays: period.paceDays,
          now: _now,
        ),
        isEmpty,
      );
    });
  });
}
