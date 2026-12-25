import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/services/buy_lists.dart';
import 'package:stock_management/services/give_back_service.dart';
import 'package:stock_management/services/goods_in_service.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/stock_plan.dart';
import 'package:stock_management/services/supplier_goods.dart';
import 'package:stock_management/utils/give_back.dart';
import 'package:stock_management/utils/khata.dart';

import '../helpers/book_shop.dart';

/// One van from Gupta ji, from the list until all is paid.
///
/// Six things were asked for. Oil came at another price, two salts are missing,
/// one biscuit came free, one soap is broken, tea and sugar did not come. The
/// paper says 3,354. Every number here can be worked out with a pencil.
void main() {
  late BookShop shop;
  late GoodsInService vans;
  late String order;

  setUp(() async {
    shop = BookShop();
    vans = GoodsInService(companyId: 'c1', firestore: shop.db);
    for (final (id, cost) in [
      ('oil', 142.0),
      ('salt', 22.0),
      ('biscuit', 45.0),
      ('soap', 30.0),
      ('tea', 60.0),
      ('sugar', 41.0),
    ]) {
      await shop.product(id, at: {'Shop': 1}, cost: cost);
    }
    order = await shop.ask({
      'oil': 12,
      'salt': 20,
      'biscuit': 10,
      'soap': 24,
      'tea': 6,
      'sugar': 10,
    });
  });

  GoodsIn van({GoodsBill? bill}) => GoodsIn(
    id: vans.newId(),
    place: 'Shop',
    at: DateTime.now(),
    vendorId: 'gupta',
    vendorName: 'gupta ji',
    orderId: order,
    bill: bill,
    lines: const [
      GoodsLine(productId: 'oil', name: 'oil', paid: 12, amount: 1788),
      GoodsLine(productId: 'salt', name: 'salt', paid: 18, amount: 396),
      GoodsLine(
        productId: 'biscuit',
        name: 'biscuit',
        paid: 10,
        free: 1,
        amount: 450,
      ),
      GoodsLine(
        productId: 'soap',
        name: 'soap',
        paid: 24,
        broken: 1,
        amount: 720,
      ),
    ],
  );

  Future<GoodsInResult> comes({GoodsBill? bill}) => vans.post(
    van(bill: bill),
    userId: 'u1',
    userName: 'Ravi',
    mayMakeBill: true,
  );

  Future<Map<String, int>> pieces() async => {
    for (final id in ['oil', 'salt', 'biscuit', 'soap', 'tea', 'sugar'])
      id: (await shop.shelf(id))['Shop'] ?? 0,
  };

  const after = {
    'oil': 13,
    'salt': 19,
    'biscuit': 12,
    'soap': 24,
    'tea': 1,
    'sugar': 1,
  };

  Future<bool> callOff() async => shop.orders.cancelOrder(
    order: await shop.order(order),
    userId: 'u1',
    userName: 'Ravi',
    defaultLocation: 'Shop',
  );

  test('goes into the books as it stood in front of the shop', () async {
    final came = await comes(
      bill: const GoodsBill(total: 3354, number: 'GT/881'),
    );
    expect(await pieces(), after);
    expect(await shop.cost('oil'), 149);
    expect(await shop.cost('salt'), 22);
    expect(await shop.cost('biscuit'), closeTo(450 / 11, 0.000001));
    // What they charge is not what a piece cost with the free one.
    expect((await shop.one('products', 'biscuit'))['vendorPrices'], {
      'gupta': 45,
    });

    final bill = await shop.bill(came.bill!.id);
    expect(bill.outstanding, 3354);
    expect(bill.supplierBillNumber, 'GT/881');
    final done = await shop.order(order);
    expect(done.status, POStatus.received);
    expect(done.items.map((l) => l.asked).reduce((a, b) => a + b), 82);
    expect(done.items.every((l) => l.stillToCome == 0), isTrue);
    // 64 pieces, each with the name of who brought it.
    final rows = await shop.all('transactions');
    expect(rows.fold(0, (all, row) => all + (row['quantity'] as int)), 64);
    expect(rows.map((row) => row['vendorId']).toSet(), {'gupta'});
  });

  test('a second bill for the same order brings nothing again', () async {
    await comes();
    await shop.save(
      BookShop.paper([
        BookShop.line('oil', 12, 149),
        BookShop.line('biscuit', 10, 45),
      ], order: order),
    );
    expect(await pieces(), after);
    // The free one is known from the order, so its price stays right.
    expect(await shop.cost('biscuit'), closeTo(450 / 11, 0.000001));
    expect((await shop.one('products', 'biscuit'))['vendorPrices'], {
      'gupta': 45,
    });
  });

  test('its bill can go without its goods', () async {
    final came = await comes(bill: const GoodsBill(total: 3354));
    expect(await shop.cancel(came.bill!.id), isTrue);
    expect(await pieces(), after);
    final left = await shop.order(order);
    expect(left.status, POStatus.received);
    expect(left.invoiceId, isEmpty);
  });

  test('is taken back where it was put in, and only there', () async {
    final came = await comes();
    expect(await callOff(), isFalse);
    expect(shop.orders.errorMessage, contains('Goods came in'));
    expect(await pieces(), after);

    final delivery = await vans.book.read(came.id);
    await vans.takeBack(delivery!, userId: 'u1', userName: 'Ravi');
    expect(await callOff(), isTrue);
    expect((await pieces()).values.toSet(), {1});
    expect(await shop.cost('oil'), 142);
    expect((await shop.order(order)).status, POStatus.cancelled);
  });

  test('the rest of a list can still be closed after a part came', () async {
    await vans.post(
      GoodsIn(
        id: vans.newId(),
        place: 'Shop',
        at: DateTime.now(),
        vendorId: 'gupta',
        orderId: order,
        restIsComing: true,
        lines: const [
          GoodsLine(productId: 'oil', name: 'oil', paid: 8, amount: 1192),
        ],
      ),
      userId: 'u1',
      userName: 'Ravi',
    );
    expect((await shop.order(order)).status, POStatus.partial);
    expect(await shop.orders.closeRest(await shop.order(order)), isTrue);
    final done = await shop.order(order);
    expect(done.status, POStatus.received);
    expect(done.items.first.quantity, 8);
    expect(done.items.first.asked, 12);
  });

  test('a good piece that goes back lowers what is owed, once', () async {
    final came = await comes(bill: const GoodsBill(total: 3354));
    final now = DateTime.now();
    final id = await shop.returns.addReturn(
      ReturnModel(
        id: '',
        type: ReturnType.vendorReturn,
        relatedOrderId: order,
        vendorId: 'gupta',
        vendorName: 'gupta ji',
        items: [
          ReturnItem(productId: 'soap', productName: 'soap', quantity: 1),
        ],
        status: ReturnStatus.approved,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await shop.returns.processReturn(
      returnModel: (await shop.data.getReturnById(id!))!,
      userId: 'u1',
      userName: 'Ravi',
      location: 'Shop',
      db: shop.data,
    );
    expect((await shop.bill(came.bill!.id)).outstanding, 3324);
    expect(await shop.shelf('soap'), {'Shop': 23});
    expect((await shop.order(order)).status, POStatus.received);
  });

  /// From the shelf that runs empty to a khata that is clear, over every service it
  /// goes through.
  test('the whole story, until nobody owes anybody anything', () async {
    const gupta = KhataParty(
      id: 'gupta',
      name: 'Gupta Traders',
      side: KhataSide.supplier,
    );
    final day = DateTime.now();
    final khatas = KhataService(companyId: 'c1', firestore: shop.db);
    Future<List<InvoiceModel>> bills() async => [
      for (final doc in (await shop.col('invoices').get()).docs)
        InvoiceModel.fromMap(doc.data(), doc.id),
    ];
    Future<double> owed() async {
      final khata = (await shop.col('khata').doc('gupta').get()).data();
      return owes(
        bills: [
          for (final bill in await bills())
            if (bill.isPurchase) bill,
        ],
        khata: khata == null ? null : KhataModel.fromMap(khata, 'gupta'),
      );
    }

    /// What stands on "To buy", and what is on the way.
    Future<Map<String, List<String>>> toBuy() async {
      final products = [
        for (final doc in (await shop.col('products').get()).docs)
          ProductModel.fromMap(
            doc.data(),
            doc.id,
          ).copyWith(preferredVendorId: 'gupta', lowStockThreshold: 5),
      ];
      final orders = [
        for (final doc in (await shop.col('purchaseOrders').get()).docs)
          PurchaseOrderModel.fromMap(doc.data(), doc.id),
      ];
      final vendors = [
        VendorModel(
          id: 'gupta',
          name: 'Gupta Traders',
          createdAt: day,
          updatedAt: day,
        ),
      ];
      final lists = BuyLists.of(
        plan: StockPlan.of(
          products,
          const [],
          vendors: vendors,
          purchaseOrders: orders,
          now: day,
        ),
        orders: orders,
        vendors: vendors,
        now: day,
      );
      return {
        'missing': [
          for (final line in lists.of('gupta')?.lines ?? const <BuyLine>[])
            if (line.missing > 0) '${line.product.id} ${line.missing}',
        ]..sort(),
        'on the way': [
          for (final order in lists.onTheWay)
            for (final line in order.items)
              if (line.stillToCome > 0) line.productId,
        ],
      };
    }

    Future<StockNow> took(String gave) => shop.data.giveBacks.theyTook(
      TheyTook(
        id: 'took_$gave',
        supplierId: 'gupta',
        supplierName: 'Gupta Traders',
        pieces: const {},
        gave: Gave.less,
        amount: 30,
      ),
      startPlace: 'Shop',
      userId: 'u1',
      userName: 'Ravi',
    );

    // Asked for: all six are on the way, and nobody asks for them again.
    expect(await owed(), 0);
    expect(await toBuy(), {
      'missing': <String>[],
      'on the way': ['oil', 'salt', 'biscuit', 'soap', 'tea', 'sugar'],
    });

    // The van. The same arrival sent again, after a lost answer, changes nothing.
    final goods = van(bill: const GoodsBill(total: 3354, number: 'GT/881'));
    for (var i = 0; i < 2; i++) {
      await vans.post(goods, userId: 'u1', userName: 'Ravi', mayMakeBill: true);
      expect(await pieces(), after);
      expect(await owed(), 3354);
      expect(await shop.cost('oil'), 149);
      expect(await shop.cost('biscuit'), closeTo(450 / 11, 0.000001));
    }
    expect(await toBuy(), {
      'missing': ['salt 2', 'sugar 10', 'tea 6'],
      'on the way': <String>[],
    });

    // The broken soap never was in the stock, and waits for their next van.
    final pile = await shop.one('returns', pileIdOf('gupta'));
    final [soap] = pile['items'] as List;
    expect((soap['productId'], soap['quantity']), ('soap', 1));
    expect((soap['condition'], soap['price']), ('broken', 30));

    // They take it, and the bill gets smaller. The stock does not move again.
    final lineId = soap['lineId'] as String;
    await shop.data.giveBacks.theyTook(
      TheyTook(
        id: 'took_soap',
        supplierId: 'gupta',
        supplierName: 'Gupta Traders',
        pieces: {lineId: 1},
        gave: Gave.less,
        amount: 30,
        bill: (await bills()).singleWhere((bill) => bill.isPurchase),
      ),
      startPlace: 'Shop',
      userId: 'u1',
      userName: 'Ravi',
    );
    expect(await owed(), 3324);
    expect(await pieces(), after);
    expect((await shop.order(order)).status, POStatus.received);
    // It is gone from here, so a second tap finds nothing.
    await expectLater(took('again'), throwsA(isA<GiveBackException>()));
    expect(await owed(), 3324);

    // Paid in three.
    for (final (i, amount) in const [1000.0, 1000.0, 1324.0].indexed) {
      await khatas.takeMoney(
        TakeMoney(
          receiptId: 'r$i',
          party: gupta,
          ways: [MoneyWay('cash', amount)],
          openBillIds: [
            for (final bill in await bills())
              if (bill.isPurchase && bill.outstanding > 0) bill.id,
          ],
          takenBy: const KhataActor(userId: 'u1', userName: 'Ravi'),
          at: day,
        ),
        actor: const KhataActor(userId: 'u1', userName: 'Ravi'),
      );
    }
    expect(await owed(), 0);
    expect(
      (await bills()).where((b) => b.isPurchase).single.status,
      InvoiceStatus.paid,
    );

    // The page of the supplier.
    expect(piecesOn([await shop.order(order)]), (asked: 82, came: 64));
    final oil = boughtFrom(
      'gupta',
      products: [
        ProductModel.fromMap(await shop.one('products', 'oil'), 'oil'),
      ],
      paid: pricesPaid(
        'gupta',
        bills: await bills(),
        orders: [await shop.order(order)],
        costsHaveGst: false,
      ),
      suppliers: const {},
      now: day,
    ).single;
    // It was 142 in the shop's own list, before anything came from them.
    expect(oil.price, 149);
    expect((await shop.one('products', 'biscuit'))['vendorPrices'], {
      'gupta': 45,
    });
  });
}
