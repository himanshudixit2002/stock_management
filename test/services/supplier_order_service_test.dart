import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/return_model.dart';

import '../helpers/book_shop.dart';

/// The life of an order from a supplier, as it stands in the books.
void main() {
  late BookShop shop;
  setUp(() async {
    shop = BookShop();
    await shop.product('oil', at: {'Shop': 1}, cost: 100);
    await shop.product('salt', at: {'Shop': 1}, cost: 20);
  });

  Future<bool> callOff(String id) async => shop.orders.cancelOrder(
    order: await shop.order(id),
    userId: 'u1',
    userName: 'Ravi',
    defaultLocation: 'Shop',
  );

  group('goods that come in with their order', () {
    test('are written down with the supplier and the price', () async {
      final id = await shop.ask({'oil': 10}, price: 104);
      expect(await shop.receive(id, {0: 8}, place: 'Shop'), isTrue);

      final row = (await shop.all('transactions')).single;
      expect(row['vendorId'], 'gupta');
      expect(row['vendorName'], 'gupta ji');
      final oil = await shop.one('products', 'oil');
      expect(oil['costPrice'], 104);
      expect(oil['vendorPrices'], {'gupta': 104});
      expect(oil['lastVendorId'], 'gupta');
      expect((await shop.all('priceHistory')).single['oldValue'], 100);
    });

    test('do not undo a price somebody typed after the order', () async {
      final id = await shop.ask({'oil': 10}, price: 104);
      await shop.col('products').doc('oil').update({'costPrice': 110});
      await shop.col('priceHistory').add({
        'productId': 'oil',
        'field': 'costPrice',
        'oldValue': 100,
        'newValue': 110,
        'timestamp': Timestamp.now(),
      });
      await shop.receive(id, {0: 10});
      expect(await shop.cost('oil'), 110);
    });

    test('a second phone hears that it is done', () async {
      final id = await shop.ask({'oil': 10});
      await shop.receive(id, {0: 10});
      expect(await shop.receive(id, {0: 10}), isFalse);
      expect(shop.orders.errorMessage, contains('is in already'));
      expect(await shop.shelf('oil'), {'Shop': 11});
    });

    test('a long order can come in small parts', () async {
      final goods = {for (var i = 0; i < 260; i++) 'p$i': 1};
      for (final id in goods.keys.take(3)) {
        await shop.product(id);
      }
      final id = await shop.ask(goods);
      expect(await shop.receive(id, {0: 1, 1: 1, 2: 1}), isTrue);
      expect(
        await shop.receive(id, {for (var i = 0; i < 260; i++) i: 1}),
        isFalse,
      );
    });
  });

  group('the rest is not coming', () {
    test('and the order is finished with what came', () async {
      final id = await shop.ask({'oil': 10, 'salt': 5});
      await shop.receive(id, {0: 8});
      expect(await shop.orders.closeRest(await shop.order(id)), isTrue);

      final done = await shop.order(id);
      expect(done.status, POStatus.received);
      expect(done.items.map((l) => (l.asked, l.quantity)), [(10, 8), (5, 0)]);
      expect(await shop.shelf('oil'), {'Shop': 9});
      expect(await shop.history(), hasLength(1));
    });

    test('counts what somebody took in a moment ago', () async {
      final id = await shop.ask({'oil': 10});
      final onThePage = await shop.order(id);
      await shop.receive(id, {0: 3});
      await shop.orders.closeRest(onThePage);
      expect((await shop.order(id)).items.single.quantity, 3);
    });
  });

  group('an order that is called off', () {
    test('moves nothing when nothing came', () async {
      final id = await shop.ask({'oil': 10});
      expect(await callOff(id), isTrue);
      expect((await shop.order(id)).status, POStatus.cancelled);
      expect(await shop.history(), isEmpty);
      expect(shop.orders.lastMoved, isEmpty);
    });

    test('gives back what came, from where it was put', () async {
      await shop.product('oil', at: {'Shop': 5, 'Godown': 1}, cost: 100);
      final id = await shop.ask({'oil': 10});
      await shop.receive(id, {0: 8}, place: 'Godown');
      expect(await callOff(id), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 5, 'Godown': 1});
      expect(shop.orders.lastMoved, {'oil'});
      expect((await shop.order(id)).items.single.receivedQuantity, 0);
    });

    test('knows what came in since the page was opened', () async {
      final id = await shop.ask({'oil': 10});
      final onThePage = await shop.order(id);
      await shop.receive(id, {0: 8});
      await shop.orders.cancelOrder(
        order: onThePage,
        userId: 'u1',
        userName: 'Ravi',
      );
      expect(await shop.shelf('oil'), {'Shop': 1});
    });

    test('says no when some is sold, and changes nothing', () async {
      final id = await shop.ask({'oil': 10, 'salt': 5});
      await shop.receive(id, {0: 10, 1: 5});
      await shop.save(
        BookShop.paper(
          [BookShop.line('salt', 4, 25)],
          customer: 'mehta',
          number: 'S-1',
        ),
      );
      expect(await callOff(id), isFalse);
      expect(shop.orders.errorMessage, contains('salt'));
      expect(await shop.shelf('oil'), {'Shop': 11});
      expect((await shop.order(id)).status, POStatus.received);
    });

    test('has to lose its bill first', () async {
      final id = await shop.ask({'oil': 10});
      await shop.receive(id, {0: 8});
      final bill = await shop.save(
        BookShop.paper([BookShop.line('oil', 8, 100)], order: id),
      );
      expect(await callOff(id), isFalse);
      expect(shop.orders.errorMessage, contains('B-1'));

      await shop.cancel(bill!);
      expect(await callOff(id), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 1});
      // Nothing is left that could take the goods out a second time.
      expect((await shop.order(id)).invoiceId, isEmpty);
    });
  });

  group('goods that go back to the supplier', () {
    Future<bool> giveBack(int n, {String order = ''}) async {
      final now = DateTime.now();
      final id = await shop.returns.addReturn(
        ReturnModel(
          id: '',
          type: ReturnType.vendorReturn,
          relatedOrderId: order,
          vendorId: 'gupta',
          vendorName: 'gupta ji',
          items: [
            ReturnItem(productId: 'oil', productName: 'oil', quantity: n),
          ],
          status: ReturnStatus.approved,
          createdAt: now,
          updatedAt: now,
        ),
      );
      return shop.returns.processReturn(
        returnModel: (await shop.data.getReturnById(id!))!,
        userId: 'u1',
        userName: 'Ravi',
        location: 'Shop',
        db: shop.data,
      );
    }

    test('are not to be paid for, and leave the order finished', () async {
      final order = await shop.ask({'oil': 10});
      await shop.receive(order, {0: 10});
      final bill = await shop.save(
        BookShop.paper([BookShop.line('oil', 10, 100, tax: 5)], order: order),
      );
      expect(await giveBack(2, order: order), isTrue);

      expect(await shop.shelf('oil'), {'Shop': 9});
      final owed = await shop.bill(bill!);
      expect(owed.creditedAmount, 210);
      expect(owed.outstanding, 840);
      final note = await shop.bill(owed.linkedCreditNoteId);
      // Not a credit note: that one lowers what the shop itself sold.
      expect(note.isDebitNote, isTrue);
      expect(note.vendorId, 'gupta');
      expect(note.invoiceNumber, 'DN-0001');
      expect(note.totalTax, 10);
      final done = await shop.order(order);
      expect(done.status, POStatus.received);
      expect(done.items.single.returnedQuantity, 2);
      expect(done.items.single.stillToCome, 0);
    });

    test('find their bill when nobody knows the order', () async {
      final bill = await shop.save(
        BookShop.paper([BookShop.line('oil', 10, 100)]),
      );
      await giveBack(1);
      expect((await shop.bill(bill!)).outstanding, 900);
      expect((await shop.all('returns')).single['refundAmount'], 100);
    });

    test('of a paid bill leave a word about the money', () async {
      final bill = await shop.save(
        BookShop.paper([BookShop.line('oil', 10, 100)]),
      );
      await shop.col('invoices').doc(bill).update({
        'amountPaid': 1000,
        'amountDue': 0,
        'status': 'paid',
      });
      expect(await giveBack(1), isTrue);
      expect(shop.returns.errorMessage, contains('paid already'));
    });

    test('are not taken out again when the order is called off', () async {
      final order = await shop.ask({'oil': 10});
      await shop.receive(order, {0: 8});
      await giveBack(2, order: order);
      expect(await shop.shelf('oil'), {'Shop': 7});
      expect(await callOff(order), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 1});
    });
  });

  test('a supplier with bills cannot be deleted', () async {
    await shop.col('vendors').doc('gupta').set({'name': 'Gupta'});
    await shop.col('invoices').add({
      'vendorId': 'gupta',
      'invoiceType': 'purchase',
    });
    await expectLater(shop.data.deleteVendor('gupta'), throwsException);
    expect((await shop.one('vendors', 'gupta'))['name'], 'Gupta');
  });
}
