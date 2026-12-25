import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/next_price.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/unit_conversion_rule.dart';
import 'package:stock_management/services/unit_conversion_planner.dart';
import 'package:stock_management/utils/old_packs.dart';
import 'package:stock_management/utils/price_change.dart';
import 'package:stock_management/utils/product_tidy.dart';

final _since = DateTime(2026, 12, 1, 10);

ProductModel _parle({
  int left = 20,
  double price = 10,
  double mrp = 10,
  NextPrice? next,
}) => ProductModel(
  id: 'parle',
  name: 'Parle-G',
  categoryId: 'bis',
  quantity: left,
  locationQuantities: {'Shop': left},
  sellingPrice: price,
  mrp: mrp,
  costPrice: 8,
  nextPrice: next,
  createdAt: _since,
  updatedAt: _since,
);

final _next = NextPrice(selling: 12, mrp: 12, old: 20, since: _since);

StockTransactionModel _row(
  int quantity, {
  TransactionType type = TransactionType.stockOut,
  int day = 1,
  String id = 'parle',
  String reason = '',
}) => StockTransactionModel(
  id: '$id$day$quantity',
  productId: id,
  type: type,
  quantity: quantity,
  reason: reason,
  userId: 'u',
  date: _since.add(Duration(days: day)),
);

void main() {
  group('old packs first', () {
    test('counts down what was there, by what was sold since', () {
      // New ones came in between, so the number in the shop says nothing.
      final p = _parle(left: 60, next: _next);
      OldPacks packs(List<StockTransactionModel> rows) => OldPacks.of(p, rows)!;
      expect(packs([]).left, 20);
      expect(packs([_row(19)]).left, 1);
      expect(packs([_row(19)]).finished, isFalse);
      expect(packs([_row(20)]).finished, isTrue);
      expect(packs([_row(21)]).finished, isTrue);
      expect(packs([_row(19, day: -1), _row(3, id: 'other')]).left, 20);
      expect(packs([_row(4, type: TransactionType.damage)]).left, 16);
      // One taken back, and what only went to the other shelf.
      expect(
        packs([
          _row(5),
          _row(5, type: TransactionType.stockIn, reason: 'Undo'),
          _row(9, type: TransactionType.transfer),
        ]).left,
        20,
      );
    });

    test('never says more than there is', () {
      expect(OldPacks.of(_parle(left: 3, next: _next), [])!.left, 3);
      expect(OldPacks.of(_parle(left: 0, next: _next), [])!.finished, isTrue);
    });

    test('is over once the new price is there, whoever wrote it', () {
      expect(OldPacks.of(_parle(), []), isNull);
      expect(OldPacks.of(_parle(price: 12, mrp: 12, next: _next), []), isNull);
    });

    test('says it in one line, for Home', () {
      expect(OldPacks.toAsk([_parle(next: _next)], []), isNull);
      expect(OldPacks.toAsk([_parle(next: _next)], [_row(20)]), (
        count: 1,
        words: 'The old Parle-G should be finished',
      ));
      final gone = OldPacks.gone([_parle(next: _next)], [_row(20)]);
      final tidy = ProductTidy.of([_parle(next: _next)], oldPacksGone: gone);
      expect(tidy.first, TidyKind.oldPacksGone);
    });

    test('is kept in the database, and left alone by a form', () {
      final stored = _parle(next: _next).toMap();
      final back = ProductModel.fromMap(stored, 'parle').nextPrice!;
      expect([back.selling, back.mrp, back.old], [12, 12, 20]);
      expect(back.since, _since);
      expect(
        ProductModel.fromMap({...stored, NextPrice.field: null}, 'p').nextPrice,
        isNull,
      );
      expect(_parle().toMap().containsKey(NextPrice.field), isFalse);
      expect(
        _parle(next: _next).toEditableMap().containsKey(NextPrice.field),
        isFalse,
      );
    });

    test('goes along when the shop counts in smaller pieces', () {
      const rule = UnitConversionRule(
        id: 'r',
        packUnit: 'pcs',
        baseUnit: 'biscuit',
        unitsPerPack: 4,
      );
      final next = NextPrice.from(
        convertedProductFields(
          _parle(next: _next),
          rule,
          at: _since,
        )[NextPrice.field],
      )!;
      expect([next.selling, next.mrp, next.old], [3, 3, 80]);
    });
  });

  test('only what would cost more than its pack says has to wait', () {
    final day = DateTime(2026, 12, 25);
    PricePlan mrp(double typed, {bool follows = true}) => PricePlan(
      field: PriceField.mrp,
      followsMrp: follows,
      typed: {'parle': typed},
    );
    final later = mrp(12).patchOldFirst(_parle(), day)!;
    expect(later.keys, [NextPrice.field]);
    final next = NextPrice.from(later[NextPrice.field])!;
    expect([next.selling, next.mrp, next.old], [12, 12, 20]);
    expect(next.since, day);

    // None left, sold for less than the old MRP, or a lower one: at once.
    for (final (plan, p) in [
      (mrp(12), _parle(left: 0)),
      (mrp(12), _parle(price: 9)),
      (mrp(12, follows: false), _parle()),
      (mrp(9), _parle()),
      (mrp(12), _parle(mrp: 0)),
    ]) {
      expect(plan.waits(p), isFalse);
      expect(plan.patchOldFirst(p, day), plan.patch(p));
    }
    // Typed over in the selling prices: "The MRP is ₹12 now too".
    const both = PricePlan(
      field: PriceField.selling,
      typed: {'parle': 12},
      newMrpToo: {'parle'},
    );
    expect(both.waits(_parle()), isTrue);
  });
}
