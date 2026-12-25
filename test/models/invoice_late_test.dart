import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';

/// "Late" was worked out in seven places, three of them in hours, and every new
/// shop has 0 days to pay. So credit given at the counter was "Late" in red a
/// minute later. Now a bill is late only when a day after the bill's own was
/// agreed and has gone by.
void main() {
  final sold = DateTime(2026, 12, 1, 18, 40);

  InvoiceModel bill({
    DateTime? due,
    InvoiceStatus status = InvoiceStatus.sent,
    InvoiceType type = InvoiceType.sales,
    double paid = 0,
  }) => InvoiceModel(
    id: 'b',
    invoiceNumber: 'INV-1',
    customerId: 'c',
    invoiceType: type,
    status: status,
    grandTotal: 500,
    amountPaid: paid,
    invoiceDate: sold,
    dueDate: due ?? sold,
    createdAt: sold,
    updatedAt: sold,
  );

  test('without an agreed day a bill gets old, not late', () {
    for (final (now, words) in [
      (DateTime(2026, 12, 1, 18, 41), 'From today'),
      (DateTime(2026, 12, 2, 0, 1), 'From yesterday'),
      (DateTime(2026, 12, 13, 9), '12 days old'),
      (DateTime(2027, 12, 1, 9), '365 days old'),
    ]) {
      expect(bill().daysLate(now: now), 0, reason: words);
      expect(bill().ageWords(now: now), words);
    }
  });

  test('a day to pay on the same date is no agreed day', () {
    // Picked in the calendar, a day is its midnight.
    expect(bill(due: DateTime(2026, 12, 1)).hasPayDay, isFalse);
    expect(bill(due: DateTime(2026, 12, 1, 23, 59)).hasPayDay, isFalse);
    expect(bill(due: DateTime(2026, 11, 20)).hasPayDay, isFalse);
    expect(bill(due: DateTime(2026, 12, 2)).hasPayDay, isTrue);
  });

  test('late begins the day after the agreed one, at midnight', () {
    // Agreed for 5 December, sold in the evening.
    final b = bill(due: DateTime(2026, 12, 5, 18, 40));
    for (final (now, late) in [
      (DateTime(2026, 12, 4, 23), 0),
      (DateTime(2026, 12, 5, 23, 59), 0),
      (DateTime(2026, 12, 6, 0, 1), 1),
      (DateTime(2026, 12, 15, 1), 10),
    ]) {
      expect(b.daysLate(now: now), late, reason: '$now');
    }
    expect(b.ageWords(now: DateTime(2026, 12, 6)), '1 day late');
    expect(b.ageWords(now: DateTime(2026, 12, 8)), '3 days late');
    expect(b.ageWords(now: DateTime(2026, 12, 4)), '3 days old');
  });

  test('nothing left to pay is never late', () {
    final due = DateTime(2026, 12, 5);
    final now = DateTime(2027, 1, 5);
    for (final b in [
      bill(due: due, paid: 500, status: InvoiceStatus.paid),
      bill(due: due, status: InvoiceStatus.cancelled),
      bill(due: due, status: InvoiceStatus.draft),
      bill(due: due, type: InvoiceType.creditNote),
      bill(due: due, type: InvoiceType.proforma),
    ]) {
      expect(b.daysLate(now: now), 0, reason: '${b.invoiceType} ${b.status}');
    }
  });

  test('a bill stored as late says so only when it is', () {
    // An older version of the app wrote "overdue" on every unpaid bill.
    final old = bill(status: InvoiceStatus.overdue);
    expect(old.statusToday, InvoiceStatus.sent);
    expect(old.statusLabel, 'Not paid');
    expect(
      bill(status: InvoiceStatus.overdue, paid: 100).statusLabel,
      'Part paid',
    );
    final late = bill(status: InvoiceStatus.sent, due: DateTime(2026, 12, 2));
    // The clock of this test runs on, so "today" is after 2 December 2026.
    if (DateTime.now().isAfter(DateTime(2026, 12, 3))) {
      expect(late.statusLabel, 'Late');
    }
    expect(bill(status: InvoiceStatus.paid, paid: 500).statusLabel, 'Paid');
  });
}
