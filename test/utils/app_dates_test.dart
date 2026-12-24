import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/utils/date_formats.dart';

void main() {
  final evening = DateTime(2026, 12, 24, 21, 30);

  test('counts calendar days, whatever the time of day', () {
    expect(AppDates.daysUntil(DateTime(2026, 12, 24), now: evening), 0);
    expect(AppDates.daysUntil(DateTime(2026, 12, 25), now: evening), 1);
    expect(AppDates.daysUntil(DateTime(2026, 12, 23, 23), now: evening), -1);
    expect(AppDates.daysUntil(DateTime(2027, 1, 1), now: evening), 8);
  });

  test('a day is over when the next one begins', () {
    expect(AppDates.isOver(DateTime(2026, 12, 24), now: evening), isFalse);
    expect(AppDates.isOver(DateTime(2026, 12, 23), now: evening), isTrue);
  });

  test('a transfer that is due today is not late', () {
    final now = DateTime.now();
    TransferOrderModel due(DateTime day) => TransferOrderModel(
      id: 't',
      fromLocation: 'Shop',
      toLocation: 'Godown',
      status: TransferOrderStatus.dispatched,
      expectedAt: day,
      createdAt: now,
      updatedAt: now,
    );
    expect(due(DateTime(now.year, now.month, now.day)).isOverdue, isFalse);
    expect(due(DateTime(now.year, now.month, now.day - 1)).isOverdue, isTrue);
  });
}
