/// What a cell of a list says: money, how many, GST, codes, who owes whom.
///
/// Every reader answers null when it cannot tell. A price that is missing can be
/// typed in, a price that is wrong is found out at the counter.
library;

import '../shop_scan/spoken_value.dart' show latinDigits;
import 'sheet_file.dart';

/// What goods are counted in.
class CountUnit {
  const CountUnit(this.name, {this.times = 1, this.holds = false});

  /// How the app writes it.
  final String name;

  /// 12 for a dozen: a number, not a name.
  final int times;

  /// It has a number of something in it, like a box.
  final bool holds;
}

const Map<String, String> _pieces = {
  'pcs': 'pc pcs pce piece pieces pis nos no nag nug unit units पीस नग',
  'pack': 'pkt pkts packet packets paket pack packs pouch pouches पैकेट पाउच',
  'bottle': 'btl btls bottle bottles botal बोतल',
  'jar': 'jar jars',
  'tin': 'tin tins',
  'tube': 'tube tubes',
  'roll': 'roll rolls',
  'set': 'set sets',
  'pair': 'pair pairs prs jodi जोड़ी',
  'sheet': 'sheet sheets',
};
const Map<String, String> _holders = {
  'box': 'box boxes bx dabba dabbe डिब्बा डिब्बे बॉक्स',
  'peti': 'peti petiya पेटी',
  'carton': 'carton cartons ctn ctns case cases cs crate crates',
  'bag': 'bag bags bori bora katta बोरी कट्टा',
  'strip': 'strip strips patta patte पत्ता',
  'bundle': 'bundle bundles bdl',
};
const Map<String, String> _loose = {
  'kg': 'kg kgs kilo kilos किलो',
  'ltr': 'ltr ltrs lt litre litres liter liters l लीटर',
  'meter': 'mtr mtrs meter meters metre metres मीटर',
};
const Map<String, (String, int)> _numbers = {
  'dz dzn doz dozen dozens darjan darzan दर्जन': ('pcs', 12),
  'gross grs': ('pcs', 144),
};

/// Weights and lengths that say which pack it is, never how many there are.
const String _sizes =
    'g gm gms gram grams mg ml mili inch in ft feet mm cm sqmm w watt watts va '
    'amp v volt no number xl xxl ग्राम मिली इंच';

final Map<String, CountUnit> _units = {
  for (final (words, holds) in [(_pieces, false), (_holders, true)])
    for (final MapEntry(key: name, :value) in words.entries)
      for (final word in value.split(' ')) word: CountUnit(name, holds: holds),
  for (final MapEntry(key: name, :value) in _loose.entries)
    for (final word in value.split(' ')) word: CountUnit(name),
  for (final MapEntry(key: words, value: (name, times)) in _numbers.entries)
    for (final word in words.split(' ')) word: CountUnit(name, times: times),
};
final Set<String> _looseWords = {
  for (final words in _loose.values) ...words.split(' '),
};
final Set<String> _sizeWords = _sizes.split(' ').toSet();

/// What [word] counts, or null when it counts nothing: "pkts" is a pack.
CountUnit? countUnitOf(String word) =>
    _units[word.trim().toLowerCase().replaceFirst(RegExp(r'\.+$'), '')];

/// "kg" and "ltr": how much, or how big the pack is.
bool isLooseUnit(String word) => _looseWords.contains(word.toLowerCase());

/// "g", "inch", "watt": part of what the thing is.
bool isSizeWord(String word) => _sizeWords.contains(word.toLowerCase());

/// A unit out of a list in the words of the shop: "Nos." is "pcs" where the
/// shop counts in pcs. Unknown ones stay as they were written.
String shopUnit(String written, Iterable<String> shopUnits) {
  final plain = written.trim().toLowerCase().replaceFirst(RegExp(r'\.+$'), '');
  if (plain.isEmpty) return '';
  for (final unit in shopUnits) {
    if (unit.trim().toLowerCase() == plain) return unit;
  }
  final known = countUnitOf(plain);
  if (known == null || known.times > 1) {
    return known == null ? written.trim() : known.name;
  }
  for (final unit in shopUnits) {
    if (countUnitOf(unit)?.name == known.name &&
        countUnitOf(unit)?.times == 1) {
      return unit;
    }
  }
  return known.name;
}

final RegExp _nothing = RegExp(
  r'^(?:n\.?\s?/?\s?a\.?|nil|null|none|no|not available|-+|—|–|x+|\.+|\?+|0+)$',
  caseSensitive: false,
);

/// Nothing, or a word that stands for nothing: "NA", "-", "nil".
bool saysNothing(SheetCell? cell) =>
    cell == null || _nothing.hasMatch(cell.text.trim());

/// The words of a cell, on one line.
String wordsIn(SheetCell? cell) => noteIn(cell).replaceAll('\n', ' ');

/// The words of a cell, with their lines.
///
/// Our own files put an apostrophe before a text that starts like a formula,
/// so Excel does not run it. Coming back, "-1.25" kept it for good.
String noteIn(SheetCell? cell) {
  final text = cell?.text.trim() ?? '';
  return RegExp(r"^'[=+\-@]").hasMatch(text) ? text.substring(1) : text;
}

final RegExp _currency = RegExp(
  r'₹|/-|/=|(?:^|(?<![\p{L}\p{M}]))(?:rs|inr|रु|रुपये|रुपए|rupees?)(?![\p{L}\p{M}])\.?',
  caseSensitive: false,
  unicode: true,
);
final RegExp _figure = RegExp(r'\d[\d,]*(?:\.\d+)?|\.\d+');

/// The figures in a text: "Rs.1,20,000/-" has one, 120000.
List<double> figuresIn(String text) => [
  for (final m in _figure.allMatches(
    latinDigits(text).replaceAll(_currency, ' '),
  ))
    ?_number(m[0]!),
];

double? _number(String written) {
  final parts = written.replaceFirst(RegExp(r',+$'), '').split(',');
  // A decimal comma, from a computer set to another country: "12,50".
  if (parts.length == 2 &&
      const {'0', '5', '00', '25', '50', '75'}.contains(parts[1])) {
    return double.tryParse('${parts[0]}.${parts[1]}');
  }
  // "10,12" is no way to write one number.
  if (parts.length > 1 && parts.last.split('.').first.length < 3) return null;
  return double.tryParse(parts.join());
}

/// A sum of money, or null. "10-12" and "10/12" are two, so null as well.
double? moneyIn(SheetCell? cell) {
  if (cell == null || cell.percent || cell.day != null) return null;
  if (cell.number case final number?) {
    return number < 0 ? null : _paise(number);
  }
  final text = cell.text;
  if (text.contains('%')) return null;
  final all = figuresIn(text);
  if (all.isEmpty || RegExp(r'^\s*-|^\s*\(').hasMatch(text)) return null;
  // "38 (10 pcs)", "120 per pc"
  final first = RegExp(r'^[^\d]*[\d,.]+\s*[(\[]').hasMatch(text);
  return all.length == 1 || first ? _paise(all.first) : null;
}

double _paise(double value) => (value * 100).roundToDouble() / 100;

/// How many, as written.
class CountCell {
  const CountCell(this.count, {this.unit = '', this.loose = 0});

  /// 12.5 stays 12.5, and an old app may say -7.
  final double count;

  /// "box" in "10 box". Empty when only a number stands there.
  final String unit;

  /// 5 in "2 box 5 pcs".
  final int loose;
}

final RegExp _counted = RegExp(
  r'^(-?)\s*([\d,]+(?:\.\d+)?|\.\d+)\s*([\p{L}\p{M}]*)\.?'
  r'(?:\s*[,+&]?\s*(\d+)\s*([\p{L}\p{M}]+)\.?)?$',
  unicode: true,
);

/// How many of a thing, or null when it cannot be told.
CountCell? countIn(SheetCell? cell) {
  if (cell == null || cell.percent || cell.day != null) return null;
  if (cell.number case final number?) return CountCell(number);
  final text = latinDigits(cell.text).toLowerCase().trim();
  if (const {'nil', 'none', 'no stock', 'out of stock'}.contains(text)) {
    return const CountCell(0);
  }
  final m = _counted.firstMatch(text.replaceFirst(RegExp('^[~≈]'), '').trim());
  if (m == null) return null;
  final number = _number(m[2]!);
  if (number == null) return null;
  final unit = countUnitOf(m[3]!);
  // "10 abc" may be anything.
  if (m[3]!.isNotEmpty && unit == null && !isSizeWord(m[3]!)) return null;
  final loose = m[4] == null ? 0 : int.parse(m[4]!);
  if (loose > 0 && (unit == null || countUnitOf(m[5]!) == null)) return null;
  final sign = m[1] == '-' ? -1 : 1;
  return CountCell(
    sign * number * (unit?.times ?? 1),
    unit: unit?.name ?? m[3]!,
    loose: loose,
  );
}

/// The GST rates there are. 12% and 28% ended in September 2025, except 12% for
/// bricks.
final Set<double> gstRatesNow = {0, 0.1, 0.25, 1.5, 3, 5, 18, 40};
final Set<double> gstRatesOld = {12, 28};

/// A GST rate out of a list.
class GstCell {
  const GstCell(this.rate, {this.strange = false});

  /// Null when the list says nothing about it. Then the shop's usual rate
  /// holds, which is not the same as 0.
  final double? rate;

  /// There is something in the cell, and it is no rate.
  final bool strange;

  bool get isOld => gstRatesOld.contains(rate);
}

/// The GST rate in a cell: 18, "18%", "GST 18", or 0.18 shown as a percentage.
///
/// [half] for a column that holds CGST or SGST alone.
GstCell gstIn(SheetCell? cell, {bool half = false}) {
  if (cell == null) return const GstCell(null);
  final text = latinDigits(cell.text).trim();
  if (RegExp(
    r'^(?:nil|nill|exempt|exempted|zero|free|शून्य)\b',
    caseSensitive: false,
  ).hasMatch(text)) {
    return const GstCell(0);
  }
  var percent = cell.percent;
  double value;
  if (cell.number case final number?) {
    value = percent ? number * 100 : number;
  } else {
    if (saysNothing(cell) && !text.startsWith('0')) return const GstCell(null);
    final all = figuresIn(text);
    // "CGST 9% SGST 9%"
    if (all.length == 2 && all[0] == all[1]) return _rate(all[0] * 2);
    if (all.length != 1) return const GstCell(null, strange: true);
    value = all.single;
    percent = RegExp('%|gst|tax', caseSensitive: false).hasMatch(text);
  }
  if (half) value *= 2;
  // 0.18 is 18%, but 0.25 can only be a quarter percent: there is no 25%.
  if (!percent && value > 0 && value < 1 && !gstRatesNow.contains(value)) {
    value *= 100;
  }
  return _rate(value);
}

GstCell _rate(double value) {
  final rounded = (value * 1000).roundToDouble() / 1000;
  return gstRatesNow.contains(rounded) || gstRatesOld.contains(rounded)
      ? GstCell(rounded)
      : const GstCell(null, strange: true);
}

/// An HSN code, or empty. Excel drops the zero in front of 0402.
String hsnIn(SheetCell? cell) {
  if (cell == null || cell.day != null) return '';
  final digits = latinDigits(cell.text).replaceAll(RegExp('[^0-9]'), '');
  return switch (digits.length) {
    3 || 5 || 7 => '0$digits',
    2 || 4 || 6 || 8 => digits,
    _ => '',
  };
}

/// A code out of a list, for a barcode or an article number.
class CodeCell {
  const CodeCell(this.code, {this.cut = false});
  final String code;

  /// Excel had shortened it to 8.90123E+12. What stood there is gone.
  final bool cut;
}

CodeCell codeIn(SheetCell? cell) {
  if (saysNothing(cell)) return const CodeCell('');
  var code = wordsIn(cell);
  if (code.startsWith("'")) code = code.substring(1).trim();
  if (RegExp(r'^\d(?:\.\d+)?e\+?\d+$', caseSensitive: false).hasMatch(code)) {
    return const CodeCell('', cut: true);
  }
  final digits = latinDigits(code).replaceAll(RegExp(r'[\s-]'), '');
  if (!RegExp(r'^\d+(?:\.0+)?$').hasMatch(digits)) return CodeCell(code);
  final plain = digits.replaceFirst(RegExp(r'\.0+$'), '');
  // 0 12345 67890 5 lost its zero, and its last digit still tells.
  if (plain.length == 11 || plain.length == 12 && !isPackCode(plain)) {
    final whole = plain.padLeft(plain.length + 1, '0');
    if (isPackCode(whole)) return CodeCell(whole);
  }
  return CodeCell(plain);
}

/// Whether [digits] is a code printed on packs: 8, 12, 13 or 14 long, and the
/// last digit fits the others.
bool isPackCode(String digits) {
  if (!const {8, 12, 13, 14}.contains(digits.length)) return false;
  var sum = 0;
  for (var i = 1; i < digits.length; i++) {
    final figure = digits.codeUnitAt(digits.length - 1 - i) - 0x30;
    if (figure < 0 || figure > 9) return false;
    sum += figure * (i.isOdd ? 3 : 1);
  }
  return (10 - sum % 10) % 10 == digits.codeUnitAt(digits.length - 1) - 0x30;
}

/// A size, with [guessed] when Excel had made a date out of it.
({String size, bool guessed}) sizeIn(SheetCell? cell) {
  final day = cell?.day;
  if (day == null) return (size: wordsIn(cell), guessed: false);
  // 1/2 inch is the first of February, or the second of January.
  final (a, b) = day.day < day.month
      ? (day.day, day.month)
      : (day.month, day.day);
  return (size: '$a/$b', guessed: true);
}

/// What is open between the shop and a person.
class BalanceCell {
  const BalanceCell(
    this.amount, {
    this.theyOwe,
    this.open = false,
    this.minus = false,
  });

  /// Never below 0.
  final double amount;

  /// True: they owe the shop. Null when the cell has no word for it.
  final bool? theyOwe;

  /// The cell says "baki" or "udhaar". See [saysOpen].
  final bool open;

  /// Below nought: the other way round than the plain numbers of the same list.
  /// Under "Suppliers", 500 is what the shop owes and -500 what it paid too much.
  final bool minus;
}

const _dotted = {
  '\u0958': '\u0915', '\u0959': '\u0916', '\u095a': '\u0917', //
  '\u095b': '\u091c', '\u095c': '\u0921', '\u095d': '\u0922',
  '\u095e': '\u092b', '\u095f': '\u092f',
};

/// Hindi without the dots under its letters. They are written in two ways, and
/// often not at all: "हज़ार" and "हजार".
String withoutDots(String text) {
  var plain = text.replaceAll('\u093c', '');
  _dotted.forEach((dotted, bare) => plain = plain.replaceAll(dotted, bare));
  return plain;
}

/// [pattern] so that it finds Hindi words with the dots and without them.
String dotsOrNot(String pattern) => withoutDots(pattern).replaceAllMapped(
  RegExp('[${_dotted.values.join()}]'),
  (m) {
    final dotted = _dotted.entries.firstWhere((e) => e.value == m[0]).key;
    return '(?:${m[0]}\u093c?|$dotted)';
  },
);

RegExp _said(String words) => RegExp(
  '(?:^|[^\\p{L}\\p{M}])(?:${dotsOrNot(words)})(?![\\p{L}\\p{M}])',
  caseSensitive: false,
  unicode: true,
);

final RegExp _owesUs = _said(
  'dr|debit|to get|get|receivable|owes|owe me|owe us|have to pay me|'
  'has to pay|lena|lene|leni|dega|degi|denge|'
  'लेना|लेने|लेनी|देगा|देगी|देंगे',
);
final RegExp _weOwe = _said(
  'cr|credit|to give|give|payable|i owe|we owe|you owe|i have to pay|'
  'we have to pay|dena|dene|deni|lega|legi|lenge|advance|jama|'
  'देना|देने|देनी|लेगा|लेगी|लेंगे|जमा|एडवांस',
);

/// "Ramesh ne 500 dene hain" is said of what Ramesh has to give.
final RegExp _theyHaveTo = _said('ne|ने');
final RegExp _giveOrTake = _said(
  'lena|lene|leni|dena|dene|deni|लेना|लेने|लेनी|देना|देने|देनी',
);
final RegExp _open = _said(
  'baki|baaki|bakaya|bakya|udhar|udhaar|udhari|udhaari|udari|due|dues|pending|'
  'outstanding|'
  'बाकी|बाक़ी|उधार|उधारी|बकाया',
);

/// Which way round a text says it: true when they owe the shop.
bool? sideIn(String text) {
  final side = _weOwe.hasMatch(text)
      ? false
      : _owesUs.hasMatch(text)
      ? true
      : null;
  final turned =
      side != null && _theyHaveTo.hasMatch(text) && _giveOrTake.hasMatch(text);
  return turned ? !side : side;
}

/// "450 baki" is open in the usual way: a customer owes it to the shop, and the
/// shop owes it to a supplier.
bool saysOpen(String text) => _open.hasMatch(text);

BalanceCell? balanceIn(SheetCell? cell) {
  if (cell == null || cell.percent || cell.day != null) return null;
  if (cell.number case final number?) {
    return BalanceCell(_paise(number.abs()), minus: number < 0);
  }
  final all = figuresIn(cell.text);
  if (all.length != 1) return null;
  final said = sideIn(cell.text);
  final minus = RegExp(r'^\s*(?:[^\d(]*-|\()\s*[^\d]*\d').hasMatch(cell.text);
  return BalanceCell(
    _paise(all.single),
    theyOwe: said,
    open: said == null && saysOpen(cell.text),
    minus: said == null && minus,
  );
}
