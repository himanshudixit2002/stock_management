import 'package:shared_preferences/shared_preferences.dart';

/// Paper formats offered from invoice print and Fast POS checkout.
enum InvoicePrintFormat { a4, thermal58, thermal80 }

extension InvoicePrintFormatX on InvoicePrintFormat {
  String get storageValue => switch (this) {
    InvoicePrintFormat.a4 => 'a4',
    InvoicePrintFormat.thermal58 => 'thermal58',
    InvoicePrintFormat.thermal80 => 'thermal80',
  };

  String get label => switch (this) {
    InvoicePrintFormat.a4 => 'A4 bill',
    InvoicePrintFormat.thermal58 => 'Small roll, 58 mm',
    InvoicePrintFormat.thermal80 => 'Roll, 80 mm',
  };

  double? get widthMm => switch (this) {
    InvoicePrintFormat.a4 => null,
    InvoicePrintFormat.thermal58 => 58,
    InvoicePrintFormat.thermal80 => 80,
  };

  int? get escPosColumns => switch (this) {
    InvoicePrintFormat.a4 => null,
    InvoicePrintFormat.thermal58 => 32,
    InvoicePrintFormat.thermal80 => 48,
  };

  bool get isThermal => this != InvoicePrintFormat.a4;

  static InvoicePrintFormat parse(
    String? raw, {
    InvoicePrintFormat fallback = InvoicePrintFormat.a4,
  }) {
    return switch (raw) {
      'a4' => InvoicePrintFormat.a4,
      'thermal58' => InvoicePrintFormat.thermal58,
      'thermal80' => InvoicePrintFormat.thermal80,
      _ => fallback,
    };
  }
}

/// Remembers the last paper size used at the counter so the next bill does
/// not force the shopkeeper back through the same choice.
class InvoicePrintPrefs {
  InvoicePrintPrefs._();

  static const invoiceKey = 'invoice_print_format';
  static const fastPosKey = 'fast_pos_print_format';

  static Future<InvoicePrintFormat> loadInvoiceFormat() =>
      _load(invoiceKey, InvoicePrintFormat.a4);

  static Future<InvoicePrintFormat> loadFastPosFormat() =>
      _load(fastPosKey, InvoicePrintFormat.thermal80);

  static Future<void> saveInvoiceFormat(InvoicePrintFormat format) =>
      _save(invoiceKey, format);

  static Future<void> saveFastPosFormat(InvoicePrintFormat format) =>
      _save(fastPosKey, format);

  static Future<InvoicePrintFormat> _load(
    String key,
    InvoicePrintFormat fallback,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return InvoicePrintFormatX.parse(
        prefs.getString(key),
        fallback: fallback,
      );
    } catch (_) {
      return fallback;
    }
  }

  static Future<void> _save(String key, InvoicePrintFormat format) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, format.storageValue);
    } catch (_) {
      // Printing still proceeds if preference storage is unavailable.
    }
  }
}
