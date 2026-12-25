import 'package:flutter/services.dart';

/// Where the ten figures of each Indian script start, Devanagari first.
const _zeros = [
  0x0966, 0x09E6, 0x0A66, 0x0AE6, 0x0B66, 0x0BE6, 0x0C66, 0x0CE6, 0x0D66, //
];

/// Our own figure for one of another script: `५` is 5.
String _figure(int rune) {
  for (final zero in _zeros) {
    if (rune >= zero && rune < zero + 10) return '${rune - zero}';
  }
  return String.fromCharCode(rune);
}

/// What somebody wrote as an amount: `2,000`, `₹ 2,000.50`, `५००`. Null when
/// there is no amount in it.
double? readAmount(String text) {
  final plain = StringBuffer();
  for (final rune in text.runes) {
    final figure = _figure(rune);
    // The comma of thousands, a space and the sign of the money mean nothing.
    if (RegExp(r'[\s,₹]').hasMatch(figure)) continue;
    plain.write(figure);
  }
  final value = double.tryParse(
    plain.toString().replaceFirst(
      RegExp(r'^(Rs\.?|INR)', caseSensitive: false),
      '',
    ),
  );
  return value == null || !value.isFinite ? null : value;
}

/// For a field that takes an amount. What is not part of one falls away while
/// it is typed or pasted, so `2,000` becomes 2000 and never 0.
class AmountInput extends TextInputFormatter {
  const AmountInput({this.whole = 8});

  /// Figures before the point.
  final int whole;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final out = StringBuffer();
    var before = 0;
    int? after;
    var cursor = 0;
    var at = 0;
    for (final rune in newValue.text.runes) {
      final figure = _figure(rune);
      final kept = switch (figure) {
        '.' when after == null => true,
        _ when !RegExp(r'^[0-9]$').hasMatch(figure) => false,
        _ => after == null ? before < whole : after < 2,
      };
      if (kept) {
        if (figure == '.') {
          after = 0;
        } else if (after == null) {
          before++;
        } else {
          after++;
        }
        out.write(figure);
        if (at < newValue.selection.end) cursor++;
      }
      at += rune > 0xFFFF ? 2 : 1;
    }
    final text = out.toString();
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor.clamp(0, text.length)),
    );
  }
}

/// The formatters of an amount field.
const amountInput = <TextInputFormatter>[AmountInput()];
