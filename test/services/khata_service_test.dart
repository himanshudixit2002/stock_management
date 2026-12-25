import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/utils/khata.dart';

import '../helpers/exact_firestore.dart';

/// Sharma ji owes 900 from the paper book and has four bills open: 800, 650, 900
/// and 400. 3,650 in all.
void main() {
  late ExactFirestore store;
  late KhataService khatas;

  const sharma = KhataParty(id: 'sharma', name: 'Sharma ji', phone: '98765');
  const raju = KhataActor(userId: 'raju', userName: 'Raju');

  CollectionReference<Map<String, dynamic>> of(String name) =>
      store.collection('companies').doc('shop').collection(name);

  DateTime day(int d, [int hour = 10]) => DateTime(2026, 11, d, hour);

  Future<void> bill(
    String id,
    double total,
    DateTime at, {
    String customer = 'sharma',
    InvoiceType type = InvoiceType.sales,
    InvoiceStatus status = InvoiceStatus.sent,
    String supplier = '',
    Map<String, dynamic> extra = const {},
  }) => of('invoices').doc(id).set({
    ...InvoiceModel(
      id: id,
      invoiceType: type,
      invoiceNumber: 'INV-$id',
      customerId: customer,
      customerName: customer.isEmpty ? 'No record' : 'Sharma ji',
      vendorId: supplier,
      status: status,
      grandTotal: total,
      amountDue: total,
      invoiceDate: at,
      dueDate: at,
      createdAt: at,
      updatedAt: at,
    ).toMap(),
    ...extra,
  });

  setUp(() async {
    store = ExactFirestore();
    khatas = KhataService(companyId: 'shop', firestore: store);
    await bill('101', 800, day(3));
    await bill('107', 650, day(8));
    await bill('112', 900, day(22));
    await bill('118', 400, DateTime(2026, 12, 9, 10));
    await khatas.setOldBalance(
      party: sharma,
      amount: 900,
      day: day(1),
      note: 'red book, page 14',
      actor: raju,
    );
  });

  Future<InvoiceModel> stored(String id) async =>
      InvoiceModel.fromMap((await of('invoices').doc(id).get()).data()!, id);
  Future<KhataModel?> khata([String id = 'sharma']) async {
    final data = (await of('khata').doc(id).get()).data();
    return data == null ? null : KhataModel.fromMap(data, id);
  }

  Future<ReceiptModel> receipt(String id) async =>
      ReceiptModel.fromMap((await of('receipts').doc(id).get()).data()!, id);

  /// Whatever the pages would show, from what is really stored.
  Future<double> owed() async => owes(
    bills: [
      for (final id in ['101', '107', '112', '118']) await stored(id),
    ],
    khata: await khata(),
  );

  TakeMoney ask(
    String id,
    double amount, {
    String method = 'cash',
    List<MoneyWay>? ways,
    double letGo = 0,
    String first = '',
    String keepFor = '',
    double? onScreen,
    KhataParty party = sharma,
    List<String> bills = const ['101', '107', '112', '118'],
  }) => TakeMoney(
    receiptId: id,
    party: party,
    ways: ways ?? [if (amount > 0) MoneyWay(method, amount)],
    openBillIds: bills,
    letGo: letGo,
    first: first,
    keepFor: keepFor,
    owedOnScreen: onScreen,
    takenBy: raju,
    at: DateTime(2026, 12, 25, 16, 30),
    registerSessionId: 'till-1',
  );

  test('2,000 goes to the old balance, then to the oldest bills', () async {
    final slip = await khatas.takeMoney(ask('r1', 2000), actor: raju);
    expect((slip.owedBefore, slip.owedAfter), (3650, 1650));
    expect(await owed(), 1650);
    expect((await khata())!.oldLeft, 0);
    expect((await khata())!.old, 900, reason: 'what stood there stays');
    expect((await stored('101')).status, InvoiceStatus.paid);
    final part = await stored('107');
    expect((part.amountPaid, part.outstanding), (300, 350));
    expect(part.status, InvoiceStatus.partiallyPaid);
    expect((await stored('112')).payments, isEmpty);

    // The slip knows where everything went, and each payment knows its slip.
    final kept = await receipt('r1');
    expect(
      [for (final p in kept.spread) (p.billId, p.paid)],
      [('', 900.0), ('101', 800.0), ('107', 300.0)],
    );
    expect(ReceiptModel.receiptOf(part.payments.single.id), 'r1');
    expect(kept.takenByName, 'Raju');
    expect(kept.registerSessionId, 'till-1');
  });

  test(
    'pressed twice, or sent again after a lost answer, it counts once',
    () async {
      store.losesAnswer = true;
      await expectLater(
        khatas.takeMoney(ask('r1', 2000), actor: raju),
        throwsA(isA<FirebaseException>()),
      );
      final again = await khatas.takeMoney(ask('r1', 2000), actor: raju);
      expect(again.owedAfter, 1650);
      expect(await owed(), 1650);
      expect((await of('receipts').get()).docs, hasLength(1));
    },
  );

  test('two phones at the same moment', () async {
    // While Raju takes 2,000, somebody else takes 700 for bill 101.
    store.meanwhile = () => khatas
        .takeMoney(ask('other', 700, first: '101'), actor: raju)
        .then((_) {});
    await khatas.takeMoney(ask('r1', 2000), actor: raju);
    expect(await owed(), 950, reason: '3,650 less both');
    expect((await stored('101')).payments, hasLength(2));
    expect((await stored('101')).outstanding, 0);
  });

  test('what changed since the sheet was opened is shown first', () async {
    await khatas.takeMoney(ask('other', 700), actor: raju);
    await expectLater(
      khatas.takeMoney(ask('r1', 2000, onScreen: 3650), actor: raju),
      throwsA(isA<KhataChangedException>()),
    );
    expect(await owed(), 2950, reason: 'nothing was written');
    await khatas.takeMoney(ask('r1', 2000, onScreen: 2950), actor: raju);
    expect(await owed(), 950);
  });

  test('part cash and part UPI is one slip', () async {
    final slip = await khatas.takeMoney(
      ask(
        'r1',
        0,
        ways: const [
          MoneyWay('cash', 1000),
          MoneyWay('upi', 1000, reference: 'T99'),
        ],
      ),
      actor: raju,
    );
    expect(slip.amount, 2000);
    final bill = await stored('101');
    expect(
      [for (final p in bill.payments) (p.method, p.amount, p.referenceNumber)],
      [('cash', 100.0, ''), ('upi', 700.0, 'T99')],
    );
  });

  test('more than they owe is kept, and used for the next bill', () async {
    await khatas.takeMoney(ask('r1', 3900), actor: raju);
    expect((await khata())!.kept, 250);
    expect(await owed(), -250);

    await bill('130', 540, DateTime(2026, 12, 26));
    // The counter would do this inside the sale. Here afterwards, by hand.
    await khatas.useKept(ask('u1', 0, bills: ['130']), actor: raju);
    final next = await stored('130');
    expect(next.outstanding, 290);
    expect(next.payments.single.method, MoneyWay.advance);
    expect(isNewMoney(next.payments.single), isFalse);
    expect((await khata())!.kept, 0);
    expect((await receipt('u1')).kind, ReceiptKind.used);
  });

  test('"leave it, the last 50"', () async {
    await khatas.takeMoney(ask('r1', 3600, letGo: 50), actor: raju);
    expect(await owed(), 0);
    final last = await stored('118');
    expect((last.amountPaid, last.letGoAmount), (350, 50));
    expect(last.status, InvoiceStatus.paid);
    // An app from before this only knows creditedAmount, and must not ask for
    // the 50 either.
    expect(last.creditedAmount, 50);
  });

  test('what the customer names comes first', () async {
    await khatas.takeMoney(ask('r1', 400, first: '118'), actor: raju);
    expect((await stored('118')).outstanding, 0);
    expect((await khata())!.oldLeft, 900);
    await khatas.takeMoney(ask('r2', 900, first: Debt.oldBalance), actor: raju);
    expect((await khata())!.oldLeft, 0);
  });

  group('under a rupee', () {
    test('116 for 116.82 settles it', () async {
      await bill('9', 116.82, day(1), customer: 'asha');
      const asha = KhataParty(id: 'asha', name: 'Asha');
      final slip = await khatas.takeMoney(
        ask('r1', 116, party: asha, bills: ['9']),
        actor: raju,
      );
      expect(slip.owedAfter, 0);
      expect((await stored('9')).status, InvoiceStatus.paid);
      expect((await stored('9')).letGoAmount, 0.82);
      // Nobody needs a khata record for that.
      expect(await khata('asha'), isNull);
    });

    test(
      '117 for 116.82 settles it too, and all of it is in the drawer',
      () async {
        await bill('9', 116.82, day(1), customer: 'asha');
        const asha = KhataParty(id: 'asha', name: 'Asha');
        final slip = await khatas.takeMoney(
          ask('r1', 117, party: asha, bills: ['9']),
          actor: raju,
        );
        expect((slip.owedAfter, slip.kept, slip.rounding), (0, 0, 0.18));
        final onBill = (await stored('9')).payments.single.amount;
        final beside = moneyOffBills([slip]).fold(0.0, (a, m) => a + m.amount);
        expect(onBill + beside, closeTo(117, 0.0001));
      },
    );
  });

  group('it was wrong', () {
    test('a slip is taken back, and everything is as before', () async {
      final before = {
        for (final id in ['101', '107', '112', '118']) id: await stored(id),
      };
      await khatas.takeMoney(ask('r1', 3620, letGo: 30), actor: raju);
      expect(await owed(), 0);
      await khatas.takeBack(receiptId: 'r1', why: 'wrong amount', actor: raju);
      expect(await owed(), 3650);
      for (final MapEntry(key: id, value: was) in before.entries) {
        final now = await stored(id);
        expect(
          (now.amountPaid, now.creditedAmount, now.letGoAmount, now.status),
          (was.amountPaid, was.creditedAmount, was.letGoAmount, was.status),
        );
        expect(now.payments, isEmpty);
      }
      final slip = await receipt('r1');
      expect(slip.state, ReceiptState.takenBack);
      expect((slip.why, slip.stateByName), ('wrong amount', 'Raju'));
      expect(slip.amount, 3620, reason: 'it stays on the page, struck through');
      expect(moneyOffBills([slip]), isEmpty);
      // Pressed again: nothing more happens.
      await khatas.takeBack(receiptId: 'r1', actor: raju);
      expect(await owed(), 3650);
    });

    test('a cheque that came back', () async {
      await khatas.takeMoney(ask('r1', 1700, method: 'cheque'), actor: raju);
      await khatas.takeBack(receiptId: 'r1', bounced: true, actor: raju);
      expect((await receipt('r1')).state, ReceiptState.bounced);
      expect(await owed(), 3650);
    });

    test('other payments on the same bill stay', () async {
      await khatas.takeMoney(ask('r1', 300, first: '101'), actor: raju);
      await khatas.takeMoney(ask('r2', 200, first: '101'), actor: raju);
      await khatas.takeBack(receiptId: 'r1', actor: raju);
      final bill = await stored('101');
      expect(bill.payments.single.amount, 200);
      expect((bill.amountPaid, bill.outstanding), (200, 600));
      expect(bill.status, InvoiceStatus.partiallyPaid);
    });

    test('the later bills open again that its kept part paid', () async {
      // 250 more than was owed. 60 of it paid a bill at the counter, the rest an
      // open bill.
      await khatas.takeMoney(ask('r1', 3900), actor: raju);
      await bill('130', 540, DateTime(2026, 12, 26));
      await store.runTransaction((txn) async {
        final theirs = await KeptMoney.read(
          txn,
          store.collection('companies').doc('shop'),
          'sharma',
        );
        final paid = theirs.use(
          txn,
          amount: 60,
          paymentId: 'pay-140',
          userId: 'u1',
          at: DateTime(2026, 12, 27),
        )!;
        txn.set(of('invoices').doc('140'), {
          ...InvoiceModel(
            id: '140',
            invoiceNumber: 'INV-140',
            customerId: 'sharma',
            customerName: 'Sharma ji',
            status: InvoiceStatus.partiallyPaid,
            grandTotal: 100,
            amountPaid: 60,
            amountDue: 40,
            payments: [paid],
            invoiceDate: DateTime(2026, 12, 27),
            dueDate: DateTime(2026, 12, 27),
            createdAt: DateTime(2026, 12, 27),
            updatedAt: DateTime(2026, 12, 27),
          ).toMap(),
        });
      });
      await khatas.useKept(ask('u1', 0, bills: ['130']), actor: raju);
      expect((await khata())!.kept, 0);
      expect((await stored('130')).amountPaid, 190);

      // Not known here which bills those are: nothing happens, and it is said.
      await expectLater(
        khatas.takeBack(receiptId: 'r1', actor: raju),
        throwsA(
          isA<KhataException>().having(
            (e) => e.message,
            'message',
            contains('went out again later'),
          ),
        ),
      );
      expect((await receipt('r1')).stands, isTrue);
      expect((await stored('101')).outstanding, 0);

      await khatas.takeBack(
        receiptId: 'r1',
        laterBillIds: ['140', '130'],
        usedIds: ['u1'],
        actor: raju,
      );
      expect(await owed(), 3650, reason: 'what stood there before it');
      for (final (id, due) in [('130', 540.0), ('140', 100.0)]) {
        final later = await stored(id);
        expect((later.payments.length, later.outstanding), (0, due));
      }
      expect((await khata())!.kept, 0);
      final fell = await receipt('u1');
      expect((fell.stands, fell.why.isEmpty), (false, false));
    });

    test('of a payment with kept money only what is missing goes', () async {
      // Two slips left 100 each, and 150 of it paid a bill.
      await khatas.takeMoney(ask('r1', 3750), actor: raju);
      await khatas.takeMoney(ask('r2', 100, bills: []), actor: raju);
      await bill(
        '130',
        150,
        DateTime(2026, 12, 26),
        status: InvoiceStatus.paid,
        extra: {
          'amountPaid': 150.0,
          'amountDue': 0.0,
          'payments': [
            PaymentRecord(
              id: 'pay-130',
              amount: 150,
              date: DateTime(2026, 12, 26),
              method: MoneyWay.advance,
            ).toMap(),
          ],
        },
      );
      await of('khata').doc('sharma').update({'kept': 50.0});
      await khatas.takeBack(
        receiptId: 'r2',
        laterBillIds: ['130'],
        actor: raju,
      );
      final later = await stored('130');
      expect((later.payments.single.amount, later.outstanding), (100, 50));
      expect((await khata())!.kept, 0);
    });

    test('not when what was kept was handed out again', () async {
      await khatas.takeMoney(ask('r1', 3900), actor: raju);
      await khatas.giveBackKept(
        receiptId: 'g1',
        party: sharma,
        amount: 250,
        method: 'cash',
        actor: raju,
      );
      await expectLater(
        khatas.takeBack(receiptId: 'r1', actor: raju),
        throwsA(isA<KhataException>()),
      );
      // First the later one, then this one.
      await khatas.takeBack(receiptId: 'g1', actor: raju);
      await khatas.takeBack(receiptId: 'r1', actor: raju);
      expect(await owed(), 3650);
    });

    test('not when money was handed out for the goods since', () async {
      await khatas.takeMoney(ask('r1', 800, first: '101'), actor: raju);
      // As the refund at the counter writes it.
      await of('invoices').doc('101').update({'creditedAmount': 800.0});
      await expectLater(
        khatas.takeBack(receiptId: 'r1', actor: raju),
        throwsA(
          isA<KhataException>().having(
            (e) => e.message,
            'message',
            contains('INV-101'),
          ),
        ),
      );
    });
  });

  group('money for a name slip', () {
    test('is kept for that, and pays nothing else', () async {
      final slip = await khatas.takeMoney(
        ask('d1', 500, keepFor: 'sari'),
        actor: raju,
      );
      expect(slip.spread, isEmpty);
      expect(await owed(), 3150);
      expect((await khata())!.keptFor, {'sari': 500.0});
      expect((await khata())!.freeKept, 0);

      // Money for the udhaar leaves the deposit where it is.
      await khatas.takeMoney(ask('r1', 3650), actor: raju);
      expect((await khata())!.keptFor, {'sari': 500.0});
      expect((await stored('118')).outstanding, 0);
      expect(await owed(), -500);
    });

    test('they do not come: given back, once', () async {
      await khatas.takeMoney(ask('d1', 500, keepFor: 'sari'), actor: raju);
      Future<ReceiptModel> back(double amount, [String id = 'b1']) =>
          khatas.giveBackKept(
            receiptId: id,
            party: sharma,
            amount: amount,
            method: 'cash',
            keepFor: 'sari',
            actor: raju,
          );
      await expectLater(back(501), throwsA(isA<KhataException>()));
      final slip = await back(500);
      await back(500);
      expect((await khata())!.kept, 0);
      expect((await khata())!.keptFor, isEmpty);
      expect(await owed(), 3650);
      expect(moneyOffBills([slip]).single.amount, -500);
    });

    test('or it stays for their next bill', () async {
      await khatas.takeMoney(ask('d1', 500, keepFor: 'sari'), actor: raju);
      await khatas.keepForNextBill(party: sharma, keepFor: 'sari', actor: raju);
      expect((await khata())!.freeKept, 500);
    });

    test('a sale uses it in its own transaction', () async {
      await khatas.takeMoney(ask('d1', 500, keepFor: 'sari'), actor: raju);
      final company = store.collection('companies').doc('shop');
      final payment = await store.runTransaction((txn) async {
        final theirs = await KeptMoney.read(txn, company, 'sharma');
        expect((theirs.free, theirs.depositOf('sari')), (0, 500));
        return theirs.use(
          txn,
          amount: 2000,
          slipId: 'sari',
          paymentId: 'pay-1',
          userId: 'raju',
        );
      });
      expect((payment!.amount, payment.method), (500, MoneyWay.advance));
      expect((await khata())!.kept, 0);
      expect((await khata())!.keptFor, isEmpty);
    });
  });

  group('the old book', () {
    test('set twice is set once', () async {
      for (var i = 0; i < 2; i++) {
        await khatas.setOldBalance(party: sharma, amount: 900, actor: raju);
      }
      expect(await owed(), 3650);
      expect((await khata())!.oldDate, day(1), reason: 'the day stays');
    });

    test('put right after part of it was paid', () async {
      await khatas.takeMoney(ask('r1', 300), actor: raju);
      expect((await khata())!.oldLeft, 600);
      await khatas.setOldBalance(party: sharma, amount: 1000, actor: raju);
      expect((await khata())!.oldLeft, 700);
      await khatas.setOldBalance(party: sharma, amount: 200, actor: raju);
      // They paid 100 more than there was: that is theirs.
      expect((await khata())!.oldLeft, 0);
      expect((await khata())!.kept, 100);
    });

    test('the other way round: the shop held money of theirs', () async {
      const asha = KhataParty(id: 'asha', name: 'Asha');
      await khatas.setOldBalance(party: asha, amount: -250, actor: raju);
      expect((await khata('asha'))!.kept, 250);
      expect(owes(bills: const [], khata: await khata('asha')), -250);
      // Used up, it cannot be written off any more.
      await bill('9', 250, day(1), customer: 'asha');
      await khatas.useKept(
        ask('u1', 0, party: asha, bills: ['9']),
        actor: raju,
      );
      await expectLater(
        khatas.setOldBalance(party: asha, amount: 0, actor: raju),
        throwsA(isA<KhataException>()),
      );
    });
  });

  test('a supplier: the same with the words turned round', () async {
    const metro = KhataParty(
      id: 'metro',
      name: 'Metro',
      side: KhataSide.supplier,
    );
    await bill(
      'P1',
      5000,
      day(2),
      customer: '',
      supplier: 'metro',
      type: InvoiceType.purchase,
    );
    await khatas.setOldBalance(party: metro, amount: 1000, actor: raju);
    final slip = await khatas.takeMoney(
      // Bill 101 is a customer's. It must not be paid by accident.
      ask('r1', 4000, party: metro, bills: ['P1', '101']),
      actor: raju,
    );
    expect((slip.owedBefore, slip.owedAfter), (6000, 2000));
    expect((await stored('P1')).outstanding, 2000);
    expect((await stored('101')).payments, isEmpty);
    expect(moneyComesIn(slip), isFalse);
    expect(moneyOffBills([slip]).single.amount, -1000);
  });

  test('a name on a bill without a record', () async {
    await bill('9', 100, day(1), customer: '');
    const nobody = KhataParty(id: '', name: 'No record');
    await expectLater(
      khatas.takeMoney(
        ask('r1', 150, party: nobody, bills: ['9']),
        actor: raju,
      ),
      throwsA(isA<KhataException>()),
      reason: 'there is nowhere to keep the 50',
    );
    await khatas.takeMoney(
      ask('r2', 100, party: nobody, bills: ['9']),
      actor: raju,
    );
    expect((await stored('9')).outstanding, 0);
  });

  test('nothing, and nothing left to pay', () async {
    await expectLater(
      khatas.takeMoney(ask('r1', 0), actor: raju),
      throwsA(isA<KhataException>()),
    );
    await khatas.takeMoney(ask('r1', 3650), actor: raju);
    await expectLater(
      khatas.takeMoney(ask('r2', 0, letGo: 10), actor: raju),
      throwsA(isA<KhataException>()),
    );
    expect((await of('receipts').get()).docs, hasLength(1));
  });

  test('a cancelled bill takes no money, and other fields stay', () async {
    await bill(
      '101',
      800,
      day(3),
      extra: {
        'fromTomorrow': 'an app that is newer than this one',
        'payments': [
          {'id': 'p0', 'amount': 50.0, 'method': 'cash', 'by': 'Asha'},
        ],
        'amountPaid': 50.0,
      },
    );
    await of('invoices').doc('107').update({'status': 'cancelled'});
    await khatas.takeMoney(ask('r1', 1000, first: '101'), actor: raju);
    expect((await stored('107')).payments, isEmpty);
    final raw = (await of('invoices').doc('101').get()).data()!;
    expect(raw['fromTomorrow'], isNotNull);
    expect((raw['payments'] as List).first['by'], 'Asha');
    expect(raw['amountPaid'], 800);
  });

  test('money taken ends the promise and the last reminder', () async {
    await khatas.remember(
      party: sharma,
      actor: raju,
      askedAt: day(20),
      promisedOn: day(25),
      language: 'hinglish',
    );
    expect((await khata())!.promisedOn, day(25));
    await khatas.takeMoney(ask('r1', 100), actor: raju);
    final after = (await khata())!;
    expect((after.promisedOn, after.askedAt), (null, null));
    expect((after.language, after.old), ('hinglish', 900));
  });

  test('it waits on the device as it was asked, and is sent once', () async {
    final waiting = TakeMoney.fromMap(
      ask('r1', 2000, letGo: 5, first: '118', onScreen: 1).toMap(),
    );
    expect(waiting.owedOnScreen, isNull, reason: 'nobody is looking any more');
    expect(waiting.at, DateTime(2026, 12, 25, 16, 30));
    // Sent the next morning, by somebody else.
    const asha = KhataActor(userId: 'asha', userName: 'Asha');
    final slip = await khatas.takeMoney(waiting, actor: asha);
    expect((slip.takenByName, slip.sentBy), ('Raju', 'asha'));
    expect(slip.date.day, 25);
    expect((await stored('118')).outstanding, 0);
  });
}
