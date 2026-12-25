import '../models/invoice_model.dart';

/// User search input: lowercase, trim, strip `#`, remove spaces.
String normalizeInvoiceSearchQuery(String q) {
  var s = q.trim().toLowerCase();
  if (s.startsWith('#')) {
    s = s.substring(1).trim();
  }
  s = s.replaceAll(RegExp(r'\s+'), '');
  return s;
}

/// Alphanumeric only (for hyphen-insensitive matching).
String compactInvoiceKey(String normalized) {
  return normalized.replaceAll(RegExp(r'[^a-z0-9]'), '');
}

int? _trailingDigitsFromInvoiceNumber(String invoiceNumber) {
  final m = RegExp(r'(\d+)\s*$').firstMatch(invoiceNumber.trim());
  if (m == null) return null;
  return int.tryParse(m.group(1)!);
}

String _digits(String text) => text.replaceAll(RegExp(r'\D'), '');

/// "7628" for whoever types "7,628", "₹7628" or "Rs 7,628/-", or null for anything
/// that is no amount.
String? _amountTyped(String asked) {
  final figures = asked
      .replaceFirst(RegExp(r'^(₹|rs\.?|inr)\s*'), '')
      .replaceFirst(RegExp(r'\s*/-$'), '')
      .replaceAll(',', '');
  return RegExp(r'^\d+(\.\d{0,2})?$').hasMatch(figures) ? figures : null;
}

/// Everything about the money of a bill that somebody may remember of it.
Iterable<double> _amountsOf(InvoiceModel bill) => [
  bill.grandTotal,
  bill.outstanding,
  if (bill.amountPaid > 0) bill.amountPaid,
];

/// Whether [inv] is a bill that somebody can mean who types [query]: who it was for,
/// the phone number, the number of the bill or an amount.
///
/// Every word of a name counts by itself. "om sai" found nothing before, because
/// only what was typed had lost its spaces.
bool invoiceMatchesSearch(InvoiceModel inv, String query) {
  final asked = query.trim().toLowerCase();
  if (asked.isEmpty) return false;

  final name = inv.partyName.toLowerCase();
  if (asked.split(RegExp(r'\s+')).every(name.contains)) return true;

  final key = compactInvoiceKey(normalizeInvoiceSearchQuery(asked));
  if (key.isNotEmpty) {
    for (final number in [inv.invoiceNumber, inv.supplierBillNumber]) {
      if (compactInvoiceKey(number.toLowerCase()).contains(key)) return true;
    }
  }

  // Nobody types the noughts of "INV-0056".
  if (RegExp(r'^#?([a-z]+)[\s#-]*0*(\d+)$').firstMatch(asked) case final m?) {
    final number = inv.invoiceNumber.toLowerCase();
    if (number.startsWith(m.group(1)!) &&
        _trailingDigitsFromInvoiceNumber(number) == int.parse(m.group(2)!)) {
      return true;
    }
  }

  // "+91 98111" and "098111" are the same phone.
  if (RegExp(r'^[\d\s()+-]+$').hasMatch(asked)) {
    final phone = _digits(inv.customerPhone);
    final typed = _digits(asked);
    final short = asked.startsWith('+91')
        ? typed.substring(2)
        : typed.replaceFirst(RegExp('^0+'), '');
    // The last four can begin with a nought.
    if ([typed, short].any((d) => d.length >= 3 && phone.contains(d))) {
      return true;
    }
  }

  final amount = _amountTyped(asked);
  if (amount != null &&
      _amountsOf(inv).any((a) => a.toStringAsFixed(2).startsWith(amount))) {
    return true;
  }
  return key.length >= 6 && inv.id.toLowerCase().contains(key);
}

/// Whether [query] is exactly the number of [inv] or one of its amounts. Those come
/// first: 590 stands in many phone numbers.
bool isJustThatInvoice(InvoiceModel inv, String query) {
  final asked = query.trim().toLowerCase();
  final value = int.tryParse(normalizeInvoiceSearchQuery(asked));
  if (value != null &&
      value == _trailingDigitsFromInvoiceNumber(inv.invoiceNumber)) {
    return true;
  }
  final amount = double.tryParse(_amountTyped(asked) ?? '');
  return amount != null &&
      _amountsOf(inv).any((a) => (a - amount).abs() < 0.005);
}

/// Stock transaction reasons use `INV #INV-0001` or `Cancelled INV #INV-0001`,
/// and `INV #INV-0001: kept-aside stock used` when goods had been put aside for
/// the customer. The colon is no part of the number. Read as one, the bill was
/// unknown, and what it sold was counted a second time as gone without a bill.
/// The same went for letters with a space in them, as in `INV #SK 26-0001`:
/// words without a figure in front of the number belong to it.
String? invoiceNumberFromStockReason(String reason) {
  final m = RegExp(
    r'(?:Cancelled\s+)?INV\s*#\s*((?:[^\s\d:;,]+\s+)*\S+?)[:;,.]?(?=\s|$)',
    caseSensitive: false,
  ).firstMatch(reason.trim());
  return m?.group(1);
}
