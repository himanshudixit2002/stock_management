import '../models/invoice_model.dart';

/// The foot of a bill for somebody with a khata: left of this bill 540, from
/// before 1,650, in all 2,190. The question everybody asks when they get a bill.
///
/// Empty when nothing else is open, or when the bill does not say, see
/// [InvoiceModel.owedBefore].
List<(String, double)> billFoot(InvoiceModel bill, {bool hinglish = false}) {
  final before = bill.owedBefore;
  if (before == null || before.abs() < 0.005) return const [];
  final (from, kept) = hinglish
      ? ('Pehle ka baaki', 'Aapke jama hain')
      : ('From before', 'Kept for you');
  final earlier = before > 0 ? (from, before) : (kept, -before);
  final left = bill.outstanding;
  // Paid in full: one number is enough.
  if (left < 0.005) return [earlier];
  final all = before + left;
  return [
    (hinglish ? 'Is bill ka baaki' : 'Left of this bill', left),
    earlier,
    all >= 0
        ? (hinglish ? 'Kul baaki' : 'To pay in all', all)
        : (hinglish ? 'Ab jama hain' : 'Then still kept', -all),
  ];
}

/// What was taken off a bill since it was made, and money that went the other way
/// again. Without it total, paid and due do not add up on the paper.
List<(String, double)> takenOff(InvoiceModel bill) {
  final credit = bill.creditedAmount - bill.letGoAmount;
  final back = bill.amountPaid + bill.creditedAmount - bill.grandTotal;
  return [
    if (credit >= 0.005) ('Credit note', -credit),
    if (credit >= 0.005 && back >= 0.005) ('Money back', back),
  ];
}
