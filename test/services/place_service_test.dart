import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/place_service.dart';
import 'package:stock_management/utils/main_place.dart';

import '../helpers/exact_firestore.dart';

void main() {
  late ExactFirestore db;
  late DocumentReference<Map<String, dynamic>> shop;
  late PlaceService service;

  setUp(() {
    db = ExactFirestore();
    shop = db.collection('companies').doc('c1');
    service = PlaceService(companyId: 'c1', firestore: db);
  });

  Future<void> put(
    String id,
    Map<String, int> lies, {
    Map<String, int>? held,
    int? quantity,
  }) => shop.collection('products').doc(id).set({
    'name': 'Product $id',
    'quantity': quantity ?? lies.values.fold<int>(0, (all, n) => all + n),
    'locationQuantities': lies,
    'heldLocationQuantities': ?held,
    'sellingPrice': 10,
  });

  Future<Map<String, dynamic>> product(String id) async =>
      (await shop.collection('products').doc(id).get()).data()!;

  Future<List<Map<String, dynamic>>> history() async => [
    for (final doc in (await shop.collection('transactions').get()).docs)
      doc.data(),
  ];

  Future<PlaceMoved> move([String from = 'Main', String to = 'Shop']) =>
      service.moveAll(from: from, to: to, userId: 'u1', userName: 'Asha');

  test('goods come together with those that are there already', () async {
    await put('a', {'Main': 5, 'Shop': 2, 'Godown': 9});
    await put('b', {'Main': 1});
    await put('c', {'Godown': 4});
    expect(await move(), (goods: 2, pieces: 6, stayed: 0));
    expect((await product('a'))['locationQuantities'], {
      'Shop': 7,
      'Godown': 9,
    });
    expect((await product('a'))['quantity'], 16);
    expect((await product('b'))['locationQuantities'], {'Shop': 1});
    expect((await product('c'))['locationQuantities'], {'Godown': 4});
    expect((await product('a'))['sellingPrice'], 10);
  });

  test('every good that moved has its line in the history', () async {
    await put('a', {'Main': 5});
    await put('b', {'Main': 0, 'Shop': 1});
    await move();
    final lines = await history();
    expect(lines, hasLength(1));
    expect(lines.single['type'], 'transfer');
    expect(lines.single['quantity'], 5);
    expect(lines.single['location'], 'Main → Shop');
    expect(lines.single['userName'], 'Asha');
  });

  test('what is kept aside comes along with its slip', () async {
    await put('a', {'Main': 5, 'Shop': 4}, held: {'Main': 3, 'Shop': 1});
    final slips = shop.collection('stockHolds');
    await slips.doc('s1').set({'productId': 'a', 'location': 'Main'});
    await slips.doc('s2').set({'productId': 'a', 'location': 'Shop'});
    await move();
    expect((await product('a'))['heldLocationQuantities'], {'Shop': 4});
    expect((await slips.doc('s1').get()).data()!['location'], 'Shop');
  });

  test('asked twice, it moves nothing twice', () async {
    await put('a', {'Main': 5});
    await move();
    expect(await move(), (goods: 0, pieces: 0, stayed: 0));
    expect((await product('a'))['locationQuantities'], {'Shop': 5});
    expect(await history(), hasLength(1));
  });

  test('a big shop is done in steps, and says how far it is', () async {
    for (var i = 0; i < 95; i++) {
      await put('p$i', {'Main': 1});
    }
    final steps = <int>[];
    final moved = await service.moveAll(
      from: 'Main',
      to: 'Shop',
      userId: '',
      userName: '',
      onStep: (done, all) => steps.add(done * 100 ~/ all),
    );
    expect(moved.goods, 95);
    expect(steps, [42, 84, 100]);
    expect(await service.goodsAt('Main'), isEmpty);
  });

  test('two different places are needed', () {
    expect(() => move('Shop', 'Shop'), throwsArgumentError);
    expect(() => move('', 'Shop'), throwsArgumentError);
  });

  group('goods in no place', () {
    test('are those under a name the shop does not have', () {
      expect(
        goodsInNoPlace(
          ['Shop', 'Godown'],
          {
            'Shop': 9,
            'Main': 5,
            'godown': 2,
            'In transit': 7,
            'At vendor': 1,
            'Old': 0,
          },
        ),
        {'Main': 5, 'godown': 2},
      );
    });

    test('a shop without places has none', () {
      expect(goodsInNoPlace([], {'Main': 5}), isEmpty);
    });
  });
}
