import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/brought_list.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/list_saver.dart';
import 'package:stock_management/services/lists/people_plan.dart';
import 'package:stock_management/services/lists/people_saver.dart';
import 'package:stock_management/services/lists/people_write.dart';
import 'package:stock_management/services/lists/sheet_file.dart';
import 'package:stock_management/utils/khata.dart';

import '../../helpers/exact_firestore.dart';

const _shop = 'shop';

/// The internet goes after so many transactions.
class _Cut extends ExactFirestore {
  int? after;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) {
    if (after case final left?) {
      if (left == 0) {
        throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      }
      after = left - 1;
    }
    return super.runTransaction(
      transactionHandler,
      timeout: timeout,
      maxAttempts: maxAttempts,
    );
  }
}

void main() {
  late _Cut db;
  late PeopleSaver saver;
  late KhataService khata;
  const actor = KhataActor(userId: 'u1', userName: 'Asha');

  CollectionReference<Map<String, dynamic>> col(String name) =>
      db.collection('companies').doc(_shop).collection(name);

  setUp(() {
    db = _Cut();
    khata = KhataService(companyId: _shop, firestore: db);
    saver = PeopleSaver(companyId: _shop, firestore: db, khata: khata);
  });

  Future<List<KnownPerson>> people() async {
    final khatas = {
      for (final doc in (await col('khata').get()).docs)
        doc.id: KhataModel.fromMap(doc.data(), doc.id),
    };
    return [
      for (final doc in (await col('customers').get()).docs)
        KnownPerson.customer(
          CustomerModel.fromMap(doc.data(), doc.id),
          open: owes(bills: const [], khata: khatas[doc.id]),
          old: khatas[doc.id]?.old ?? 0,
        ),
      for (final doc in (await col('vendors').get()).docs)
        KnownPerson.vendor(
          VendorModel.fromMap(doc.data(), doc.id),
          open: owes(bills: const [], khata: khatas[doc.id]),
          old: khatas[doc.id]?.old ?? 0,
        ),
    ];
  }

  Future<void> has(
    String id,
    String name, {
    String phone = '',
    bool hidden = false,
  }) => col('customers')
      .doc(id)
      .set(
        CustomerModel(
          id: id,
          name: name,
          phone: phone,
          isActive: !hidden,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ).toMap(),
      );

  Future<List<PersonWrite>> planned(
    String csv, {
    bool suppliers = false,
  }) async => PeoplePlan(
    readSheets([openText(csv)]).people,
    await people(),
    suppliers: suppliers,
    turned: false,
  ).writes();

  Future<BroughtList> begin(List<PersonWrite> writes, {String id = 'l1'}) =>
      saver.begin(
        id: id,
        title: 'Khatabook.xlsx',
        writes: writes,
        mark: 'm',
        userId: 'u1',
        userName: 'Asha',
      );

  Future<ListOutcome> run(BroughtList list) =>
      saver.run(list, userId: 'u1', userName: 'Asha');

  Future<BroughtList> put(
    String csv, {
    bool suppliers = false,
    String id = 'l1',
  }) async {
    final list = await begin(await planned(csv, suppliers: suppliers), id: id);
    await run(list);
    return list;
  }

  Future<BroughtList> slip([String id = 'l1']) async => (await ListSaver(
    companyId: _shop,
    firestore: db,
  ).latest()).firstWhere((l) => l.id == id);

  Future<ListOutcome> back({
    String id = 'l1',
    WayOut way = WayOut.delete,
  }) async => saver.takeBack(
    await slip(id),
    userId: 'u1',
    userName: 'Asha',
    wayOut: ({required supplier}) => way,
  );

  /// What everybody owes, by name: from the same sum all pages read.
  Future<Map<String, double>> open({
    KhataSide side = KhataSide.customer,
  }) async => {
    for (final p in OweBook.of(
      bills: const [],
      khatas: [
        for (final doc in (await col('khata').get()).docs)
          KhataModel.fromMap(doc.data(), doc.id),
      ],
      side: side,
    ).people)
      p.name: p.total,
  };
  Future<Map<String, Map<String, dynamic>>> all(String name) async => {
    for (final doc in (await col(name).get()).docs)
      '${doc.data()['name']}': doc.data(),
  };

  Future<void> pay(String id, String name, double amount) => khata.takeMoney(
    TakeMoney(
      receiptId: 'slip-$id-$amount',
      party: KhataParty(id: id, name: name),
      ways: [MoneyWay('cash', amount)],
      openBillIds: const [],
      takenBy: actor,
      at: DateTime.now(),
    ),
    actor: actor,
  );

  const csv =
      'Name,Phone,Balance\nRamesh,9876543210,450\nMeena,,1250.50\n'
      'Sunil,9811122233,-80\nTara,9811122244,0\n';

  test('people with their old khata, to the paisa', () async {
    final list = await put(csv);
    expect((list.count, list.fresh, list.parts), (4, 4, 1));
    expect(await open(), {'Ramesh': 450, 'Meena': 1250.5, 'Sunil': -80});
    final ramesh = (await all('customers'))['Ramesh']!;
    expect((ramesh['phone'], ramesh['listId']), ('9876543210', 'l1'));
    expect(ramesh['createdByName'], 'Asha');
    // Money of theirs is kept, not owed.
    final sunil = (await khata.khataOf('l1_2'))!;
    expect((sunil.oldLeft, sunil.kept, sunil.old), (0, 80, -80));
    // Tara had nothing open, so she has no khata yet.
    expect((await col('khata').get()).docs, hasLength(3));
    final said = [
      for (final doc in (await col('auditLogs').get()).docs) doc['action'],
    ];
    expect(said.where((a) => a == 'old_balance_set'), hasLength(3));
    expect(said.where((a) => a == 'list_brought'), hasLength(1));
    final now = await slip();
    expect(
      (now.about, now.doneCount, now.stopped),
      (ListAbout.people, 4, false),
    );
  });

  test('suppliers: what the shop owes them', () async {
    await put('Name,Balance\nMetro,3200\nABC Oils,-150\n', suppliers: true);
    expect(await open(side: KhataSide.supplier), {
      'Metro': 3200,
      'ABC Oils': -150,
    });
    expect(await open(), isEmpty);
    expect((await all('vendors')).keys, ['Metro', 'ABC Oils']);
  });

  test('the same list again: nobody twice, nothing added', () async {
    await put(csv);
    expect(await planned(csv), isEmpty);
    // A newer one of the same book sets, and does not add.
    await put(csv.replaceFirst('450', '500'), id: 'l2');
    expect((await open())['Ramesh'], 500);
    expect(await all('customers'), hasLength(4));
  });

  test('a lost answer, a second tap, two phones', () async {
    final writes = await planned(csv);
    final list = await begin(writes);
    db.losesAnswer = true;
    await expectLater(run(list), throwsA(isA<FirebaseException>()));
    final done = await run(list);
    expect(done.made, 4);
    expect(done.stayed, isEmpty);
    await run(await begin(writes));
    expect(await all('customers'), hasLength(4));
    expect(await open(), {'Ramesh': 450, 'Meena': 1250.5, 'Sunil': -80});
    expect((await slip()).doneCount, 4);
  });

  test('stopped half way, another phone carries on', () async {
    final long = StringBuffer('Name,Phone,Balance\n');
    for (var i = 0; i < 130; i++) {
      long.write('Person $i,98${'$i'.padLeft(8, '0')},${i + 1}\n');
    }
    final list = await begin(await planned('$long'));
    expect(list.parts, 3);
    db.after = 2;
    await expectLater(run(list), throwsA(isA<FirebaseException>()));
    final stopped = await slip();
    expect((stopped.stopped, stopped.doneCount), (true, 120));
    db.after = null;
    await run(stopped);
    expect(await all('customers'), hasLength(130));
    final sum = (await open()).values.fold<double>(0, (a, b) => a + b);
    expect(sum, 130 * 131 / 2);
  });

  test(
    'a known one gets what is missing, and comes back from hiding',
    () async {
      await has('r', 'Ramesh', hidden: true);
      await has('m', 'Meena', phone: '9000000001');
      await put('Name,Phone,Balance\nRamesh,9876543210,450\nMeena,,90\n');
      final now = await all('customers');
      expect(
        (now['Ramesh']!['phone'], now['Ramesh']!['isActive']),
        ('9876543210', true),
      );
      expect(now['Meena']!['phone'], '9000000001');
      expect(await open(), {'Ramesh': 450, 'Meena': 90});
    },
  );

  test('somebody deleted while the list was looked at', () async {
    await has('r', 'Ramesh');
    final writes = await planned('Name,Balance\nRamesh,450\n');
    await col('customers').doc('r').delete();
    final done = await run(await begin(writes));
    expect((done.gone, done.changed), (1, 0));
    // No khata of nobody.
    expect(await open(), isEmpty);
  });

  group('taking it back', () {
    test('new ones go out, known ones are as before', () async {
      await has('r', 'Ramesh');
      await khata.setOldBalance(
        party: const KhataParty(id: 'r', name: 'Ramesh'),
        amount: 300,
        note: 'red book',
        actor: actor,
      );
      await put('Name,Phone,Balance\nRamesh,9876543210,450\nMeena,,90\n');
      final done = await back();
      expect((done.removed, done.putBack), (1, 1));
      expect([...done.stayed, ...done.needed], isEmpty);
      final now = await all('customers');
      expect(now.keys, ['Ramesh']);
      expect(now['Ramesh']!['phone'], '');
      expect(await open(), {'Ramesh': 300});
      expect((await khata.khataOf('r'))!.oldNote, 'red book');
      expect((await slip()).isBack, isTrue);
      // Once more changes nothing.
      expect((await back()).removed, 0);
    });

    test('who paid since stays, and so does the money', () async {
      await put(csv);
      await pay('l1_0', 'Ramesh', 200);
      final done = await back();
      expect(done.stayed, ['Ramesh']);
      expect(done.removed, 3);
      expect((await all('customers')).keys, ['Ramesh']);
      expect(await open(), {'Ramesh': 250});
      expect((await col('receipts').get()).docs, hasLength(1));
    });

    test('who paid all of it stays as well', () async {
      await put('Name,Balance\nRamesh,450\n');
      await pay('l1_0', 'Ramesh', 450);
      final done = await back();
      expect(done.stayed, ['Ramesh']);
      expect(done.removed, 0);
      expect(await open(), isEmpty);
    });

    test(
      'money given for the next bill is theirs, whoever brought them',
      () async {
        await put('Name,Balance\nTara,0\nMeena,90\n');
        await pay('l1_0', 'Tara', 500);
        final done = await back();
        expect(done.needed, ['Tara']);
        expect(await open(), {'Tara': -500});
      },
    );

    test(
      'a bill has their name by now: they stay, the old balance goes',
      () async {
        await put('Name,Balance\nRamesh,450\nMeena,90\n');
        await col(
          'invoices',
        ).add({'customerId': 'l1_0', 'invoiceType': 'sale'});
        final done = await back();
        expect(done.needed, ['Ramesh']);
        expect(done.removed, 1);
        expect((await all('customers')).keys, ['Ramesh']);
        expect(await open(), isEmpty);
      },
    );

    test('changed by hand since: they stay', () async {
      await put('Name,Balance\nRamesh,450\nMeena,90\n');
      await col('customers').doc('l1_0').update({
        'phone': '9876543210',
        'updatedAt': Timestamp.fromDate(DateTime(2027)),
      });
      final done = await back();
      expect(done.needed, ['Ramesh']);
      expect((await all('customers'))['Ramesh']!['phone'], '9876543210');
    });

    test('another balance written since is not the list\'s to undo', () async {
      await has('r', 'Ramesh');
      await put('Name,Balance\nRamesh,450\n');
      await khata.setOldBalance(
        party: const KhataParty(id: 'r', name: 'Ramesh'),
        amount: 600,
        actor: actor,
      );
      final done = await back();
      expect(done.stayed, ['Ramesh']);
      expect(await open(), {'Ramesh': 600});
    });

    test('goods are bought from them by now', () async {
      await put('Name,Balance\nMetro,3200\nABC Oils,0\n', suppliers: true);
      await col('products').add({'name': 'Oil', 'lastVendorId': 'l1_1'});
      final done = await back();
      expect(done.needed, ['ABC Oils']);
      expect(done.removed, 1);
      expect(await open(side: KhataSide.supplier), isEmpty);
    });

    test(
      'who may not delete hides them, and the list finds them again',
      () async {
        await put('Name,Phone,Balance\nRamesh,9876543210,450\n');
        expect((await back(way: WayOut.hide)).removed, 1);
        expect((await all('customers'))['Ramesh']!['isActive'], false);
        expect(await open(), isEmpty);
        await put('Name,Phone,Balance\nRamesh,9876543210,450\n', id: 'l2');
        expect((await all('customers'))['Ramesh']!['isActive'], true);
        expect(await all('customers'), hasLength(1));
        expect(await open(), {'Ramesh': 450});
      },
    );

    test('a list that had stopped half way', () async {
      final long = StringBuffer('Name,Phone,Balance\n');
      for (var i = 0; i < 100; i++) {
        long.write('Person $i,98${'$i'.padLeft(8, '0')},5\n');
      }
      final list = await begin(await planned('$long'));
      db.after = 1;
      await expectLater(run(list), throwsA(isA<FirebaseException>()));
      db.after = null;
      final done = await back();
      expect(done.removed, 60);
      expect(await all('customers'), isEmpty);
      // The rest never comes in any more.
      await run(await slip());
      expect(await all('customers'), isEmpty);
    });
  });
}
