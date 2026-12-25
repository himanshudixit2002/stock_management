import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/delivery.dart';
import 'package:stock_management/models/goods_draft.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/screens/goods_in/goods_in_controller.dart';
import 'package:stock_management/services/goods_draft_store.dart';
import 'package:stock_management/services/goods_sums.dart';
import 'package:stock_management/services/goods_to_do.dart';
import 'package:stock_management/services/total_check.dart';

import '../../helpers/goods_shop.dart';

void main() {
  late PretendShop shop;
  const store = GoodsDraftStore();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    shop = PretendShop();
  });

  Future<GoodsInController> opened([
    GoodsInStart start = const GoodsInStart(),
  ]) async {
    final c = shop.controller();
    addTearDown(c.dispose);
    await c.begin(start);
    return c;
  }

  Future<List<GoodsDraft>> keptOf(GoodsInController c) async {
    await c.kept;
    return store.load('c', 'u');
  }

  PurchaseOrderModel order(List<POItem> items) => PurchaseOrderModel(
    id: 'po1',
    vendorId: 'sharma',
    vendorName: 'Sharma Traders',
    items: items,
    status: POStatus.sent,
    expectedDate: shopDay,
    createdAt: shopDay,
    updatedAt: shopDay,
  );

  group('a list is kept on the device', () {
    test('all of it, while it is being typed', () async {
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma Traders');
      c.take(lux, paid: const Count(boxes: 1));
      c.change(
        c.draft.lines.single.copyWith(
          free: const Count(loose: 6),
          price: 2160,
          per: PriceFor.box,
        ),
      );
      c.setTotal(2160);
      c.setPaid(1000, method: 'upi');
      c.setBill(number: '4471', date: DateTime(2026, 12, 24));
      final kept = (await keptOf(c)).single;
      expect(kept.toMap(), c.draft.toMap());

      // The phone was switched off. It stands there again.
      final again = await opened();
      expect(again.draft.toMap(), c.draft.toMap());
      expect(again.draft.lines.single.amount, 2160);
    });

    test('nothing is kept of a page that was only looked at', () async {
      final c = await opened(const GoodsInStart(productIds: ['lux']));
      expect(await keptOf(c), isEmpty);
      final d = await opened();
      d.chooseSupplier('sharma', 'Sharma Traders');
      expect(await keptOf(d), isEmpty);
    });

    test('an order that was opened and closed again is no list', () async {
      shop.orders = [
        order([POItem(productId: 'lux', productName: 'Lux', quantity: 72)]),
      ];
      final c = await opened(const GoodsInStart(orderId: 'po1'));
      expect(await keptOf(c), isEmpty);
      c.setTotal(100);
      expect((await keptOf(c)).single.orderId, 'po1');
    });

    test('quick fingers: the last figure counts, not one before it', () async {
      final c = await opened();
      final line = c.take(lux);
      for (var n = 1; n <= 40; n++) {
        c.change(line.copyWith(paid: Count(loose: n)));
      }
      expect((await keptOf(c)).single.lines.single.paid.loose, 40);
    });

    test('back within the hour goes on, tomorrow it is another van', () async {
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma Traders');
      c.take(lux, paid: const Count(boxes: 1));
      await c.kept;
      shop.now = shopDay.add(const Duration(hours: 1));
      expect((await opened()).draft.id, c.draft.id);

      shop.now = shopDay.add(const Duration(hours: 20));
      final tomorrow = await opened();
      expect(tomorrow.draft.lines, isEmpty);
      expect(tomorrow.others.single.id, c.draft.id);
      // Whoever asks for that list gets it.
      final asked = await opened(GoodsInStart(draftId: c.draft.id));
      expect(asked.draft.id, c.draft.id);
    });

    test('a second van does not touch the first list', () async {
      final c = await opened();
      c.take(lux, paid: const Count(boxes: 1));
      final first = c.draft.id;
      c.beginAnother();
      expect(c.draft.lines, isEmpty);
      c.take(vim, paid: const Count(loose: 10));
      expect((await keptOf(c)).map((d) => d.id), [c.draft.id, first]);
      c.open(c.others.single);
      expect(c.draft.lines.single.productId, 'lux');
      expect(c.others.single.lines.single.productId, 'vim');
    });

    test('emptied by mistake, and back', () async {
      final c = await opened();
      c.take(lux, paid: const Count(boxes: 1));
      final undo = c.clear();
      expect(c.draft.lines, isEmpty);
      expect(await keptOf(c), isEmpty);
      undo();
      expect(c.draft.lines.single.productId, 'lux');
      expect((await keptOf(c)).single.lines.single.productId, 'lux');
    });

    test('a line taken off comes back where it stood', () async {
      final c = await opened();
      for (final p in [lux, vim, oil]) {
        c.take(p, paid: const Count(loose: 1));
      }
      c.remove(c.draft.lines[1].id)();
      expect(c.draft.lines.map((l) => l.productId), ['lux', 'vim', 'oil']);
    });
  });

  group('what is taken', () {
    test('one tap takes as much as the last time, in boxes', () async {
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma Traders');
      expect(c.usual.map((u) => (u.product.id, u.pieces)), [
        ('lux', 72),
        ('vim', 60),
      ]);
      c.takeAsLastTime(c.usual.first);
      expect(c.draft.lines.single.paid, const Count(boxes: 1));
      expect(c.usual.map((u) => u.product.id), ['vim']);
    });

    test('a message says who came, where their name stands alone', () async {
      shop.vendors.add(shopVendor('masala', 'Mangal Masala Udyog'));
      for (final (message, who, things) in [
        ('lux 1 box\nsalt 5 pcs\nSharma Traders', 'sharma', 2),
        ('Sharma Traders\nlux 1 box\nsalt 5 pcs', 'sharma', 2),
        ('lux 1 box\nsalt 5 pcs\nfrom sharma traders 🙏', 'sharma', 2),
        // A shelf, and not a supplier who has the same word in the name.
        ('Masala\nlux 1 box\nsalt 5 pcs', '', 2),
        ('lux 1 box\nsalt 5 pcs', '', 2),
      ]) {
        final c = await opened();
        expect(c.takeWords(message), things, reason: message);
        expect(c.draft.vendorId, who, reason: message);
        c.clear();
        await c.kept;
      }
    });

    test('what is typed already stays, whatever the message says', () async {
      final c = await opened();
      c
        ..chooseSupplier('gupta', 'Gupta Agency')
        ..setTotal(100)
        ..setBill(number: '12');
      c.takeWords('lux 1 box\nBill no 4471\nTotal 2,160\nSharma Traders');
      expect(
        (c.draft.vendorId, c.draft.total, c.draft.billNumber),
        ('gupta', 100, '12'),
      );
      expect(c.draft.things, 1);
    });

    test('a helper reads no total out of it', () async {
      shop.seesPrices = false;
      final c = await opened();
      c.takeWords('lux 1 box 2160\nsalt 5 pcs\nTotal 2,270');
      expect(c.draft.total, isNull);
      expect(c.toGoods().lines.every((line) => line.amount == null), isTrue);
    });

    test('the same thing twice is one line', () async {
      final c = await opened();
      c.take(lux, paid: const Count(boxes: 1));
      c.take(lux, paid: const Count(boxes: 1, loose: 5));
      expect(c.draft.lines.single.paid, const Count(boxes: 2, loose: 5));
      expect(c.take(lux).id, c.draft.lines.single.id);
    });

    test('who was asked comes first, and their list is offered', () async {
      expect((await opened()).suppliers.first.id, 'sharma');
      final list = order([
        POItem(productId: 'oil', productName: 'Oil 1L', quantity: 24),
        POItem(productId: 'salt', productName: 'Salt', quantity: 20),
      ]);
      shop.orders = [
        list.copyWith(id: 'po2', vendorId: 'gupta', vendorName: 'Gupta Agency'),
        list.copyWith(
          id: 'po1',
          vendorId: 'gupta',
          vendorName: 'Gupta Agency',
          sentAt: shopDay.subtract(const Duration(days: 3)),
        ),
      ];
      final c = await opened();
      expect(c.suppliers.map((v) => v.id), ['gupta', 'sharma']);
      expect(c.askedOfThem, isEmpty);
      c.chooseSupplier('sharma', 'Sharma Traders');
      expect(c.askedOfThem, isEmpty);
      c.chooseSupplier('gupta', 'Gupta Agency');
      expect(c.askedOfThem.map((o) => o.id), ['po1', 'po2']);

      // Some of it is counted already, and something nobody asked for. A name
      // nobody knows is on the list as well.
      c.take(salt, paid: const Count(loose: 18));
      c.take(lux, paid: const Count(loose: 5));
      c.takeAll([
        const DraftLine(id: 'n', productId: '', name: 'Odd thing', unit: 'pcs'),
      ]);
      final undo = c.countAgainst(shop.orders.last);
      expect(c.draft.orderId, 'po1');
      expect(c.askedOfThem, isEmpty);
      expect(c.draft.lines.map((l) => (l.productId, l.asked, l.pieces)), [
        ('oil', 24, 24),
        ('salt', 20, 18),
        ('lux', null, 5),
        ('', null, 0),
      ]);
      expect(c.toGoods().orderId, 'po1');
      expect((await keptOf(c)).single.orderId, 'po1');

      undo();
      expect(c.draft.orderId, isEmpty);
      expect(c.draft.lines.map((l) => (l.productId, l.pieces)), [
        ('salt', 18),
        ('lux', 5),
        ('', 0),
      ]);
      expect(c.askedOfThem, hasLength(2));
    });

    test('an order is there already, as it was asked for', () async {
      shop.orders = [
        order([
          POItem(
            productId: 'lux',
            productName: 'Lux',
            quantity: 144,
            receivedQuantity: 72,
          ),
          POItem(productId: 'salt', productName: 'Salt', quantity: 20),
          // This one is here already.
          POItem(
            productId: 'vim',
            productName: 'Vim bar',
            quantity: 10,
            receivedQuantity: 10,
          ),
        ]),
      ];
      final c = await opened(const GoodsInStart(orderId: 'po1'));
      expect(c.draft.vendorName, 'Sharma Traders');
      expect(c.draft.lines.map((l) => (l.productId, l.asked, l.pieces)), [
        ('lux', 72, 72),
        ('salt', 20, 20),
      ]);
      expect(c.toGoods().orderSeen, 82);

      // The salt did not come. It stays on the list and is not put in.
      c.change(c.draft.lines.last.copyWith(came: false));
      expect(c.toGoods().lines.map((l) => l.productId), ['lux']);
      expect(c.draft.things, 1);
    });

    test('one thing alone comes from whom it always comes', () async {
      shop.products = [shopProduct('ghee', 'Ghee', preferred: 'sharma')];
      final c = await opened(const GoodsInStart(productIds: ['ghee']));
      expect(c.draft.lines.single.name, 'Ghee');
      expect(c.draft.vendorId, 'sharma');
    });
  });

  group('the price of the last time', () {
    test("is this supplier's, not the last one of anybody", () async {
      shop.products = [
        shopProduct('oil', 'Oil', cost: 142, theirs: {'sharma': 140}),
      ];
      final c = await opened();
      final line = c.take(shop.products.single, paid: const Count(loose: 12));
      expect(c.lastPriceOf(line), 142);
      c.chooseSupplier('sharma', 'Sharma Traders');
      expect(c.lastPriceOf(line), 140);
      expect(c.amountOf(line), (amount: 1680.0, isTyped: false));
    });

    test(
      'is not saved as a price until the total says that it is right',
      () async {
        final c = await opened();
        c.chooseSupplier('sharma', 'Sharma Traders');
        c.take(vim, paid: const Count(boxes: 1));
        expect(c.toGoods().lines.single.amount, isNull);
        c.setTotal(900);
        expect(c.check!.state, TotalState.off);
        expect(c.toGoods().lines.single.amount, isNull);
        c.setTotal(720);
        expect(c.check!.state, TotalState.right);
        expect(c.toGoods().lines.single.amount, 720);
      },
    );

    test('one thing without any price gets what is left', () async {
      shop.products = [lux, shopProduct('new', 'New soap')];
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma Traders');
      c.take(lux, paid: const Count(boxes: 1));
      c.take(shop.products.last, paid: const Count(loose: 20));
      c.setTotal(2660);
      expect(c.toGoods().lines.map((l) => l.amount), [null, 500.0]);
    });
  });

  group('one tap puts it right', () {
    test('boxes for pieces', () async {
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma Traders');
      c.take(vim, paid: const Count(loose: 2));
      c.take(salt, paid: const Count(loose: 10));
      c.setTotal(2 * 60 * 12 + 220);
      c.follow(c.check!.hunches.first);
      expect(c.draft.lines.first.paid, const Count(boxes: 2));
      expect(c.check!.state, TotalState.right);
    });

    test('billed and not in the cart', () async {
      shop.orders = [
        order([POItem(productId: 'salt', productName: 'Salt', quantity: 20)]),
      ];
      final c = await opened(const GoodsInStart(orderId: 'po1'));
      final line = c.draft.lines.single;
      c.change(line.copyWith(paid: const Count(loose: 18)));
      c.setTotal(20 * 22);
      final hunch = c.check!.hunches.first as WrongCount;
      expect((hunch.paid, hunch.slip), (20, Slip.asked));
      c.follow(hunch, notHere: true);
      final goods = c.toGoods().lines.single;
      expect((goods.paid, goods.missing, goods.good), (20, 2, 18));
      expect(c.check!.state, TotalState.right);
    });

    test('a new price, written as the paper has it', () async {
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma Traders');
      c.take(vim, paid: const Count(boxes: 1));
      c.setTotal(750);
      c.follow(c.check!.newPrices.single);
      final line = c.draft.lines.single;
      expect((line.price, line.per, line.amount), (12.5, PriceFor.piece, 750));
    });

    test('something off at the foot stays off', () async {
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma Traders');
      c.take(salt, paid: const Count(loose: 100));
      c.setTotal(2090);
      c.follow(c.check!.hunches.whereType<Discount>().single);
      expect(c.check!.state, TotalState.right);
      final goods = c.toGoods();
      expect((goods.lines.single.amount, goods.bill!.total), (2200, 2090));
      // Typed again, it is asked again.
      c.setTotal(2000);
      expect(c.check!.state, TotalState.off);
    });

    test('GST that was added at the end', () async {
      shop.billing = const BillingSettings(
        billingEnabled: true,
        enableTax: true,
        defaultTaxRate: 0,
      );
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma Traders');
      c.take(salt, paid: const Count(loose: 100));
      c.setTotal(2310);
      c.follow(c.check!.hunches.whereType<OtherGst>().first);
      expect(c.check!.state, TotalState.right);
      expect(c.toGoods().tax.usualRate, 5);
    });
  });

  group('who may see prices', () {
    test('a helper counts, and the prices are left for the owner', () async {
      shop.seesPrices = false;
      final c = await opened();
      final line = c.take(vim, paid: const Count(boxes: 1));
      c.change(line.copyWith(paid: const Count(boxes: 1), price: 10));
      c.setTotal(600);
      expect(c.amountOf(c.draft.lines.single), isNull);
      expect(c.check, isNull);
      final goods = c.toGoods();
      expect(goods.pricesLeft, isTrue);
      expect(goods.bill, isNull);
      expect(goods.lines.single.amount, isNull);
    });

    test('money that is owed needs a name, goods alone do not', () async {
      final c = await opened();
      expect(c.problem, 'Write what came first.');
      c.take(vim, paid: const Count(boxes: 1));
      expect(c.problem, isNull);
      c.setTotal(720);
      expect(c.problem, contains('Choose who brought it'));
      c.setPaid(720);
      expect(c.problem, isNull);
      c.setPaid(0);
      c.chooseSupplier('', 'A man with a bicycle');
      expect(c.problem, isNull);
    });
  });

  group('prices written later', () {
    Delivery counted() => Delivery(
      id: 'g7',
      at: shopDay,
      savedAt: shopDay,
      place: 'Shop',
      byId: 'raju',
      byName: 'Raju',
      vendorId: 'sharma',
      vendorName: 'Sharma Traders',
      pricesLeft: true,
      lines: const [
        GoodsLine(productId: 'vim', name: 'Vim bar', paid: 60, inStock: true),
        GoodsLine(productId: '', name: 'Blue soap', paid: 10),
      ],
      putIn: const [
        (productId: 'vim', name: 'Vim bar', place: 'Shop', pieces: 60),
      ],
    );

    test('one line after the other, and how many stands fast', () async {
      final c = shop.controller();
      addTearDown(c.dispose);
      await c.beginFinishing(counted());
      expect(c.finishes, isTrue);
      final first = c.draft.lines.first;
      expect(first.paid, const Count(boxes: 1));
      c.change(first.copyWith(price: 750, per: PriceFor.box));
      expect(c.nextWithoutPrice(first.id)!.name, 'Blue soap');
      c.change(c.draft.lines.last.onto(salt).copyWith(price: 21));
      expect(c.nextWithoutPrice(first.id), isNull);
      final goods = c.toFinished();
      expect(goods.id, 'g7');
      expect(goods.byName, 'Raju');
      expect(
        goods.lines.map((l) => (l.productId, l.amount, l.inStock, l.paid)),
        [('vim', 750.0, true, 60), ('salt', 210.0, false, 10)],
      );
    });

    test('begin with what the supplier had written back', () async {
      // Vim at 12 the last time, and they said 13 before the van came.
      shop.orders = [
        order([
          POItem(
            productId: 'vim',
            productName: 'Vim bar',
            quantity: 60,
            receivedQuantity: 60,
            unitPrice: 13,
            priceBefore: 12,
          ),
        ]).copyWith(status: POStatus.received, answeredAt: shopDay),
      ];
      final c = shop.controller();
      addTearDown(c.dispose);
      Delivery came({required bool pricesLeft}) => Delivery(
        id: 'g8',
        at: shopDay,
        savedAt: shopDay,
        vendorId: 'sharma',
        vendorName: 'Sharma Traders',
        orderId: 'po1',
        pricesLeft: pricesLeft,
        lines: const [
          GoodsLine(productId: 'vim', name: 'Vim bar', paid: 60, inStock: true),
        ],
      );
      await c.beginFinishing(came(pricesLeft: true));
      expect(c.lastPriceOf(c.draft.lines.single), 13);
      expect(c.isPriceTold(c.draft.lines.single), isTrue);

      // Once somebody has written the prices, the product knows better.
      final later = shop.controller();
      addTearDown(later.dispose);
      await later.beginFinishing(came(pricesLeft: false));
      expect(later.isPriceTold(later.draft.lines.single), isFalse);
    });

    test('half done is not lost, and is no list to put in', () async {
      final c = shop.controller();
      await c.beginFinishing(counted());
      c.change(c.draft.lines.first.copyWith(price: 12.5));
      await c.kept;
      c.dispose();
      final again = shop.controller();
      addTearDown(again.dispose);
      await again.beginFinishing(counted());
      expect(again.draft.lines.first.price, 12.5);
      // "Goods came in" does not open it as a new delivery.
      expect((await opened()).draft.lines, isEmpty);
    });
  });

  group('for Home', () {
    test('what matters most first, each with where to go', () async {
      final c = await opened();
      c.chooseSupplier('sharma', 'Sharma');
      c.take(lux, paid: const Count(boxes: 1));
      c.take(vim, paid: const Count(boxes: 1));
      final todo = goodsToDo(
        drafts: await keptOf(c),
        waiting: [
          (goods: c.toGoods(), error: ''),
          (goods: c.toGoods(), error: 'This order is gone.'),
        ],
        toFinish: [
          Delivery(
            id: 'g7',
            at: shopDay,
            savedAt: shopDay,
            place: 'Shop',
            byId: 'raju',
            byName: 'Raju',
            vendorName: 'Gupta',
            pricesLeft: true,
          ),
        ],
      );
      expect(todo.map((t) => (t.words, t.button, t.urgent)), [
        ('Sharma, 2 things. They could not go in.', 'Look', true),
        ('Sharma, 2 things. Not in stock yet.', 'Go on', false),
        ('Raju put in goods from Gupta.', 'Write the prices', false),
      ]);
      expect(todo[1].route, AppRoutes.goodsIn);
      expect((todo[1].arguments! as GoodsInStart).draftId, c.draft.id);
      expect((todo[2].arguments! as GoodsInStart).deliveryId, 'g7');
    });
  });
}
