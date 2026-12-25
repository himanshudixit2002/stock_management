import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/services/goods_on_order.dart';
import 'package:stock_management/services/goods_sums.dart';
import 'package:stock_management/services/tax_summary_service.dart';

GoodsLine line(
  String id, {
  int paid = 0,
  int free = 0,
  int missing = 0,
  int broken = 0,
  double? amount,
  double? rate,
  String place = '',
}) => GoodsLine(
  productId: id,
  name: id,
  paid: paid,
  free: free,
  missing: missing,
  broken: broken,
  amount: amount,
  taxRate: rate,
  place: place,
);

/// GST at the foot, and the shop writes its buying prices without it.
const atFoot = GoodsTax(onBills: true, usualRate: 18);

void main() {
  group('what goes on the shelf', () {
    // paid, free, missing, broken → came, on the shelf, fills of the order
    for (final (paid, free, missing, broken, came, good, filled) in [
      (12, 0, 0, 0, 12, 12, 12),
      (10, 1, 0, 0, 11, 11, 10),
      (24, 0, 0, 1, 24, 23, 24),
      (20, 0, 2, 0, 18, 18, 18),
      (10, 1, 1, 1, 10, 9, 9),
      (0, 3, 0, 0, 3, 3, 0),
      (5, 0, 5, 0, 0, 0, 0),
      (5, 0, 9, 9, 0, 0, 0),
      (0, 0, 0, 0, 0, 0, 0),
    ]) {
      test('$paid + $free, $missing missing, $broken broken', () {
        final l = line(
          'a',
          paid: paid,
          free: free,
          missing: missing,
          broken: broken,
        );
        expect((l.came, l.good, l.filled), (came, good, filled));
      });
    }
  });

  group('what a line comes to', () {
    for (final (price, per, pieces, box, amount) in [
      (12.5, PriceFor.piece, 24, 24, 300.0),
      (96.0, PriceFor.box, 48, 24, 192.0),
      // One box and six loose ones of a box of 24.
      (96.0, PriceFor.box, 30, 24, 120.0),
      (100.0, PriceFor.box, 7, 12, 58.33),
      (450.0, PriceFor.all, 11, 1, 450.0),
      (0.01, PriceFor.piece, 1, 1, 0.01),
      (0.285, PriceFor.piece, 100, 1, 28.5),
      (0.285, PriceFor.piece, 1, 1, 0.29),
      (0.0, PriceFor.piece, 10, 1, 0.0),
      // No box: the price of one is the price of a piece.
      (9.0, PriceFor.box, 3, 0, 27.0),
      (99999.0, PriceFor.piece, 99999, 1, 9999800001.0),
    ]) {
      test('₹$price for a ${per.name}, $pieces pieces', () {
        expect(
          GoodsSums.amountOf(
            price: price,
            per: per,
            pieces: pieces,
            unitsPerBox: box,
          ),
          amount,
        );
      });
    }
  });

  group('what one piece cost', () {
    test('free pieces share the money, and the next ten cost the same', () {
      final p = GoodsSums.priceOf([
        line('a', paid: 10, free: 1, amount: 450),
      ], const GoodsTax())!;
      expect(p.cost, 40.909091);
      expect(p.cost * 11, closeTo(450, .005));
      expect(p.charged, 45);
    });

    test('free pieces on a line of their own share it too', () {
      final p = GoodsSums.priceOf([
        line('a', paid: 10, amount: 450),
        line('a', free: 1),
      ], const GoodsTax())!;
      expect(p.cost, 40.909091);
    });

    test('broken and missing pieces do not make the others dearer', () {
      final p = GoodsSums.priceOf([
        line('a', paid: 24, broken: 1, missing: 2, amount: 720),
      ], const GoodsTax())!;
      expect((p.cost, p.charged), (30, 30));
    });

    test('a whole box still adds up to its price', () {
      final p = GoodsSums.priceOf([
        line('a', paid: 144, amount: 96),
      ], const GoodsTax())!;
      expect(GoodsSums.paise(p.cost * 144), 96);
    });

    test('two lines of one product are one price', () {
      final p = GoodsSums.priceOf([
        line('a', paid: 5, amount: 50),
        line('a', paid: 5, amount: 55),
      ], const GoodsTax())!;
      expect(p.cost, 10.5);
    });

    for (final (what, lines) in [
      ('nobody wrote a price', [line('a', paid: 10)]),
      ('it was a gift', [line('a', free: 5)]),
      ('it was a gift with a 0 beside it', [line('a', free: 5, amount: 0)]),
      ('the price is 0', [line('a', paid: 5, amount: 0)]),
      ('there is nothing', <GoodsLine>[]),
    ]) {
      test('none when $what', () {
        expect(GoodsSums.priceOf(lines, const GoodsTax()), isNull);
      });
    }

    test('an unpriced line does not make the priced one cheaper', () {
      final p = GoodsSums.priceOf([
        line('a', paid: 10, amount: 100),
        line('a', paid: 10),
      ], const GoodsTax())!;
      expect(p.cost, 10);
    });
  });

  group('GST inside or outside', () {
    // The paper says ₹118, or ₹100 and GST on top. What does the shop write?
    for (final (onBills, onPaper, inCosts, typed, cost) in [
      (true, false, false, 100.0, 100.0),
      (true, false, true, 100.0, 118.0),
      (true, true, true, 118.0, 118.0),
      (true, true, false, 118.0, 100.0),
      // Nobody said how the shop writes it: as it was typed.
      (true, false, null, 100.0, 100.0),
      (true, true, null, 118.0, 118.0),
      // No GST on its bills: the GST it pays is part of what the goods cost.
      (false, false, null, 100.0, 118.0),
      (false, false, false, 100.0, 118.0),
      (false, true, null, 118.0, 118.0),
    ]) {
      test('bills $onBills, on paper $onPaper, in costs $inCosts', () {
        final p = GoodsSums.priceOf([
          line('a', paid: 1, amount: typed, rate: 18),
        ], GoodsTax(onBills: onBills, onPaper: onPaper, inCosts: inCosts))!;
        expect(p.cost, closeTo(cost, .000001));
      });
    }

    test('a price of the shop, as this paper would write it', () {
      for (final onPaper in [true, false]) {
        for (final inCosts in [true, false, null]) {
          final tax = GoodsTax(
            onBills: true,
            onPaper: onPaper,
            inCosts: inCosts,
          );
          final there = GoodsSums.onPaper(118, 18, tax);
          expect(GoodsSums.inShop(there, 18, tax), closeTo(118, .000001));
        }
      }
      expect(
        GoodsSums.onPaper(
          118,
          18,
          const GoodsTax(onBills: true, inCosts: true),
        ),
        closeTo(100, .000001),
      );
      expect(GoodsSums.onPaper(118, 0, atFoot), 118);
    });

    test('each product has its own rate', () {
      final foot = GoodsSums.footOf([
        line('oil', paid: 1, amount: 100, rate: 5),
        line('soap', paid: 1, amount: 100),
        line('salt', paid: 1, amount: 100, rate: 0),
      ], atFoot);
      expect((foot.goods, foot.tax, foot.total), (300, 23, 323));
    });

    test('nothing is added when it is inside', () {
      final foot = GoodsSums.footOf([
        line('a', paid: 1, amount: 118),
      ], atFoot.copyWith(onPaper: true));
      expect(foot.total, 118);
    });

    test('a line without a price is counted, a gift is not', () {
      final foot = GoodsSums.footOf([
        line('a', paid: 1),
        line('b', free: 2),
        line('c', paid: 1, amount: 0),
      ], atFoot);
      expect((foot.total, foot.withoutPrice), (0, 1));
    });
  });

  group('the bill of the supplier', () {
    final day = DateTime(2026, 12, 25, 11);

    InvoiceModel bill(
      List<GoodsLine> lines, {
      required double total,
      double paid = 0,
      GoodsTax tax = const GoodsTax(),
      bool otherState = false,
    }) => GoodsSums.billOf(
      GoodsIn(
        id: 'goods_1',
        place: 'Shop',
        lines: lines,
        at: day,
        vendorId: 'v1',
        vendorName: 'Sharma Traders',
        orderId: 'o1',
        byId: 'raju',
        byName: 'Raju',
        tax: tax,
        bill: GoodsBill(
          total: total,
          paid: paid,
          number: '4471',
          date: DateTime(2026, 12, 24),
          method: 'upi',
          otherState: otherState,
        ),
      ),
      number: 'BILL-0003',
      now: day,
      userId: 'u1',
      userName: 'Till',
    );

    /// What the bill page prints, line under line.
    double printed(InvoiceModel b) => GoodsSums.paise(
      b.subtotal -
          b.totalDiscount +
          (b.taxInclusive ? 0 : b.totalTax) +
          b.roundOff,
    );

    test('says whose it is, whose number, and owes what the paper says', () {
      final b = bill([line('a', paid: 10, free: 1, amount: 450)], total: 450);
      expect(b.invoiceType, InvoiceType.purchase);
      expect((b.vendorId, b.vendorName), ('v1', 'Sharma Traders'));
      expect((b.invoiceNumber, b.supplierBillNumber), ('BILL-0003', '4471'));
      expect(b.supplierBillDate, DateTime(2026, 12, 24));
      expect(b.invoiceDate, DateTime(2026, 12, 24));
      expect(b.dueDate, b.invoiceDate);
      expect(b.linkedPurchaseOrderId, 'o1');
      expect((b.createdBy, b.createdByName), ('raju', 'Raju'));
      expect((b.outstanding, b.amountDue), (450, 450));
      expect(b.status, InvoiceStatus.sent);
      expect(b.items.single.quantity, 10);
      expect(b.items.single.unitPrice, 45);
      // The delivery moved the stock. Cancelling the bill must not do it again.
      expect(b.stockDeducted, isFalse);
    });

    for (final (what, lines, tax, total, off, round) in [
      (
        'it matches',
        [line('a', paid: 24, amount: 300)],
        const GoodsTax(),
        300.0,
        0.0,
        0.0,
      ),
      (
        'rounded to the rupee',
        [line('a', paid: 3, amount: 100.40)],
        const GoodsTax(),
        100.0,
        0.0,
        -0.40,
      ),
      (
        'rounded up',
        [line('a', paid: 3, amount: 99.60)],
        const GoodsTax(),
        100.0,
        0.0,
        0.40,
      ),
      (
        'a discount at the foot',
        [line('a', paid: 40, amount: 4380)],
        const GoodsTax(),
        4180.0,
        200.0,
        0.0,
      ),
      (
        'a discount before GST',
        [line('a', paid: 1, amount: 1000)],
        atFoot,
        1062.0,
        100.0,
        0.0,
      ),
      (
        'a discount with GST inside',
        [line('a', paid: 1, amount: 1180)],
        const GoodsTax(onBills: true, usualRate: 18, onPaper: true),
        1062.0,
        118.0,
        0.0,
      ),
    ]) {
      test('adds up when $what', () {
        final b = bill(lines, total: total, tax: tax);
        expect(b.grandTotal, total);
        expect(printed(b), total);
        expect(b.invoiceDiscount, closeTo(off, .01));
        expect(b.roundOff, closeTo(round, .011));
        expect(
          GoodsSums.paise(b.cgstTotal + b.sgstTotal + b.igstTotal),
          b.totalTax,
        );
      });
    }

    test('more than the goods is a line of its own', () {
      final b = bill([line('a', paid: 1, amount: 1000)], total: 1120);
      expect(b.items.last.productName, 'Other charges');
      expect(b.items.last.unitPrice, 120);
      expect(printed(b), 1120);
    });

    test(
      'only the total is known: the things are named, the money is whole',
      () {
        final b = bill([
          line('a', paid: 24),
          line('b', paid: 12, amount: 180),
        ], total: 4180);
        expect(b.items.map((i) => i.productName), [
          'a',
          'b',
          'Things without a price',
        ]);
        expect(b.items.last.unitPrice, 4000);
        expect(printed(b), 4180);
      },
    );

    test('GST goes to the right side of the return', () {
      final b = bill(
        [
          line('oil', paid: 2, amount: 200, rate: 5),
          line('soap', paid: 1, amount: 100),
        ],
        total: 328,
        tax: atFoot,
      );
      final sum = TaxSummaryService.build([b], TaxPeriod.month(day));
      expect(sum.input.taxAmount, closeTo(28, .001));
      expect(sum.input.taxableValue, closeTo(300, .001));
      expect((b.cgstTotal, b.sgstTotal, b.igstTotal), (14, 14, 0));
      final far = bill(
        [line('soap', paid: 1, amount: 100)],
        total: 118,
        tax: atFoot,
        otherState: true,
      );
      expect((far.igstTotal, far.cgstTotal), (18, 0));
    });

    test('a shop without GST owes the whole amount and shows no tax', () {
      final b = bill(
        [line('a', paid: 10, amount: 1000, rate: 5)],
        total: 1050,
        tax: const GoodsTax(),
      );
      expect((b.totalTax, b.taxEnabled), (0, false));
      expect(b.items.single.unitPrice, 105);
      expect(printed(b), 1050);
    });

    for (final (paid, status, due) in [
      (0.0, InvoiceStatus.sent, 450.0),
      (0.01, InvoiceStatus.partiallyPaid, 449.99),
      (200.0, InvoiceStatus.partiallyPaid, 250.0),
      (450.0, InvoiceStatus.paid, 0.0),
      // Nobody can pay more than the paper says.
      (900.0, InvoiceStatus.paid, 0.0),
    ]) {
      test('₹$paid paid now', () {
        final b = bill(
          [line('a', paid: 1, amount: 450)],
          total: 450,
          paid: paid,
        );
        expect((b.status, b.outstanding, b.amountDue), (status, due, due));
        expect(b.amountPaid + b.amountDue, 450);
        expect(b.payments.length, paid > 0 ? 1 : 0);
        if (paid > 0) {
          expect(b.payments.single.method, 'upi');
          expect(b.payments.single.amount, b.amountPaid);
        }
      });
    }
  });

  group('ticked off on the order', () {
    final day = DateTime(2026, 12, 25, 11);
    PurchaseOrderModel order(List<POItem> items, {POStatus? status}) =>
        PurchaseOrderModel(
          id: 'o1',
          vendorId: 'v1',
          status: status ?? POStatus.sent,
          items: items,
          totalAmount: 1000,
          expectedDate: day,
          createdAt: day,
          updatedAt: day,
        );
    POItem asked(String id, int n, {int came = 0, double price = 10}) => POItem(
      productId: id,
      productName: id,
      quantity: n,
      receivedQuantity: came,
      unitPrice: price,
    );
    GoodsIn van(List<GoodsLine> lines, {bool rest = false}) => GoodsIn(
      id: 'g',
      place: 'Shop',
      lines: lines,
      at: day,
      restIsComing: rest,
    );
    (int, int, int, int, int) row(POItem i) => (
      i.asked,
      i.quantity,
      i.receivedQuantity,
      i.freeQuantity,
      i.brokenQuantity,
    );

    // The van of the study: six things asked, the van brings something else.
    test('one van, everything different', () {
      final (:order, :steps) = goodsOntoOrder(
        PurchaseOrderModel(
          id: 'o1',
          vendorId: 'v1',
          status: POStatus.sent,
          items: [
            asked('oil', 12, price: 142),
            asked('salt', 20, price: 22),
            asked('biscuit', 10, price: 45),
            asked('soap', 24, price: 30),
            asked('tea', 6),
            asked('sugar', 10),
          ],
          expectedDate: day,
          createdAt: day,
          updatedAt: day,
        ),
        van([
          line('oil', paid: 12, amount: 1788),
          line('salt', paid: 18, amount: 396),
          line('biscuit', paid: 10, free: 1, amount: 450),
          line('soap', paid: 24, broken: 1, amount: 720),
        ]),
        at: day,
      );
      expect(
        [for (final i in order.items) row(i)],
        [
          (12, 12, 12, 0, 0),
          (20, 18, 18, 0, 0),
          (10, 11, 11, 1, 0),
          (24, 23, 23, 0, 1),
          (6, 0, 0, 0, 0),
          (10, 0, 0, 0, 0),
        ],
      );
      expect(order.status, POStatus.received);
      expect(order.receivedDate, day);
      expect(order.items.first.unitPrice, 149);
      // 3,354 on the paper, less the soap that goes back.
      expect(order.totalAmount, 3324);
      expect(order.items.fold(0, (n, i) => n + i.receivedQuantity), 64);
      expect(order.items.fold(0, (n, i) => n + i.asked), 82);
      expect(steps, hasLength(6));

      final back = goodsOffOrder(order, steps, at: day);
      expect(
        [for (final i in back.items) row(i)],
        [
          (12, 12, 0, 0, 0),
          (20, 20, 0, 0, 0),
          (10, 10, 0, 0, 0),
          (24, 24, 0, 0, 0),
          (6, 6, 0, 0, 0),
          (10, 10, 0, 0, 0),
        ],
      );
      expect(back.items.first.unitPrice, 142);
      expect(back.status, POStatus.sent);
      expect(back.receivedDate, isNull);
    });

    for (final (what, had, l, rest, now, status) in [
      (
        'some came, the rest is coming',
        asked('a', 10),
        line('a', paid: 8),
        true,
        (10, 10, 8, 0, 0),
        POStatus.partial,
      ),
      (
        'some came, the rest is not',
        asked('a', 10),
        line('a', paid: 8),
        false,
        (10, 8, 8, 0, 0),
        POStatus.received,
      ),
      (
        'the rest came on another day',
        asked('a', 10, came: 8),
        line('a', paid: 2),
        false,
        (10, 10, 10, 0, 0),
        POStatus.received,
      ),
      (
        'more came than was asked',
        asked('a', 10),
        line('a', paid: 12),
        true,
        (10, 12, 12, 0, 0),
        POStatus.received,
      ),
      (
        'a free piece fills nothing',
        asked('a', 10),
        line('a', paid: 8, free: 1),
        true,
        (10, 11, 9, 1, 0),
        POStatus.partial,
      ),
      (
        'a broken piece came, and is not to come again',
        asked('a', 10),
        line('a', paid: 10, broken: 1),
        true,
        (10, 9, 9, 0, 1),
        POStatus.received,
      ),
      (
        'all of it broken',
        asked('a', 2),
        line('a', paid: 2, broken: 2),
        false,
        (2, 0, 0, 0, 2),
        POStatus.received,
      ),
      (
        'billed and not in the cart',
        asked('a', 10),
        line('a', paid: 10, missing: 3),
        true,
        (10, 10, 7, 0, 0),
        POStatus.partial,
      ),
      (
        'it had all come before',
        asked('a', 10, came: 10),
        line('a', paid: 2),
        false,
        (10, 12, 12, 0, 0),
        POStatus.received,
      ),
    ]) {
      test('$what, and off again', () {
        final before = order([had]);
        final (order: after, :steps) = goodsOntoOrder(
          before,
          van([l], rest: rest),
          at: day,
        );
        expect(row(after.items.single), now);
        expect(after.status, status);
        // Still to come is what it always was: asked for and not here.
        final open =
            after.items.single.quantity - after.items.single.receivedQuantity;
        expect(open, greaterThanOrEqualTo(0));

        final back = goodsOffOrder(after, steps, at: day).items.single;
        expect(back.quantity, had.quantity);
        expect(back.receivedQuantity, had.receivedQuantity);
        expect((back.freeQuantity, back.brokenQuantity), (0, 0));
      });
    }

    test('something nobody asked for is on the order, asked 0', () {
      final (order: after, :steps) = goodsOntoOrder(
        order([asked('a', 1)]),
        van([line('a', paid: 1), line('new', paid: 5, amount: 60)]),
        at: day,
      );
      expect(row(after.items.last), (0, 5, 5, 0, 0));
      expect(after.items.last.unitPrice, 12);
      expect(after.status, POStatus.received);
      final back = goodsOffOrder(after, steps, at: day);
      expect(back.items.map((i) => i.productId), ['a']);
    });

    test('one product on two lines of the order', () {
      final (order: after, :steps) = goodsOntoOrder(
        order([asked('a', 10), asked('b', 1), asked('a', 5)]),
        van([line('a', paid: 12, free: 2, broken: 1), line('b', paid: 1)]),
        at: day,
      );
      expect(after.items.fold(0, (n, i) => n + i.receivedQuantity), 13 + 1);
      expect(after.items[0].receivedQuantity, 10);
      expect(row(after.items[2]), (5, 3, 3, 2, 1));
      final back = goodsOffOrder(after, steps, at: day);
      expect([for (final i in back.items) i.quantity], [10, 1, 5]);
      expect([for (final i in back.items) i.receivedQuantity], [0, 0, 0]);
    });

    test('taking the first van off leaves the second one alone', () {
      final (order: first, :steps) = goodsOntoOrder(
        order([asked('a', 10)]),
        van([line('a', paid: 4)], rest: true),
        at: day,
      );
      final (order: second, steps: _) = goodsOntoOrder(
        first,
        van([line('a', paid: 5, amount: 60)], rest: true),
        at: day,
      );
      final back = goodsOffOrder(second, steps, at: day);
      expect(row(back.items.single), (10, 10, 5, 0, 0));
      expect(back.items.single.unitPrice, 12, reason: 'the second van said it');
      expect(back.status, POStatus.partial);
    });

    test('a list nobody had sent is not a sent one afterwards', () {
      final draft = order([asked('a', 1)], status: POStatus.draft);
      final (order: after, :steps) = goodsOntoOrder(
        draft,
        van([line('a', paid: 1)]),
        at: day,
      );
      final back = goodsOffOrder(after, steps, at: day, before: draft.status);
      expect(back.status, POStatus.draft);
    });

    test('a note of something new is on no order', () {
      final (order: after, steps: _) = goodsOntoOrder(
        order([asked('a', 1)]),
        van([line('a', paid: 1), line('', paid: 3)]),
        at: day,
      );
      expect(after.items, hasLength(1));
    });

    test('an order in the database keeps its old shape until goods come', () {
      final item = asked('a', 3);
      expect(item.toMap().keys, isNot(contains('askedQuantity')));
      expect(POItem.fromMap(item.toMap()).asked, 3);
      final late = POItem.fromMap(
        asked('a', 8).copyWith(askedQuantity: 0, brokenQuantity: 2).toMap(),
      );
      expect((late.asked, late.brokenQuantity), (0, 2));
    });
  });

  test('a delivery waits on the device and comes back the same', () {
    final day = DateTime(2026, 12, 25, 11);
    final goods = GoodsIn(
      id: 'g',
      place: 'Shop',
      lines: [
        line('a', paid: 10, free: 1, broken: 2, missing: 1, amount: 45.5),
        line('b', paid: 1, place: 'Godown', rate: 5),
      ],
      at: day,
      vendorId: 'v',
      orderId: 'o',
      orderSeen: 4,
      restIsComing: true,
      bill: GoodsBill(total: 99.5, date: day, paid: 9, otherState: true),
      tax: const GoodsTax(onBills: true, usualRate: 5, inCosts: false),
      byName: 'Raju',
      pricesLeft: true,
    );
    expect(GoodsIn.fromMap(goods.toMap()).toMap(), goods.toMap());
    expect((goods.things, goods.pieces, goods.broken), (2, 9, 2));
  });
}
