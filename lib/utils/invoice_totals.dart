class InvoiceTotalsLineInput {
  final int quantity;
  final double unitPrice;
  final double lineDiscountPercent;
  final double lineTaxRate;

  const InvoiceTotalsLineInput({
    required this.quantity,
    required this.unitPrice,
    this.lineDiscountPercent = 0,
    this.lineTaxRate = 0,
  });
}

class InvoiceTotals {
  final double subtotal;
  final double lineDiscount;
  final double invoiceDiscount;
  final double totalDiscount;
  final double taxableAmount;
  final double totalTax;
  final double roundOff;
  final double grandTotal;

  const InvoiceTotals({
    required this.subtotal,
    required this.lineDiscount,
    required this.invoiceDiscount,
    required this.totalDiscount,
    required this.taxableAmount,
    required this.totalTax,
    this.roundOff = 0,
    required this.grandTotal,
  });
}

InvoiceTotals calculateInvoiceTotals({
  required List<InvoiceTotalsLineInput> lines,
  double invoiceDiscountPercent = 0,
  double invoiceDiscountAmount = 0,
  bool taxEnabled = true,
  bool discountEnabled = true,
  bool taxInclusive = false,
  bool enableRoundOff = false,
}) {
  var subtotal = 0.0;
  var totalLineDiscount = 0.0;
  var totalTax = 0.0;

  for (final line in lines) {
    if (line.quantity <= 0) continue;
    final lineSubtotal = line.quantity * line.unitPrice;
    subtotal += lineSubtotal;

    final lineDiscountPct = discountEnabled
        ? line.lineDiscountPercent.clamp(0, 100)
        : 0.0;
    final lineDiscount = lineSubtotal * lineDiscountPct / 100;
    totalLineDiscount += lineDiscount;

    if (taxEnabled) {
      final afterLineDiscount = lineSubtotal - lineDiscount;
      final taxRate = line.lineTaxRate < 0 ? 0.0 : line.lineTaxRate;
      if (taxInclusive && taxRate > 0) {
        final lineTaxable = afterLineDiscount / (1 + taxRate / 100);
        totalTax += afterLineDiscount - lineTaxable;
      } else {
        totalTax += afterLineDiscount * taxRate / 100;
      }
    }
  }

  final invoicePct = discountEnabled
      ? invoiceDiscountPercent.clamp(0, 100)
      : 0.0;
  final invoiceFlat = discountEnabled ? invoiceDiscountAmount : 0.0;

  final preInvoiceBase = subtotal - totalLineDiscount;
  double invoiceDiscount = preInvoiceBase * invoicePct / 100 + invoiceFlat;

  // Clamp invoice discount so it doesn't exceed the remaining amount.
  if (invoiceDiscount > preInvoiceBase) {
    invoiceDiscount = preInvoiceBase;
  }
  if (invoiceDiscount < 0) {
    invoiceDiscount = 0;
  }

  final totalDiscount = totalLineDiscount + invoiceDiscount;
  final netAfterDiscount = subtotal - totalDiscount;

  if (taxEnabled) {
    if (preInvoiceBase > 0) {
      totalTax *= (netAfterDiscount / preInvoiceBase);
    } else {
      totalTax = 0;
    }
  } else {
    totalTax = 0;
  }

  final taxableAmount = taxInclusive
      ? (netAfterDiscount - totalTax)
      : netAfterDiscount;
  final rawGrandTotal = taxInclusive
      ? netAfterDiscount
      : (taxableAmount + totalTax);
  final roundedTotal = enableRoundOff
      ? rawGrandTotal.roundToDouble()
      : _cents(rawGrandTotal);
  final roundOff = enableRoundOff
      ? _cents(roundedTotal - _cents(rawGrandTotal))
      : 0.0;

  // Rounded to the cent as it leaves so persisted totals match payment checks.
  return InvoiceTotals(
    subtotal: _cents(subtotal),
    lineDiscount: _cents(totalLineDiscount),
    invoiceDiscount: _cents(invoiceDiscount),
    totalDiscount: _cents(totalDiscount),
    taxableAmount: _cents(taxableAmount),
    totalTax: _cents(totalTax),
    roundOff: roundOff,
    grandTotal: roundedTotal,
  );
}

/// Rounds to two decimal places, the smallest unit any of this is billed in.
double _cents(double value) => (value * 100).roundToDouble() / 100;
