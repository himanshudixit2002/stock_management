import '../models/invoice_model.dart';

/// Separates value from tax on a saved bill.
///
/// `InvoiceItem.lineTaxable` is the price the shop typed, less the line
/// discount. On a bill marked `taxInclusive` that price still has tax inside
/// it, so a report that adds tax on top counts it twice: a 118 item at 18%
/// becomes 21.24 of tax on 118, when the bill charged 18 on 100.
extension InvoiceTaxSplit on InvoiceModel {
  /// The rate [item] was really taxed at: none on a bill made with tax switched
  /// off, though its lines still carry the shop's default rate.
  double taxRateOf(InvoiceItem item) => _chargedTax ? item.taxRate : 0;

  /// Bills saved before 21 December 2026 did not record whether tax was on, and
  /// read as on. One that has value and rates but no tax was made with it off.
  bool get _chargedTax {
    if (!taxEnabled) return false;
    if (totalTax > 0 || taxableTotal <= 0) return true;
    return !items.any((i) => i.taxRate > 0 && i.lineTaxable > 0);
  }

  /// [amount] of [item] with any tax inside it taken out.
  double beforeTax(InvoiceItem item, double amount) {
    final rate = taxRateOf(item);
    return taxInclusive && rate > 0 ? amount / (1 + rate / 100) : amount;
  }

  /// The bill's value before tax, after every discount.
  double get taxableTotal {
    final net = subtotal - totalDiscount;
    return taxInclusive ? net - totalTax : net;
  }
}
