import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/services/bill_origin.dart';
import 'package:stock_management/services/counter_sale_service.dart';
import 'package:stock_management/services/slip_service.dart';

import '../helpers/book_shop.dart';

/// Bills that are made from something that lies there already: a name slip with a
/// deposit, money the shop holds, a bill that was not finished. Each is used up
/// once, whoever presses and however often.
void main() {
  late BookShop shop;
  late CounterSaleService bills;
  late SlipService slips;

  setUp(() async {
    shop = BookShop();
    bills = CounterSaleService(companyId: 'c1', firestore: shop.db);
    slips = SlipService(companyId: 'c1', firestore: shop.db);
    await shop.product('saree', at: {'Shop': 3, 'Godown': 4}, cost: 600);
    await shop.product('shawl', at: {'Shop': 5}, cost: 300);
  });

  InvoiceItem saree(int n, {String place = ''}) =>
      BookShop.line('saree', n, 1000, place: place);
  InvoiceItem shawl(int n) => BookShop.line('shawl', n, 500);

  Future<void> tie(
    String id,
    Map<String, int> goods, {
    String place = 'Shop',
  }) => slips.tie(
    SlipDraft(
      id: id,
      customerId: 'asha',
      customerName: 'Asha',
      place: place,
      goods: [
        for (final MapEntry(:key, :value) in goods.entries)
          SlipGoods(
            productId: key,
            name: key,
            quantity: value,
            unit: 'pcs',
            price: 1000,
          ),
      ],
    ),
    userId: 'u1',
    userName: 'Ravi',
  );
  Future<List<NameSlip>> tied() async => NameSlip.of([
    for (final doc in (await shop.col('stockHolds').get()).docs)
      StockHoldModel.fromMap(doc.data(), doc.id),
  ]);
  BillOrigin ofSlip(String id) => KeptGoodsOrigin(
    companyId: 'c1',
    firestore: shop.db,
    sourceType: 'slip',
    sourceId: id,
  );

  Future<CounterSaleResult> make(
    List<InvoiceItem> lines, {
    String id = 'b1',
    BillOrigin? origin,
    double useKept = 0,
    String slip = '',
    bool fromDraft = false,
    DateTime? seen,
    String by = 'u1',
  }) => bills.post(
    invoice: BookShop.paper(
      lines,
      customer: 'asha',
      number: '',
    ).copyWith(id: id),
    saleId: id,
    invoicePrefix: 'INV',
    defaultLocation: 'Shop',
    actingUserId: by,
    actingUserName: by,
    origin: origin,
    useKept: useKept,
    keptSlipId: slip,
    fromDraft: fromDraft,
    draftSeen: seen,
    action: 'bill_made',
  );

  Matcher says(String words) => throwsA(
    isA<CounterSaleException>().having(
      (e) => e.message,
      'words',
      contains(words),
    ),
  );

  group('from a name slip', () {
    test('its goods leave first, from where they were tied', () async {
      await tie('s1', {'saree': 5});
      expect(await shop.aside('saree'), {'Shop': 3, 'Godown': 2});

      final made = await make([saree(5)], origin: ofSlip('s1'));

      expect(made.invoice.stockDeducted, isTrue);
      expect(await shop.shelf('saree'), {'Godown': 2});
      expect(await shop.aside('saree'), isEmpty);
      expect(await tied(), isEmpty);
      expect((await shop.history()).skip(2), [
        '-3 saree at Shop, INV #INV-0001',
        '-2 saree at Godown, INV #INV-0001',
      ]);
    });

    test('what is not on the bill stays tied', () async {
      await tie('s1', {'saree': 2, 'shawl': 2});
      await make([saree(1)], origin: ofSlip('s1'));
      expect(await shop.aside('saree'), {'Shop': 1});
      expect(await shop.aside('shawl'), {'Shop': 2});
      expect((await tied()).single.pieces, 3);
    });

    test('more than was tied comes from what is free, never from the slip of '
        'somebody else', () async {
      await tie('s1', {'shawl': 2});
      await tie('other', {'shawl': 2});
      await expectLater(
        make([shawl(4)], origin: ofSlip('s1')),
        throwsA(
          isA<StockShortException>().having(
            (e) => e.shortages.single.available,
            'theirs and the free one',
            3,
          ),
        ),
      );
      expect(await shop.aside('shawl'), {'Shop': 4});
      await make([shawl(3)], origin: ofSlip('s1'));
      expect(await shop.shelf('shawl'), {'Shop': 2});
      expect(await shop.aside('shawl'), {'Shop': 2});
      expect((await tied()).single.id, 'other');
    });

    test('two phones at once make one bill of it', () async {
      await tie('s1', {'saree': 2});
      shop.db.meanwhile = () =>
          make([saree(2)], id: 'b2', origin: ofSlip('s1'), by: 'u2');
      await expectLater(
        make([saree(2)], origin: ofSlip('s1')),
        throwsA(isA<SlipIsEmptyException>()),
      );
      // There are more of them. They were not sold in place of the tied ones.
      expect(await shop.shelf('saree'), {'Shop': 1, 'Godown': 4});
      expect(await shop.all('invoices'), hasLength(1));
    });
  });

  group('paid with money the shop holds', () {
    Future<void> holds(
      double kept, {
      Map<String, double> forSlips = const {},
    }) => shop.col('khata').doc('asha').set({
      'partyId': 'asha',
      'side': 'customer',
      'kept': kept,
      'keptFor': forSlips,
    });

    /// What is held, and what of it for which slip.
    Future<List<Object?>> held() async {
      final khata = await shop.one('khata', 'asha');
      return [khata['kept'], khata['keptFor']];
    }

    test('it is used once, also when the answer got lost', () async {
      await holds(700);
      shop.db.losesAnswer = true;
      await expectLater(make([saree(1)], useKept: 700), throwsException);
      final again = await make([saree(1)], useKept: 700);

      expect(again.alreadySaved, isTrue);
      final bill = again.invoice;
      expect(
        (bill.amountPaid, bill.amountDue, bill.status),
        (700, 300, InvoiceStatus.partiallyPaid),
      );
      expect(bill.payments.single.method, 'advance');
      expect(await held(), [0, isEmpty]);
    });

    test('never more than the bill comes to', () async {
      await holds(1500);
      final bill = (await make([saree(1)], useKept: 1500)).invoice;
      expect(
        (bill.amountPaid, bill.amountDue, bill.status),
        (1000, 0, InvoiceStatus.paid),
      );
      expect(await held(), [500, isEmpty]);
    });

    test('somebody else was quicker: nothing is written', () async {
      await holds(700);
      shop.db.meanwhile = () => make([shawl(2)], id: 'b2', useKept: 700);
      await expectLater(
        make([saree(1)], useKept: 700),
        says('You hold no money of asha any more'),
      );
      expect(await shop.all('invoices'), hasLength(1));
      expect(await shop.shelf('saree'), {'Shop': 3, 'Godown': 4});
      expect(
        (await shop.all('billingSequences')).single['nextInvoiceNumber'],
        2,
      );
    });

    test('the deposit of a slip pays the bill of that slip only', () async {
      await tie('s1', {'saree': 1});
      await holds(600, forSlips: {'s1': 500});
      await expectLater(
        make([shawl(1)], id: 'b2', useKept: 500),
        says('You hold less money'),
      );
      final bill = (await make(
        [saree(1)],
        origin: ofSlip('s1'),
        useKept: 500,
        slip: 's1',
      )).invoice;
      expect((bill.amountPaid, bill.amountDue), (500, 500));
      expect(await held(), [100, isEmpty]);
    });
  });

  group('a bill that was not finished', () {
    Future<InvoiceModel> put(
      List<InvoiceItem> lines, {
      bool isNew = true,
      DateTime? seen,
      DateTime? at,
    }) async {
      final draft = BookShop.paper(
        lines,
        customer: 'asha',
        number: '',
        status: InvoiceStatus.draft,
      ).copyWith(id: 'b1', updatedAt: at);
      await bills.putDown(draft, isNew: isNew, seen: seen);
      return shop.bill('b1');
    }

    Future<Object?> counted() async =>
        ((await shop.company.get()).data()!['counts'] as Map)['invoices'];

    test('has no number, moves nothing, and nobody owes for it', () async {
      final draft = await put([saree(2)]);
      expect((draft.isDraft, draft.invoiceNumber), (true, ''));
      expect(draft.outstanding, 0);
      expect(await shop.shelf('saree'), {'Shop': 3, 'Godown': 4});
      expect(await shop.all('billingSequences'), isEmpty);
      expect(await counted(), 1);
    });

    test('becomes the bill once, with the first free number', () async {
      final draft = await put([saree(2)]);
      // Somebody else is served in between.
      expect(
        (await make([shawl(1)], id: 'b2')).invoice.invoiceNumber,
        'INV-0001',
      );

      final made = await make(
        [saree(2), shawl(1)],
        fromDraft: true,
        seen: draft.updatedAt,
      );
      expect(made.invoice.invoiceNumber, 'INV-0002');
      expect(await shop.shelf('saree'), {'Shop': 1, 'Godown': 4});
      expect(await shop.shelf('shawl'), {'Shop': 3});
      expect(await counted(), 2, reason: 'it was counted when it was put down');

      final again = await make([saree(2)], fromDraft: true);
      expect(again.alreadySaved, isTrue);
      expect(again.invoice.items, hasLength(2));
      expect(await shop.shelf('saree'), {'Shop': 1, 'Godown': 4});
    });

    test('stays with whoever began it, to the last thousandth', () async {
      await put([saree(1)]);
      final at = Timestamp(1798000000, 123456789);
      await shop.col('invoices').doc('b1').update({
        'createdAt': at,
        'createdBy': 'u9',
        'createdByName': 'Raju',
      });
      final now = await shop.bill('b1');
      await bills.putDown(
        now.copyWith(createdAt: DateTime(2026, 12, 25), createdBy: 'u1'),
        isNew: false,
      );
      expect((await shop.one('invoices', 'b1'))['createdAt'], at);
      await make([saree(1)], fromDraft: true);
      final bill = await shop.one('invoices', 'b1');
      expect(
        (bill['createdAt'], bill['createdBy'], bill['createdByName']),
        (at, 'u9', 'Raju'),
      );
    });

    test('keeps the number an app from before gave it', () async {
      await put([saree(1)]);
      await shop.col('invoices').doc('b1').update({
        'invoiceNumber': 'INV-0040',
      });
      final made = await make([saree(1)], fromDraft: true);
      expect(made.invoice.invoiceNumber, 'INV-0040');
      expect(await shop.all('billingSequences'), isEmpty);
    });

    test('goods that left with it already do not leave again', () async {
      await put([saree(1)]);
      await shop.col('invoices').doc('b1').update({'stockDeducted': true});
      final made = await make([saree(1)], fromDraft: true);
      expect(made.invoice.stockDeducted, isTrue);
      expect(await shop.shelf('saree'), {'Shop': 3, 'Godown': 4});
    });

    test('pressing again after a lost answer finds it', () async {
      final draft = await put([saree(2)]);
      shop.db.losesAnswer = true;
      await expectLater(
        make([saree(2)], fromDraft: true, seen: draft.updatedAt),
        throwsException,
      );
      final again = await make(
        [saree(2)],
        fromDraft: true,
        seen: draft.updatedAt,
      );
      expect(again.invoice.invoiceNumber, 'INV-0001');
      expect(await shop.shelf('saree'), {'Shop': 1, 'Godown': 4});
    });

    test('two phones finish it at once: there is one bill', () async {
      final draft = await put([saree(2)]);
      shop.db.meanwhile = () =>
          make([saree(2)], fromDraft: true, seen: draft.updatedAt, by: 'u2');
      final second = await make(
        [saree(2)],
        fromDraft: true,
        seen: draft.updatedAt,
      );
      expect(second.alreadySaved, isTrue);
      expect(await shop.all('invoices'), hasLength(1));
      expect(await shop.shelf('saree'), {'Shop': 1, 'Godown': 4});
    });

    test('what somebody else added to it is not written over', () async {
      final mine = await put([saree(1)], at: DateTime(2026, 12, 25, 10));
      final theirs = await put(
        [saree(1), shawl(1)],
        isNew: false,
        seen: mine.updatedAt,
        at: DateTime(2026, 12, 25, 11),
      );
      await expectLater(
        make([saree(1)], fromDraft: true, seen: mine.updatedAt),
        throwsA(isA<DraftChangedException>()),
      );
      await expectLater(
        put([saree(3)], isNew: false, seen: mine.updatedAt),
        throwsA(isA<DraftChangedException>()),
      );
      expect((await shop.bill('b1')).items, hasLength(2));
      expect(await counted(), 1);
      await make([saree(1)], fromDraft: true, seen: theirs.updatedAt);
      expect((await shop.bill('b1')).isDraft, isFalse);
    });

    test('a bill that is made does not turn back into one', () async {
      final draft = await put([saree(1)]);
      await make([saree(1)], fromDraft: true);
      await expectLater(
        put([saree(2)], isNew: false, seen: draft.updatedAt),
        says('made already: INV-0001'),
      );
      expect((await shop.bill('b1')).items.single.quantity, 1);
    });
  });
}
