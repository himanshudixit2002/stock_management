import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/services/bill_origin.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/slip_service.dart';

import '../helpers/book_shop.dart';

/// What becomes of a slip, its goods and its money when a bill is made: for the
/// person it is for, and for somebody else who wants the same thing.
void main() {
  late BookShop shop;
  late CounterSaleService bills;
  late SlipService slips;
  late KhataService khata;
  const sharma = KhataParty(id: 'sharma', name: 'Sharma ji');
  const ravi = KhataActor(userId: 'u1', userName: 'Ravi');

  setUp(() async {
    shop = BookShop();
    bills = CounterSaleService(companyId: 'c1', firestore: shop.db);
    slips = SlipService(companyId: 'c1', firestore: shop.db);
    khata = KhataService(companyId: 'c1', firestore: shop.db);
    await shop.product('saree', name: 'Saree', at: {'Shop': 3}, cost: 600);
    await shop.product('shirt', name: 'Shirt', at: {'Shop': 1}, cost: 250);
  });

  InvoiceItem saree(int n) => BookShop.line('saree', n, 920);
  InvoiceItem shirt(int n) => BookShop.line('shirt', n, 400);

  Future<void> tie(
    Map<String, int> goods, {
    String id = 's1',
    String who = 'Sharma ji',
    String customer = 'sharma',
  }) => slips.tie(
    SlipDraft(
      id: id,
      customerId: customer,
      customerName: who,
      place: 'Shop',
      goods: [
        for (final MapEntry(:key, :value) in goods.entries)
          SlipGoods(productId: key, name: key, quantity: value, price: 920),
      ],
    ),
    userId: 'u1',
    userName: 'Ravi',
  );
  Future<void> give(double amount, {String slip = 's1'}) => khata.takeMoney(
    TakeMoney(
      receiptId: 'r-$slip',
      party: sharma,
      ways: [MoneyWay('cash', amount)],
      openBillIds: const [],
      keepFor: slip,
      takenBy: ravi,
      at: DateTime(2026, 12, 22, 11),
    ),
    actor: ravi,
  );
  Future<List<Object?>> held() async {
    final now = await shop.one('khata', 'sharma');
    return [now['kept'], now['keptFor']];
  }

  Future<List<StockHoldModel>> lines() async => [
    for (final doc in (await shop.col('stockHolds').get()).docs)
      StockHoldModel.fromMap(doc.data(), doc.id),
  ];
  Future<List<NameSlip>> tied() async => NameSlip.of(await lines());

  Future<InvoiceModel> make(
    List<InvoiceItem> items, {
    String id = 'b1',
    String customer = 'sharma',
    String slip = 's1',
    Map<String, int> sold = const {},
    double useKept = 0,
    String by = 'Ravi',
    bool allowShort = false,
  }) async => (await bills.post(
    invoice: BookShop.paper(
      items,
      customer: customer,
      number: '',
    ).copyWith(id: id),
    saleId: id,
    invoicePrefix: 'INV',
    defaultLocation: 'Shop',
    actingUserId: 'u1',
    actingUserName: by,
    allowShortStock: allowShort,
    origin: slip.isEmpty && sold.isEmpty
        ? null
        : CounterOrigin(
            companyId: 'c1',
            firestore: shop.db,
            slipId: slip,
            sold: sold,
          ),
    useKept: useKept,
    keptSlipId: slip,
  )).invoice;

  group('the money given before', () {
    setUp(() => tie({'saree': 2, 'shirt': 1}));

    test('is on the bill, and the slip is done', () async {
      await give(500);
      final bill = await make([saree(2), shirt(1)], useKept: 500);
      expect(
        (bill.grandTotal, bill.amountPaid, bill.amountDue),
        (2240, 500, 1740),
      );
      expect(await held(), [0, isEmpty]);
      expect(await tied(), isEmpty);
      expect(await shop.shelf('saree'), {'Shop': 1});
      expect(await shop.aside('saree'), isEmpty);
    });

    test(
      'a part goes now: all of the money pays it, the rest stays tied',
      () async {
        await give(500);
        final bill = await make([saree(1)], useKept: 500);
        expect((bill.amountPaid, bill.amountDue), (500, 420));
        expect(await held(), [0, isEmpty]);
        expect((await tied()).single.pieces, 2);
      },
    );

    test('more than the part costs stays with the slip', () async {
      await give(1000);
      final bill = await make([shirt(1)], useKept: 1000);
      expect((bill.amountPaid, bill.status), (400, InvoiceStatus.paid));
      expect(await held(), [
        600,
        {'s1': 600},
      ]);
    });

    // It was meant for a slip that is not there any more, and no bill could use it.
    test('more than all of it costs is theirs for any bill', () async {
      await give(3000);
      final bill = await make([saree(2), shirt(1)], useKept: 3000);
      expect(bill.amountPaid, 2240);
      expect(await held(), [760, isEmpty]);
      await make([saree(1)], id: 'b2', slip: '', useKept: 760);
      expect(await held(), [0, isEmpty]);
    });

    test('not used on the last bill, it is theirs for the next', () async {
      await give(500);
      final bill = await make([saree(2), shirt(1)]);
      expect(bill.amountPaid, 0);
      expect(bill.payments, isEmpty);
      expect(await held(), [500, isEmpty]);
    });

    test('the khata names the bill of the same moment', () async {
      await give(500);
      await make([saree(1)], useKept: 200);
      final now = await shop.one('khata', 'sharma');
      final bill = await shop.one('invoices', 'b1');
      expect(now['lastBill'], 'b1');
      expect(now['updatedAt'], bill['updatedAt']);
      final line = (await lines()).firstWhere((l) => l.productId == 'saree');
      expect(
        (await shop.one('stockHolds', line.id))['updatedAt'],
        bill['updatedAt'],
      );
    });
  });

  group('sold to somebody else although it is kept', () {
    late String line;
    setUp(() async {
      await tie({'saree': 2});
      line = (await lines()).single.id;
    });

    test('what is free goes first, and nobody loses anything', () async {
      await make([saree(1)], customer: 'gupta', slip: '', sold: {line: 1});
      expect((await tied()).single.pieces, 2);
      expect(await shop.shelf('saree'), {'Shop': 2});
      expect((await lines()).single.soldQuantity, 0);
    });

    test('the slip has one less, and it says who did it', () async {
      final bill = await make(
        [saree(2)],
        customer: 'gupta',
        slip: '',
        sold: {line: 2},
        by: 'Sunita',
      );
      expect(await shop.shelf('saree'), {'Shop': 1});
      expect(await shop.aside('saree'), {'Shop': 1});
      final left = (await lines()).single;
      expect(
        (left.remainingQuantity, left.soldQuantity, left.soldByName),
        (1, 1, 'Sunita'),
      );
      // Theirs is not taken for sold to the one it was kept for.
      expect(left.consumedQuantity, 0);
      expect(
        (await shop.history()).skip(1),
        containsAll([
          contains('Was kept for Sharma ji, sold to somebody else'),
          '-2 saree at Shop, INV #${bill.invoiceNumber}',
        ]),
      );
      final log = (await shop.all(
        'auditLogs',
      )).singleWhere((l) => l['action'] == 'slip_sold_to_other');
      expect(
        [log['entityId'], log['entityName'], log['userName'], log['changes']],
        [
          's1',
          'Sharma ji',
          'Sunita',
          {'units': 1, 'product': 'Saree', 'bill': bill.invoiceNumber},
        ],
      );
    });

    // The cashier sees the piece lie there: "out of stock" was no answer.
    test(
      'what lies there for somebody else is not called out of stock',
      () async {
        Matcher says(String words) => throwsA(
          isA<StockShortException>().having((e) => e.message, 'words', words),
        );
        // 3 stand in the shop, 2 of them with a name.
        await expectLater(
          make([saree(2)], customer: 'gupta', slip: ''),
          says(
            'saree: only 1 left at Shop, bill has 2. 2 more are there, but kept '
            'aside for somebody.',
          ),
        );
        await make([saree(1)], customer: 'gupta', slip: '');
        await expectLater(
          make([saree(1)], id: 'b2', customer: 'gupta', slip: ''),
          says('saree: 2 are there, but kept aside for somebody.'),
        );
      },
    );

    test('never more than was said', () async {
      await expectLater(
        make([saree(3)], customer: 'gupta', slip: '', sold: {line: 1}),
        throwsA(
          isA<StockShortException>().having(
            (e) => e.shortages.single.missing,
            'missing',
            1,
          ),
        ),
      );
      expect(await shop.aside('saree'), {'Shop': 2});
      expect(await shop.all('invoices'), isEmpty);
    });

    test('put back in the meantime, it is simply free', () async {
      final slip = (await tied()).single;
      shop.db.meanwhile = () =>
          slips.putBack(slip, userId: 'u2', userName: 'Meena');
      await make([saree(3)], customer: 'gupta', slip: '', sold: {line: 2});
      expect(await shop.shelf('saree'), isEmpty);
      expect((await lines()).single.soldQuantity, 0);
    });

    test('a slip of before, without a name', () async {
      await shop.product(
        'tea',
        name: 'Tea',
        at: {'Shop': 1},
        aside: {'Shop': 1},
      );
      final now = DateTime(2026, 12, 20);
      await shop
          .col('stockHolds')
          .doc('old')
          .set(
            StockHoldModel(
              id: 'old',
              productId: 'tea',
              productName: 'Tea',
              location: 'Shop',
              quantity: 1,
              challanNumber: '12',
              createdAt: now,
              updatedAt: now,
            ).toMap(),
          );
      await make(
        [BookShop.line('tea', 1, 50)],
        customer: 'gupta',
        slip: '',
        sold: {'old': 1},
      );
      expect(await shop.aside('tea'), isEmpty);
      expect(await shop.shelf('tea'), isEmpty);
    });

    test('on one bill with goods of their own slip', () async {
      await tie({'shirt': 1}, id: 's2', who: 'Gupta ji', customer: 'gupta');
      final bill = await make(
        [saree(2), shirt(1)],
        customer: 'gupta',
        slip: 's2',
        sold: {line: 1},
      );
      expect(bill.items, hasLength(2));
      expect(await shop.shelf('shirt'), isEmpty);
      expect(await shop.shelf('saree'), {'Shop': 1});
      final left = await tied();
      expect((left.single.name, left.single.pieces), ('Sharma ji', 1));
    });

    test('pressed twice, it goes once', () async {
      shop.db.losesAnswer = true;
      await expectLater(
        make([saree(2)], customer: 'gupta', slip: '', sold: {line: 1}),
        throwsException,
      );
      await make([saree(2)], customer: 'gupta', slip: '', sold: {line: 1});
      expect(await shop.shelf('saree'), {'Shop': 1});
      expect((await lines()).single.soldQuantity, 1);
    });
  });

  test('a shop that sells beyond its records keeps what is kept', () async {
    await tie({'saree': 3});
    await make([saree(1)], customer: 'gupta', slip: '', allowShort: true);
    expect(await shop.shelf('saree'), {'Shop': 3});
    expect((await tied()).single.pieces, 3);
  });

  test('the money of a slip whose goods were sold stays theirs', () async {
    await tie({'shirt': 1});
    await give(100);
    final line = (await lines()).single.id;
    await make([shirt(1)], customer: 'gupta', slip: '', sold: {line: 1});
    // The seller may not touch the khata of Sharma ji. The page asks about it.
    expect(await held(), [
      100,
      {'s1': 100},
    ]);
    expect(await tied(), isEmpty);
  });
}
