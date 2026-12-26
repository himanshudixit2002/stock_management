import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/first_day.dart';

import '../day/day_test_app.dart';

void main() {
  final now = DateTime(2026, 12, 25, 21, 10);
  FirstDay? of({
    bool products = true,
    List<InvoiceModel> bills = const [],
    bool closed = false,
  }) => FirstDay.of(
    hasProducts: products,
    bills: bills,
    everClosed: closed,
    now: now,
  );
  InvoiceModel sold(int daysAgo) =>
      DayShop.bill('B$daysAgo', 100, on: DayShop.at(12, 0, daysAgo));

  test('each of the three is there when it was done', () {
    expect(of(products: false)!.done, isEmpty);
    expect(of(products: false)!.next, FirstThing.product);
    expect(of()!.next, FirstThing.bill);
    expect(of(bills: [sold(0)])!.next, FirstThing.evening);
    final all = of(bills: [sold(0)], closed: true)!;
    expect(all.next, isNull);
    expect(all.done, FirstThing.values.toSet());
  });

  test('it goes by itself, done or not', () {
    // On the second day it may still wait for the first evening.
    expect(of(bills: [sold(1), sold(0)])!.next, FirstThing.evening);
    expect(of(bills: [sold(1), sold(0)], closed: true), isNull);
    // Nobody is reminded of it on the third.
    expect(of(bills: [sold(2), sold(0)]), isNull);
    // Nor in a shop that has been running for months.
    expect(of(bills: [sold(200)], closed: true), isNull);
  });

  test('a bill that was called off, or of a supplier, is no first sale', () {
    expect(
      of(
        bills: [
          sold(0).copyWith(status: InvoiceStatus.cancelled),
          sold(0).copyWith(status: InvoiceStatus.draft),
          DayShop.bill('P', 50, type: InvoiceType.purchase),
        ],
      )!.next,
      FirstThing.bill,
    );
  });
}
