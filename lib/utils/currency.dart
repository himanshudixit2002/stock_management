import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/theme.dart';
import '../providers/billing_settings_provider.dart';

/// Single source of truth for money display.
///
/// The currency symbol is user-configurable (Settings → Billing → currency
/// symbol). Before this helper existed only the billing screens honoured it —
/// products, orders, POS, returns and reports read the hard-coded
/// [AppTheme.currencySymbol], so a company that switched to `$` still saw `₹`
/// nearly everywhere. Route every money string through here so the setting
/// applies app-wide and grouping/decimals stay consistent.
///
/// Rupees are grouped in lakhs and crores (`₹3,28,381.20`), every other
/// currency in thousands (`$328,381.20`). The symbol decides, because it is
/// free text in settings and it is what the reader sees next to the number.
///
/// [NumberFormat] parses its pattern on construction, so formatters are cached
/// here instead of being rebuilt inside `build`.
class Money {
  const Money._();

  /// Used when billing settings have not loaded yet, or the symbol was cleared.
  /// Matches the historical hard-coded default.
  static const String fallbackSymbol = AppTheme.currencySymbol;

  static final Map<(int, bool), NumberFormat> _formatters = {};

  // The grouping is spelled out in the pattern: passing `en_IN` with `#,##0`
  // still groups in thousands, because an explicit pattern wins.
  static NumberFormat _formatter(int decimals, {required bool inLakhs}) =>
      _formatters[(decimals, inLakhs)] ??= NumberFormat(
        '${inLakhs ? '#,##,##0' : '#,##0'}'
        '${decimals > 0 ? '.${'0' * decimals}' : ''}',
      );

  /// The other ways a rupee gets typed into the currency symbol setting.
  static const Set<String> _rupeeSpellings = {'RS', 'INR', 'रु', 'रू'};

  static bool _isRupee(String symbol) =>
      symbol.contains(fallbackSymbol) ||
      _rupeeSpellings.contains(symbol.toUpperCase().replaceAll('.', ''));

  /// Normalizes a raw configured symbol, falling back when unset.
  static String symbolOrFallback(String? symbol) {
    final trimmed = symbol?.trim() ?? '';
    return trimmed.isEmpty ? fallbackSymbol : trimmed;
  }

  /// The company's configured currency symbol.
  ///
  /// Defaults to watching so a currency change repaints. Pass `listen: false`
  /// from callbacks, `initState` and other non-build contexts.
  static String symbolOf(BuildContext context, {bool listen = true}) {
    final settings = listen
        ? context.watch<BillingSettingsProvider>().settings
        : context.read<BillingSettingsProvider>().settings;
    return symbolOrFallback(settings.currencySymbol);
  }

  /// Formatted amount with the company's symbol, e.g. `₹1,234.50`.
  static String of(
    BuildContext context,
    num value, {
    int decimals = 2,
    bool listen = true,
  }) =>
      withSymbol(symbolOf(context, listen: listen), value, decimals: decimals);

  /// For callers that already resolved the symbol, or have no [BuildContext]
  /// (the PDF/Excel services). A [minus] goes first: `−₹1,234.50`.
  static String withSymbol(String symbol, num value, {int decimals = 2}) {
    final sym = symbolOrFallback(symbol);
    final amount = number(value.abs(), symbol: sym, decimals: decimals);
    return '${value < 0 ? minus : ''}$sym$amount';
  }

  /// Before an amount that goes out or comes off, with no space after it. The
  /// real sign and not a hyphen: there were four ways to write it, and a hyphen
  /// beside ₹ is easily missed.
  static const String minus = '−';

  /// `₹1,25,000` or `₹1,25,000.50`: paise only when there are some.
  static String short(String symbol, num value) => withSymbol(
    symbol,
    value,
    decimals: (value - value.roundToDouble()).abs() < 0.005 ? 0 : 2,
  );

  /// Grouped number with no symbol, for places that leave it out, such as a
  /// till receipt. [symbol] is not shown: it decides the grouping.
  static String number(num value, {required String symbol, int decimals = 2}) =>
      _formatter(
        decimals,
        inLakhs: _isRupee(symbolOrFallback(symbol)),
      ).format(value);

  /// Abbreviated Indian-style magnitudes for charts and stat tiles:
  /// `₹1.2Cr`, `₹3.4L`, `₹5.6K`. Falls back to the full format below 1,000.
  static String compact(
    BuildContext context,
    num value, {
    bool listen = true,
  }) => compactWithSymbol(symbolOf(context, listen: listen), value);

  static String compactWithSymbol(String symbol, num value) =>
      '${value < 0 ? minus : ''}${symbolOrFallback(symbol)}'
      '${compactNumber(value.abs())}';

  /// Abbreviated magnitude without a currency symbol (chart axis labels).
  static String compactNumber(num value) {
    final v = value.toDouble();
    final abs = v.abs();
    if (abs >= 1e7) return '${(v / 1e7).toStringAsFixed(1)}Cr';
    if (abs >= 1e5) return '${(v / 1e5).toStringAsFixed(1)}L';
    if (abs >= 1e3) return '${(v / 1e3).toStringAsFixed(1)}K';
    // Below a thousand no currency has a separator.
    return _formatter(2, inLakhs: false).format(v);
  }
}
