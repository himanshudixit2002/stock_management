import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/shelf_book.dart';

import '../helpers/exact_firestore.dart';
import '../helpers/firebase_test_setup.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  late ExactFirestore db;
  late DocumentReference<Map<String, dynamic>> shop;
  late ShelfBook book;

  CollectionReference<Map<String, dynamic>> col(String name) =>
      shop.collection(name);
  Future<Map<String, dynamic>?> read(String path) async =>
      (await shop.firestore.doc('${shop.path}/$path').get()).data();
  Future<Object?> shelfOf(String id) async {
    final p = (await read('products/$id'))!;
    return (p['categoryId'], p['categoryName']);
  }

  Future<List<Object?>> list(String key) async =>
      ((await shop.get()).data()!['settings'] as Map)[key] as List<Object?>;

  setUp(() async {
    db = ExactFirestore();
    shop = db.collection('companies').doc('c1');
    book = ShelfBook(companyId: 'c1', firestore: db);
    await shop.set({
      'settings': {
        'companies': ['Tata', 'tata', 'Parle'],
        'unitConversions': ['old rule'],
      },
    });
    for (final (id, name) in [('b1', 'Biscuit'), ('b2', 'Biscuits')]) {
      await col(
        'categories',
      ).doc(id).set({'name': name, 'description': 'd$id'});
    }
    for (final (id, shelf, name, company) in [
      ('parle', 'b1', 'Biscuit', 'Parle'),
      ('oreo', 'b2', 'Biscuits', 'Tata'),
      ('good', 'b1', 'Biscuit', 'tata'),
    ]) {
      await col('products').doc(id).set({
        'name': id,
        'quantity': 5,
        'categoryId': shelf,
        'categoryName': name,
        'company': company,
      });
    }
  });

  Future<ShelvesChanged> change(
    String title, {
    Iterable<String> goods = const [],
    Map<String, Object?> fields = const {},
    Beside beside = const Beside(),
    String? id,
  }) => book.change(
    title: title,
    productIds: goods,
    fields: fields,
    beside: beside,
    userId: 'u1',
    userName: 'Raju',
    changeId: id,
  );
  Future<ShelvesChanged> back(String id) =>
      book.putBack(id, userId: 'u2', userName: 'Asha');

  const onBiscuits = {'categoryId': 'b2', 'categoryName': 'Biscuits'};

  test('goods move, and come back', () async {
    final done = await change(
      'To Biscuits',
      goods: ['parle'],
      fields: onBiscuits,
    );
    expect(await shelfOf('parle'), ('b2', 'Biscuits'));
    expect((await read('products/parle'))!['quantity'], 5);
    await back(done.id);
    expect(await shelfOf('parle'), ('b1', 'Biscuit'));
  });

  group('two are put together', () {
    Future<ShelvesChanged> join([String? id]) => change(
      'Biscuit and Biscuits put together',
      goods: ['parle', 'good'],
      fields: onBiscuits,
      beside: const Beside(clear: {'b1'}),
      id: id,
    );

    test('and the empty shelf goes', () async {
      final done = await join();
      expect(done.stillInUse, 0);
      expect(await shelfOf('good'), ('b2', 'Biscuits'));
      expect(await read('categories/b1'), isNull);
    });

    test('and parted again, with the shelf as it was', () async {
      final done = await join();
      final undone = await back(done.id);
      expect(undone.stillInUse, 0);
      expect(await read('categories/b1'), {
        'name': 'Biscuit',
        'description': 'db1',
      });
      expect(await shelfOf('parle'), ('b1', 'Biscuit'));
      expect(await shelfOf('good'), ('b1', 'Biscuit'));
      expect(await shelfOf('oreo'), ('b2', 'Biscuits'));
    });

    test('what was moved on since stays where it is', () async {
      final done = await join();
      await col(
        'products',
      ).doc('good').update({'categoryId': 'b3', 'categoryName': 'Sweets'});
      final undone = await back(done.id);
      expect(undone.goods.changedSince, 1);
      expect(await shelfOf('good'), ('b3', 'Sweets'));
      expect(await shelfOf('parle'), ('b1', 'Biscuit'));
    });

    test('a product put on it on another phone keeps the shelf', () async {
      db.meanwhile = () => col('products').doc('new').set({
        'name': 'new',
        'categoryId': 'b1',
        'categoryName': 'Biscuit',
      });
      final done = await join();
      expect(done.stillInUse, 1);
      expect(await read('categories/b1'), isNotNull);
    });

    test('cut off in the middle, once more finishes it', () async {
      final id = book.newId();
      db.losesAnswer = true;
      await expectLater(join(id), throwsA(isA<FirebaseException>()));
      await join(id);
      expect(await shelfOf('parle'), ('b2', 'Biscuits'));
      expect(await read('categories/b1'), isNull);
      expect(await book.latest(), hasLength(1));
      await back(id);
      expect(await read('categories/b1'), isNotNull);
    });
  });

  test('some go on a new shelf, and back it is swept away', () async {
    final done = await change(
      'To Cream biscuits',
      goods: ['parle'],
      fields: {'categoryId': 'n1', 'categoryName': 'Cream biscuits'},
      beside: const Beside(
        make: {
          'n1': {'name': 'Cream biscuits'},
        },
      ),
    );
    expect(await read('categories/n1'), {'name': 'Cream biscuits'});
    expect(await shelfOf('parle'), ('n1', 'Cream biscuits'));
    await back(done.id);
    expect(await shelfOf('parle'), ('b1', 'Biscuit'));
    expect(await read('categories/n1'), isNull);
  });

  test(
    'empty shelves are swept away without any goods, and come back',
    () async {
      await col('categories').doc('e1').set({'name': 'Dairy'});
      await col('categories').doc('e2').set({'name': 'Baby'});
      final done = await change(
        '2 empty shelves',
        beside: const Beside(clear: {'e1', 'e2'}),
      );
      expect(await read('categories/e1'), isNull);
      final line = (await book.latest()).single;
      expect(
        (line.title, line.count, line.byName),
        ('2 empty shelves', 0, 'Raju'),
      );
      await back(done.id);
      expect(await read('categories/e1'), {'name': 'Dairy'});
      expect(await read('categories/e2'), {'name': 'Baby'});
      final lines = await book.latest();
      expect(lines.single.title, '2 empty shelves');
      expect(lines.single.putBack, isTrue);
    },
  );

  test('a new name reaches the shelf and its goods, and goes back', () async {
    final done = await change(
      'Biscuit is Rusk now',
      goods: ['parle', 'good'],
      fields: {'categoryName': 'Rusk'},
      beside: const Beside(
        change: {
          'b1': {'name': 'Rusk'},
        },
      ),
    );
    expect((await read('categories/b1'))!['name'], 'Rusk');
    expect(await shelfOf('good'), ('b1', 'Rusk'));
    await back(done.id);
    expect((await read('categories/b1'))!['name'], 'Biscuit');
    expect(await shelfOf('good'), ('b1', 'Biscuit'));
  });

  group('companies', () {
    Future<ShelvesChanged> join() => change(
      'tata and Tata put together',
      goods: ['good'],
      fields: {'company': 'Tata'},
      beside: const Beside(
        dropNames: {
          'companies': ['tata'],
        },
        settings: {
          'unitConversions': ['new rule'],
        },
      ),
    );

    test('are put together on the goods and on the list', () async {
      await join();
      expect((await read('products/good'))!['company'], 'Tata');
      expect(await list('companies'), ['Tata', 'Parle']);
      expect(await list('unitConversions'), ['new rule']);
    });

    test('and parted again', () async {
      final done = await join();
      await back(done.id);
      expect((await read('products/good'))!['company'], 'tata');
      expect(
        await list('companies'),
        unorderedEquals(['Tata', 'tata', 'Parle']),
      );
      expect(await list('unitConversions'), ['old rule']);
    });

    test('a list changed since is left alone', () async {
      final done = await join();
      await shop.update({
        'settings.unitConversions': ['newer rule'],
      });
      await back(done.id);
      expect(await list('unitConversions'), ['newer rule']);
    });
  });

  test(
    'put back from the page of all changes, the shelf is there too',
    () async {
      final done = await change(
        'Biscuit and Biscuits put together',
        goods: ['parle', 'good'],
        fields: {'categoryId': 'b2', 'categoryName': 'Biscuits'},
        beside: const Beside(clear: {'b1'}),
      );
      expect(await read('categories/b1'), isNull);
      SharedPreferences.setMockInitialValues({});
      final products = ProductProvider(
        database: DatabaseService.on(db, companyId: 'c1'),
      );
      await products.initialize(companyId: 'c1');
      final back = await products.putBackChange(
        done.id,
        userId: 'u1',
        userName: 'Asha',
      );
      expect(back?.changed.keys, unorderedEquals(['parle', 'good']));
      expect(await shelfOf('parle'), ('b1', 'Biscuit'));
      // It gave the goods a shelf that was not there any more.
      expect((await read('categories/b1'))?['name'], 'Biscuit');
      final again = await products.putBackChange(
        done.id,
        userId: 'u1',
        userName: 'Asha',
      );
      expect(again?.alreadyDone, isTrue);
    },
  );

  test('putting back can itself be put back', () async {
    final done = await change(
      'Together',
      goods: ['parle', 'good'],
      fields: onBiscuits,
      beside: const Beside(clear: {'b1'}),
    );
    final undone = await back(done.id);
    await back(undone.id);
    expect(await shelfOf('parle'), ('b2', 'Biscuits'));
    expect(await read('categories/b1'), isNull);
  });
}
