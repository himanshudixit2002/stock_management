import 'package:intl/intl.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../utils/bill_foot.dart';
import '../utils/currency.dart';
import '../utils/gst_helpers.dart';

/// Column counts used by 2-inch (58mm) and 3-inch (80mm) thermal printers.
class ThermalPaper {
  ThermalPaper._();

  static const int columns58mm = 32;
  static const int columns80mm = 48;

  static int columnsForWidthMm(num widthMm) =>
      widthMm <= 58 ? columns58mm : columns80mm;
}

/// Builds a fixed-width plain-text receipt that can be copied, shared, or
/// fed to an ESC/POS printer without a vendor SDK.
class ThermalReceiptText {
  ThermalReceiptText._();

  static final _dateFmt = DateFormat('dd/MM/yyyy HH:mm');

  static String format(
    InvoiceModel invoice,
    BillingSettings bs, {
    int columns = ThermalPaper.columns58mm,
  }) {
    final w = columns < 24 ? ThermalPaper.columns58mm : columns;
    final lines = <String>[];

    String money(double value) =>
        Money.number(value, symbol: bs.currencySymbol);

    void addCentered(String value) {
      for (final part in wrap(value, w)) {
        lines.add(center(part, w));
      }
    }

    void addLeft(String value) {
      lines.addAll(wrap(value, w));
    }

    void addPair(String left, String right) {
      lines.addAll(pair(left, right, w));
    }

    if (bs.businessName.trim().isNotEmpty) {
      addCentered(bs.businessName.trim());
    }
    if (bs.businessAddress.trim().isNotEmpty) {
      addCentered(bs.businessAddress.trim());
    }
    if (bs.businessPhone.trim().isNotEmpty) {
      addCentered('Ph: ${bs.businessPhone.trim()}');
    }
    if (bs.taxId.trim().isNotEmpty) {
      addCentered('${_taxIdLabel(bs)}: ${bs.taxId.trim()}');
    }

    lines.add(rule(w));
    if (invoice.isCancelled) {
      addCentered('*** CANCELLED ***');
    } else if (invoice.isDraft) {
      addCentered('*** DRAFT ***');
    }
    addLeft('${invoice.typeLabel}: ${invoice.invoiceNumber}');
    if (invoice.hasTemporaryNumber) addLeft(temporaryNumberNote);
    addLeft('Date: ${_dateFmt.format(invoice.invoiceDate)}');
    if (invoice.partyName.trim().isNotEmpty) {
      final partyLabel = invoice.isVendorSide ? 'Supplier' : 'Customer';
      addLeft('$partyLabel: ${invoice.partyName.trim()}');
    }
    if (invoice.partyGstin.trim().isNotEmpty) {
      addLeft('GSTIN: ${invoice.partyGstin.trim()}');
    }
    lines.add(rule(w));

    if (invoice.items.isEmpty) {
      addLeft('No items');
    } else {
      for (final item in invoice.items) {
        final name = item.productName.trim().isEmpty
            ? 'Item'
            : item.productName.trim();
        addLeft(name);
        if (item.hsnCode.trim().isNotEmpty) {
          addLeft('  HSN: ${item.hsnCode.trim()}');
        }
        final qty = _qty(item.quantity);
        final rate = money(item.unitPrice);
        final adjustments = <String>[
          if (item.discountPercent > 0) '-${_pct(item.discountPercent)}%',
          if (item.taxRate > 0)
            invoice.taxInclusive
                ? 'incl. ${_pct(item.taxRate)}%'
                : '+${_pct(item.taxRate)}%',
        ];
        final amount = invoice.amountOf(item);
        final note =
            adjustments.isNotEmpty &&
                (invoice.taxInclusive ||
                    (amount - item.lineSubtotal).abs() > 0.005)
            ? ' (${adjustments.join(', ')})'
            : '';
        addPair('  $qty x $rate$note', money(amount));
      }
    }

    lines.add(rule(w));
    addPair('Subtotal', money(invoice.subtotal));
    if (invoice.totalDiscount > 0) {
      addPair('Discount', '-${money(invoice.totalDiscount)}');
    }
    if (invoice.totalTax > 0) {
      final split = _taxSplit(invoice);
      if (split != null &&
          (split.cgst > 0 || split.sgst > 0 || split.igst > 0)) {
        if (split.isInterState) {
          addPair('IGST', money(split.igst));
        } else {
          if (split.cgst > 0) addPair('CGST', money(split.cgst));
          if (split.sgst > 0) addPair('SGST', money(split.sgst));
        }
      } else {
        addPair(
          bs.taxLabel.trim().isEmpty ? 'Tax' : bs.taxLabel,
          money(invoice.totalTax),
        );
      }
    }
    if (invoice.roundOff.abs() >= 0.005) {
      final sign = invoice.roundOff > 0 ? '+' : '-';
      addPair('Round Off', '$sign${money(invoice.roundOff.abs())}');
    }
    lines.add(rule(w, ch: '='));
    addPair('TOTAL', money(invoice.grandTotal));

    final payMode = paymentModeLabel(invoice);
    if (payMode.isNotEmpty) {
      addPair('Payment', payMode);
    }
    for (final (label, amount) in paymentDetails(invoice)) {
      addPair(label, money(amount));
    }
    if (invoice.isCreditNote) {
      // Money going back to the customer, or off what they owe. "Due" below it
      // asked them to pay it.
      if (invoice.amountPaid > 0.005) {
        addPair('Given back', money(invoice.amountPaid));
      }
    } else if (bs.enablePaymentTracking) {
      addPair('Paid', money(invoice.amountPaid));
      for (final (label, amount) in takenOff(invoice)) {
        addPair(label, amount < 0 ? '-${money(-amount)}' : money(amount));
      }
      if (invoice.letGoAmount >= 0.005) {
        addPair('Let go', money(invoice.letGoAmount));
      }
      final due = invoice.outstanding;
      if (due > 0.01) {
        addPair('Due', money(due));
      }
    }
    if (invoice.collectedBy.isNotEmpty) {
      addPair('Taken by', invoice.collectedBy);
    }
    final foot = billFoot(invoice);
    if (foot.isNotEmpty) {
      lines.add(rule(w));
      for (final (label, amount) in foot) {
        addPair(label, money(amount));
      }
    }

    lines.add(rule(w));
    final footer = bs.invoiceFooter.trim().isNotEmpty
        ? bs.invoiceFooter.trim()
        : 'Thank you!';
    addCentered(footer);
    if (footer != 'Thank you!') {
      addCentered('Thank you!');
    }

    return '${lines.join('\n')}\n';
  }

  static const temporaryNumberNote =
      'This number is for now. The final number comes later.';

  /// How a split was made up, and the change given out of cash.
  static List<(String, double)> paymentDetails(InvoiceModel invoice) => [
    if (invoice.payments.length > 1)
      for (final payment in invoice.payments)
        ('  ${payment.methodLabel}', payment.amount),
    for (final payment in invoice.payments)
      if (payment.change > 0) ...[
        ('Cash given', payment.tendered),
        ('Change', payment.change),
      ],
  ];

  /// Payment methods recorded on the bill, or a short unpaid/credit label.
  static String paymentModeLabel(InvoiceModel invoice) {
    if (invoice.payments.isNotEmpty) {
      final labels = <String>[];
      for (final payment in invoice.payments) {
        final label = payment.methodLabel.trim();
        if (label.isNotEmpty && !labels.contains(label)) {
          labels.add(label);
        }
      }
      if (labels.isNotEmpty) return labels.join(', ');
    }
    if (invoice.isCancelled) return 'Cancelled';
    if (invoice.isDraft && invoice.amountPaid <= 0.005) return 'Draft';
    final due = invoice.outstanding;
    if (invoice.amountPaid > 0.005 && due <= 0.01) {
      return 'Paid';
    }
    if (due > 0.01) {
      return invoice.amountPaid > 0.005 ? 'Part paid' : 'Not paid';
    }
    return '';
  }

  static String rule(int width, {String ch = '-'}) => ch * width;

  static String center(String text, int width) {
    final value = text.length <= width ? text : text.substring(0, width);
    if (value.length >= width) return value;
    final pad = width - value.length;
    final left = pad ~/ 2;
    return '${' ' * left}$value${' ' * (pad - left)}';
  }

  static List<String> wrap(String text, int width) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return const [''];
    if (width <= 0) return [cleaned];

    final lines = <String>[];
    var remaining = cleaned;
    while (remaining.length > width) {
      var breakAt = remaining.lastIndexOf(' ', width);
      if (breakAt <= 0) breakAt = width;
      lines.add(remaining.substring(0, breakAt).trimRight());
      remaining = remaining.substring(breakAt).trimLeft();
    }
    if (remaining.isNotEmpty) lines.add(remaining);
    return lines;
  }

  static List<String> pair(String left, String right, int width) {
    final rightText = right.length <= width ? right : right.substring(0, width);
    if (rightText.length >= width) return [rightText];
    final maxLeft = width - rightText.length - 1;
    final wrapped = wrap(left, maxLeft);
    final out = <String>[];
    for (var i = 0; i < wrapped.length; i++) {
      final chunk = wrapped[i];
      if (i == wrapped.length - 1) {
        final gap = width - chunk.length - rightText.length;
        out.add('$chunk${' ' * (gap < 1 ? 1 : gap)}$rightText');
      } else {
        out.add(chunk);
      }
    }
    return out;
  }

  static String _qty(int quantity) => quantity.toString();

  static String _pct(double rate) => rate == rate.roundToDouble()
      ? '${rate.round()}'
      : rate.toStringAsFixed(1);

  static String _taxIdLabel(BillingSettings bs) {
    final label = bs.taxLabel.trim();
    if (label.isEmpty || label.toUpperCase() == 'GST') return 'GSTIN';
    return label;
  }

  static GstSplit? _taxSplit(InvoiceModel invoice) {
    if (invoice.cgstTotal > 0 ||
        invoice.sgstTotal > 0 ||
        invoice.igstTotal > 0) {
      return GstSplit(
        cgst: invoice.cgstTotal,
        sgst: invoice.sgstTotal,
        igst: invoice.igstTotal,
        isInterState: invoice.isInterState || invoice.igstTotal > 0,
      );
    }
    if (invoice.totalTax <= 0) return null;
    return GstHelpers.splitTax(
      invoice.totalTax,
      isInterState: invoice.isInterState,
    );
  }
}
