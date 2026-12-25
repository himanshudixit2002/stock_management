import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/brought_list.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/list_saver.dart';
import 'package:stock_management/services/lists/sheet_file.dart';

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
  late ListSaver saver;

  CollectionReference<Map<String, dynamic>> col(String name) =>
      db.collection('companies').doc(_shop).collection(name);

  setUp(() async {
    db = _Cut();
    saver = ListSaver(companyId: _shop, firestore: db);
    await db.collection('companies').doc(_shop).set({
      'counts': {'products': 0},
    });
  });

  final day = DateTime(2025, 12, 20);
  Future<void> has(
    String name, {
    Map<String, int> at = const {'Shop': 40},
    int? quantity,
    Map<String, int> held = const {},
    double sell = 36,
    double cost = 30,
    String unit = 'pcs',
    String hsn = '',
  }) => col('products')
      .doc(name.toLowerCase())
      .set(
        ProductModel(
          id: '',
          name: name,
          categoryId: 'soap',
          categoryName: 'Soap',
          quantity: quantity ?? at.values.fold(0, (a, b) => a + b),
          locationQuantities: at,
          heldQuantity: held.values.fold(0, (a, b) => a + b),
          heldLocationQuantities: held,
          sellingPrice: sell,
          costPrice: cost,
          unit: unit,
          baseUnit: unit,
          hsnCode: hsn,
          createdAt: day,
          updatedAt: day,
        ).toMap(),
      );

  Future<ProductModel?> product(String id) async {
    final doc = await col('products').doc(id).get();
    return doc.exists ? ProductModel.fromMap(doc.data()!, doc.id) : null;
  }

  Future<List<ProductModel>> products() async => [
    for (final doc in (await col('products').get()).docs)
      ProductModel.fromMap(doc.data(), doc.id),
  ];

  Future<List<String>> history() async => [
    for (final doc in (await col('transactions').get()).docs)
      if (doc.data() case final t)
        '${t['productName']} ${t['type']} '
            '${t['quantityDelta'] ?? t['quantity']} ${t['location']} '
            '(${t['reason']})',
  ]..sort();

  Future<int> counted() async =>
      ((await db.collection('companies').doc(_shop).get()).data()!['counts']
              as Map)['products']
          as int;

  Future<ListPlan> planned(
    String csv, {
    StockWay way = StockWay.cameIn,
    List<String> places = const ['Shop', 'Godown'],
  }) async => planList(
    readSheets([openText(csv)], places: places),
    ListShop(products: await products(), places: places, mainPlace: 'Shop'),
    way: way,
  );

  Future<BroughtList> begin(
    String csv, {
    StockWay way = StockWay.cameIn,
    String id = 'l1',
    void Function(ListPlan plan)? answer,
  }) async {
    final plan = await planned(csv, way: way);
    answer?.call(plan);
    return saver.begin(
      id: id,
      title: 'Stock Dec.xlsx',
      writes: plan.writes,
      mark: ListSaver.markOf(csv.split('\n')),
      mainPlace: 'Shop',
      userId: 'u1',
      userName: 'Asha',
    );
  }

  Future<ListOutcome> run(BroughtList list) =>
      saver.run(list, userId: 'u1', userName: 'Asha');
  Future<ListOutcome> back(String id) async => saver.takeBack(
    (await saver.latest()).firstWhere((l) => l.id == id),
    userId: 'u2',
    userName: 'Ravi',
  );
  Future<ListOutcome> bring(
    String csv, {
    StockWay way = StockWay.cameIn,
  }) async => run(await begin(csv, way: way));

  test('new goods, with their stock in the history', () async {
    final list = await begin(
      'Item,Qty,Godown,Rate,GST,HSN\nLux,24,,38,18,3401\nVim,0,,10,,\n',
    );
    expect(await products(), isEmpty, reason: 'only written down so far');
    final steps = <(int, int)>[];
    final done = await saver.run(
      list,
      userId: 'u1',
      userName: 'Asha',
      onStep: (n, all) => steps.add((n, all)),
    );
    expect((done.made, done.changed), (2, 0));
    expect(steps, [(2, 2)]);
    final lux = (await products()).firstWhere((p) => p.name == 'Lux');
    expect(lux.quantity, 24);
    expect(lux.locationQuantities, {'Shop': 24});
    expect((lux.sellingPrice, lux.taxRate, lux.hsnCode), (38.0, 18.0, '3401'));
    expect((lux.createdBy, lux.createdByName), ('u1', 'Asha'));
    expect(await history(), ['Lux stock_in 24 Shop (Opening stock)']);
    expect(await counted(), 2);

    final slip = (await saver.latest()).single;
    expect((slip.count, slip.fresh, slip.doneCount), (2, 2, 2));
    expect((slip.stopped, slip.isBack, slip.byName), (false, false, 'Asha'));
    expect((await saver.allWithMark(list.mark)).single.id, 'l1');
    expect(await saver.allWithMark('other'), isEmpty);
  });

  test('a sale in the middle is not undone', () async {
    await has('Lux');
    final list = await begin('Item,Qty,Rate\nLux,24,38\n');
    db.meanwhile = () => col('products').doc('lux').update({
      'quantity': 37,
      'locationQuantities': {'Shop': 37},
    });
    await run(list);
    final lux = (await product('lux'))!;
    expect(lux.quantity, 61);
    expect(lux.locationQuantities, {'Shop': 61});
    expect(lux.sellingPrice, 38);
    expect(await history(), ['Lux stock_in 24 Shop (List: Stock Dec.xlsx)']);
    final prices = (await col('priceHistory').get()).docs;
    expect(prices.single.data()['oldValue'], 36);
    expect(prices.single.data()['newValue'], 38);
    expect(prices.single.data()['changeId'], 'l1');
  });

  test('a lost answer and a second tap add nothing', () async {
    await has('Lux');
    final list = await begin('Item,Qty,Rate\nLux,24,36\nVim,5,10\n');
    db.losesAnswer = true;
    await expectLater(run(list), throwsA(isA<FirebaseException>()));
    final again = await run(list);
    expect((again.made, again.changed), (1, 1));
    await run(list);
    expect((await product('lux'))!.quantity, 64);
    expect(await products(), hasLength(2));
    expect(await history(), hasLength(2));
    expect(await counted(), 1);
    // Written down again after a lost answer, it is the same list.
    final same = await begin('Item,Qty,Rate\nLux,24,36\nVim,5,10\n');
    expect(same.done, 1);
  });

  test('stopped half way, it carries on where it was', () async {
    final csv = StringBuffer('Item,Qty,Rate\n');
    for (var i = 0; i < 300; i++) {
      csv.writeln('Thing no$i,2,10');
    }
    final list = await begin('$csv');
    expect(list.parts, 3);
    db.after = 2;
    await expectLater(run(list), throwsA(isA<FirebaseException>()));
    expect(await products(), hasLength(240));
    var slip = (await saver.latest()).single;
    expect((slip.stopped, slip.doneCount, slip.count), (true, 240, 300));

    db.after = null;
    final steps = <int>[];
    // On another phone, which only has the slip.
    await saver.run(
      slip,
      userId: 'u2',
      userName: 'Ravi',
      onStep: (n, _) => steps.add(n),
    );
    expect(steps, [120, 240, 300]);
    expect(await products(), hasLength(300));
    expect(await history(), hasLength(300));
    expect(await counted(), 300);
    slip = (await saver.latest()).single;
    expect((slip.stopped, slip.doneCount), (false, 300));
  });

  test('all there is: one place, several, kept aside, on the way', () async {
    await has('One');
    await has('Two', at: {'Shop': 30, 'Godown': 10});
    await has('Less', at: {'Shop': 5, 'Godown': 30});
    await has('Kept', at: {'Shop': 10}, held: {'Shop': 6});
    await has('Road', at: {'Shop': 10, 'In transit': 5});
    await has('Loose', at: {}, quantity: 20);
    await has('Zero');
    await has('Same');
    final done = await bring(
      'Item,Closing Stock\nOne,24\nTwo,24\nLess,12\nKept,4\nRoad,12\n'
      'Loose,8\nZero,0\nSame,40\n',
      way: StockWay.allIHave,
    );
    Future<Map<String, int>> at(String id) async =>
        (await product(id))!.locationQuantities;
    expect(await at('one'), {'Shop': 24});
    expect(await at('two'), {'Shop': 14, 'Godown': 10});
    expect(await at('less'), {'Godown': 12});
    expect(await at('kept'), {'Shop': 6}, reason: 'six are for somebody');
    expect(await at('road'), {'Shop': 12, 'In transit': 5});
    expect((await product('road'))!.quantity, 17);
    expect(await at('loose'), {'Shop': 8});
    expect(await at('zero'), isEmpty);
    expect((await product('zero'))!.quantity, 0);
    // What is right already is not written at all.
    expect((done.changed, done.same), (7, 0));
    expect(done.keptAside, ['Kept']);
    expect(
      await history(),
      containsAll([
        'One adjustment -16 Shop (List: Stock Dec.xlsx)',
        'Two adjustment -16 Shop (List: Stock Dec.xlsx)',
        'Road adjustment 2 Shop (List: Stock Dec.xlsx)',
      ]),
    );
  });

  test('what was said about a name holds for the next list', () async {
    await has('Lux Soap 100g');
    ListPlan next(List<ProductModel> goods, Map<String, String> called) =>
        planList(
          readSheets([openText('Item,Closing Stock\nLux Saboon,24\n')]),
          ListShop(products: goods),
          called: called,
        );
    final plan = next(await products(), const {});
    plan.lines.single.isSameAs((await products()).single);
    final list = await saver.begin(
      id: 'x',
      title: 'x',
      writes: plan.writes,
      names: plan.order.names,
      mark: 'm',
      mainPlace: 'Shop',
      userId: 'u1',
      userName: 'Asha',
    );
    await run(list);
    final called = await saver.namesSaid(await saver.latest());
    final again = next(await products(), called);
    expect(again.lines.single.known?.name, 'Lux Soap 100g');
    // The very same counts: nothing to write.
    expect(again.writes, isEmpty);
    // It goes on from list to list.
    expect(again.order.names, plan.names);
    // A list that was taken back says nothing any more.
    await saver.takeBack(
      (await saver.latest()).single,
      userId: 'u1',
      userName: 'Asha',
    );
    expect(await saver.namesSaid(await saver.latest()), isEmpty);
  });

  test('never a new place on the way', () async {
    final list = await saver.begin(
      id: 'x',
      title: 'x',
      writes: const [
        ListWrite(
          name: 'Lux',
          make: {'name': 'Lux'},
          add: {'In transit': 5, 'Shop': 2},
        ),
      ],
      mark: 'm',
      mainPlace: 'Shop',
      userId: 'u1',
      userName: 'Asha',
    );
    await run(list);
    expect((await products()).single.locationQuantities, {'Shop': 7});
  });

  test('what changed on another phone since', () async {
    await has('Lux');
    await has('Dal', unit: 'box');
    await has('Gone');
    final list = await begin(
      'Item,Qty,HSN,Rate\nLux,24,3401,36\nDal,5 box,,40\nGone,3,,36\n',
    );
    // Somebody filled in the HSN, counted Dal in pieces and threw Gone away.
    await col('products').doc('lux').update({'hsnCode': '34011110'});
    await col('products').doc('dal').update({'baseUnit': 'pcs', 'unit': 'pcs'});
    await col('products').doc('gone').delete();
    final done = await run(list);
    expect(done.gone, 1);
    expect((await product('lux'))!.hsnCode, '34011110');
    expect((await product('lux'))!.quantity, 64);
    expect((await product('dal'))!.quantity, 40, reason: '5 box are not 5 pcs');
    expect((await product('dal'))!.sellingPrice, 40);
  });

  group('taking it back', () {
    test('new ones go out, known ones are as before', () async {
      await has('Lux');
      await bring('Item,Qty,Rate,HSN\nLux,24,38,3401\nVim,5,10,\n');
      expect(await counted(), 1);
      final done = await back('l1');
      expect((done.removed, done.putBack), (1, 1));
      expect(done.stayed, isEmpty);
      final all = await products();
      expect(all.single.name, 'Lux');
      expect(all.single.locationQuantities, {'Shop': 40});
      expect((all.single.sellingPrice, all.single.hsnCode), (36.0, ''));
      expect(await counted(), 0);
      expect(await history(), [
        'Lux adjustment -24 Shop (Undo list: Stock Dec.xlsx)',
        'Lux stock_in 24 Shop (List: Stock Dec.xlsx)',
        'Vim adjustment -5 Shop (Undo list: Stock Dec.xlsx)',
        'Vim stock_in 5 Shop (Opening stock)',
      ]);
      final slip = (await saver.latest()).single;
      expect((slip.isBack, slip.backByName), (true, 'Ravi'));

      // Once is enough.
      final again = await back('l1');
      expect((again.removed, again.putBack), (0, 0));
      expect((await product('lux'))!.quantity, 40);
      expect(await counted(), 0);
      // And what was taken back does not go in by itself.
      expect((await run(slip)).made, 0);
      expect(await products(), hasLength(1));
    });

    test('what was sold or changed since stays true', () async {
      await has('Lux');
      await has('Rin');
      await bring('Item,Qty,Rate\nLux,24,38\nRin,10,40\nVim,5,10\nTide,5,90\n');
      final vim = (await products()).firstWhere((p) => p.name == 'Vim').id;
      Future<void> sell(String id, int left) => col('products').doc(id).update({
        'quantity': left,
        'locationQuantities': {'Shop': left},
        'updatedAt': Timestamp.now(),
      });
      await sell('lux', 61); // three of 64
      await sell(vim, 4);
      // A better price since.
      await col('products').doc('lux').update({'sellingPrice': 39.0});
      // Nearly all of it was sold: 10 cannot go out again.
      await sell('rin', 4);

      final done = await back('l1');
      final lux = (await product('lux'))!;
      expect((lux.quantity, lux.sellingPrice), (37, 39.0));
      final rin = (await product('rin'))!;
      expect((rin.quantity, rin.sellingPrice), (0, 36.0));
      expect((await product(vim))!.quantity, 4);
      expect(done.removed, 1);
      expect(done.stayed, unorderedEquals(['Lux', 'Rin', 'Vim']));
      expect((await saver.latest()).single.stayed, 3);
      expect(await counted(), 1);
    });

    test('a count is undone by its difference', () async {
      await has('Lux', at: {'Shop': 30, 'Godown': 10});
      await bring('Item,Closing Stock\nLux,24\n', way: StockWay.allIHave);
      expect((await product('lux'))!.locationQuantities, {
        'Shop': 14,
        'Godown': 10,
      });
      await back('l1');
      expect((await product('lux'))!.locationQuantities, {
        'Shop': 30,
        'Godown': 10,
      });
    });

    test('goods kept aside meanwhile stay for them', () async {
      await has('Lux');
      await bring('Item,Qty,Rate\nLux,24,36\n');
      await col('products').doc('lux').update({
        'heldQuantity': 50,
        'heldLocationQuantities': {'Shop': 50},
      });
      final done = await back('l1');
      expect((await product('lux'))!.quantity, 50);
      expect(done.stayed, ['Lux']);
    });

    test('a list that had stopped half way', () async {
      final csv = StringBuffer('Item,Qty,Rate\n');
      for (var i = 0; i < 200; i++) {
        csv.writeln('Thing no$i,2,10');
      }
      final list = await begin('$csv');
      db.after = 1;
      await expectLater(run(list), throwsA(isA<FirebaseException>()));
      db.after = null;
      final done = await back('l1');
      expect(done.removed, 120);
      expect(await products(), isEmpty);
      expect(await counted(), 0);
      final slip = (await saver.latest()).single;
      expect((slip.isBack, slip.stopped), (true, false));
      await run(slip);
      expect(await products(), isEmpty);
    });

    test('shelves that came with it and are empty again', () async {
      final made = await saver.makeNames(
        categories: ['Snacks', 'Oil'],
        suppliers: ['Gupta Traders'],
        userId: 'u1',
        userName: 'Asha',
      );
      expect(made.categories.values, ['Snacks', 'Oil']);
      expect((await col('vendors').get()).docs.single['name'], 'Gupta Traders');
      final oil = made.categories.entries
          .firstWhere((e) => e.value == 'Oil')
          .key;
      await col(
        'products',
      ).doc('x').set({'categoryId': oil, 'company': 'Tata'});
      final unused = await saver.unusedOf(
        BroughtNames(
          categories: made.categories,
          companies: const ['Tata', 'Parle'],
        ),
      );
      expect(unused.categories.values, ['Snacks']);
      expect(unused.companies, ['Parle']);
      await saver.removeShelves(unused.categories.keys);
      expect((await col('categories').get()).docs.single['name'], 'Oil');
    });
  });

  test('room in the plan', () async {
    await has('Lux');
    await has('Vim');
    expect(await saver.roomFor(null), isNull);
    expect(await saver.roomFor(5), 3);
    expect(await saver.roomFor(1), 0);
  });

  test('the mark is of the rows, and stays the same', () {
    final rows = ['Lux|24|38', 'Vim|5|10'];
    expect(ListSaver.markOf(rows), ListSaver.markOf([...rows]));
    expect(ListSaver.markOf(rows), isNot(ListSaver.markOf(rows.reversed)));
    expect(ListSaver.markOf(rows), isNot(ListSaver.markOf(rows.take(1))));
    expect(ListSaver.markOf(['ab', 'c']), isNot(ListSaver.markOf(['a', 'bc'])));
    // The web has other whole numbers: it must come to the same there.
    expect(ListSaver.markOf(rows), matches(r'^[0-9a-f]{16}_2$'));
  });
}
