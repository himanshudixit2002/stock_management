import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/stock_plan.dart';
import 'package:stock_management/utils/price_change.dart';

final _now = DateTime(2026, 12, 25, 15);

ProductModel product(
  String id, {
  double price = 0,
  double cost = 0,
  double mrp = 0,
  String company = '',
  String kind = '',
}) => ProductModel(
  id: id,
  name: 'Product $id',
  categoryId: kind,
  categoryName: kind,
  company: company,
  quantity: 20,
  sellingPrice: price,
  costPrice: cost,
  mrp: mrp,
  createdAt: _now.subtract(const Duration(days: 90)),
  updatedAt: _now,
);

void main() {
  PricePlan plan(
    double amount, {
    PriceField field = PriceField.selling,
    bool up = true,
    bool percent = true,
    PriceRounding rounding = PriceRounding.one,
    bool stopsAtMrp = true,
  }) => PricePlan(
    field: field,
    amount: amount,
    up: up,
    percent: percent,
    rounding: rounding,
    stopsAtMrp: stopsAtMrp,
  );

  test('higher and lower, by percent and by rupees, made round', () {
    const one = PriceRounding.one;
    for (final (now, amount, up, percent, rounding, next) in const [
      (140.0, 5.0, true, true, one, 147.0),
      (45.0, 5.0, true, true, one, 47.0),
      (45.0, 5.0, true, true, PriceRounding.none, 47.25),
      (45.0, 5.0, true, true, PriceRounding.half, 47.5),
      (99.0, 5.0, true, true, PriceRounding.five, 105.0),
      (99.0, 5.0, true, true, PriceRounding.ten, 100.0),
      (45.0, 2.0, false, false, one, 43.0),
      (45.0, 5.0, false, true, one, 43.0),
      (33.33, 10.0, true, true, PriceRounding.none, 36.66),
      // An ending in 9, but not for what costs a few rupees.
      (140.0, 5.0, true, true, PriceRounding.nine, 149.0),
      (36.0, 5.0, true, true, PriceRounding.nine, 39.0),
      (12.0, 5.0, true, true, PriceRounding.nine, 13.0),
      // Higher never ends lower, and lower never higher.
      (11.0, 5.0, true, true, PriceRounding.five, 11.0),
      (32.0, 2.0, true, true, PriceRounding.nine, 32.0),
      (13.0, 5.0, false, true, PriceRounding.five, 10.0),
      (14.0, 5.0, false, true, PriceRounding.five, 14.0),
      // Nothing is given away, and nothing is made up.
      (40.0, 100.0, false, true, one, 40.0),
      (40.0, 60.0, false, false, one, 40.0),
      (2.0, 10.0, false, true, PriceRounding.five, 1.8),
      (0.0, 10.0, true, true, one, 0.0),
      (10.0, 0.0, true, true, one, 10.0),
      (0.05, 10.0, true, true, PriceRounding.none, 0.06),
    ]) {
      final price = plan(
        amount,
        up: up,
        percent: percent,
        rounding: rounding,
      ).of(product('p', price: now));
      expect(
        price.next,
        closeTo(next, .001),
        reason: '$now ${up ? '+' : '-'}$amount${percent ? '%' : ''} $rounding',
      );
    }
  });

  test('says why something stays, or goes further than asked', () {
    PriceNote? note(ProductModel p, {double amount = 5, bool up = true}) =>
        plan(amount, up: up).of(p).note;
    expect(note(product('p', price: 5)), PriceNote.tooSmall);
    expect(note(product('p', price: 10)), PriceNote.jumps);
    expect(note(product('p', price: 100)), isNull);
    expect(note(product('p')), PriceNote.noPrice);
    expect(
      note(product('p', price: 4), amount: 100, up: false),
      PriceNote.nothingLeft,
    );
    expect(note(product('p', price: 18, mrp: 18)), PriceNote.stopsAtMrp);
    expect(note(product('p', price: 90, cost: 99)), PriceNote.belowCost);
    // Whoever may not know what was paid is not told by the back door.
    expect(
      plan(5).of(product('p', price: 90, cost: 99), cost: false).note,
      isNull,
    );
  });

  test('stops at the MRP, unless told not to', () {
    final packed = product('p', price: 96, mrp: 100);
    expect(plan(10).of(packed).next, 100);
    expect(plan(10).of(packed).note, PriceNote.stopsAtMrp);
    expect(plan(10, stopsAtMrp: false).of(packed).next, 106);
    // At it already.
    final full = plan(10).of(product('p', price: 100, mrp: 100));
    expect(full.changes, isFalse);
    // The buying price has nothing to do with it.
    final cost = plan(
      10,
      field: PriceField.cost,
    ).of(product('p', cost: 96, mrp: 100));
    expect(cost.next, 106);
  });

  test('typed over, left out, and a pack that says more now', () {
    final p = product('p', price: 10, mrp: 10);
    PricePlan typed(double price, {bool mrpToo = false, bool out = false}) =>
        PricePlan(
          field: PriceField.selling,
          amount: 5,
          rounding: PriceRounding.one,
          typed: {'p': price},
          newMrpToo: {if (mrpToo) 'p'},
          leftOut: {if (out) 'p'},
        );
    expect(typed(9.5).patch(p), {'sellingPrice': 9.5});
    expect(typed(12).of(p).note, PriceNote.aboveMrp);
    expect(typed(12).patch(p), isNull);
    expect(typed(12, mrpToo: true).patch(p), {
      'sellingPrice': 12.0,
      'mrp': 12.0,
    });
    expect(typed(9, out: true).patch(p), isNull);
    expect(typed(10).patch(p), isNull);
    // A price for something that had none.
    expect(typed(12).patch(product('p')), {'sellingPrice': 12.0});
  });

  test('asks when a figure is missing, or one too many', () {
    PriceNote? note(
      double typed, {
      PriceField field = PriceField.selling,
      double price = 799,
      double cost = 520,
      double mrp = 950,
    }) => PricePlan(
      field: field,
      typed: {'p': typed},
    ).of(product('p', price: price, cost: cost, mrp: mrp)).note;
    expect(note(79), PriceNote.farOff);
    expect(note(849), isNull);
    expect(note(499), PriceNote.belowCost);
    expect(note(52, field: PriceField.cost), PriceNote.farOff);
    expect(note(48, field: PriceField.mrp), PriceNote.farOff);
    expect(note(990, field: PriceField.mrp), isNull);
    // The selling price comes down with the MRP, below what was paid.
    expect(note(500, field: PriceField.mrp), PriceNote.belowCost);
    // A first price is far from nothing.
    expect(note(799, price: 0, mrp: 0), isNull);
  });

  test('a new MRP takes along what sells at it', () {
    Map<String, Object?>? patch(
      ProductModel p,
      double mrp, {
      bool follows = true,
    }) => PricePlan(
      field: PriceField.mrp,
      followsMrp: follows,
      typed: {'p': mrp},
    ).patch(p);
    expect(patch(product('p', price: 10, mrp: 10), 12), {
      'mrp': 12.0,
      'sellingPrice': 12.0,
    });
    expect(patch(product('p', price: 9, mrp: 10), 12), {'mrp': 12.0});
    expect(patch(product('p', price: 10, mrp: 10), 12, follows: false), {
      'mrp': 12.0,
    });
    // Down: nobody may sell above it.
    expect(patch(product('p', price: 10, mrp: 12), 9), {
      'mrp': 9.0,
      'sellingPrice': 9.0,
    });
    expect(patch(product('p', price: 9), 12), {'mrp': 12.0});
    expect(patch(product('p', price: 10, mrp: 10), 10), isNull);
    // By a percentage nobody changes what is printed on a pack.
    expect(
      plan(5, field: PriceField.mrp).patch(product('p', price: 10, mrp: 10)),
      isNull,
    );
  });

  test('is called after what the products have in common', () {
    final parle = [
      product('a', company: 'Parle', kind: 'Biscuits'),
      product('b', company: 'Parle', kind: 'Snacks'),
    ];
    final snacks = [
      product('a', company: 'Parle', kind: 'Snacks'),
      product('b', company: 'Lays', kind: 'Snacks'),
    ];
    final mixed = [...parle, product('c')];
    String title(PricePlan plan, List<ProductModel> of) => plan.title(of, '₹');
    expect(title(plan(5), parle), 'Parle up 5%');
    expect(title(plan(5), snacks), 'Snacks up 5%');
    expect(title(plan(2.5, up: false), mixed), 'Prices down 2.5%');
    expect(title(plan(2, percent: false), mixed), 'Prices up ₹2');
    expect(title(plan(0), mixed), 'New prices');
    expect(title(plan(0), parle), 'Parle, new prices');
    expect(
      title(plan(5, field: PriceField.cost), mixed),
      'Buying prices up 5%',
    );
    expect(
      title(plan(5, field: PriceField.cost), parle),
      'Parle, buying prices up 5%',
    );
    expect(title(plan(0, field: PriceField.mrp), parle), 'Parle, new MRP');
    expect(title(plan(0, field: PriceField.mrp), mixed), 'New MRP');
  });

  test('what a month brings, as things sell now', () {
    final chai = product('chai', price: 100);
    final soap = product('soap', price: 20);
    final sales = [
      for (var day = 1; day <= 60; day++)
        StockTransactionModel(
          id: '$day',
          productId: 'chai',
          type: TransactionType.stockOut,
          quantity: 2,
          userId: 'u',
          date: _now.subtract(Duration(days: day)),
        ),
    ];
    final stock = StockPlan.of([chai, soap], sales, now: _now);
    expect(
      monthlyEffect([(chai, 5), (soap, 100)], stock),
      closeTo(300, 5),
      reason: 'two a day, five rupees more. Soap does not sell.',
    );
    expect(monthlyEffect([(chai, -5)], stock), closeTo(-300, 5));
    expect(monthlyEffect([(soap, 5)], stock), isNull);
    expect(monthlyEffect([], stock), isNull);
    for (final (sum, said) in const [
      (1913.0, 1900.0),
      (19130.0, 19000.0),
      (-1913.0, -1900.0),
      (123.0, 120.0),
      (45.4, 45.0),
      (4.6, 5.0),
      (0.0, 0.0),
    ]) {
      expect(roughly(sum), said);
    }
  });
}
