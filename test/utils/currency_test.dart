import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/currency.dart';

void main() {
  group('Money.symbolOrFallback', () {
    test('returns the configured symbol when set', () {
      expect(Money.symbolOrFallback(r'$'), r'$');
      expect(Money.symbolOrFallback('AED'), 'AED');
    });

    test('falls back when the symbol is null, empty or whitespace', () {
      expect(Money.symbolOrFallback(null), Money.fallbackSymbol);
      expect(Money.symbolOrFallback(''), Money.fallbackSymbol);
      expect(Money.symbolOrFallback('   '), Money.fallbackSymbol);
    });

    test('trims surrounding whitespace', () {
      expect(Money.symbolOrFallback(r'  $ '), r'$');
    });
  });

  group('Money.withSymbol', () {
    test('prefixes the symbol and groups with two decimals by default', () {
      expect(Money.withSymbol(r'$', 1234.5), r'$1,234.50');
    });

    test('honours a decimals override', () {
      expect(Money.withSymbol(r'$', 1234.5, decimals: 0), r'$1,235');
      expect(Money.withSymbol(r'$', 1234.567, decimals: 3), r'$1,234.567');
    });

    test('uses the fallback symbol when none is configured', () {
      expect(Money.withSymbol('', 10), '${Money.fallbackSymbol}10.00');
    });

    test('puts the sign before the symbol for negatives', () {
      expect(Money.withSymbol(r'$', -5), r'−$5.00');
      expect(Money.withSymbol('₹', -328381.2), '−₹3,28,381.20');
    });
  });

  group('grouping by currency', () {
    test('rupees are grouped in lakhs and crores', () {
      expect(Money.withSymbol('₹', 99999), '₹99,999.00');
      expect(Money.withSymbol('₹', 100000), '₹1,00,000.00');
      expect(Money.withSymbol('₹', 328381.2), '₹3,28,381.20');
      expect(Money.withSymbol('₹', 12345678.9), '₹1,23,45,678.90');
      expect(Money.withSymbol('₹', 177438, decimals: 0), '₹1,77,438');
    });

    test('other currencies are grouped in thousands', () {
      expect(Money.withSymbol(r'$', 328381.2), r'$328,381.20');
      expect(Money.withSymbol('€', 12345678.9), '€12,345,678.90');
      expect(Money.withSymbol('AED', 177438, decimals: 0), 'AED177,438');
    });

    test('a rupee written in letters is still a rupee', () {
      for (final symbol in ['Rs', 'Rs.', 'rs', 'INR', 'रु', 'रु.', 'रू']) {
        expect(Money.withSymbol(symbol, 328381.2), '${symbol}3,28,381.20');
      }
    });

    test('no symbol set means rupees, as everywhere else', () {
      expect(Money.withSymbol('', 328381.2), '₹3,28,381.20');
    });
  });

  group('Money.number', () {
    test('formats without a symbol', () {
      expect(Money.number(1234.5, symbol: '₹'), '1,234.50');
      expect(Money.number(0, symbol: '₹'), '0.00');
    });

    test('groups the way the currency beside it is grouped', () {
      expect(Money.number(328381.2, symbol: '₹'), '3,28,381.20');
      expect(Money.number(328381.2, symbol: r'$'), '328,381.20');
    });
  });

  group('Money.short', () {
    test('shows paise only when there are some', () {
      expect(Money.short('₹', 125000), '₹1,25,000');
      expect(Money.short('₹', 125000.5), '₹1,25,000.50');
      expect(Money.short(r'$', 125000), r'$125,000');
    });
  });

  group('Money.compactWithSymbol', () {
    test('abbreviates at crore, lakh and thousand thresholds', () {
      expect(Money.compactWithSymbol(r'$', 12000000), r'$1.2Cr');
      expect(Money.compactWithSymbol(r'$', 340000), r'$3.4L');
      expect(Money.compactWithSymbol(r'$', 5600), r'$5.6K');
    });

    test('uses the full format below one thousand', () {
      expect(Money.compactWithSymbol(r'$', 999.5), r'$999.50');
    });

    test('abbreviates negatives by magnitude, keeping the sign', () {
      expect(Money.compactWithSymbol(r'$', -340000), r'−$3.4L');
      expect(Money.compactWithSymbol(r'$', -12), r'−$12.00');
    });

    test('boundaries land on the larger unit', () {
      expect(Money.compactWithSymbol(r'$', 100000), r'$1.0L');
      expect(Money.compactWithSymbol(r'$', 10000000), r'$1.0Cr');
    });
  });

  group('Money.compactNumber', () {
    test('abbreviates without a symbol', () {
      expect(Money.compactNumber(5600), '5.6K');
      expect(Money.compactNumber(12000000), '1.2Cr');
      expect(Money.compactNumber(12), '12.00');
    });
  });
}
