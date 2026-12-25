import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/services/database_service.dart';

import '../helpers/exact_firestore.dart';
import '../helpers/firebase_test_setup.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  late ExactFirestore db;
  late CategoryProvider categories;

  Future<List<String>> stored() async => [
    for (final d in (await db.collection('companies/c1/categories').get()).docs)
      '${d.data()['name']}',
  ]..sort();

  setUp(() async {
    db = ExactFirestore();
    for (final (id, name) in [('z', 'Zandu'), ('b', 'biscuits')]) {
      await db.doc('companies/c1/categories/$id').set({
        'name': name,
        'createdAt': null,
      });
    }
    await db.doc('companies/c1/products/oreo').set({
      'name': 'Oreo',
      'quantity': 4,
      'categoryId': 'b',
      'categoryName': 'biscuits',
    });
    categories = CategoryProvider(
      databaseService: DatabaseService.on(db, companyId: 'c1'),
    )..initialize(companyId: 'c1');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });
  tearDown(() => categories.dispose());

  test('small and capital letters stand in one order', () {
    expect(
      [for (final c in categories.categories) c.name],
      ['biscuits', 'Zandu'],
    );
  });

  test('the same name in other letters is the one that is there', () async {
    for (final said in ['Biscuits', ' BISCUITS ', 'biscuits']) {
      expect((await categories.addCategory(said))?.id, 'b', reason: said);
    }
    expect(await stored(), ['Zandu', 'biscuits']);
    expect((await categories.addCategory('Soap'))?.name, 'Soap');
    expect(await stored(), ['Soap', 'Zandu', 'biscuits']);
  });

  test('"biscuits" may become "Biscuits", on its products too', () async {
    final biscuits = categories.categories.first;
    expect(
      await categories.updateCategory(biscuits.copyWith(name: 'Biscuits')),
      isTrue,
      reason: categories.errorMessage,
    );
    final oreo = await db.doc('companies/c1/products/oreo').get();
    expect(oreo.data()!['categoryName'], 'Biscuits');
    expect(oreo.data()!['quantity'], 4);
  });
}
