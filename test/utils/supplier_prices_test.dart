import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/utils/supplier_prices.dart';

import '../helpers/book_shop.dart';

void main() {
  InvoiceItem line(
    int n,
    double price, {
    String id = 'oil',
    double tax = 0,
    double discount = 0,
  }) => BookShop.line(id, n, price, tax: tax, discount: discount);

  double oil(InvoiceModel bill, {bool withGst = false, int free = 0}) =>
      pieceCosts(bill, withGst: withGst, free: {'oil': free})['oil']?.cost ?? 0;

  group('what one piece cost', () {
    test('is the price on the paper', () {
      expect(oil(BookShop.paper([line(12, 149)])), 149);
      expect(oil(BookShop.paper([line(7, 0.735)])), 0.735);
      expect(oil(BookShop.paper([line(1, 0.01)])), 0.01);
    });

    test('is written with GST or without, as the shop does it', () {
      final outside = BookShop.paper([line(10, 100, tax: 5)]);
      expect(oil(outside), 100);
      expect(oil(outside, withGst: true), 105);

      final inside = BookShop.paper([line(10, 105, tax: 5)], gstInside: true);
      expect(oil(inside), 100);
      expect(oil(inside, withGst: true), 105);
    });

    test('is the money of ten over eleven when one came free', () {
      expect(oil(BookShop.paper([line(10, 45)]), free: 1), 40.909091);
      expect(oil(BookShop.paper([line(10, 45), line(1, 0)])), 40.909091);
      expect((40.909091 * 11).toStringAsFixed(2), '450.00');
    });

    test('is not what the supplier charges when some came free', () {
      for (final (bill, free) in [
        (BookShop.paper([line(10, 45)]), 1),
        (BookShop.paper([line(10, 45), line(1, 0)]), 0),
      ]) {
        final price = pieceCosts(bill, withGst: false, free: {'oil': free});
        expect(price['oil']!.charged, 45);
      }
    });

    test('is less a discount on the line and on the whole bill', () {
      expect(oil(BookShop.paper([line(10, 100, discount: 10)])), 90);
      final bill = BookShop.paper([
        line(10, 100),
        line(1, 1000, id: 'salt'),
      ], billDiscount: 200);
      expect(oil(bill), 90);
    });

    test('does not move by rounding the bill to a rupee', () {
      final bill = BookShop.paper([
        line(3, 33.33),
      ]).copyWith(grandTotal: 100, roundOff: 0.01);
      expect(oil(bill), 33.33);
    });

    test('is not known without a price', () {
      expect(pieceCosts(BookShop.paper([line(3, 0)]), withGst: false), isEmpty);
    });
  });

  group('what a price changes on the product', () {
    final day = DateTime(2026, 12, 20, 15);
    Map<String, Object?> patch(
      Map<String, dynamic> product, {
      double? cost = 149,
      String supplier = 'gupta',
      DateTime? on,
    }) => supplierPricePatch(
      product,
      supplierId: supplier,
      cost: cost,
      day: on ?? day,
    );
    Map<String, dynamic> known(String supplier, DateTime since) => {
      'costPrice': 142,
      'vendorPrices': {supplier: 142.0},
      'vendorPriceDays': {supplier: Timestamp.fromDate(since)},
    };

    test('all of it when nothing was known', () {
      final all = patch({});
      expect(all['costPrice'], 149);
      expect(all['vendorPrices'], {'gupta': 149});
      expect(all['vendorPriceDays'], {'gupta': Timestamp.fromDate(day)});
    });

    test('nothing without a price', () {
      expect(patch({}, cost: null), isEmpty);
      expect(patch({}, cost: 0), isEmpty);
    });

    test('keeps what other suppliers charged', () {
      final all = patch(known('verma', DateTime(2026, 12, 1)));
      expect(all['vendorPrices'], {'verma': 142, 'gupta': 149});
    });

    test('remembers what it was before, when that was another price', () {
      final day = DateTime(2026, 12, 1);
      expect(patch(known('gupta', day))['vendorPricesBefore'], {'gupta': 142});
      expect(
        patch(known('gupta', day), cost: 142).containsKey('vendorPricesBefore'),
        isFalse,
      );
      expect(
        patch(known('verma', day)).containsKey('vendorPricesBefore'),
        isFalse,
      );
      expect(
        patch({
          ...known('gupta', day),
          'vendorPricesBefore': {'verma': 140.0, 'gupta': 130.0},
        })['vendorPricesBefore'],
        {'verma': 140, 'gupta': 142},
      );
    });

    test('the same day is news, whatever the hour', () {
      expect(
        patch(known('gupta', DateTime(2026, 12, 20, 18)))['costPrice'],
        149,
      );
    });

    test('an older paper only tells of a supplier nobody knew', () {
      final late = patch(known('verma', DateTime(2026, 12, 21)));
      expect(late.containsKey('costPrice'), isFalse);
      expect(late['vendorPrices'], {'verma': 142, 'gupta': 149});
      expect(patch(known('gupta', DateTime(2026, 12, 21))), isEmpty);
    });

    test('the same price again writes no change of price', () {
      final same = patch(known('gupta', DateTime(2026, 12, 1)), cost: 142);
      expect(same.containsKey('costPrice'), isFalse);
      expect(same['vendorPriceDays'], {'gupta': Timestamp.fromDate(day)});
    });

    test('a supplier nobody wrote down changes only the buying price', () {
      expect(patch({}, supplier: ''), {'costPrice': 149});
    });
  });
}
