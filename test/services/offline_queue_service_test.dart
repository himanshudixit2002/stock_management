import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/services/offline_queue_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('enqueue deduplicates by id and filters by companyId', () async {
    final q = OfflineQueueService();
    final now = DateTime(2026, 4, 10);
    await q.enqueue(
      QueuedMutation(
        id: 'm1',
        companyId: 'co1',
        operation: 'createInvoice',
        payload: {'n': 1},
        createdAt: now,
      ),
    );
    await q.enqueue(
      QueuedMutation(
        id: 'm1',
        companyId: 'co1',
        operation: 'createInvoice',
        payload: {'n': 2},
        createdAt: now,
      ),
    );
    await q.enqueue(
      QueuedMutation(
        id: 'm2',
        companyId: 'co2',
        operation: 'stockIn',
        payload: {'qty': 5},
        createdAt: now,
      ),
    );

    final co1 = await q.loadForCompany('co1');
    expect(co1, hasLength(1));
    expect(co1.single.payload['n'], 2);
  });

  test(
    'flush removes succeeded items and retains failed items with retryCount',
    () async {
      final q = OfflineQueueService();
      final now = DateTime(2026, 4, 10);
      await q.enqueue(
        QueuedMutation(
          id: 'ok',
          companyId: 'co1',
          operation: 'a',
          payload: const {},
          createdAt: now,
        ),
      );
      await q.enqueue(
        QueuedMutation(
          id: 'fail',
          companyId: 'co1',
          operation: 'b',
          payload: const {},
          createdAt: now,
        ),
      );

      final succeeded = await q.flush((item) async {
        if (item.id == 'fail') throw StateError('offline');
      }, companyId: 'co1');

      expect(succeeded, 1);
      final remaining = await q.loadAll();
      expect(remaining, hasLength(1));
      expect(remaining.single.id, 'fail');
      expect(remaining.single.retryCount, 1);
      expect(remaining.single.lastError, contains('offline'));
    },
  );
}
