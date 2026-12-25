import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/change_book.dart';

import '../helpers/exact_firestore.dart';

void main() {
  late ExactFirestore db;
  late DocumentReference<Map<String, dynamic>> company;
  late ChangeBook book;

  CollectionReference<Map<String, dynamic>> col(String name) =>
      company.collection(name);
  Future<Map<String, dynamic>> product(String id) async =>
      (await col('products').doc(id).get()).data()!;
  Future<void> put(String id, Map<String, dynamic> data) =>
      col('products').doc(id).set({
        'name': 'Product $id',
        'quantity': 7,
        'sellingPrice': 100.0,
        'costPrice': 60.0,
        ...data,
      });

  /// Selling price up by [percent] of what it is in the database now.
  Map<String, Object?>? Function(String, Map<String, dynamic>) up(
    double percent,
  ) =>
      (id, now) => {
        'sellingPrice': (now['sellingPrice'] as num) * (1 + percent / 100),
      };

  Future<ChangeOutcome> change(
    Iterable<String> ids,
    Map<String, Object?>? Function(String, Map<String, dynamic>) next, {
    String title = 'Parle up 5%',
    String? id,
  }) => book.change(
    kind: 'prices',
    title: title,
    productIds: ids,
    next: next,
    userId: 'u1',
    userName: 'Ravi',
    changeId: id,
  );

  setUp(() {
    db = ExactFirestore();
    company = db.collection('companies').doc('c1');
    book = ChangeBook(companyId: 'c1', firestore: db);
  });

  test('works from the price in the database, not from an old copy', () async {
    await put('a', {'sellingPrice': 120.0});
    final done = await change(['a'], up(5));
    expect((await product('a'))['sellingPrice'], closeTo(126, .001));
    expect(done.changed['a'], {'sellingPrice': closeTo(126, .001)});
  });

  test('leaves everything else on the product alone', () async {
    await put('a', {});
    await change(['a'], up(10));
    final now = await product('a');
    expect(now['quantity'], 7);
    expect(now['costPrice'], 60);
    expect(now['updatedBy'], 'u1');
    expect(now['updatedByName'], 'Ravi');
  });

  test('what stays the same is not written, and is counted', () async {
    await put('a', {});
    await put('b', {});
    final done = await change([
      'a',
      'b',
      'gone',
    ], (id, now) => {'sellingPrice': id == 'a' ? 100 : 110});
    expect(done.changed.keys, ['b']);
    expect(done.same, 1);
    expect(done.gone, 1);
    expect((await product('a')).containsKey('updatedBy'), isFalse);
  });

  test('nothing to change leaves no line', () async {
    await put('a', {});
    final done = await change(['a'], (_, _) => null);
    expect(done.id, isNull);
    expect(await book.latest(), isEmpty);
    expect((await col('auditLogs').get()).docs, isEmpty);
  });

  test('each price that moved gets its line in the price history', () async {
    await put('a', {'mrp': 0});
    await change(
      ['a'],
      (_, _) => {'sellingPrice': 110, 'costPrice': 70, 'mrp': 120, 'size': 'L'},
    );
    final lines = {
      for (final d in (await col('priceHistory').get()).docs)
        d.data()['field']: d.data(),
    };
    expect(lines.keys.toSet(), {'sellingPrice', 'costPrice', 'mrp'});
    expect(lines['sellingPrice']!['oldValue'], 100);
    expect(lines['sellingPrice']!['newValue'], 110);
    expect(lines['mrp']!['oldValue'], 0);
    expect(lines['mrp']!['changedBy'], 'u1');
    expect(lines['mrp']!['productName'], 'Product a');
  });

  test('the latest change is first, with who, when and how many', () async {
    await put('a', {});
    await put('b', {});
    await change(['a'], up(5), title: 'One up');
    await Future<void>.delayed(const Duration(milliseconds: 3));
    await change(['a', 'b'], up(5), title: 'Two up');
    final list = await book.latest();
    expect(list.map((c) => c.title), ['Two up', 'One up']);
    expect(list.first.count, 2);
    expect(list.first.byName, 'Ravi');
    expect(list.first.kind, 'prices');
    expect(list.first.putBack, isFalse);
    expect(DateTime.now().difference(list.first.at).inMinutes, 0);
  });

  test('a second try with the same id changes nothing twice', () async {
    await put('a', {});
    final id = book.newId();
    await change(['a'], up(10), id: id);
    final again = await change(['a'], up(10), id: id);
    expect(again.alreadyDone, isTrue);
    expect((await product('a'))['sellingPrice'], closeTo(110, .001));
    expect(await book.latest(), hasLength(1));
  });

  group('put back', () {
    test('gives every product what it had', () async {
      await put('a', {});
      await put('b', {'sellingPrice': 50.0, 'company': 'Parle'});
      final done = await change(
        ['a', 'b'],
        (_, now) => {
          'sellingPrice': (now['sellingPrice'] as num) + 1,
          'company': 'Britannia',
        },
      );
      final back = await book.putBack(done.id!, userId: 'u2', userName: 'Asha');
      expect(back.changed.keys.toSet(), {'a', 'b'});
      expect((await product('a'))['sellingPrice'], 100);
      // It had none before.
      expect((await product('a'))['company'] ?? '', '');
      expect((await product('b'))['sellingPrice'], 50);
      expect((await product('b'))['company'], 'Parle');
    });

    test('leaves alone what was changed again since', () async {
      await put('a', {});
      await put('b', {});
      final done = await change(['a', 'b'], up(5));
      await col('products').doc('a').update({'sellingPrice': 130});
      final back = await book.putBack(done.id!, userId: 'u1', userName: 'Ravi');
      expect((await product('a'))['sellingPrice'], 130);
      expect((await product('b'))['sellingPrice'], 100);
      expect(back.changedSince, 1);
      expect(back.changed.keys, ['b']);
    });

    test('does not stumble over a product that was deleted', () async {
      await put('a', {});
      await put('b', {});
      final done = await change(['a', 'b'], up(5));
      await col('products').doc('a').delete();
      final back = await book.putBack(done.id!, userId: 'u1', userName: 'Ravi');
      expect(back.gone, 1);
      expect((await product('b'))['sellingPrice'], 100);
    });

    test('is told in the list, and only goes once', () async {
      await put('a', {});
      final done = await change(['a'], up(5));
      await book.putBack(done.id!, userId: 'u1', userName: 'Ravi');
      final list = await book.latest();
      expect(list.firstWhere((c) => c.id == done.id).putBack, isTrue);
      await col('products').doc('a').update({'sellingPrice': 105});
      final again = await book.putBack(
        done.id!,
        userId: 'u1',
        userName: 'Ravi',
      );
      expect(again.alreadyDone, isTrue);
      expect((await product('a'))['sellingPrice'], 105);
    });

    test('can itself be put back', () async {
      await put('a', {});
      final done = await change(['a'], up(5));
      final back = await book.putBack(done.id!, userId: 'u1', userName: 'Ravi');
      expect((await book.latest()).first.title, 'Put back: Parle up 5%');
      await book.putBack(back.id!, userId: 'u1', userName: 'Ravi');
      expect((await product('a'))['sellingPrice'], closeTo(105, .001));
      // That is the change once more, not "Put back: Put back".
      expect((await book.latest()).first.title, 'Parle up 5%');
    });

    test('works for more products than fit in one go', () async {
      final ids = [for (var i = 0; i < 333; i++) 'p$i'];
      for (final id in ids) {
        await put(id, {});
      }
      final steps = <int>[];
      final done = await book.change(
        kind: 'prices',
        title: 'All up',
        productIds: ids,
        next: up(5),
        userId: 'u1',
        userName: 'Ravi',
        onStep: (n, all) => steps.add(n),
      );
      expect(done.changed, hasLength(333));
      expect(steps.last, 333);
      expect((await book.latest()).single.count, 333);
      final back = await book.putBack(done.id!, userId: 'u1', userName: 'Ravi');
      expect(back.changed, hasLength(333));
      for (final id in ids) {
        expect((await product(id))['sellingPrice'], 100);
      }
    });
  });

  group('a change too big for one go', () {
    final ids = [for (var i = 0; i < 400; i++) 'p$i'];
    Future<List<num>> prices() async => [
      for (final id in ids) (await product(id))['sellingPrice'] as num,
    ];
    setUp(() async {
      for (final id in ids) {
        await put(id, {});
      }
    });

    /// The line goes away before the step with this [number] is written.
    void breaks(int number) {
      var step = 0;
      Future<void> next() async {
        if (step++ == number) throw StateError('no line');
        db.meanwhile = next;
      }

      db.meanwhile = next;
    }

    test('says how far it came when it stops halfway', () async {
      breaks(2);
      final done = await change(ids, up(10));
      expect(done.interrupted, isNotNull);
      expect(done.changed, hasLength(ChangeBook.perStep * 2));
      expect(done.left, ids.length - ChangeBook.perStep * 2);
      // What is done can be taken back.
      final back = await book.putBack(done.id!, userId: 'u1', userName: 'Ravi');
      expect(back.changed, hasLength(ChangeBook.perStep * 2));
      expect(await prices(), everyElement(100));
    });

    test('goes on with the rest, and raises nothing twice', () async {
      breaks(2);
      final id = book.newId();
      await change(ids, up(10), id: id);
      final again = await change(ids, up(10), id: id);
      expect(again.interrupted, isNull);
      expect(again.alreadyDone, isFalse);
      expect(again.changed, hasLength(400));
      expect(await prices(), everyElement(closeTo(110, .001)));
      expect(await book.latest(), hasLength(1));
      // Pressed once more, all of it is there already.
      final third = await change(ids, up(10), id: id);
      expect(third.alreadyDone, isTrue);
      expect(third.changed, hasLength(400));
      expect(await prices(), everyElement(closeTo(110, .001)));
    });

    test('is found whole, also when most of it stayed the same', () async {
      final done = await change(
        ids,
        (id, _) => id == 'p0' || id == 'p399' ? {'sellingPrice': 7} : null,
      );
      expect(done.changed, hasLength(2));
      expect((await book.rowsOf(done.id!)).map((r) => r.productId), [
        'p0',
        'p399',
      ]);
      await book.putBack(done.id!, userId: 'u1', userName: 'Ravi');
      expect(await prices(), everyElement(100));
    });

    test('three prices each still fit into what one commit may hold', () {
      // The product, three lines of price history, and two for the book.
      expect(ChangeBook.perStep * 4 + 2, lessThanOrEqualTo(500));
    });
  });

  test(
    'another phone in the middle: the price goes up from the new one',
    () async {
      await put('a', {});
      db.meanwhile = () =>
          col('products').doc('a').update({'sellingPrice': 200.0});
      final done = await change(['a'], up(10));
      expect((await product('a'))['sellingPrice'], closeTo(220, .001));
      expect(done.changed['a'], {'sellingPrice': closeTo(220, .001)});
      final rows = await book.rowsOf(done.id!);
      expect(rows.single.fields['sellingPrice']!.$1, 200);
    },
  );

  test(
    'a lost answer: the second try changes nothing, and knows it all',
    () async {
      await put('a', {});
      final id = book.newId();
      db.losesAnswer = true;
      await expectLater(change(['a'], up(10), id: id), throwsException);
      final again = await change(['a'], up(10), id: id);
      expect(again.alreadyDone, isTrue);
      expect(again.changed['a'], {'sellingPrice': closeTo(110, .001)});
      expect(again.id, id);
      expect((await product('a'))['sellingPrice'], closeTo(110, .001));
      expect((await col('priceHistory').get()).docs, hasLength(1));
    },
  );

  test('a field that was not there goes away again', () async {
    await put('a', {});
    final done = await change(['a'], (_, _) => {'mrp': 120});
    await book.putBack(done.id!, userId: 'u1', userName: 'Ravi');
    expect((await product('a')).containsKey('mrp'), isFalse);
  });

  test('the products behind a change can be shown', () async {
    await put('a', {'name': 'Parle-G'});
    final done = await change(['a'], up(5));
    final rows = await book.rowsOf(done.id!);
    expect(rows.single.productId, 'a');
    expect(rows.single.name, 'Parle-G');
    expect(rows.single.fields['sellingPrice']!.$1, 100);
    expect(rows.single.fields['sellingPrice']!.$2, closeTo(105, .001));
  });
}
