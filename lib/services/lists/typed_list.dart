/// A list as people type it, on WhatsApp or out of a notebook.
///
/// "parle g 10rs 24 pcs" says itself what each number is. A number is explained
/// by what stands beside it, and what one number has used explains no other. A
/// number that nothing explains stays in [TypedLine.loose]: the page asks once
/// for the whole list, with one line of it as the example.
///
/// Works without internet. Cells copied out of a sheet are a table, for
/// `openText` in `sheet_file.dart`: see [looksLikeTable].
library;

import '../shop_scan/spoken_value.dart' show latinDigits;
import 'list_cells.dart';
import 'list_words.dart' show gstWords;

/// What the numbers mean that say nothing: "parle g 10 24".
enum BareNumbers {
  /// ₹10, and 24 of them.
  priceThenCount,

  /// 10 of them, at ₹24.
  countThenPrice,

  /// ₹10. The other one is not known.
  priceOnly,

  /// 10 of them.
  countOnly,

  /// ₹142, and ₹165 stands on the pack. A wholesaler writes it so.
  priceThenMrp,

  /// ₹165 stands on the pack, and it costs ₹142.
  mrpThenPrice;

  bool get hasMrp => this == priceThenMrp || this == mrpThenPrice;
}

/// One line that was typed.
class TypedLine {
  const TypedLine({
    required this.number,
    required this.text,
    required this.name,
    this.size = '',
    this.category = '',
    this.price,
    this.per = '',
    this.cost,
    this.mrp,
    this.gst,
    this.total,
    this.count,
    this.unit = '',
    this.packUnit = '',
    this.inPack = 0,
    this.loose = const [],
  });

  /// Its place in the text, from 1.
  final int number;
  final String text;
  final String name;

  /// "100g", which is also in [name] when it was typed there.
  final String size;

  /// The line above it that has no number: "Biscuits".
  final String category;

  /// What one costs the customer, as far as the line says. In a delivery it is
  /// what the shop pays.
  final double? price;

  /// "kg" in "45 rs/kg".
  final String per;
  final double? cost;
  final double? mrp;
  final double? gst;

  /// "total 480".
  final double? total;

  /// How many, in [unit]: "3 peti (24)" is 72 pieces.
  final double? count;
  final String unit;

  /// "peti" and 24 in "3 peti (24)".
  final String packUnit;
  final int inPack;

  /// Numbers nothing explains, in their order.
  final List<double> loose;

  TypedLine _with({
    double? price,
    double? count,
    double? mrp,
    required List<double> loose,
  }) => TypedLine(
    number: number,
    text: text,
    name: name,
    size: size,
    category: category,
    price: price ?? this.price,
    per: per,
    cost: cost,
    mrp: mrp ?? this.mrp,
    gst: gst,
    total: total,
    count: count ?? this.count,
    unit: unit,
    packUnit: packUnit,
    inPack: inPack,
    loose: loose,
  );

  /// The line with its loose numbers taken as [bare] says. One loose number is
  /// whatever is still missing.
  TypedLine settled(BareNumbers bare) {
    if (loose.isEmpty) return this;
    final left = [...loose];
    var (price, count, mrp) = (this.price, this.count, this.mrp);
    double next() => left.removeAt(0);
    if (price == null && count == null && left.length > 1) {
      switch (bare) {
        case BareNumbers.priceThenCount:
          price = next();
          count = next();
        case BareNumbers.countThenPrice:
          count = next();
          price = next();
        case BareNumbers.priceOnly:
          price = next();
        case BareNumbers.countOnly:
          count = next();
        case BareNumbers.priceThenMrp:
          price = next();
          mrp = next();
        case BareNumbers.mrpThenPrice:
          mrp = next();
          price = next();
      }
    } else if (price == null && bare != BareNumbers.countOnly) {
      price = next();
    } else if (bare.hasMrp) {
      mrp ??= next();
    } else if (count == null && bare != BareNumbers.priceOnly) {
      count = next();
    }
    return _with(price: price, count: count, mrp: mrp, loose: left);
  }
}

/// Everything that was typed.
class TypedList {
  const TypedList(this.lines, {this.gstInside});

  final List<TypedLine> lines;

  /// "GST extra", "all rates incl GST": whether it is in the prices. Null when
  /// nobody says it.
  final bool? gstInside;

  /// A line to ask with: two numbers, and nothing says which is which. Null
  /// when the list explains itself.
  TypedLine? get example => lines
      .where((l) => l.loose.length > 1 && l.price == null && l.count == null)
      .firstOrNull;

  /// The two numbers without a word are most likely two prices: what it costs, and
  /// what stands on the pack. A count is seldom that close to a price.
  bool get isTwoPrices {
    var (two, close) = (0, 0);
    for (final line in lines) {
      if (line.loose.length < 2 || line.price != null || line.count != null) {
        continue;
      }
      final [a, b, ...] = line.loose;
      two++;
      if (a <= b * 2 && b <= a * 2 && a != b) close++;
    }
    return two > 0 && close * 3 >= two * 2;
  }

  /// All lines with [bare] as the answer.
  List<TypedLine> settled(BareNumbers bare) => [
    for (final line in lines) line.settled(bare),
  ];
}

/// Whether [text] is cells copied out of a sheet, and not lines somebody typed.
bool looksLikeTable(String text) {
  final lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
  if (lines.isEmpty) return false;
  final tabs = lines.where((l) => l.contains('\t')).length;
  return tabs >= (lines.length * 0.6).ceil();
}

enum _Is { name, size, price, cost, mrp, gst, count, total }

class _Number {
  _Number(this.at, this.end, [this.value = 0, this.role]);

  final int at;

  /// Behind the number and the words that belong to it.
  int end;
  final double value;
  _Is? role;
  CountUnit? unit;

  /// "kg", "ltr": a size, or how much there is.
  bool isWeight = false;
  String per = '';

  /// "x 12"
  bool times = false;
}

const String _figure = r'\d+(?:,\d{2,3})*(?:\.\d+)?';
const String _notInWord = r'(?![\p{L}\p{M}])';

RegExp _words(String pattern) =>
    RegExp(pattern, caseSensitive: false, unicode: true);

/// What stands before a number and names it.
final List<(_Is, RegExp)> _before = [
  (_Is.mrp, _words(r'(?:m\.?r\.?p\.?|एमआरपी)\s*[:=-]?\s*(?:rs\.?|₹)?\s*$')),
  (
    _Is.cost,
    _words(
      r'(?:^|[^\p{L}])(?:cost|c\.?p|buying|purchase|p\.?\s?rate|kharid|landing|'
      r'net|खरीद)\s*[:=-]?\s*(?:rs\.?|₹)?\s*$',
    ),
  ),
  (
    _Is.total,
    _words(
      r'(?:^|[^\p{L}])(?:total|amount|amt|कुल)\s*[:=-]?\s*(?:rs\.?|₹)?\s*$',
    ),
  ),
  (
    _Is.price,
    _words(
      r'(?:^|[^\p{L}])(?:rate|price|sell|selling|sale|s\.?p|daam|bhav|दाम|भाव|'
      r'रेट|कीमत)\s*[:=-]?\s*(?:rs\.?|₹)?\s*$',
    ),
  ),
  (
    _Is.count,
    _words(
      r'(?:^|[^\p{L}])(?:qty|quantity|stock|maal|bal|मात्रा|स्टॉक|माल)'
      r'\s*[:=-]?\s*$',
    ),
  ),
  (_Is.gst, _words(r'(?:gst|tax|जीएसटी)\s*[:=@-]?\s*$')),
  (_Is.price, _words(r'(?:₹|(?:^|[^\p{L}])(?:rs|inr|रु|रुपये)\.?|@)\s*$')),
];

final RegExp _rupeeAfter = _words(
  r'^\s*(?:/-|/=|₹|(?:rs|rupees?|rupaye|rupay|rupiya|रु|रुपये|रुपए|रुपया|ka|का|'
  'wala|wali|wale|वाला|वाली|वाले)$_notInWord)\\.?',
);

/// "3x100g", "2 x 1.5 mm": one size and not a sum.
final RegExp _packSize = _words(
  '(?<![\\p{L}\\d])$_figure\\s*[x×*]\\s*$_figure\\s*'
  '(?:g|gm|gms|ml|mm|cm|inch|ft)$_notInWord',
);

/// 1/2", 3/4 inch, 1 1/2
final RegExp _fraction = _words(
  r'(?<![\p{L}\d.])\d+(?:[. ]\d+)?\s*/\s*\d+\s*'
  "(?:inch|in|\"|'')?(?![\\p{L}\\p{M}\\d])",
);
final RegExp _anyNumber = _words('(?<![\\p{L}\\d.])($_figure)(?!\\d)');
final RegExp _gluedWord = _words(r'^([\p{L}\p{M}]+)');
final RegExp _nextWord = _words(r'^\s+([\p{L}\p{M}]+)');
final RegExp _unitWord = _words(r"""^\s*\.?\s*([\p{L}\p{M}]+|"|'')""");
final RegExp _perWord = _words(r'^\s*/\s*([\p{L}\p{M}]+)');
final RegExp _perAnyWord = _words(r'^\s*(?:/|per|प्रति)?\s*([\p{L}\p{M}]+)');

/// Words that may follow a number without being a part of the name.
final RegExp _little = _words(
  r'^(?:aur|and|or|x|per|gst|mrp|rate|price|cost|qty|stock|rs|net|total)$',
);

bool _isUnit(String word) =>
    isSizeWord(word) || isLooseUnit(word) || countUnitOf(word) != null;

String _rest(String line, int from) => line.substring(from);

/// The numbers of one line, each with what the line itself says about it.
List<_Number> _numbersOf(String line) {
  final out = <_Number>[
    for (final m in [
      ..._packSize.allMatches(line),
      ..._fraction.allMatches(line),
    ])
      _Number(m.start, m.start + m[0]!.trimRight().length, 0, _Is.size),
  ];
  final taken = [for (final n in out) (n.at, n.end)];
  var from = 0;
  for (final m in _anyNumber.allMatches(line)) {
    final at = m.start;
    var end = m.end;
    if (at < from || taken.any((t) => at >= t.$1 && at < t.$2)) continue;
    final before = line.substring(from, at);
    final after = _rest(line, end);
    final isMoney = _rupeeAfter.hasMatch(after);

    // "7up", "3in1", "2nd": letters that are no unit.
    final glued = _gluedWord.firstMatch(after)?[1]?.toLowerCase();
    if (glued != null && !_isUnit(glued) && !isMoney) continue;
    // "200 pages", "2 minute", "7 up": a plain word behind it makes it a part of
    // the name, as long as other numbers follow.
    final next = _nextWord.firstMatch(after)?[1]?.toLowerCase();
    final named = _before.where((b) => b.$2.hasMatch(before)).firstOrNull?.$1;
    if (next != null &&
        glued == null &&
        named == null &&
        !_isUnit(next) &&
        !isMoney &&
        !_little.hasMatch(next) &&
        !_before.any((b) => b.$2.hasMatch(' $next ')) &&
        RegExp(r'\d').hasMatch(after)) {
      continue;
    }
    // "A4", "N95-3" keep their figure.
    if (_words(r'\p{L}-$').hasMatch(before) &&
        !RegExp(r'\s-$').hasMatch(before)) {
      continue;
    }
    if (_words(r'\b(?:of|no\.?|number|size)\s*$').hasMatch(before) &&
        !isMoney) {
      continue;
    }

    final number = _Number(at, end, double.parse(m[1]!.replaceAll(',', '')));
    final each = _perWord.firstMatch(after);
    final eachUnit = each == null ? null : countUnitOf(each[1]!);
    final percent = RegExp(r'^\s*%').firstMatch(after);
    if (eachUnit != null && !isSizeWord(each![1]!)) {
      number
        ..role = _Is.price
        ..per = eachUnit.name
        ..end = end + each.end;
    } else if (percent != null) {
      number
        ..role = _Is.gst
        ..end = end + percent.end;
    } else {
      number.role = named;
      final rupees = _rupeeAfter.firstMatch(after);
      final word = _unitWord.firstMatch(after);
      final unit = word?[1]?.toLowerCase() ?? '';
      if (rupees != null) {
        number
          ..role ??= _Is.price
          ..end = end + rupees.end;
      } else if (unit.isNotEmpty &&
          (_isUnit(unit) || unit == '"' || unit == "''") &&
          (named == null || named == _Is.count)) {
        number.end = end + word!.end;
        if (!_isUnit(unit) || isSizeWord(unit)) {
          number.role = _Is.size;
        } else {
          number.unit = countUnitOf(unit);
          number.isWeight = isLooseUnit(unit);
          if (!number.isWeight) number.role = _Is.count;
        }
      } else if (RegExp(r'\(\s*$').hasMatch(before) &&
          RegExp(r'^\s*\)').hasMatch(after)) {
        number.role ??= _Is.count;
      }
    }
    // "45 rs kg", "₹45 per kg": what one of them is.
    if (number.role == _Is.price || number.role == _Is.cost) {
      final per = _perAnyWord.firstMatch(_rest(line, number.end));
      final unit = per == null || isSizeWord(per[1]!)
          ? null
          : countUnitOf(per[1]!);
      if (unit != null) {
        number
          ..per = unit.name
          ..end = number.end + per!.end;
      }
    }
    number.times = RegExp(r'[x×*]\s*$', caseSensitive: false).hasMatch(before);
    end = number.end;
    from = end;
    out.add(number);
  }
  return out..sort((a, b) => a.at - b.at);
}

/// "[25/12, 10:31 am] Ramesh:" and "25/12/26, 10:31 am - Ramesh:"
final RegExp _chat = _words(
  r'^\s*\[?\d{1,2}[/.-]\d{1,2}(?:[/.-]\d{2,4})?,?\s+\d{1,2}:\d{2}(?::\d{2})?'
  r'\s*(?:[ap]\.?m\.?)?\]?\s*(?:-\s*)?[^:]{1,40}:\s*',
);
final RegExp _marks = RegExp(r'[*_~`]+(?=\S)|(?<=\S)[*_~`]+');
final RegExp _bullets = _words(r'^\s*(?:[-•▪●➡✅👉]+\s*)+');
final RegExp _place = RegExp(r'^\d{1,3}\s*[.)\-:]?\s+(?=\S)');
final RegExp _title = _words(
  r'(?:rate|price|stock)\s*list|^date\b|^\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}$|'
  r'\b\d{1,2}\s*(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)',
);

/// "mrp35", "rs.10": the word apart from its number.
final RegExp _namedNumber = _words(
  r'(^|[^\p{L}])(rs|mrp|inr|rate|qty|stock|cost|price)\.?\s*[-:=]?\s*(?=\d)',
);

String _clean(String line) {
  var text = latinDigits(line)
      .replaceAll('\u00a0', ' ')
      .replaceAll(RegExp('[\u200e\u200f\u202a-\u202e]'), '')
      .replaceFirst(_chat, '');
  // *Biscuits* is bold. "10*12" is not.
  text = text.replaceAllMapped(_marks, (m) {
    final sum =
        RegExp(r'\d\s*$').hasMatch(text.substring(0, m.start)) &&
        RegExp(r'^\s*\d').hasMatch(text.substring(m.end));
    return sum ? m[0]! : '';
  });
  return text
      .replaceFirst(_bullets, '')
      .trim()
      .replaceAllMapped(_namedNumber, (m) => '${m[1]}${m[2]} ');
}

/// More than a star or a row of dashes.
final RegExp _says = _words(r'[\p{L}\d]');

/// What [text] says, line by line.
TypedList readTyped(String text) {
  final typed = text.split(RegExp(r'\r?\n'));
  var lines = [
    for (final (i, line) in typed.indexed)
      if (_clean(line) case final clean when _says.hasMatch(clean))
        (i + 1, clean),
  ];
  // 1. 2. 3. in front are places in the list, and no numbers of the goods.
  final run = [
    for (final (_, line) in lines)
      if (_place.firstMatch(line) case final m?)
        int.parse(RegExp(r'\d+').firstMatch(m[0]!)![0]!),
  ];
  var inOrder = 0;
  for (var i = 1; i < run.length; i++) {
    if (run[i] == run[i - 1] + 1) inOrder++;
  }
  if (run.length >= 2 && inOrder >= (run.length - 1) * 0.8) {
    lines = [for (final (i, line) in lines) (i, line.replaceFirst(_place, ''))];
  }

  final read = [
    for (final (number, line) in lines) (number, line, _numbersOf(line)),
  ];
  final out = <TypedLine>[];
  var category = '';
  bool? gstInside;
  for (final (i, (number, line, numbers)) in read.indexed) {
    // A word about all prices is no thing one can buy.
    if (numbers.isEmpty) {
      if (gstWords(line.toLowerCase()) case final inside?) {
        gstInside = inside;
        continue;
      }
    }
    if (_title.hasMatch(line) &&
        !numbers.any((n) => n.role == _Is.price || n.role == _Is.count)) {
      continue;
    }
    if (numbers.every((n) => n.role == _Is.size)) {
      // No number of its own: a shelf, when goods follow, or a thing about
      // which nothing is said.
      final followed = i + 1 < read.length && read[i + 1].$3.isNotEmpty;
      if (numbers.isEmpty && followed && line.length <= 40) {
        category = line.replaceFirst(RegExp(r'[:\-=\s]+$'), '');
      } else {
        out.add(
          TypedLine(
            number: number,
            text: typed[number - 1].trim(),
            name: _bare(line),
            size: _sizeIn(line, numbers),
            category: category,
          ),
        );
      }
      continue;
    }
    out.add(_read(number, typed[number - 1].trim(), line, numbers, category));
  }
  return TypedList(out, gstInside: gstInside);
}

String _sizeIn(String line, List<_Number> numbers) {
  final size = numbers.where((n) => n.role == _Is.size).firstOrNull;
  return size == null
      ? ''
      : line
            .substring(size.at, size.end)
            .trim()
            .replaceAll(RegExp(r'\s+'), ' ');
}

final RegExp _edges = RegExp(r'[\s\-–:=@,.|(/₹]+$|^[\s\-–:=@,.|)/*]+');
final RegExp _lastWord = _words(
  r'\s+(?:mrp|rate|price|cost|rs|qty|stock|gst|total|@|रु|दाम|रेट)\.?$',
);

/// A name without the signs and the words that led to a number.
String _bare(String text) => text
    .replaceAll(_edges, '')
    .replaceFirst(_lastWord, '')
    .replaceFirst(RegExp(r'\s*[₹@]+\s*$'), '')
    .replaceFirst(RegExp(r'[\s\-–:=@,.|(/]+$'), '')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');

TypedLine _read(
  int number,
  String typed,
  String line,
  List<_Number> all,
  String category,
) {
  var numbers = all;
  // A figure at the very start is a part of the name ("555 sewai"), unless it
  // says what it is.
  if (numbers.length > 1 &&
      numbers.first.at == 0 &&
      numbers.first.role == null &&
      numbers.first.unit == null) {
    numbers = numbers.sublist(1);
  }
  // A weight right behind the name is the size of the pack. Behind a price it
  // is how much there is.
  final weights = numbers.where((n) => n.isWeight && n.role == null).toList();
  final priced = numbers
      .where((n) => const {_Is.price, _Is.cost, _Is.mrp}.contains(n.role))
      .firstOrNull;
  for (final weight in weights) {
    final isLast = identical(weight, numbers.last);
    final others = numbers.any(
      (n) => !identical(n, weight) && n.role != _Is.size,
    );
    if (priced != null &&
        weight.at > priced.at &&
        (isLast || priced.per == weight.unit!.name)) {
      weight.role = _Is.count;
    } else if (weights.length > 1 && isLast) {
      weight.role = _Is.count;
    } else {
      weight.role = others ? _Is.size : _Is.count;
    }
  }
  // "Scotch brite 3 pcs pack 60 rs 10 pkt": how many are in it.
  final priceAt = numbers.where((n) => n.role == _Is.price).firstOrNull?.at;
  if (priceAt != null &&
      numbers.any((n) => n.role == _Is.count && n.at > priceAt)) {
    for (final n in numbers) {
      if (n.role == _Is.count && n.at < priceAt) n.role = _Is.name;
    }
  }

  final counts = numbers.where((n) => n.role == _Is.count).toList();
  final loose = numbers.where((n) => n.role == null).toList();
  double? count;
  var unit = '';
  var packUnit = '';
  var inPack = 0;
  // "2 box x 12", "3 peti (24)", "10 box 12 pcs"
  final box = counts.where((n) => n.unit?.holds ?? false).firstOrNull;
  final inside = box == null
      ? null
      : counts.where((n) => n.at > box.at).firstOrNull ??
            loose.where((n) => n.times && n.at > box.at).firstOrNull;
  if (box != null && inside != null) {
    count = box.value * inside.value;
    unit = 'pcs';
    packUnit = box.unit!.name;
    inPack = inside.value.toInt();
    loose.remove(inside);
  } else if (counts.firstOrNull case final first?) {
    count = first.value * (first.unit?.times ?? 1);
    unit = first.unit?.name ?? '';
  }

  double? said(_Is role) =>
      numbers.where((n) => n.role == role).firstOrNull?.value;
  final per = numbers.where((n) => n.per.isNotEmpty).firstOrNull?.per ?? '';

  // The name is what stands before the first number that is not its size.
  final first = numbers
      .where((n) => n.role != _Is.size && n.role != _Is.name)
      .firstOrNull;
  var name = first == null ? line : line.substring(0, first.at);
  if (first != null && !_words(r'\p{L}').hasMatch(name)) {
    // "24 pcs parle g 10rs"
    final next = numbers
        .where((n) => n.at > first.at && n.role != _Is.size)
        .firstOrNull;
    name = line.substring(first.end, next?.at);
  }
  return TypedLine(
    number: number,
    text: typed,
    name: _bare(name),
    size: _sizeIn(line, numbers),
    category: category,
    price: said(_Is.price),
    per: per,
    cost: said(_Is.cost),
    mrp: said(_Is.mrp),
    gst: said(_Is.gst),
    total: said(_Is.total),
    count: count,
    unit: unit.isEmpty ? per : unit,
    packUnit: packUnit,
    inPack: inPack,
    loose: [for (final n in loose) n.value],
  );
}
