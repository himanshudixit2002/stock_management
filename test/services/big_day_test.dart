import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/big_day.dart';

/// "Best day of the week" was the only nice thing the app ever said. These are
/// rare, true, and cannot be lost again.
void main() {
  final now = DateTime(2026, 12, 26, 18);
  InvoiceModel bill(
    String id,
    DateTime at, {
    double total = 100,
    InvoiceType type = InvoiceType.sales,
    InvoiceStatus status = InvoiceStatus.paid,
  }) => InvoiceModel(
    id: id,
    invoiceNumber: id,
    invoiceType: type,
    status: status,
    customerId: '',
    items: const [],
    grandTotal: total,
    invoiceDate: at,
    dueDate: at,
    createdAt: at,
    updatedAt: at,
  );
  String? words(List<InvoiceModel> bills, {InvoiceModel? made}) =>
      bigDayWords(bills, now: now, symbol: '₹', bill: made);

  test('the 100th bill, on its day and for itself', () {
    final before = [
      for (var i = 0; i < 99; i++)
        bill('b$i', now.subtract(Duration(days: 5, minutes: i))),
      // Neither was sold.
      bill('draft', now, status: InvoiceStatus.draft),
      bill('gone', now, status: InvoiceStatus.cancelled),
    ];
    expect(words(before), isNull);
    final made = bill('b100', now);
    final then = bill('b101', now.add(const Duration(minutes: 5)));
    expect(words([...before, made]), 'Bill number 100 of your shop!');
    expect(words([...before, made], made: made), contains('number 100'));
    // All day on Home, and only once at the counter.
    expect(words([...before, made, then]), contains('number 100'));
    expect(words([...before, made, then], made: then), isNull);
  });

  test('the best month, once, and not in the second month of a shop', () {
    final october = bill('o', DateTime(2026, 10, 5), total: 5000);
    final november = bill('n', DateTime(2026, 11, 5), total: 8000);
    final earlier = bill('d', DateTime(2026, 12, 2), total: 7000);
    final made = bill('t', now, total: 1400);
    expect(
      words([october, november, earlier, made]),
      'Your best month so far: ₹8,400!',
    );
    expect(words([october, november, earlier, made], made: made), isNotNull);
    // The bill after it did not do that.
    final next = bill('u', now, total: 50);
    expect(words([october, november, earlier, made, next], made: next), isNull);
    // It was passed yesterday, so today is no news.
    final passed = bill('p', DateTime(2026, 12, 25), total: 2000);
    expect(words([october, november, earlier, passed, made]), isNull);
    // What came back does not count.
    final back = bill('c', now, total: 900, type: InvoiceType.creditNote);
    expect(words([october, november, earlier, made, back]), isNull);
    // One month before is too little to be better than.
    expect(words([november, earlier, made]), isNull);
  });
}
