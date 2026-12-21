/// India GST helpers: state codes, GSTIN parsing, CGST/SGST/IGST split, and UPI URI.
library;

class GstSplit {
  final double cgst;
  final double sgst;
  final double igst;
  final bool isInterState;

  const GstSplit({
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.isInterState,
  });

  double get total => cgst + sgst + igst;
}

class GstHelpers {
  GstHelpers._();

  static final RegExp gstinPattern = RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$',
  );

  static const Map<String, String> stateCodes = {
    '01': 'Jammu & Kashmir',
    '02': 'Himachal Pradesh',
    '03': 'Punjab',
    '04': 'Chandigarh',
    '05': 'Uttarakhand',
    '06': 'Haryana',
    '07': 'Delhi',
    '08': 'Rajasthan',
    '09': 'Uttar Pradesh',
    '10': 'Bihar',
    '11': 'Sikkim',
    '12': 'Arunachal Pradesh',
    '13': 'Nagaland',
    '14': 'Manipur',
    '15': 'Mizoram',
    '16': 'Tripura',
    '17': 'Meghalaya',
    '18': 'Assam',
    '19': 'West Bengal',
    '20': 'Jharkhand',
    '21': 'Odisha',
    '22': 'Chhattisgarh',
    '23': 'Madhya Pradesh',
    '24': 'Gujarat',
    '26': 'Dadra & Nagar Haveli and Daman & Diu',
    '27': 'Maharashtra',
    '29': 'Karnataka',
    '30': 'Goa',
    '31': 'Lakshadweep',
    '32': 'Kerala',
    '33': 'Tamil Nadu',
    '34': 'Puducherry',
    '35': 'Andaman & Nicobar Islands',
    '36': 'Telangana',
    '37': 'Andhra Pradesh',
    '38': 'Ladakh',
    '97': 'Other Territory',
  };

  static bool isValidGstin(String value) {
    final normalized = value.trim().toUpperCase();
    return normalized.isEmpty || gstinPattern.hasMatch(normalized);
  }

  /// Extracts a 2-digit GST state code from a GSTIN or state name/code string.
  static String stateCodeOf(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length >= 2) {
      final prefix = trimmed.substring(0, 2);
      if (stateCodes.containsKey(prefix)) return prefix;
    }
    final lower = trimmed.toLowerCase();
    for (final entry in stateCodes.entries) {
      if (entry.value.toLowerCase() == lower) return entry.key;
    }
    return '';
  }

  static String stateLabel(String value) {
    final code = stateCodeOf(value);
    if (code.isEmpty) return value.trim();
    return '$code-${stateCodes[code]}';
  }

  /// True only when both seller and supply states resolve and differ.
  /// Defaults to intra-state (CGST+SGST) when either side is unset.
  static bool isInterStateSupply({
    String sellerGstin = '',
    String sellerState = '',
    String partyGstin = '',
    String placeOfSupply = '',
  }) {
    final from = stateCodeOf(sellerGstin).isNotEmpty
        ? stateCodeOf(sellerGstin)
        : stateCodeOf(sellerState);
    final to = stateCodeOf(placeOfSupply).isNotEmpty
        ? stateCodeOf(placeOfSupply)
        : stateCodeOf(partyGstin);
    if (from.isEmpty || to.isEmpty) return false;
    return from != to;
  }

  static GstSplit splitTax(double taxAmount, {required bool isInterState}) {
    if (taxAmount <= 0) {
      return GstSplit(cgst: 0, sgst: 0, igst: 0, isInterState: isInterState);
    }
    final roundedTotal = _cents(taxAmount);
    if (isInterState) {
      return GstSplit(cgst: 0, sgst: 0, igst: roundedTotal, isInterState: true);
    }
    final half = _cents(roundedTotal / 2);
    // Put any odd-paisa remainder on SGST so CGST + SGST == totalTax exactly.
    return GstSplit(
      cgst: half,
      sgst: _cents(roundedTotal - half),
      igst: 0,
      isInterState: false,
    );
  }

  static String buildUpiPaymentUri({
    required String upiId,
    required String payeeName,
    required double amount,
    String transactionNote = '',
    String currency = 'INR',
  }) {
    final vpa = upiId.trim();
    if (vpa.isEmpty) return '';
    final params = <String, String>{
      'pa': vpa,
      if (payeeName.trim().isNotEmpty) 'pn': payeeName.trim(),
      if (amount > 0) 'am': amount.toStringAsFixed(2),
      'cu': currency.trim().isEmpty ? 'INR' : currency.trim().toUpperCase(),
      if (transactionNote.trim().isNotEmpty) 'tn': transactionNote.trim(),
    };
    return Uri(scheme: 'upi', host: 'pay', queryParameters: params).toString();
  }

  static double _cents(double value) => (value * 100).roundToDouble() / 100;
}
