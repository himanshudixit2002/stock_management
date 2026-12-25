import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/utils/order_billing.dart';

import '../helpers/book_shop.dart';

/// Goods leave with an order or with its bill, in whatever order the shop does
/// the two. Each piece leaves once, stands on one bill, and is sold once.
void main() {
  late BookShop shop;
  setUp(() async {
    shop = BookShop();
    // Bought for 100, sold for 120.
    await shop.product('oil', at: {'Shop': 20}, cost: 100);
  });

  InvoiceItem oil(int n, {String place = ''}) =>
      BookShop.line('oil', n, 120, place: place);

  Future<InvoiceModel> billFor(
    String order,
    List<InvoiceItem> lines, {
    String place = 'Shop',
  }) async {
    final id = await shop.save(
      BookShop.paper(lines, customer: 'mehta', number: '', promise: order),
      place: place,
    );
    expect(id, isNotNull, reason: shop.billing.errorMessage);
    return shop.bill(id!);
  }

  test('sent first, billed later: gone once and sold once', () async {
    final order = await shop.promise({'oil': 10});
    expect(await shop.aside('oil'), {'Shop': 10});
    await shop.send(order, {0: 10});
    expect(await shop.shelf('oil'), {'Shop': 10});

    // Until there is a bill, the goods count as gone without one.
    var report = await shop.report();
    expect((report.revenue, report.grossProfit), (1200, 200));

    final bill = await billFor(order, [oil(10)]);

    expect(await shop.shelf('oil'), {'Shop': 10});
    expect(await shop.aside('oil'), isEmpty);
    expect(bill.stockDeducted, isFalse);
    expect(bill.items.single.sentBefore, 10);
    final done = await shop.promised(order);
    expect(done.status, SOStatus.dispatched);
    expect(done.invoiceId, bill.id);
    expect(done.items.single.billedQuantity, 10);
    expect(hasGoodsToBill(done), isFalse);

    report = await shop.report();
    expect((report.revenue, report.grossProfit), (1200, 200));
    expect(report.withoutBill, 0);
  });

  test(
    'billed first: the goods kept for it leave, and nothing stays kept',
    () async {
      final order = await shop.promise({'oil': 10});
      final bill = await billFor(order, [oil(10)]);

      expect(await shop.shelf('oil'), {'Shop': 10});
      expect(await shop.aside('oil'), isEmpty);
      expect(bill.stockDeducted, isTrue);
      expect(bill.items.single.sentBefore, 0);
      final done = await shop.promised(order);
      expect(done.status, SOStatus.dispatched);
      expect(done.items.single.dispatchedQuantity, 10);
      expect(done.items.single.sentFrom, {'Shop': 10});
      final report = await shop.report();
      expect((report.revenue, report.grossProfit), (1200, 200));
    },
  );

  test('sent in part: the bill is for all, and only the rest leaves', () async {
    final order = await shop.promise({'oil': 10});
    await shop.send(order, {0: 4});
    expect(await shop.shelf('oil'), {'Shop': 16});
    expect(await shop.aside('oil'), {'Shop': 6});

    final open = await shop.promised(order);
    expect(openToBill(open, open.items.single), (sent: 4, toGo: 6));
    final bill = await billFor(order, [oil(10)]);

    expect(await shop.shelf('oil'), {'Shop': 10});
    expect(await shop.aside('oil'), isEmpty);
    expect(bill.items.single.sentBefore, 4);
    expect(await shop.history(), [
      'hold 10 oil at Shop, SO #${order.substring(0, 6)} confirmed',
      '-4 oil at Shop, SO #${order.substring(0, 6)}: kept-aside stock used',
      '-6 oil at Shop, INV #INV-0001',
    ]);
    final done = await shop.promised(order);
    expect(done.status, SOStatus.dispatched);
    expect(done.items.single.sentFrom, {'Shop': 10});
    final report = await shop.report();
    expect((report.revenue, report.grossProfit), (1200, 200));
    expect(report.withoutBill, 0);
  });

  test(
    'a bill for what was sent leaves the rest kept, for the next one',
    () async {
      final order = await shop.promise({'oil': 10});
      await shop.send(order, {0: 4});
      final first = await billFor(order, [oil(4)]);
      expect(first.stockDeducted, isFalse);
      expect(await shop.shelf('oil'), {'Shop': 16});
      expect(await shop.aside('oil'), {'Shop': 6});
      var now = await shop.promised(order);
      expect(now.status, SOStatus.confirmed);
      expect(openToBill(now, now.items.single), (sent: 0, toGo: 6));

      final second = await billFor(order, [oil(6)]);
      expect(second.items.single.sentBefore, 0);
      expect(await shop.shelf('oil'), {'Shop': 10});
      expect(await shop.aside('oil'), isEmpty);
      now = await shop.promised(order);
      expect(now.status, SOStatus.dispatched);
      expect(hasGoodsToBill(now), isFalse);
      final report = await shop.report();
      expect((report.revenue, report.grossProfit), (1200, 200));
    },
  );

  test('goods leave from where they were kept for the order', () async {
    await shop.product('salt', at: {'Shop': 5, 'Godown': 30}, cost: 10);
    final order = await shop.promise({'salt': 12}, place: 'Godown');
    expect(await shop.aside('salt'), {'Godown': 12});
    await billFor(order, [BookShop.line('salt', 12, 20)]);
    expect(await shop.shelf('salt'), {'Shop': 5, 'Godown': 18});
    expect(await shop.aside('salt'), isEmpty);
  });

  test('more than was ordered comes from what is free', () async {
    final order = await shop.promise({'oil': 10});
    final bill = await billFor(order, [oil(12)]);
    expect(await shop.shelf('oil'), {'Shop': 8});
    expect(await shop.aside('oil'), isEmpty);
    expect(bill.items.single.moved, 12);
    final done = await shop.promised(order);
    expect(done.items.single.dispatchedQuantity, 10);
    expect(done.items.single.billedQuantity, 10);
  });

  test('never takes what is kept for somebody else', () async {
    await shop.promise({'oil': 15});
    final order = await shop.promise({'oil': 5});
    // 20 there, all kept: 15 for one, 5 for the other.
    expect(
      await shop.save(
        BookShop.paper([oil(6)], customer: 'mehta', number: '', promise: order),
      ),
      isNull,
    );
    expect(shop.billing.errorMessage, contains('only 5'));
    expect(await shop.all('invoices'), isEmpty);
    expect(await shop.all('billingSequences'), isEmpty);
    expect(await shop.aside('oil'), {'Shop': 20});

    await billFor(order, [oil(5)]);
    expect(await shop.shelf('oil'), {'Shop': 15});
    expect(await shop.aside('oil'), {'Shop': 15});
  });

  test('what came back before there was a bill is not billed', () async {
    final order = await shop.promise({'oil': 10});
    await shop.send(order, {0: 10});
    final sent = await shop.promised(order);
    final back = sent.copyWith(
      items: [sent.items.single.copyWith(returnedQuantity: 2)],
    );
    expect(openToBill(back, back.items.single), (sent: 8, toGo: 0));
  });

  test('two phones at once make one bill of it', () async {
    final order = await shop.promise({'oil': 10});
    Future<String?> make() => shop.save(
      BookShop.paper([oil(10)], customer: 'mehta', number: '', promise: order),
    );
    String? other;
    shop.db.meanwhile = () async => other = await make();
    expect(await make(), isNull);
    expect(other, isNotNull);
    expect(shop.billing.errorMessage, contains('on a bill already'));
    expect(await shop.shelf('oil'), {'Shop': 10});
    expect(await shop.all('invoices'), hasLength(1));
  });

  test('pressing again after a lost answer finds the bill', () async {
    final order = await shop.promise({'oil': 10});
    final paper = BookShop.paper(
      [oil(10)],
      customer: 'mehta',
      number: '',
      promise: order,
    ).copyWith(id: 'my-bill');
    shop.db.losesAnswer = true;
    expect(await shop.save(paper), isNull);
    expect(await shop.save(paper), 'my-bill');
    expect(await shop.shelf('oil'), {'Shop': 10});
    expect(await shop.all('invoices'), hasLength(1));
  });

  group('taking the bill back', () {
    test('brings back what it moved, kept for the order again', () async {
      final order = await shop.promise({'oil': 10});
      await shop.send(order, {0: 4});
      final bill = await billFor(order, [oil(10)]);
      expect(await shop.cancel(bill.id), isTrue);

      // The 4 that were sent before are still with the customer.
      expect(await shop.shelf('oil'), {'Shop': 16});
      expect(await shop.aside('oil'), {'Shop': 6});
      final now = await shop.promised(order);
      expect(now.status, SOStatus.confirmed);
      expect(now.invoiceId, '');
      expect(now.items.single.dispatchedQuantity, 4);
      expect(openToBill(now, now.items.single), (sent: 4, toGo: 6));

      // And the right one is made after it.
      await billFor(order, [oil(10)]);
      expect(await shop.shelf('oil'), {'Shop': 10});
      expect(await shop.aside('oil'), isEmpty);
      final report = await shop.report();
      expect((report.revenue, report.grossProfit), (1200, 200));
    });

    test('leaves them free when this person may not keep aside', () async {
      final order = await shop.promise({'oil': 10});
      final bill = await billFor(order, [oil(10)]);
      expect(await shop.cancel(bill.id, mayKeepAside: false), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 20});
      expect(await shop.aside('oil'), isEmpty);
    });

    test('one of two leaves the other one on the order', () async {
      final order = await shop.promise({'oil': 10});
      final first = await billFor(order, [oil(4)]);
      final second = await billFor(order, [oil(6)]);
      expect(await shop.cancel(second.id), isTrue);
      final now = await shop.promised(order);
      expect(now.invoiceId, first.id);
      expect(now.items.single.billedQuantity, 4);
      expect(await shop.aside('oil'), {'Shop': 6});
    });
  });

  test('goods whose bill was taken back count as gone without one', () async {
    final order = await shop.promise({'oil': 10});
    await shop.send(order, {0: 4});
    final first = await billFor(order, [oil(4)]);
    // Nothing of this one had left before. It says so, or it would be taken for
    // a bill from before and stand for the 4 as well.
    final second = await billFor(order, [oil(6)]);
    expect(second.items.single.sentBefore, 0);
    expect(await shop.cancel(first.id), isTrue);

    final report = await shop.report();
    expect(report.withoutBill, 480);
    expect((report.revenue, report.grossProfit), (1200, 200));
  });

  test('an order from before with a bill has nothing left to bill', () async {
    final order = await shop.promise({'oil': 10});
    await shop.col('salesOrders').doc(order).update({'invoiceId': 'old'});
    expect(hasGoodsToBill(await shop.promised(order)), isFalse);
    expect(
      await shop.save(
        BookShop.paper([oil(1)], customer: 'mehta', number: '', promise: order),
      ),
      isNull,
    );
  });

  test('goods of an order that was called off are not sold', () async {
    final order = await shop.promise({'oil': 10});
    await shop.send(order, {0: 10});
    await shop.promises.cancelOrder(
      order: await shop.promised(order),
      userId: 'u1',
      userName: 'Ravi',
      defaultLocation: 'Shop',
    );
    expect(await shop.shelf('oil'), {'Shop': 20});
    final report = await shop.report();
    expect((report.revenue, report.grossProfit), (0, 0));
  });

  test('a bill from before the change counts its order once', () async {
    final order = await shop.promise({'oil': 10});
    await shop.send(order, {0: 10});
    // As an app from before wrote it: no line says what had left.
    final old = BookShop.paper(
      [BookShop.line('oil', 10, 120).copyWith(unitCostAtSale: 100)],
      customer: 'mehta',
      number: 'INV-9',
      promise: order,
      on: DateTime.now().add(const Duration(minutes: 1)),
    );
    await shop.col('invoices').add(old.toMap());
    final report = await shop.report();
    expect((report.revenue, report.grossProfit), (1200, 200));
  });
}
