import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/utils/buyer_habits.dart';

void main() {
  InvoiceModel bill(
    int day,
    List<String> goods, {
    String who = 'asha',
    double total = 100,
    List<PaymentRecord> paid = const [],
    InvoiceStatus status = InvoiceStatus.sent,
    InvoiceType type = InvoiceType.sales,
  }) {
    final on = DateTime(2026, 12, day, 11);
    return InvoiceModel(
      id: '$who-$day',
      invoiceNumber: 'INV-$day',
      invoiceType: type,
      customerId: who,
      status: status,
      items: [for (final id in goods) InvoiceItem(productId: id, quantity: 3)],
      grandTotal: total,
      payments: paid,
      invoiceDate: on,
      dueDate: on,
      createdAt: on,
      updatedAt: on,
    );
  }

  PaymentRecord money(double amount, int day, {String method = 'cash'}) =>
      PaymentRecord(
        id: '$method-$day',
        amount: amount,
        date: DateTime(2026, 12, day, 18),
        method: method,
      );

  test('what they take most comes first, then what they took last', () {
    final habits = BuyerHabits.of([
      bill(1, ['rice', 'oil']),
      bill(9, ['salt', 'rice']),
      bill(12, ['tea', 'rice', 'rice']),
      bill(20, ['oil'], who: 'mehta'),
    ], 'asha');
    expect(habits.often, ['rice', 'tea', 'salt', 'oil']);
    expect(habits.last!.id, 'asha-12');
  });

  test('how they paid the last time, and only when that is clear', () {
    BuyerHabits last(List<PaymentRecord> paid) => BuyerHabits.of([
      bill(12, ['tea'], paid: paid),
    ], 'asha');
    expect(last([]).paysAtOnce, isFalse);
    expect(last([money(100, 12, method: 'upi')]).paysAtOnce, isTrue);
    expect(last([money(100, 12, method: 'upi')]).way, 'upi');
    final both = last([money(60, 12), money(40, 12, method: 'upi')]);
    expect((both.paysAtOnce, both.way), (true, ''));
    // Paid a week later is udhaar.
    expect(last([money(100, 19)]).paysAtOnce, isFalse);
    expect(last([money(40, 12)]).paysAtOnce, isFalse);
  });

  test('says nothing of somebody who never bought', () {
    final habits = BuyerHabits.of([
      bill(12, ['tea'], status: InvoiceStatus.cancelled),
      bill(13, ['tea'], status: InvoiceStatus.draft),
      bill(14, ['tea'], type: InvoiceType.creditNote),
    ], 'asha');
    expect(habits.last, isNull);
    expect(habits.often, isEmpty);
    expect(habits.paysAtOnce, isNull);
  });

  test('for a person who only comes in: what the shop sells most', () {
    final habits = BuyerHabits.of([
      bill(1, ['rice']),
      bill(2, ['rice'], who: ''),
      bill(3, ['oil'], who: 'mehta'),
    ], '');
    expect(habits.often, ['rice', 'oil']);
    expect(habits.paysAtOnce, isNull);
  });
}
