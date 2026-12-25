import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/plan_limits.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/services/give_back_service.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/shop_money.dart';
import 'package:stock_management/utils/give_back.dart';
import 'package:stock_management/utils/khata.dart';

import '../helpers/book_shop.dart';

/// Broken, old and wrong goods on their way back to a supplier: what leaves the
/// shelf, what is owed, and what is in the drawer.
void main() {
  late BookShop shop;
  late GiveBackService backs;

  setUp(() async {
    shop = BookShop();
    backs = shop.data.giveBacks;
    await shop.product('soap', at: {'Shop': 23, 'Godown': 5}, cost: 30);
    await shop.product('oil', at: {'Shop': 12}, cost: 149);
  });

  // --- Doing ----------------------------------------------------------------

  ToGiveBack soaps(
    int many, {
    String id = 's:1',
    BackWhy why = BackWhy.broken,
    String place = 'Shop',
    String of = 'soap',
  }) => ToGiveBack(
    id: id,
    productId: of,
    name: of,
    quantity: many,
    why: why,
    place: place,
    unit: 'pcs',
  );

  Future<StockNow> lay(List<ToGiveBack> things, {String supplier = 'gupta'}) =>
      backs.layDown(
        supplierId: supplier,
        supplierName: supplier.isEmpty ? '' : '$supplier ji',
        things: things,
        startPlace: 'Shop',
        userId: 'raju',
        userName: 'Raju',
      );

  Future<StockNow> took(
    Map<String, int> pieces,
    Gave gave, {
    double amount = 0,
    String bill = '',
    String id = 'took_1',
    String method = 'cash',
    String place = '',
  }) async => backs.theyTook(
    TheyTook(
      id: id,
      supplierId: 'gupta',
      supplierName: 'gupta ji',
      pieces: pieces,
      gave: gave,
      amount: amount,
      method: method,
      place: place,
      bill: bill.isEmpty ? null : await shop.bill(bill),
    ),
    startPlace: 'Shop',
    userId: 'asha',
    userName: 'Asha',
  );

  Future<StockNow> undo([String id = 'took_1']) =>
      backs.undo(id, userId: 'asha', userName: 'Asha');

  /// Gupta's bill for 24 soaps and 12 oils: 720 + 1,788.
  Future<String> bill({double paid = 0, double gst = 0}) async {
    final id = (await shop.save(
      BookShop.paper([
        BookShop.line('soap', 24, 30, tax: gst),
        BookShop.line('oil', 12, 149, tax: gst),
      ]),
    ))!;
    if (paid > 0) {
      await shop.data.recordPaymentOnInvoice(
        id,
        PaymentRecord(
          id: 'p1',
          amount: paid,
          date: DateTime.now(),
          method: 'cash',
        ),
      );
    }
    // The bill brought goods. What stands on the shelf is said here.
    await shop.product('soap', at: {'Shop': 23, 'Godown': 5}, cost: 30);
    await shop.product('oil', at: {'Shop': 12}, cost: 149);
    for (final row in (await shop.col('transactions').get()).docs) {
      await row.reference.delete();
    }
    return id;
  }

  // --- Looking --------------------------------------------------------------

  Future<List<String>> pile([String supplier = 'gupta']) async {
    final data = await shop.one('returns', pileIdOf(supplier));
    return [
      for (final line in data['items'] as List? ?? const [])
        '${line['quantity']} ${line['productId']} ${line['condition']}',
    ];
  }

  Future<ReturnModel> visit([String id = 'took_1']) async =>
      ReturnModel.fromMap(await shop.one('returns', id), id);

  Future<KhataView> khata() async {
    final data = await shop.one('khata', 'gupta');
    return KhataView(
      papers: [
        for (final doc in (await shop.col('invoices').get()).docs)
          if (InvoiceModel.fromMap(doc.data(), doc.id) case final paper
              when paper.isVendorSide)
            paper,
      ],
      khata: data.isEmpty ? null : KhataModel.fromMap(data, 'gupta'),
      receipts: [
        for (final doc in (await shop.col('receipts').get()).docs)
          ReceiptModel.fromMap(doc.data(), doc.id),
      ],
    );
  }

  /// What the shop owes them. The page of the khata has to end on the same, and
  /// nothing on it may be without a paper behind it.
  Future<double> owed() async {
    final view = await khata();
    final lines = view.lines;
    if (lines.any((l) => l.kind == KhataLineKind.forward)) {
      throw StateError('A line that nobody can explain: ${lines.first.counts}');
    }
    final last = lines.isEmpty ? 0 : lines.last.left;
    if (toPaise(view.owed) != last) {
      throw StateError('owed ${view.owed}, the page says $last');
    }
    return view.owed;
  }

  /// Money that came into the drawer less what went out, by way of paying.
  Future<Map<String, double>> money() async {
    final view = await khata();
    final sums = <String, double>{};
    for (final m in shopMoney(bills: view.papers, slips: view.receipts)) {
      sums[m.way] = (sums[m.way] ?? 0) + m.amount;
    }
    return sums;
  }

  Future<void> refused(Future<Object?> work, String words) => expectLater(
    work,
    throwsA(
      isA<GiveBackException>().having(
        (e) => e.message,
        'words',
        contains(words),
      ),
    ),
  );

  // --- Onto the pile --------------------------------------------------------

  group('laid on the pile', () {
    test('it leaves its shelf once, and nobody bought it', () async {
      final now = await lay([soaps(2)]);
      expect(now, {
        'soap': {'Shop': 21, 'Godown': 5},
      });
      expect(await shop.shelf('soap'), {'Shop': 21, 'Godown': 5});
      expect(await pile(), ['2 soap broken']);
      expect(await shop.history(), [
        '-2 soap at Shop, Back to the supplier, broken',
      ]);
      final row = (await shop.all('transactions')).single;
      expect((row['vendorId'], row['vendorName']), ('gupta', 'gupta ji'));
      final report = await shop.report();
      expect((report.revenue, report.damageLoss), (0, 0));

      // The answer was lost and it is sent again, or the button pressed twice.
      expect(await lay([soaps(2)]), isEmpty);
      expect(await shop.shelf('soap'), {'Shop': 21, 'Godown': 5});
      expect(await pile(), ['2 soap broken']);
    });

    test('an answer that got lost counts once', () async {
      shop.db.losesAnswer = true;
      await expectLater(lay([soaps(2)]), throwsA(isA<FirebaseException>()));
      await lay([soaps(2)]);
      expect(await shop.shelf('soap'), {'Shop': 21, 'Godown': 5});
      expect(await pile(), ['2 soap broken']);
    });

    test('two phones find the same pile', () async {
      shop.db.meanwhile = () =>
          lay([soaps(1, id: 's:2', why: BackWhy.old, of: 'oil')]);
      await lay([soaps(2)]);
      expect(await pile(), ['1 oil expired', '2 soap broken']);
      expect(await shop.all('returns'), hasLength(1));
      expect(await shop.shelf('oil'), {'Shop': 11});
    });

    test('each supplier has their own', () async {
      await lay([soaps(1)]);
      await lay([soaps(1, id: 's:2')], supplier: 'verma');
      expect(await pile(), ['1 soap broken']);
      expect(await pile('verma'), ['1 soap broken']);
    });

    test('not more than stands there, nor what is kept for somebody', () async {
      await refused(lay([soaps(24)]), 'Only 23 of soap can leave Shop now.');
      // Two lines of the same thing count together.
      await refused(
        lay([soaps(20), soaps(4, id: 's:2')]),
        'Only 3 of soap can leave Shop',
      );
      await shop.product('soap', at: {'Shop': 5}, aside: {'Shop': 4}, cost: 30);
      await refused(lay([soaps(2)]), 'Only 1 of soap');
      await refused(lay([soaps(0)]), 'Write how many');
      await refused(lay([soaps(1)], supplier: ''), 'Choose the supplier');
      await refused(lay([soaps(1, of: 'gone')]), 'not in your products');
      expect(await pile(), isEmpty);
      expect(await shop.history(), isEmpty);
    });

    test('what is counted in another unit now is left alone', () async {
      await shop.product(
        'soap',
        at: {'Shop': 230},
        more: {'baseUnit': 'g', 'unit': 'g'},
      );
      await refused(lay([soaps(2)]), 'counted in g now, not in pcs');
    });

    test('back on the shelf, it was never away', () async {
      await lay([soaps(3, place: 'Godown')]);
      await backs.takeOff(
        supplierId: 'gupta',
        supplierName: 'gupta ji',
        lineId: 's:1',
        pieces: 1,
        startPlace: 'Shop',
        userId: 'raju',
        userName: 'Raju',
      );
      expect(await pile(), ['2 soap broken']);
      expect(await shop.shelf('soap'), {'Shop': 23, 'Godown': 3});
      final report = await shop.report();
      expect((report.revenue, report.damageLoss), (0, 0));
    });

    test('thrown away it is a loss, and leaves the shelf only once', () async {
      Future<StockNow> bin(int many) => backs.takeOff(
        supplierId: 'gupta',
        supplierName: 'gupta ji',
        lineId: 's:1',
        pieces: many,
        startPlace: 'Shop',
        userId: 'raju',
        userName: 'Raju',
        throwAway: true,
      );
      await lay([soaps(3)]);
      await refused(bin(4), 'Only 3');
      await bin(3);
      expect(await pile(), isEmpty);
      expect(await shop.shelf('soap'), {'Shop': 20, 'Godown': 5});
      expect((await shop.report()).damageLoss, 90);
      await refused(bin(1), 'has just changed');
    });

    test(
      'a pile finished in an app from before stays, a new one begins',
      () async {
        await lay([soaps(2)]);
        await shop.col('returns').doc(pileIdOf('gupta')).update({
          'status': 'processed',
          'refundAmount': 60,
        });
        await lay([soaps(1, id: 's:2')]);
        await lay([soaps(1, id: 's:3')]);
        expect(await shop.all('returns'), hasLength(2));
        final next = pileIdOf('gupta', number: 2);
        expect((await visit(next)).pieces, 2);
        final before = await visit(pileIdOf('gupta'));
        expect(
          (before.status, before.refundAmount),
          (ReturnStatus.processed, 60),
        );
        expect(before.pieces, 2);
        await took({'s:2': 1}, Gave.goods);
        expect((await visit(next)).pieces, 1);
      },
    );

    test('what they say it is worth, not what the bill says', () async {
      final id = await bill();
      await lay([soaps(2)]);
      await took({'s:1': 2}, Gave.less, amount: 45.5, bill: id);
      expect(await owed(), 2462.5);
      final note = await shop.bill('took_1');
      expect(note.grandTotal, 45.5);
      expect(note.items.single.lineTotal, closeTo(45.5, .001));
    });

    test('with GST: the note takes the tax back too', () async {
      final id = await bill(gst: 18);
      await lay([soaps(1)]);
      final worth = BackWorth(bills: [await shop.bill(id)], costOf: (_) => 0);
      final item = ReturnItem(productId: 'soap', quantity: 1);
      expect(worth.of(item), 35.4);
      await took({'s:1': 1}, Gave.less, amount: 35.4, bill: id);
      final note = await shop.bill('took_1');
      expect((note.grandTotal, note.totalTax), (35.4, 5.4));
      expect((note.cgstTotal, note.sgstTotal), (2.7, 2.7));
      expect(await owed(), closeTo(2959.44 - 35.4, .001));
    });

    test('more than the bill has open: they owe the rest', () async {
      final id = await bill(paid: 2500);
      expect(await owed(), 8);
      await lay([soaps(1)]);
      await took({'s:1': 1}, Gave.less, amount: 30, bill: id);
      expect(await owed(), -22);
      final now = await shop.bill(id);
      expect((now.creditedAmount, now.outstanding), (8, 0));
      expect(now.status, InvoiceStatus.paid);
      final book = await shop.one('khata', 'gupta');
      expect((book['kept'], book['side']), (22, 'supplier'));
      // The next bill is that much smaller, with the next money.
      final next = await shop.save(
        BookShop.paper([BookShop.line('soap', 10, 30)], number: 'B-2'),
      );
      expect(await owed(), 278);
      await KhataService(companyId: 'c1', firestore: shop.db).takeMoney(
        TakeMoney(
          receiptId: 'r1',
          party: const KhataParty(
            id: 'gupta',
            name: 'gupta ji',
            side: KhataSide.supplier,
          ),
          ways: const [MoneyWay('cash', 278)],
          openBillIds: [next!],
          takenBy: const KhataActor(userId: 'asha', userName: 'Asha'),
          at: DateTime.now(),
          owedOnScreen: 278,
        ),
        actor: const KhataActor(userId: 'asha', userName: 'Asha'),
      );
      expect(await owed(), 0);
    });

    test('money: it is in the drawer, and what is owed stays', () async {
      final id = await bill(paid: 1000);
      await lay([soaps(1)]);
      await took({'s:1': 1}, Gave.money, amount: 30, bill: id, method: 'upi');
      expect(await owed(), 1508);
      // 1,000 went out in cash, 30 came in by UPI.
      expect(await money(), {'cash': -1000, 'upi': 30});
      expect((await shop.bill(id)).creditedAmount, 0);
      final slip = await shop.one('receipts', 'took_1');
      expect((slip['kind'], slip['side']), ('givenBack', 'supplier'));
      expect(slip['amount'], 30);
      final lines = (await khata()).lines;
      // The payment of that day stands on the line of the bill.
      expect(lines.skip(1).map((l) => (l.kind, l.gave, l.got)), [
        (KhataLineKind.back, 0, 3000),
        (KhataLineKind.moneyBack, 3000, 0),
      ]);
    });

    test('and no bill of theirs is in here', () async {
      await lay([soaps(2)]);
      await took({'s:1': 2}, Gave.less, amount: 60);
      expect(await owed(), -60);
      final note = await shop.bill('took_1');
      expect((note.grandTotal, note.creditedInvoiceId), (60, ''));
      expect(note.vendorName, 'gupta ji');
      await lay([soaps(1, id: 's:2')]);
      await took({'s:2': 1}, Gave.money, amount: 30, id: 'took_2');
      expect(await owed(), -60);
      expect(await money(), {'cash': 30});
    });

    test('new ones: they are on the shelf, and no money moves', () async {
      final id = await bill();
      await lay([soaps(2)]);
      final now = await took({'s:1': 2}, Gave.goods, place: 'Godown', bill: id);
      expect(now, {
        'soap': {'Shop': 21, 'Godown': 7},
      });
      expect(await shop.shelf('soap'), {'Shop': 21, 'Godown': 7});
      expect(await owed(), 2508);
      expect(await shop.cost('soap'), 30);
      expect((await shop.history()).last, contains('+2 soap at Godown, New'));
      expect((await visit()).place, 'Godown');
      expect(await shop.all('invoices'), hasLength(1));
    });

    test('nothing: then it is a loss', () async {
      final id = await bill();
      await lay([soaps(2)]);
      await took({'s:1': 2}, Gave.nothing, bill: id);
      expect(await owed(), 2508);
      expect((await shop.report()).damageLoss, 60);
      expect(await shop.shelf('soap'), {'Shop': 21, 'Godown': 5});
      await refused(undo(), 'a loss already');
    });

    test('some of it, and the rest goes on waiting', () async {
      final id = await bill();
      await lay([soaps(3), soaps(1, id: 's:2', of: 'oil', why: BackWhy.wrong)]);
      await took({'s:1': 2}, Gave.less, amount: 60, bill: id);
      expect(await pile(), ['1 soap broken', '1 oil wrong']);
      await refused(
        took({'s:1': 2}, Gave.less, amount: 60, bill: id, id: 'took_2'),
        'has just changed',
      );
      await took({'s:1': 1, 's:2': 1}, Gave.less, amount: 179, id: 'took_3');
      expect(await pile(), isEmpty);
    });

    test('later: they still owe for it until somebody says what', () async {
      final id = await bill();
      await lay([soaps(2)]);
      await took({'s:1': 2}, Gave.open);
      expect(await pile(), isEmpty);
      expect(await owed(), 2508);
      expect((await visit()).status, ReturnStatus.approved);

      Future<void> settle(Gave gave, double amount) async => backs.settle(
        'took_1',
        TheyTook(
          id: 'took_1',
          supplierId: 'gupta',
          supplierName: 'gupta ji',
          pieces: const {},
          gave: gave,
          amount: amount,
          bill: await shop.bill(id),
        ),
        startPlace: 'Shop',
        userId: 'asha',
        userName: 'Asha',
      );
      await settle(Gave.less, 60);
      expect(await owed(), 2448);
      expect((await visit()).status, ReturnStatus.processed);
      // On two phones at once.
      await settle(Gave.less, 60);
      expect(await owed(), 2448);
      expect(await shop.all('invoices'), hasLength(2));
    });

    test('0, less than 0 and nothing at all are refused', () async {
      final id = await bill();
      await lay([soaps(2)]);
      await refused(took({'s:1': 2}, Gave.less, bill: id), 'above 0');
      await refused(
        took({'s:1': 2}, Gave.money, amount: -5, bill: id),
        'above 0',
      );
      await refused(took({}, Gave.less, amount: 5, bill: id), 'Choose what');
      await refused(took({'s:1': 0}, Gave.less, amount: 5), 'Choose what');
      await refused(took({'s:1': 3}, Gave.less, amount: 5), 'just changed');
      expect(await pile(), ['2 soap broken']);
      expect(await owed(), 2508);
    });

    test('nothing comes off a bill that was cancelled since', () async {
      final id = await bill();
      final seen = await shop.bill(id);
      await lay([soaps(1)]);
      await shop.cancel(id, leaveGoods: true);
      await backs.theyTook(
        TheyTook(
          id: 'took_1',
          supplierId: 'gupta',
          supplierName: 'gupta ji',
          pieces: const {'s:1': 1},
          gave: Gave.less,
          amount: 30,
          bill: seen,
        ),
        startPlace: 'Shop',
        userId: 'asha',
        userName: 'Asha',
      );
      expect((await shop.bill(id)).creditedAmount, 0);
      expect(await owed(), -30);
    });

    test(
      'a plan without room for the note says so, and keeps the pile',
      () async {
        final id = await bill();
        await lay([soaps(1)]);
        await shop.company.update({
          'counts': {PlanLimitKeys.invoices: 5},
        });
        final full = GiveBackService(
          companyId: 'c1',
          firestore: shop.db,
          plan: const CompanyPlan(limitOverrides: {PlanLimitKeys.invoices: 5}),
        );
        final ask = TheyTook(
          id: 'took_1',
          supplierId: 'gupta',
          supplierName: 'gupta ji',
          pieces: const {'s:1': 1},
          gave: Gave.less,
          amount: 30,
          bill: await shop.bill(id),
        );
        await expectLater(
          full.theyTook(ask, startPlace: 'Shop', userId: 'a', userName: 'A'),
          throwsA(isA<PlanLimitException>()),
        );
        expect(await pile(), ['1 soap broken']);
        expect(await owed(), 2508);
      },
    );
  });

  // --- It was a mistake -----------------------------------------------------

  group('taken back', () {
    for (final (name, gave, amount) in [
      ('less to pay', Gave.less, 60.0),
      ('money', Gave.money, 60.0),
      ('new ones', Gave.goods, 0.0),
      ('not said yet', Gave.open, 0.0),
    ]) {
      test('$name: all is as it was before', () async {
        final id = await bill(paid: 2480);
        await lay([soaps(2)]);
        await took({'s:1': 2}, gave, amount: amount, bill: id);
        await undo();
        expect(await pile(), ['2 soap broken']);
        expect(await owed(), 28);
        expect(await money(), {'cash': -2480});
        expect(await shop.shelf('soap'), {'Shop': 21, 'Godown': 5});
        final now = await shop.bill(id);
        expect((now.creditedAmount, now.outstanding), (0, 28));
        expect((await visit()).status, ReturnStatus.rejected);
        final report = await shop.report();
        expect((report.revenue, report.damageLoss), (0, 0));
        // Pressed twice.
        await undo();
        expect(await pile(), ['2 soap broken']);
        // And they take it another day.
        await took({'s:1': 2}, Gave.less, amount: 60, bill: id, id: 'took_9');
        expect(await owed(), -32);
      });
    }

    test('not when what they gave has paid a later bill', () async {
      await lay([soaps(2)]);
      await took({'s:1': 2}, Gave.less, amount: 60);
      final next = await bill();
      await KhataService(companyId: 'c1', firestore: shop.db).useKept(
        TakeMoney(
          receiptId: 'r1',
          party: const KhataParty(
            id: 'gupta',
            name: 'gupta ji',
            side: KhataSide.supplier,
          ),
          ways: const [],
          openBillIds: [next],
          takenBy: const KhataActor(userId: 'asha', userName: 'Asha'),
          at: DateTime.now(),
        ),
        actor: const KhataActor(userId: 'asha', userName: 'Asha'),
      );
      expect(await owed(), 2448);
      await refused(undo(), 'used for a later bill');
      expect(await owed(), 2448);
      expect(await pile(), isEmpty);
    });

    test('not when the new ones are sold', () async {
      await lay([soaps(2)]);
      await took({'s:1': 2}, Gave.goods);
      await shop.product('soap', at: {'Shop': 1}, cost: 30);
      await refused(undo(), 'sold already');
      expect(await pile(), isEmpty);
    });

    test('after its money slip was struck through in the khata', () async {
      await lay([soaps(2)]);
      await took({'s:1': 2}, Gave.money, amount: 60);
      const asha = KhataActor(userId: 'asha', userName: 'Asha');
      await KhataService(
        companyId: 'c1',
        firestore: shop.db,
      ).takeBack(receiptId: 'took_1', actor: asha);
      // They gave no money after all, and owe it.
      expect(await owed(), -60);
      await undo();
      expect(await owed(), 0);
      expect(await money(), isEmpty);
    });

    test('its note cannot be called off by itself', () async {
      final id = await bill();
      await lay([soaps(1)]);
      await took({'s:1': 1}, Gave.less, amount: 30, bill: id);
      expect(await shop.cancel('took_1'), isFalse);
      expect(shop.billing.errorMessage, contains('page of the supplier'));
      expect(await owed(), 2478);
    });
  });
}
