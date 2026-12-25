import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/utils/gone_without_bill.dart';

StockTransactionModel _row(
  String reason, {
  TransactionType type = TransactionType.stockOut,
  String vendorId = '',
}) => StockTransactionModel(
  id: 'r',
  productId: 'tea',
  type: type,
  quantity: 2,
  reason: reason,
  vendorId: vendorId,
  userId: 'u',
  date: DateTime(2026, 12, 25),
);

void main() {
  test('goods sold without a bill count as sold', () {
    for (final reason in [
      '',
      'Sold',
      'sold to Ramesh ji',
      'diwali ke liye',
      'INV #INV-0001',
      'SO #a1b2c3',
      'Given to Sharma ji, was kept aside',
    ]) {
      expect(mayBeASale(_row(reason)), isTrue, reason: reason);
    }
    // The supplier was only named to say whose goods they were.
    expect(mayBeASale(_row('Sold', vendorId: 'v1')), isTrue);
  });

  test('goods that nobody bought do not', () {
    for (final reason in [
      'Cancelled PO #a1b2c3',
      'Cancelled BILL #44',
      'Supplier Return #a1b2c3',
      'Assembly build — Gift hamper',
      'Assembly unbuild — Gift hamper',
      'Used in job work: Kurta',
      'Used in job work JW-7',
      'Service job',
      'Service job SJ-12',
      for (final reason in goneReasons.skip(1)) ...[reason, '$reason, 25 Dec'],
    ]) {
      expect(mayBeASale(_row(reason)), isFalse, reason: reason);
    }
    expect(mayBeASale(_row('', vendorId: 'v1')), isFalse);
    expect(mayBeASale(_row('purana maal', vendorId: 'v1')), isFalse);
    expect(mayBeASale(_row('Undo: Sold')), isFalse);
    expect(mayBeASale(_row('', type: TransactionType.damage)), isFalse);
  });
}
