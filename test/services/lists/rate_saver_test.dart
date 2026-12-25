import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/brought_list.dart';
import 'package:stock_management/models/next_price.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/screens/products/widgets/change_rows.dart';
import 'package:stock_management/services/change_book.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/list_saver.dart';
import 'package:stock_management/services/lists/rate_list.dart';
import 'package:stock_management/services/lists/rate_saver.dart';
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
  late RateSaver saver;

  CollectionReference<Map<String, dynamic>> col(String name) =>
      db.collection('companies').doc(_shop).collection(name);

  setUp(() {
    db = _Cut();
    saver = RateSaver(companyId: _shop, firestore: db);
  });

  final made = DateTime(2026, 11, 2);
  Future<ProductModel> has(
    String name, {
    double cost = 138,
    double sell = 150,
    double mrp = 165,
    int stock = 12,
    String last = 'gupta',
    Map<String, double> asks = const {},
  }) async {
    final product = ProductModel(
      id: name.toLowerCase(),
      name: name,
      categoryId: '',
      quantity: stock,
      locationQuantities: {if (stock > 0) 'Shop': stock},
      costPrice: cost,
      sellingPrice: sell,
      mrp: mrp,
      lastVendorId: last,
      vendorPrices: asks,
      vendorPriceDays: {for (final id in asks.keys) id: made},
      createdAt: made,
      updatedAt: made,
    );
    await col('products').doc(product.id).set(product.toMap());
    return product;
  }

  Future<ProductModel> now(String name) async => ProductModel.fromMap(
    (await col('products').doc(name.toLowerCase()).get()).data()!,
    name.toLowerCase(),
  );

  RatePlan planned(String csv, List<ProductModel> products) => planRates(
    readSheets([openText(csv)], fromSupplier: true),
    ListShop(products: products, places: const ['Shop'], mainPlace: 'Shop'),
    supplierId: 'gupta',
    supplierName: 'Gupta Traders',
    day: DateTime.now(),
  );

  RateOrder orderOf(
    RatePlan plan, {
    String id = 'list1',
    bool oldFirst = false,
    bool isNew = false,
  }) {
    final since = DateTime.now();
    return RateOrder(
      id: id,
      mark: 'mark',
      supplierId: 'gupta',
      supplierName: 'Gupta Traders',
      supplierIsNew: isNew,
      gstInside: true,
      layout: 'item|rate',
      columns: const {'rate': 'cost'},
      names: RateMemory.write(plan.names),
      costs: {for (final l in plan.goingIn) l.product.id: l.costPatch},
      prices: {
        for (final l in plan.goingIn)
          if (l.changes)
            l.product.id: (now) =>
                l.pricePatch(now, oldFirst: oldFirst, since: since),
      },
      costsChange: saver.newChangeId(),
      pricesChange: saver.newChangeId(),
      count: plan.newPrices,
    );
  }

  Future<RateOutcome> put(RateOrder order) =>
      saver.run(order, userId: 'u1', userName: 'Asha');

  const csv = 'Item,Rate,MRP\nOil,142,165\nSalt,22,28\nNoodles,12,14\n';
  Future<List<ProductModel>> stocked() async => [
    await has('Oil'),
    await has('Salt', cost: 22, sell: 25, mrp: 28),
    await has('Noodles', cost: 12.5, sell: 14, mrp: 14),
  ];

  test(
    'what the shop pays and what it asks, and nothing of the stock',
    () async {
      final goods = await stocked();
      final done = await put(orderOf(planned(csv, goods)));
      final oil = await now('Oil');
      expect((oil.costPrice, oil.sellingPrice, oil.mrp), (142, 154, 165));
      expect(oil.vendorPrices, {'gupta': 142});
      expect(
        DateTime.now().difference(oil.vendorPriceDays['gupta']!).inHours,
        0,
      );
      expect(oil.quantity, 12);
      expect(oil.locationQuantities, {'Shop': 12});
      // Cheaper: what it is sold for stays, as nobody ticked it.
      final noodles = await now('Noodles');
      expect((noodles.costPrice, noodles.sellingPrice), (12, 14));
      // The same price is a price of today.
      final salt = await now('Salt');
      expect(salt.costPrice, 22);
      expect(salt.vendorPrices, {'gupta': 22});
      expect(salt.vendorPricesBefore, isEmpty);
      expect(done.oldTags, ['oil']);
      expect((done.newSelling, done.waiting), (1, 0));
      expect((await col('transactions').get()).docs, isEmpty);

      // Two lines in "What was changed": one of them is not for everybody.
      final book = ChangeBook(companyId: _shop, firestore: db);
      expect(
        {for (final c in await book.latest()) c.kind: c.count},
        {ChangeKind.costs: 3, ChangeKind.prices: 1},
      );
      final history = await col('priceHistory').get();
      expect(
        [
          for (final doc in history.docs)
            '${doc['productName']} ${doc['field']} ${doc['oldValue']} '
                '${doc['newValue']}',
        ],
        unorderedEquals([
          'Oil costPrice 138.0 142.0',
          'Oil sellingPrice 150.0 154.0',
          'Noodles costPrice 12.5 12.0',
        ]),
      );
    },
  );

  test('in "What was changed" each thing says what it was about', () async {
    final goods = [
      ...await stocked(),
      await has('Soap', cost: 30, last: 'sharma', asks: {'gupta': 31}),
    ];
    await put(orderOf(planned('${csv}Soap,33,40\n', goods)));
    final book = ChangeBook(companyId: _shop, firestore: db);
    Future<Map<String, String>> said({required bool costs}) async {
      final change = (await book.latest()).firstWhere(
        (c) => c.kind == ChangeKind.costs,
      );
      final sees = ChangeSight(
        costs: costs,
        edit: true,
        bulk: true,
        add: true,
        symbol: '₹',
      );
      return {
        for (final row in await book.rowsOf(change.id))
          row.name: sees.words(row).join(', '),
      };
    }

    expect(await said(costs: true), {
      'Oil': 'Buying price ₹138 → ₹142',
      'Salt': 'They ask ₹22',
      'Noodles': 'Buying price ₹12.50 → ₹12',
      'Soap': 'They ask ₹31 → ₹33',
    });
    // Not a word of it for whoever may not know.
    expect((await said(costs: false)).values.toSet(), {''});
  });

  test('the next list of this supplier asks nothing twice', () async {
    final goods = await stocked();
    await put(orderOf(planned(csv, goods)));
    final slip = (await ListSaver(
      companyId: _shop,
      firestore: db,
    ).latest()).single;
    expect(slip.about, ListAbout.rates);
    expect((slip.count, slip.supplierName), (2, 'Gupta Traders'));
    expect(slip.layout, 'item|rate');
    expect(slip.columns, {'rate': 'cost'});
    expect((slip.stopped, slip.isBack), (false, false));
    final memory = await saver.memoryOf('gupta');
    expect(memory.gstInside, isTrue);
    expect(RateMemory.read(memory.names).keys, contains('oil|'));
    // Of somebody else nothing is known.
    final other = await saver.memoryOf('sharma');
    expect((other.gstInside, other.names), (null, ''));
  });

  test('a supplier who is not in the shop yet, once', () async {
    final goods = [await has('Oil', last: '')];
    final order = orderOf(planned(csv, goods), isNew: true);
    await put(order);
    await put(order);
    final vendors = await col('vendors').get();
    expect(
      [for (final doc in vendors.docs) (doc.id, doc['name'])],
      [('gupta', 'Gupta Traders')],
    );
  });

  test('a lost answer and a second tap change nothing twice', () async {
    final goods = await stocked();
    final order = orderOf(planned(csv, goods));
    db.losesAnswer = true;
    await expectLater(put(order), throwsA(isA<FirebaseException>()));
    final done = await put(order);
    expect(done.costs.changed.length, 3);
    await put(order);
    final oil = await now('Oil');
    expect((oil.costPrice, oil.sellingPrice), (142, 154));
    expect((await col('priceHistory').get()).docs, hasLength(3));
    expect((await col('imports').get()).docs, hasLength(1));
  });

  test('stopped between the two halves, it goes on', () async {
    final goods = await stocked();
    final order = orderOf(planned(csv, goods));
    db.after = 1;
    await expectLater(put(order), throwsA(isA<FirebaseException>()));
    expect((await now('Oil')).costPrice, 142);
    expect((await now('Oil')).sellingPrice, 150);
    expect((await col('imports').get()).docs, isEmpty);
    db.after = null;
    await put(order);
    expect((await now('Oil')).sellingPrice, 154);
    expect((await col('imports').get()).docs, hasLength(1));
  });

  test('old packs first: the price waits', () async {
    final goods = [await has('Oil', sell: 150, mrp: 150)];
    final plan = planned('Item,Rate,MRP\nOil,142,160\n', goods);
    final done = await put(orderOf(plan, oldFirst: true));
    final oil = await now('Oil');
    expect((oil.sellingPrice, oil.mrp, oil.costPrice), (150, 150, 142));
    expect((oil.nextPrice!.selling, oil.nextPrice!.old), (160, 12));
    expect(done.waiting, 1);
    expect(done.oldTags, isEmpty);
    expect(NextPrice.from(done.changed['oil']![NextPrice.field]), isNotNull);
  });

  group('put back', () {
    Future<BroughtList> slip() async =>
        (await ListSaver(companyId: _shop, firestore: db).latest()).first;

    test('all of it is as it was', () async {
      final goods = await stocked();
      final before = {for (final p in goods) p.id: (await now(p.name)).toMap()};
      await put(orderOf(planned(csv, goods)));
      final back = await saver.takeBack(
        await slip(),
        userId: 'u1',
        userName: 'Asha',
      );
      expect(back.putBack, 3);
      expect(back.stayed, isEmpty);
      for (final p in goods) {
        final after = (await now(p.name)).toMap();
        for (final field in [
          'costPrice',
          'sellingPrice',
          'mrp',
          'vendorPrices',
          'vendorPriceDays',
          'vendorPricesBefore',
          'quantity',
        ]) {
          expect(
            after[field],
            before[p.id]![field],
            reason: '${p.name} $field',
          );
        }
      }
      expect((await slip()).isBack, isTrue);
    });

    test('what was changed since stays, also what another one asks', () async {
      await has('Oil', asks: {'sharma': 140, 'gupta': 137});
      await has('Salt', cost: 21, sell: 25, mrp: 28);
      final goods = [await now('Oil'), await now('Salt')];
      await put(orderOf(planned(csv, goods)));
      // What it was before the last one, for the page of the supplier.
      expect((await now('Oil')).vendorPricesBefore, {'gupta': 137});
      // Sharma came by with a new price for the oil, and somebody changed what
      // the salt is sold for.
      final day = Timestamp.fromDate(DateTime.now());
      final oil = await now('Oil');
      await col('products').doc('oil').update({
        'costPrice': 139,
        'vendorPrices': {...oil.vendorPrices, 'sharma': 139},
        'vendorPriceDays': {
          'gupta': Timestamp.fromDate(oil.vendorPriceDays['gupta']!),
          'sharma': day,
        },
        'vendorPricesBefore': {...oil.vendorPricesBefore, 'sharma': 140},
      });
      await col('products').doc('salt').update({'sellingPrice': 27});
      final back = await saver.takeBack(
        await slip(),
        userId: 'u1',
        userName: 'Asha',
      );
      final after = await now('Oil');
      expect(after.vendorPrices, {'sharma': 139, 'gupta': 137});
      expect(after.vendorPriceDays['gupta'], made);
      expect(after.vendorPricesBefore, {'sharma': 140});
      expect((after.costPrice, after.sellingPrice), (139, 150));
      final salt = await now('Salt');
      expect((salt.costPrice, salt.sellingPrice), (21, 27));
      expect(back.stayed, unorderedEquals(['Oil', 'Salt']));
    });
  });
}
