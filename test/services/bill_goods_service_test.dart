import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';

import '../helpers/book_shop.dart';

/// What a bill really does to the shop's books, and what is left of it when it
/// is cancelled.
void main() {
  late BookShop shop;
  setUp(() => shop = BookShop());

  InvoiceItem line(String id, int n, double price, {String place = ''}) =>
      BookShop.line(id, n, price, place: place);

  group("a supplier's bill", () {
    test('brings its goods to the place that was chosen', () async {
      await shop.product('oil', at: {'Shop': 4, 'Godown': 2}, cost: 142);
      final id = await shop.save(
        BookShop.paper([line('oil', 12, 149, place: 'Godown')]),
      );

      expect(await shop.shelf('oil'), {'Shop': 4, 'Godown': 14});
      expect(await shop.history(), ['+12 oil at Godown, BILL #B-1']);
      final bill = await shop.bill(id!);
      expect(bill.status, InvoiceStatus.sent);
      expect(bill.stockDeducted, isTrue);
      expect(bill.items.single.location, 'Godown');
    });

    test('and keeps the place on the line when nobody chose one', () async {
      await shop.product('oil', at: {'Shop': 4});
      final id = await shop.save(BookShop.paper([line('oil', 12, 149)]));
      expect((await shop.bill(id!)).items.single.location, 'Shop');
    });

    test('writes the buying price, whose it is, and since when', () async {
      await shop.product('oil', cost: 142);
      final day = DateTime(2026, 12, 20);
      await shop.save(BookShop.paper([line('oil', 12, 149)], on: day));

      final oil = await shop.one('products', 'oil');
      expect(oil['costPrice'], 149);
      expect(oil['vendorPrices'], {'gupta': 149});
      expect((oil['vendorPriceDays']['gupta'] as Timestamp).toDate(), day);
      expect(oil['lastVendorId'], 'gupta');
      final change = (await shop.all('priceHistory')).single;
      expect(change['field'], 'costPrice');
      expect(change['oldValue'], 142);
      expect(change['newValue'], 149);
      // The supplier's page reads what came from the stock history.
      final row = (await shop.all('transactions')).single;
      expect(row['vendorId'], 'gupta');
      expect(row['vendorName'], 'gupta ji');
    });

    test('that is older than the last price leaves the price alone', () async {
      await shop.product('oil', cost: 142);
      await shop.save(
        BookShop.paper([line('oil', 1, 149)], on: DateTime(2026, 12, 20)),
      );
      await shop.save(
        BookShop.paper(
          [line('oil', 1, 130)],
          number: 'B-2',
          supplier: 'verma',
          on: DateTime(2026, 11, 3),
        ),
      );
      expect(await shop.cost('oil'), 149);
      expect((await shop.one('products', 'oil'))['vendorPrices'], {
        'gupta': 149,
        'verma': 130,
      });
    });

    test('says no and leaves nothing behind when a product is gone', () async {
      await shop.product('oil', at: {'Shop': 1}, cost: 142);
      final id = await shop.save(
        BookShop.paper([line('oil', 12, 149), line('salt', 5, 20)]),
      );
      expect(id, isNull);
      expect(
        shop.billing.errorMessage,
        contains('salt is not in your products'),
      );
      expect(await shop.shelf('oil'), {'Shop': 1});
      expect(await shop.cost('oil'), 142);
      expect(await shop.history(), isEmpty);
      expect(await shop.all('invoices'), isEmpty);
      expect(await shop.all('billingSequences'), isEmpty);
    });

    test('gets its number when it is saved, and only then', () async {
      await shop.product('oil');
      Future<String?> save(String id) =>
          shop.save(BookShop.paper([line(id, 1, 100)], number: ''));
      expect(await save('salt'), isNull);
      final id = await save('oil');
      expect((await shop.bill(id!)).invoiceNumber, 'BILL-0001');
      expect(await shop.history(), ['+1 oil at Shop, BILL #BILL-0001']);
      expect((await shop.company.get()).data()!['counts'], {'invoices': 1});
    });

    test('is saved once when the answer gets lost', () async {
      await shop.product('oil', at: {'Shop': 1});
      shop.db.losesAnswer = true;
      final id = await shop.save(BookShop.paper([line('oil', 12, 149)]));
      expect(id, isNotNull);
      expect(await shop.shelf('oil'), {'Shop': 13});
      expect(await shop.all('invoices'), hasLength(1));
    });

    test('is not half saved by somebody who may not change stock', () async {
      await shop.product('oil', at: {'Shop': 1}, cost: 142);
      final id = await shop.save(
        BookShop.paper([line('oil', 12, 149)]),
        mayMoveStock: false,
      );
      expect(id, isNull);
      expect(shop.billing.errorMessage, contains('may not change stock'));
      expect(await shop.shelf('oil'), {'Shop': 1});
    });
  });

  group('goods that came with their order', () {
    test('are not added again by the bill for a part of it', () async {
      await shop.product('oil', cost: 100);
      final order = await shop.ask({'oil': 10});
      await shop.receive(order, {0: 8});
      expect(await shop.shelf('oil'), {'Shop': 8});

      final id = await shop.save(
        BookShop.paper([line('oil', 8, 104)], order: order),
      );

      expect(await shop.shelf('oil'), {'Shop': 8});
      expect((await shop.bill(id!)).stockDeducted, isFalse);
      final left = await shop.order(order);
      expect(left.items.single.receivedQuantity, 8);
      expect(left.items.single.stillToCome, 2);
      expect(left.status, POStatus.partial);
      expect(left.invoiceId, id);
      // The bill knows better than the order what was paid.
      expect(await shop.cost('oil'), 104);
    });

    test('nor by the bill for all of it', () async {
      await shop.product('oil');
      final order = await shop.ask({'oil': 10});
      await shop.receive(order, {0: 10});
      await shop.save(BookShop.paper([line('oil', 10, 100)], order: order));
      expect(await shop.shelf('oil'), {'Shop': 10});
    });

    test('come in with the bill when nothing was received before', () async {
      await shop.product('oil');
      final order = await shop.ask({'oil': 10});
      await shop.save(
        BookShop.paper([line('oil', 10, 100, place: 'Godown')], order: order),
      );
      expect(await shop.shelf('oil'), {'Godown': 10});
      final done = await shop.order(order);
      expect(done.status, POStatus.received);
      expect(done.items.single.receivedLocation, 'Godown');
    });

    test('and a bill for the money needs no right to change stock', () async {
      await shop.product('oil', cost: 100);
      final order = await shop.ask({'oil': 10});
      await shop.receive(order, {0: 10});
      final id = await shop.save(
        BookShop.paper([line('oil', 10, 104)], order: order),
        mayMoveStock: false,
      );
      expect(id, isNotNull);
      expect(await shop.cost('oil'), 100);
    });
  });

  group("cancelling a customer's bill", () {
    test('puts the goods back where they left from', () async {
      await shop.product('oil', at: {'Attic': 3, 'Shop': 9}, cost: 100);
      final id = await shop.save(
        BookShop.paper([line('oil', 4, 120)], customer: 'mehta', number: 'S-1'),
      );
      expect(await shop.shelf('oil'), {'Attic': 3, 'Shop': 5});

      // By now another place is the first in the list.
      expect(await shop.cancel(id!, place: 'Attic'), isTrue);
      expect(await shop.shelf('oil'), {'Attic': 3, 'Shop': 9});
      expect(await shop.history(), [
        '-4 oil at Shop, INV #S-1',
        '+4 oil at Shop, Cancelled INV #S-1',
      ]);
      final bill = await shop.bill(id);
      expect(bill.isCancelled, isTrue);
      expect(bill.stockDeducted, isFalse);
    });

    /// A bill from before its lines kept a place.
    Future<String> oldBill(
      String number,
      List<InvoiceItem> lines, {
      DateTime? on,
      bool moved = true,
    }) async {
      final bill = BookShop.paper(
        lines,
        customer: 'mehta',
        number: number,
        on: on ?? BookShop.day,
      ).copyWith(stockDeducted: moved);
      return (await shop.col('invoices').add(bill.toMap())).id;
    }

    Future<void> wentOut(
      String reason,
      int n,
      String place, {
      DateTime? on,
      String type = 'stock_out',
    }) => shop.col('transactions').add({
      'productId': 'oil',
      'type': type,
      'quantity': n,
      'location': place,
      'reason': reason,
      'date': Timestamp.fromDate(on ?? BookShop.day),
    });

    test('reads the places of an old one from the stock history', () async {
      await shop.product('oil', at: {'Attic': 1});
      final id = await oldBill('S-1', [line('oil', 5, 120)]);
      await wentOut('INV #S-1', 3, 'Shop');
      await wentOut('INV #S-1 hold consumed', 2, 'Godown');
      await wentOut('INV #S-10', 7, 'Attic');

      expect(await shop.cancel(id), isTrue);
      expect(await shop.shelf('oil'), {'Attic': 1, 'Shop': 3, 'Godown': 2});
    });

    test('tells it from another with the same number', () async {
      await shop.product('oil');
      final id = await oldBill('S-1', [line('oil', 5, 120)]);
      await wentOut('INV #S-1', 5, 'Attic', on: DateTime(2025, 4, 1));
      await wentOut('INV #S-1', 5, 'Shop');
      await wentOut('INV #S-1', 5, 'Godown', on: DateTime(2027, 4, 1));
      await shop.cancel(id);
      expect(await shop.shelf('oil'), {'Shop': 5});
    });

    test('does not count a try that was rolled back', () async {
      await shop.product('oil');
      final id = await oldBill('S-1', [line('oil', 5, 120)]);
      await wentOut('INV #S-1', 5, 'Shop');
      await wentOut(
        'Rolled back INV #S-1',
        5,
        'Shop',
        type: 'stock_in',
        on: BookShop.day.add(const Duration(minutes: 1)),
      );
      await wentOut(
        'INV #S-1',
        5,
        'Godown',
        on: BookShop.day.add(const Duration(hours: 2)),
      );
      await shop.cancel(id);
      expect(await shop.shelf('oil'), {'Godown': 5});
    });

    test('puts them where the rest stands when nobody knows', () async {
      await shop.product('oil', at: {'Attic': 1, 'Godown': 8});
      final id = await oldBill('S-1', [line('oil', 5, 120)]);
      await shop.cancel(id, place: 'Shop');
      expect(await shop.shelf('oil'), {'Attic': 1, 'Godown': 13});
    });

    test('puts nothing back that never left', () async {
      await shop.product('oil', at: {'Shop': 2});
      final id = await oldBill('S-1', [line('oil', 5, 120)], moved: false);
      expect(await shop.cancel(id), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 2});
    });

    test('a second tap or a second phone puts them back once', () async {
      await shop.product('oil', at: {'Shop': 9});
      final id = await shop.save(
        BookShop.paper([line('oil', 4, 120)], customer: 'mehta', number: 'S-1'),
      );
      await Future.wait([shop.cancel(id!), shop.cancel(id)]);
      expect(await shop.cancel(id), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 9});
    });

    test('and once when the answer got lost', () async {
      await shop.product('oil', at: {'Shop': 9});
      final id = await shop.save(
        BookShop.paper([line('oil', 4, 120)], customer: 'mehta', number: 'S-1'),
      );
      shop.db.losesAnswer = true;
      expect(await shop.cancel(id!), isFalse);
      expect(await shop.cancel(id), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 9});
    });

    test('counts what another phone sold in the same moment', () async {
      await shop.product('oil', at: {'Shop': 9});
      final id = await shop.save(
        BookShop.paper([line('oil', 4, 120)], customer: 'mehta', number: 'S-1'),
      );
      shop.db.meanwhile = () => shop.col('products').doc('oil').update({
        'locationQuantities.Shop': 3,
        'quantity': 3,
      });
      expect(await shop.cancel(id!), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 7});
    });

    test('never puts them on the road or with a worker', () async {
      await shop.product('oil', at: {'In transit': 6, 'Shop': 1});
      final id = await oldBill('S-1', [
        line('oil', 5, 120, place: 'In transit'),
      ]);
      await shop.cancel(id, place: 'Godown');
      expect(await shop.shelf('oil'), {'In transit': 6, 'Shop': 6});
    });

    test('needs the right to change stock, or nothing happens', () async {
      await shop.product('oil', at: {'Shop': 9});
      final id = await shop.save(
        BookShop.paper([line('oil', 4, 120)], customer: 'mehta', number: 'S-1'),
      );
      expect(await shop.cancel(id!, mayMoveStock: false), isFalse);
      expect(shop.billing.errorMessage, contains('may not change stock'));
      expect((await shop.bill(id)).isCancelled, isFalse);
      expect(await shop.shelf('oil'), {'Shop': 5});
    });

    test('says so when a product is deleted, and does the rest', () async {
      await shop.product('oil', at: {'Shop': 9});
      await shop.product('salt', at: {'Shop': 9});
      final id = await shop.save(
        BookShop.paper(
          [line('oil', 4, 120), line('salt', 1, 20)],
          customer: 'mehta',
          number: 'S-1',
        ),
      );
      await shop.col('products').doc('salt').delete();
      expect(await shop.cancel(id!), isTrue);
      expect(await shop.shelf('oil'), {'Shop': 9});
      expect(shop.billing.saveWarning, contains('salt'));
    });

    test('is refused with money or a credit note on it', () async {
      await shop.product('oil', at: {'Shop': 9});
      final id = await shop.save(
        BookShop.paper([line('oil', 4, 120)], customer: 'mehta', number: 'S-1'),
      );
      final ref = shop.col('invoices').doc(id);
      await ref.update({'amountPaid': 100, 'status': 'overdue'});
      expect(await shop.cancel(id!), isFalse);
      await ref.update({'amountPaid': 0, 'creditedAmount': 120});
      expect(await shop.cancel(id), isFalse);
      expect(await shop.shelf('oil'), {'Shop': 5});
    });

    test(
      'is refused when the product is counted in another unit now',
      () async {
        await shop.product('oil', at: {'Shop': 9});
        final id = await shop.save(
          BookShop.paper(
            [line('oil', 4, 120)],
            customer: 'mehta',
            number: 'S-1',
          ),
        );
        await shop.col('products').doc('oil').update({
          'unitsConvertedAt': Timestamp.fromDate(
            DateTime.now().add(const Duration(minutes: 1)),
          ),
        });
        expect(await shop.cancel(id!), isFalse);
        expect(shop.billing.errorMessage, contains('oil'));
        expect(await shop.shelf('oil'), {'Shop': 5});
      },
    );
  });

  group("cancelling a supplier's bill", () {
    test('takes the goods out again, and puts the old prices back', () async {
      final before = DateTime(2026, 11, 2);
      await shop.product(
        'oil',
        at: {'Shop': 4, 'Godown': 2},
        cost: 142,
        more: {
          'vendorPrices': {'gupta': 140, 'verma': 139},
          'vendorPriceDays': {
            'gupta': Timestamp.fromDate(before),
            'verma': Timestamp.fromDate(before),
          },
        },
      );
      final id = await shop.save(
        BookShop.paper([line('oil', 12, 149, place: 'Godown')]),
      );
      expect((await shop.one('products', 'oil'))['vendorPrices'], {
        'gupta': 149,
        'verma': 139,
      });
      expect(await shop.cancel(id!, place: 'Shop'), isTrue);

      expect(await shop.shelf('oil'), {'Shop': 4, 'Godown': 2});
      expect(await shop.cost('oil'), 142);
      final oil = await shop.one('products', 'oil');
      expect(oil['vendorPrices'], {'gupta': 140, 'verma': 139});
      expect(oil['vendorPriceDays']['gupta'], Timestamp.fromDate(before));
      expect(
        (await shop.history()).last,
        '-12 oil at Godown, Cancelled BILL #B-1',
      );
      final prices = await shop.all('priceHistory');
      expect(prices.map((p) => p['newValue']), [149, 142]);
    });

    test('leaves nothing of it on a shelf that was empty before', () async {
      await shop.product('oil', at: {'Shop': 4});
      final id = await shop.save(
        BookShop.paper([line('oil', 12, 149, place: 'Godown')]),
      );
      await shop.cancel(id!);
      expect(await shop.shelf('oil'), {'Shop': 4});
      final oil = await shop.one('products', 'oil');
      expect(oil['vendorPrices'], isEmpty);
      expect(oil['vendorPriceDays'], isEmpty);
    });

    test('leaves what is on its way to another place', () async {
      await shop.product('oil');
      final id = await shop.save(BookShop.paper([line('oil', 12, 149)]));
      await shop.col('products').doc('oil').update({
        'locationQuantities': {'Shop': 4, 'In transit': 8},
      });
      expect(await shop.cancel(id!), isFalse);
      expect(shop.billing.goodsGone!.short.single.left, 4);
    });

    test('leaves a price that somebody set since', () async {
      await shop.product('oil', cost: 142);
      final id = await shop.save(BookShop.paper([line('oil', 12, 149)]));
      await shop.col('products').doc('oil').update({'costPrice': 151});
      await shop.cancel(id!);
      expect(await shop.cost('oil'), 151);
    });

    test('finds goods that were carried to another place', () async {
      await shop.product('oil');
      final id = await shop.save(
        BookShop.paper([line('oil', 12, 149, place: 'Godown')]),
      );
      await shop.col('products').doc('oil').update({
        'locationQuantities': {'Godown': 6, 'Shop': 8},
        'quantity': 14,
        'heldLocationQuantities': {'Godown': 1},
        'heldQuantity': 1,
      });
      await shop.cancel(id!);
      expect(await shop.shelf('oil'), {'Godown': 1, 'Shop': 1});
      expect((await shop.history()).skip(1), [
        '-5 oil at Godown, Cancelled BILL #B-1',
        '-7 oil at Shop, Cancelled BILL #B-1',
      ]);
    });

    test('asks when some are sold, and can leave the stock alone', () async {
      await shop.product('oil');
      final id = await shop.save(BookShop.paper([line('oil', 12, 149)]));
      await shop.save(
        BookShop.paper([line('oil', 5, 160)], customer: 'mehta', number: 'S-1'),
      );

      expect(await shop.cancel(id!), isFalse);
      expect(
        shop.billing.goodsGone!.message,
        'This bill brought 12 oil, and only 7 are left to take out.',
      );
      expect((await shop.bill(id)).isCancelled, isFalse);
      expect(await shop.shelf('oil'), {'Shop': 7});

      expect(await shop.cancel(id, leaveGoods: true), isTrue);
      expect((await shop.bill(id)).isCancelled, isTrue);
      expect(await shop.shelf('oil'), {'Shop': 7});
    });

    test('never takes what is kept aside for somebody', () async {
      await shop.product('oil');
      final id = await shop.save(BookShop.paper([line('oil', 12, 149)]));
      await shop.col('products').doc('oil').update({
        'heldLocationQuantities': {'Shop': 2},
        'heldQuantity': 2,
      });
      expect(await shop.cancel(id!), isFalse);
      expect(await shop.shelf('oil'), {'Shop': 12});
    });

    test('its order waits for the goods again', () async {
      await shop.product('oil');
      final order = await shop.ask({'oil': 12});
      final id = await shop.save(
        BookShop.paper([line('oil', 12, 149)], order: order),
      );
      expect((await shop.order(order)).receivedDate, isNotNull);
      await shop.cancel(id!);
      final again = await shop.order(order);
      expect(again.status, POStatus.sent);
      expect(again.items.single.receivedQuantity, 0);
      expect(again.receivedDate, isNull);
      expect(again.invoiceId, isEmpty);
    });

    test('goods that came with the order stay', () async {
      await shop.product('oil');
      final order = await shop.ask({'oil': 10});
      await shop.receive(order, {0: 8});
      final id = await shop.save(
        BookShop.paper([line('oil', 8, 104)], order: order),
      );
      await shop.cancel(id!);
      expect(await shop.shelf('oil'), {'Shop': 8});
      final left = await shop.order(order);
      expect(left.items.single.receivedQuantity, 8);
      expect(left.invoiceId, isEmpty);
    });

    test('an order that was only made along with it goes too', () async {
      await shop.product('oil');
      final id = await shop.save(
        BookShop.paper([line('oil', 8, 104)]),
        orderAlong: true,
      );
      final made = (await shop.bill(id!)).linkedPurchaseOrderId;
      expect((await shop.order(made)).status, POStatus.received);
      await shop.cancel(id);
      expect((await shop.order(made)).status, POStatus.cancelled);
    });
  });

  test('a note that is taken back gives its bill the balance back', () async {
    await shop.product('oil', at: {'Shop': 9});
    final id = await shop.save(
      BookShop.paper([line('oil', 4, 100)], customer: 'mehta', number: 'S-1'),
    );
    await shop.data.issueCreditNote(
      sourceInvoiceId: id!,
      creditNote: BookShop.paper(
        [line('', 1, 400)],
        customer: 'mehta',
        number: 'CN-1',
      ),
    );
    expect((await shop.bill(id)).status, InvoiceStatus.paid);
    final note = (await shop.bill(id)).linkedCreditNoteId;

    expect(await shop.cancel(note), isTrue);
    final bill = await shop.bill(id);
    expect(bill.outstanding, 400);
    expect(bill.amountDue, 400);
    expect(bill.status, InvoiceStatus.sent);
  });
}
