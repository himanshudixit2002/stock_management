import '../models/invoice_model.dart';

/// How a bill stands, as one says it at the counter. "Sent" and "Overdue" told a
/// shopkeeper nothing: the question is whether it is paid.
enum BillState {
  notFinished('Not finished'),
  notPaid('Not paid'),
  partly('Part paid'),
  late('Late'),
  paid('Paid'),
  cancelled('Cancelled'),

  /// Only a paper: a delivery slip, a bill before the sale, a credit note.
  paper('');

  const BillState(this.label);

  final String label;
}

BillState billStateOf(InvoiceModel bill, {DateTime? now}) {
  if (bill.isDraft) return BillState.notFinished;
  if (bill.isCancelled) return BillState.cancelled;
  if (!bill.isSales && !bill.isPurchase) return BillState.paper;
  if (bill.outstanding <= 0) return BillState.paid;
  if (bill.daysLate(now: now) > 0) return BillState.late;
  return bill.outstanding < bill.grandTotal - 0.01
      ? BillState.partly
      : BillState.notPaid;
}

/// What the state is called on [bill]: with the days, where it is late.
String billStateWords(InvoiceModel bill, {DateTime? now}) =>
    switch (billStateOf(bill, now: now)) {
      BillState.late => bill.ageWords(now: now),
      final state => state.label,
    };

/// What a paper is, for whoever never heard of a proforma. A bill is just a bill.
String paperNameOf(InvoiceType type) => switch (type) {
  InvoiceType.sales => 'Bill',
  InvoiceType.purchase => "Supplier's bill",
  InvoiceType.creditNote => 'Goods came back',
  InvoiceType.debitNote => 'Goods went back',
  InvoiceType.deliveryChallan => 'Delivery slip',
  InvoiceType.proforma => 'Bill before the sale',
};

/// The same for one paper: a credit note can be for goods, or for money alone.
String paperTitleOf(InvoiceModel bill) =>
    bill.isCreditNote &&
        bill.items.isNotEmpty &&
        bill.items.every((item) => item.productId.isEmpty)
    ? 'Money off the bill'
    : paperNameOf(bill.invoiceType);

/// What such a customer is called, on every page. Bills are stored with a name of
/// their own for it, which is printed: see `BillForm.walkIn`.
const walkInName = 'Walk-in customer';

/// Somebody who came in off the street and left no name.
bool isWalkIn(InvoiceModel bill) {
  return !bill.isVendorSide && buyerNameOf(bill.partyName) == walkInName;
}

/// [name] as it stands on a bill, or [walkInName] when it is nobody.
String buyerNameOf(String name) => switch (name.trim()) {
  '' || 'Walk-in Customer' => walkInName,
  final somebody => somebody,
};

/// Whom a bill is for.
String billNameOf(InvoiceModel bill) {
  final name = bill.partyName.trim();
  return isWalkIn(bill)
      ? walkInName
      : name.isEmpty
      ? 'No name'
      : name;
}

/// "in cash", "by UPI".
String wayWords(String way) => switch (way) {
  'cash' => 'in cash',
  'upi' => 'by UPI',
  'card' => 'by card',
  'bank' => 'by bank',
  'cheque' => 'by cheque',
  'advance' => 'with their money',
  '' => '',
  _ => 'by $way',
};

/// "in cash", "by UPI", "in cash and by UPI", or nothing.
String paidByWords(InvoiceModel bill) => {
  for (final p in bill.payments)
    if (p.method.isNotEmpty) wayWords(p.method),
}.join(' and ');
