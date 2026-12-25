import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/shop_money.dart';
import 'package:stock_management/utils/bill_sums.dart';
import 'package:stock_management/utils/give_back.dart';
import 'package:stock_management/utils/khata.dart';
import 'package:stock_management/utils/sale_refund.dart';

import '../helpers/book_shop.dart';

/// Goods of a bill come back: the stock, the money, the bill, the khata and the
/// order all change in one step, once, and to the paisa.
void main() {
  late BookShop shop;
  late CounterSaleService bills;

  setUp(() async {
    shop = BookShop();
    bills = CounterSaleService(companyId: 'c1', firestore: shop.db);
    await shop.product('oil', at: {'Shop': 20, 'Godown': 30}, cost: 100);
    await shop.product('tea', at: {'Shop': 20}, cost: 40);
  });

  InvoiceItem oil(int n, {String place = 'Shop'}) =>
      BookShop.line('oil', n, 120, place: place);
  InvoiceItem tea(int n) => BookShop.line('tea', n, 60, place: 'Shop');

  /// A bill of [lines], with [paid] of it in cash.
  Future<InvoiceModel> sold(
    List<InvoiceItem> lines, {
    double paid = 0,
    double letGo = 0,
    double discount = 0,
    double tax = 0,
    String who = 'asha',
    String id = 'b1',
  }) async {
    // Added up as the app does it.
    final paper = withSums(
      BookShop.paper(
        [for (final line in lines) line.copyWith(taxRate: tax)],
        customer: who,
        number: '',
      ).copyWith(id: id, customerName: 'Asha', discountAmount: discount),
      shop: const BillingSettings(),
      roundsOff: false,
    );
    final now = paper.invoiceDate;
    final bill = paid <= 0 && letGo <= 0
        ? paper
        : billAfter(
            paper,
            add: [
              if (paid > 0) PaymentRecord(id: 'p-$id', amount: paid, date: now),
            ],
            letGo: toPaise(letGo),
            now: now,
          );
    return (await bills.post(
      invoice: bill,
      saleId: id,
      invoicePrefix: 'INV',
      defaultLocation: 'Shop',
      actingUserId: 'u1',
      actingUserName: 'Ravi',
    )).invoice;
  }

  Future<List<InvoiceModel>> notes(String bill) async => [
    for (final doc in (await shop.col('invoices').get()).docs)
      if (InvoiceModel.fromMap(doc.data(), doc.id) case final note
          when note.isCreditNote && note.creditedInvoiceId == bill)
        note,
  ];

  /// Brings [many] back, by the line of the bill, as somebody who has just opened
  /// the bill sees it.
  Future<InvoiceModel> back(
    InvoiceModel bill,
    Map<int, int> many, {
    String id = 'r1',
    bool keep = false,
    Map<int, int> broken = const {},
    String place = '',
    bool look = true,
    bool order = false,
    ReturnModel? asked,
    Map<String, ({String id, String name})> goesBack = const {},
  }) async {
    final now = look ? await shop.bill(bill.id) : bill;
    return bills.refund(
      source: now,
      quote: quoteRefund(
        source: now,
        lines: refundableLines(now, look ? await notes(bill.id) : const []),
        quantities: many,
      ),
      refundId: id,
      method: 'cash',
      keep: keep,
      broken: broken,
      goesBack: goesBack,
      place: place,
      defaultLocation: 'Shop',
      userId: 'u2',
      userName: 'Meena',
      updateOrder: order,
      asked: asked,
    );
  }

  Future<KhataModel?> khata() async {
    final data = await shop.one('khata', 'asha');
    return data.isEmpty ? null : KhataModel.fromMap(data, 'asha');
  }

  /// What the pages say afterwards: what they owe, and the last line of the khata.
  Future<(double, double)> stands() async {
    final papers = [
      for (final doc in (await shop.col('invoices').get()).docs)
        InvoiceModel.fromMap(doc.data(), doc.id),
    ];
    final now = await khata();
    final lines = khataLines(papers: papers, khata: now);
    expect(
      lines.where((l) => l.kind == KhataLineKind.forward),
      isEmpty,
      reason: 'every line of the khata is explained',
    );
    return (
      owes(bills: papers.where((p) => p.isSales), khata: now),
      fromPaise(lines.last.left),
    );
  }

  Future<double> cashOut() async => shopMoney(
    bills: [
      for (final doc in (await shop.col('invoices').get()).docs)
        InvoiceModel.fromMap(doc.data(), doc.id),
    ],
  ).where((m) => m.amount < 0).fold<double>(0, (sum, m) => sum - m.amount);

  Matcher says(String words) => throwsA(
    isA<CounterSaleException>().having(
      (e) => e.message,
      'words',
      contains(words),
    ),
  );

  test('a part of a line, twice, and then the rest', () async {
    // 10 x 33.33 with 18% on top and 7 off: nothing comes out even.
    final bill = await sold(
      [BookShop.line('oil', 10, 33.33, place: 'Shop'), tea(3)],
      paid: 597.43,
      tax: 18,
      discount: 7,
    );
    final all = toPaise(bill.grandTotal);
    expect((all, bill.outstanding), (59743, 0));

    final first = await back(bill, {0: 3});
    final second = await back(bill, {0: 2}, id: 'r2');
    expect(await shop.shelf('oil'), {'Shop': 15, 'Godown': 30});
    // Two pieces are two thirds of three, to the paisa.
    expect(second.grandTotal, closeTo(first.grandTotal * 2 / 3, .011));
    final third = await back(bill, {0: 5, 1: 3}, id: 'r3');
    expect(
      [first, second, third].fold(0, (sum, n) => sum + toPaise(n.amountPaid)),
      all,
    );
    expect(await shop.shelf('oil'), {'Shop': 20, 'Godown': 30});
    expect(await shop.shelf('tea'), {'Shop': 20});
    final now = await shop.bill('b1');
    expect((now.outstanding, toPaise(now.creditedAmount)), (0, all));
    expect(await stands(), (0, 0));
    final left = refundableLines(now, await notes('b1'));
    expect([for (final line in left) line.left], [0, 0]);
  });

  group('the money of a paid bill', () {
    test('is given back', () async {
      final bill = await sold([oil(5)], paid: 600);
      final note = await back(bill, {0: 2});
      expect((note.invoiceNumber, note.amountPaid), ('CN-0001', 240));
      expect(await cashOut(), 240);
      expect(await khata(), isNull);
      expect(await stands(), (0, 0));
    });

    test('or stays for the next bill, and pays it', () async {
      final bill = await sold([oil(5)], paid: 600);
      final note = await back(bill, {0: 2}, keep: true);
      expect(note.payments.single.method, 'advance');
      expect(await cashOut(), 0, reason: 'nothing left the drawer');
      expect((await khata())!.freeKept, 240);
      expect((await khata())!.partyName, 'Asha');
      expect(await stands(), (-240, -240));

      final next = await bills.post(
        invoice: BookShop.paper(
          [tea(5)],
          customer: 'asha',
          number: '',
        ).copyWith(id: 'b2'),
        saleId: 'b2',
        invoicePrefix: 'INV',
        defaultLocation: 'Shop',
        actingUserId: 'u1',
        actingUserName: 'Ravi',
        useKept: 240,
      );
      expect((next.invoice.amountPaid, next.invoice.outstanding), (240, 60));
      expect((await khata())!.kept, 0);
      expect(await stands(), (60, 60));
    });

    test('is kept once, also when the answer got lost', () async {
      final bill = await sold([oil(5)], paid: 600);
      final seen = await shop.bill(bill.id);
      shop.db.losesAnswer = true;
      await expectLater(
        back(seen, {0: 2}, keep: true, look: false),
        throwsException,
      );
      final note = await back(seen, {0: 2}, keep: true, look: false);
      expect(note.invoiceNumber, 'CN-0001');
      expect((await khata())!.kept, 240);
      expect(await shop.shelf('oil'), {'Shop': 17, 'Godown': 30});
    });

    test('is added to what is kept already, and to no deposit', () async {
      await shop.col('khata').doc('asha').set({
        'partyId': 'asha',
        'side': 'customer',
        'kept': 500.0,
        'keptFor': {'slip': 300.0},
        'oldLeft': 0,
      });
      final bill = await sold([oil(5)], paid: 600);
      await back(bill, {0: 1}, keep: true);
      final now = (await khata())!;
      expect((now.kept, now.freeKept), (620, 320));
      expect(now.keptFor, {'slip': 300.0});
    });

    test('cannot be kept for somebody nobody knows', () async {
      final bill = await sold([oil(5)], paid: 600, who: '');
      await expectLater(back(bill, {0: 2}, keep: true), says('Give it back'));
    });

    test('of a part paid bill settles what is open first', () async {
      final bill = await sold([oil(5)], paid: 500);
      final note = await back(bill, {0: 2}, keep: true);
      // 100 was open, so 140 of the 240 is theirs.
      expect((note.grandTotal, note.amountPaid), (240, 140));
      final now = await shop.bill('b1');
      expect((now.outstanding, now.status), (0, InvoiceStatus.paid));
      expect(await stands(), (-140, -140));
    });

    test('of a bill that nobody paid is only taken off', () async {
      final bill = await sold([oil(5)]);
      final note = await back(bill, {0: 2});
      expect(note.amountPaid, 0);
      expect(note.payments, isEmpty);
      expect(await stands(), (360, 360));
    });

    test('does not bring back what was let go', () async {
      final bill = await sold([oil(5)], paid: 580, letGo: 20, tax: 0);
      final all = await back(bill, {0: 5});
      // The goods are worth 600 to the GST office, and 580 were paid.
      expect((all.grandTotal, all.subtotal, all.amountPaid), (600, 600, 580));
      final now = await shop.bill('b1');
      expect(
        (now.creditedAmount, now.letGoAmount, now.outstanding),
        (600, 0, 0),
      );
    });

    test('for a half keeps the favour on the other half', () async {
      final bill = await sold([oil(5)], paid: 580, letGo: 20);
      final some = await back(bill, {0: 2});
      expect((some.grandTotal, some.amountPaid), (240, 240));
      expect((await shop.bill('b1')).letGoAmount, 20);
      final rest = await back(bill, {0: 3}, id: 'r2');
      expect((rest.grandTotal, rest.amountPaid), (360, 340));
      expect((await shop.bill('b1')).letGoAmount, 0);
    });
  });

  group('the goods', () {
    test(
      'go back to where each left from, or where somebody puts them',
      () async {
        final bill = await sold([oil(5, place: 'Godown')], paid: 600);
        await back(bill, {0: 2});
        expect(await shop.shelf('oil'), {'Shop': 20, 'Godown': 27});
        await back(bill, {0: 2}, id: 'r2', place: 'Shop');
        expect(await shop.shelf('oil'), {'Shop': 22, 'Godown': 27});
      },
    );

    test('that are broken wait for the van of who brought them', () async {
      final bill = await sold([oil(3), tea(5)], paid: 660);
      const gupta = (id: 'gupta', name: 'Gupta Traders');
      final note = await back(
        bill,
        {0: 2, 1: 1},
        broken: {0: 1},
        goesBack: {'oil': gupta, 'tea': gupta},
      );
      // The good ones are on their shelf. The broken one came and went.
      expect(await shop.shelf('oil'), {'Shop': 18, 'Godown': 30});
      expect(await shop.shelf('tea'), {'Shop': 16});
      expect(
        await shop.history(),
        contains(
          '-1 oil at Shop, Back to the supplier, came back broken, '
          '${note.invoiceNumber}',
        ),
      );
      final pile = await shop.one('returns', pileIdOf('gupta'));
      final line = (pile['items'] as List).single as Map;
      expect((line['productId'], line['quantity']), ('oil', 1));
      expect((line['condition'], line['price']), ('broken', 100));
      expect(line['lineId'], startsWith('c:'));
      expect((await shop.report()).damageLoss, 0);
    });

    test('that are broken are written off, and count as a loss', () async {
      final bill = await sold([oil(5), tea(2)], paid: 720);
      await back(bill, {0: 2, 1: 1}, broken: {0: 2});
      expect(await shop.shelf('oil'), {'Shop': 15, 'Godown': 30});
      expect(await shop.shelf('tea'), {'Shop': 19});
      expect((await shop.history()).skip(2).toSet(), {
        '+2 oil at Shop, Returned, CN-0001 for INV #INV-0001',
        'damage 2 oil at Shop, Came back broken, CN-0001',
        '+1 tea at Shop, Returned, CN-0001 for INV #INV-0001',
      });
      final report = await shop.report();
      // Sold: 3 oil and 1 tea. Two oils of 100 are lost.
      expect((report.revenue, report.grossProfit), (420, 80));
      expect(report.damageLoss, 200);
    });

    test('can be good and broken on one line', () async {
      final bill = await sold([oil(5)], paid: 600);
      await back(bill, {0: 4}, broken: {0: 1});
      expect(await shop.shelf('oil'), {'Shop': 18, 'Godown': 30});
      expect((await shop.history()).skip(1).toSet(), {
        '+4 oil at Shop, Returned, CN-0001 for INV #INV-0001',
        'damage 1 oil at Shop, Came back broken, CN-0001',
      });
      expect((await shop.report()).damageLoss, 100);
    });

    test('are not there for money alone: nothing moves', () async {
      final bill = await sold([oil(5)], paid: 600);
      final note = await bills.refund(
        source: await shop.bill(bill.id),
        quote: quoteMoney(source: bill, amount: 50),
        refundId: 'r1',
        method: 'upi',
        defaultLocation: 'Shop',
        userId: 'u2',
        userName: 'Meena',
        reason: 'The price was wrong',
      );
      expect((note.grandTotal, note.amountPaid), (50, 50));
      expect((note.stockDeducted, note.notes), (false, 'The price was wrong'));
      expect(await shop.shelf('oil'), {'Shop': 15, 'Godown': 30});
      expect(await cashOut(), 50);
      expect(await stands(), (0, 0));
      // The goods can still come back, for what they were in the end.
      final all = await back(bill, {0: 5}, id: 'r2');
      expect((all.grandTotal, all.amountPaid), (550, 550));
      expect(await shop.shelf('oil'), {'Shop': 20, 'Godown': 30});
      expect(await stands(), (0, 0));
    });

    test('are back once: such a note is not cancelled', () async {
      final bill = await sold([oil(5)]);
      final note = await back(bill, {0: 2});
      expect(await shop.cancel(note.id), isFalse);
      expect(shop.billing.errorMessage, contains('back in your stock'));
      expect(await shop.shelf('oil'), {'Shop': 17, 'Godown': 30});
    });

    test('cannot come back twice from two phones', () async {
      final bill = await sold([oil(5)], paid: 600);
      final seen = await shop.bill(bill.id);
      shop.db.meanwhile = () => back(seen, {0: 5}, id: 'other', look: false);
      await expectLater(
        back(seen, {0: 5}, look: false),
        says('Somebody else has changed'),
      );
      expect(await shop.shelf('oil'), {'Shop': 20, 'Godown': 30});
      expect(await cashOut(), 600);
    });
  });

  group('a return that was asked for', () {
    Future<ReturnModel> asks(
      List<ReturnItem> items, {
      List<int> moved = const [],
    }) async {
      final now = DateTime.now();
      final asked = ReturnModel(
        id: 'ret-1',
        type: ReturnType.customerReturn,
        customerId: 'asha',
        customerName: 'Asha',
        items: items,
        status: ReturnStatus.approved,
        stockAppliedLines: moved,
        createdAt: now,
        updatedAt: now,
      );
      await shop.col('returns').doc(asked.id).set(asked.toMap());
      return asked;
    }

    test('is done in the same step, and once', () async {
      final bill = await sold([oil(5)], paid: 600);
      final asked = await asks([
        ReturnItem(productId: 'oil', productName: 'oil', quantity: 2),
        // Bought another time: it comes in without money.
        ReturnItem(productId: 'tea', productName: 'tea', quantity: 1),
      ]);
      await back(bill, {0: 2}, asked: asked);
      final done = ReturnModel.fromMap(
        await shop.one('returns', 'ret-1'),
        'ret-1',
      );
      expect((done.status, done.refundAmount), (ReturnStatus.processed, 240));
      expect(await shop.shelf('oil'), {'Shop': 17, 'Godown': 30});
      expect(await shop.shelf('tea'), {'Shop': 21});
      await expectLater(
        back(bill, {0: 1}, id: 'r2', asked: asked),
        says('done already'),
      );
      expect(await shop.shelf('oil'), {'Shop': 17, 'Godown': 30});
    });

    test('goes on where an app from before stopped', () async {
      final bill = await sold([oil(5), tea(2)], paid: 720);
      // The oil is on the shelf already, the tea is not.
      final asked = await asks(
        [
          ReturnItem(productId: 'oil', productName: 'oil', quantity: 2),
          ReturnItem(productId: 'tea', productName: 'tea', quantity: 1),
        ],
        moved: [0],
      );
      await back(bill, {0: 2, 1: 1}, asked: asked);
      expect(await shop.shelf('oil'), {'Shop': 15, 'Godown': 30});
      expect(await shop.shelf('tea'), {'Shop': 19});
      expect((await shop.bill('b1')).creditedAmount, 300);
    });

    test('its order knows what came back', () async {
      final order = await shop.promise({'oil': 5});
      final id = await shop.save(
        BookShop.paper([oil(5)], customer: 'mehta', number: '', promise: order),
      );
      await back(await shop.bill(id!), {0: 2}, order: true);
      final now = await shop.promised(order);
      expect(now.items.single.returnedQuantity, 2);
      expect(now.status, SOStatus.dispatched);
    });
  });

  test(
    'five hundred shops in a hurry: the money always comes out even',
    () async {
      final luck = Random(7);
      for (var round = 0; round < 500; round++) {
        final price = (luck.nextInt(99900) + 100) / 100;
        final many = luck.nextInt(9) + 1;
        final worth = InvoiceItem(
          productId: 'x',
          quantity: many,
          unitPrice: price,
        );
        final total = toPaise(worth.lineSubtotal);
        final paid = [0, total, luck.nextInt(total + 1)][luck.nextInt(3)];
        final letGo = luck.nextBool()
            ? min(total - paid, luck.nextInt(900))
            : 0;
        final now = DateTime(2026, 12, 25);
        var bill = InvoiceModel(
          id: 'b',
          customerId: 'asha',
          invoiceNumber: 'INV-1',
          status: InvoiceStatus.sent,
          items: [worth],
          subtotal: worth.lineSubtotal,
          grandTotal: fromPaise(total),
          invoiceDate: now,
          dueDate: now,
          createdAt: now,
          updatedAt: now,
        );
        bill = billAfter(
          bill,
          add: [
            if (paid > 0)
              PaymentRecord(id: 'p', amount: fromPaise(paid), date: now),
          ],
          letGo: letGo,
          now: now,
        );
        final notes = <InvoiceModel>[];
        var kept = 0, given = 0;
        while (true) {
          final lines = refundableLines(bill, notes);
          final left = lines.single.left;
          if (left == 0 || notes.length > 1 && luck.nextBool()) break;
          final q = quoteRefund(
            source: bill,
            lines: lines,
            quantities: {0: luck.nextInt(left) + 1},
          );
          final money = toPaise(q.moneyBack);
          expect(money, greaterThanOrEqualTo(0));
          final keep = luck.nextBool();
          keep ? kept += money : given += money;
          notes.add(
            bill.copyWith(
              id: 'n${notes.length}',
              invoiceType: InvoiceType.creditNote,
              linkedSalesOrderId: 'b',
              items: q.items,
              grandTotal: q.total,
              payments: [
                if (money > 0)
                  PaymentRecord(
                    id: 'r',
                    amount: q.moneyBack,
                    date: now,
                    method: keep ? 'advance' : 'cash',
                  ),
              ],
            ),
          );
          bill = bill.copyWith(
            creditedAmount: bill.creditedAmount + q.total - q.letGoBack,
            letGoAmount: bill.letGoAmount - q.letGoBack,
          );
        }
        final back = notes.fold(0, (sum, n) => sum + toPaise(n.grandTotal));
        // What they paid in the end is what the goods they keep cost, less what is
        // still open and what was let go of it.
        expect(
          paid - given - kept,
          closeTo(
            total -
                back -
                toPaise(bill.outstanding) -
                toPaise(bill.letGoAmount),
            1,
          ),
          reason: 'round $round',
        );
        if (refundableLines(bill, notes).single.left == 0) {
          expect(given + kept, paid, reason: 'all of it is back, round $round');
        }
      }
    },
  );
}
