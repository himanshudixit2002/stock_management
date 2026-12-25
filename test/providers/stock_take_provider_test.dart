import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/providers/stock_take_provider.dart';
import 'package:stock_management/services/database_service.dart';

import '../helpers/exact_firestore.dart';
import '../helpers/firebase_test_setup.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  late ExactFirestore db;
  late StockTakeProvider counts;

  Future<void> count(String id, String status, {String shop = 'c1'}) => db
      .collection('companies')
      .doc(shop)
      .collection('stockTakes')
      .doc(id)
      .set({'name': id, 'status': status, 'items': const []});

  setUp(() async {
    db = ExactFirestore();
    await count('done', 'completed');
    await count('open', 'inProgress');
    await count('other', 'inProgress', shop: 'c2');
    counts = StockTakeProvider(
      databaseService: DatabaseService.on(db, companyId: 'c1'),
    );
    addTearDown(counts.dispose);
  });

  test(
    'a page that is faster than the start of the app has its list',
    () async {
      counts.open('c1');
      // The app gets round to it a moment later.
      counts.initialize(companyId: 'c1');
      await pumpEventQueue();
      expect(counts.isLoading, isFalse);
      expect({for (final c in counts.stockTakes) c.id}, {'done', 'open'});
    },
  );

  test('another shop has its own', () async {
    counts.initialize(companyId: 'c1');
    await pumpEventQueue();
    expect([for (final c in counts.stockTakes) c.id], ['open']);
    expect(counts.isLoading, isTrue);
    counts.initialize(companyId: 'c2');
    await pumpEventQueue();
    expect([for (final c in counts.stockTakes) c.id], ['other']);
  });
}
