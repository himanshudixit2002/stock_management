/// Finding a product from what a shopkeeper types or says.
///
/// Runs on every key press, in a browser too, so a catalogue is read once into
/// an index of its words and a search compares the typed words with those, not
/// with every field of every product.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../models/product_model.dart';
import '../services/shop_scan/spoken_name.dart';
import '../services/shop_scan/spoken_value.dart';
import 'category_tree.dart';
import 'goods_words.dart';

/// Normalized free-text: lowercase, trim, collapse whitespace.
String normalizeProductSearchText(String q) {
  return q.trim().toLowerCase().replaceAll(_spaces, ' ');
}

/// Alphanumeric only for barcode / SKU style matching.
String compactProductToken(String s) {
  return s.toLowerCase().replaceAll(_notPlain, '');
}

final _spaces = RegExp(r'\s+');
final _notPlain = RegExp(r'[^a-z0-9]');

/// Whether [p]'s stored barcode matches a camera/manual [scannedRaw] value.
/// Uses case-insensitive equality and compact (alphanumeric-only) equality
/// so formats like `890-123-456` and `890123456` match.
bool productMatchesBarcodeScan(ProductModel p, String scannedRaw) {
  final stored = p.barcode.trim();
  if (stored.isEmpty) return false;
  final scan = scannedRaw.trim();
  if (scan.isEmpty) return false;
  if (stored.toLowerCase() == scan.toLowerCase()) return true;
  final a = compactProductToken(stored);
  final b = compactProductToken(scan);
  if (a.isEmpty || b.isEmpty) return false;
  return a == b;
}

/// Barcode-aware match (see [productMatchesBarcodeScan]) or product name
/// contains query. Words that are in no name as typed ("meggi", "cheeni") are
/// then searched for; a code never is, so a scan cannot open a lookalike.
List<ProductModel> productsMatchingBarcodeOrName(
  List<ProductModel> products,
  String query,
) {
  final trimmed = query.trim();
  final q = trimmed.toLowerCase();
  if (q.isEmpty) return [];
  final direct = products
      .where(
        (p) =>
            (p.barcode.isNotEmpty && productMatchesBarcodeScan(p, trimmed)) ||
            p.name.toLowerCase().contains(q),
      )
      .toList();
  if (direct.isNotEmpty || _hasCode.hasMatch(trimmed)) return direct;
  return [
    for (final r in searchProductsRanked(products, trimmed))
      if (r.matchHint != _someWords) r.product,
  ];
}

final _hasCode = RegExp(r'\d{4}');

/// Fast POS oriented candidate resolver: [searchProductsRanked] without the
/// hints. An exact barcode is first.
List<ProductModel> rankedProductsByBarcodeOrName(
  List<ProductModel> products,
  String query, {
  int limit = 50,
}) {
  if (query.trim().isEmpty) return const [];
  return [
    for (final r in searchProductsRanked(products, query, limit: limit))
      r.product,
  ];
}

class ProductSearchFilters {
  const ProductSearchFilters({
    this.stock,
    this.categorySubstr,
    this.companySubstr,
    this.locationSubstr,
    this.vendorSubstr,
  });

  /// `out` | `low` | `in`
  final String? stock;
  final String? categorySubstr;
  final String? companySubstr;
  final String? locationSubstr;
  final String? vendorSubstr;
}

class ParsedProductQuery {
  const ParsedProductQuery({
    required this.filters,
    required this.freeTextTokens,
  });

  final ProductSearchFilters filters;
  final List<String> freeTextTokens;
}

final RegExp _structuredTokenRe = RegExp(
  r'\b(stock|cat|category|company|loc|location|vendor):(\S+)',
  caseSensitive: false,
);

/// Pulls `key:value` pairs from [query]; remaining text becomes [freeTextTokens].
ParsedProductQuery parseProductSearchQuery(String query) {
  var rest = query.trim();
  String? stock;
  String? categorySubstr;
  String? companySubstr;
  String? locationSubstr;
  String? vendorSubstr;

  for (final m in _structuredTokenRe.allMatches(rest)) {
    final key = m.group(1)!.toLowerCase();
    final rawVal = m.group(2)!;
    final val = normalizeProductSearchText(rawVal);
    if (val.isEmpty) continue;

    switch (key) {
      case 'stock':
        final v = val.replaceAll('-', '');
        if (v == 'out' || v == 'oos') {
          stock = 'out';
        } else if (v == 'low' || v == 'lowstock') {
          stock = 'low';
        } else if (v == 'in' || v == 'instock') {
          stock = 'in';
        }
        break;
      case 'cat':
      case 'category':
        categorySubstr = val;
        break;
      case 'company':
        companySubstr = val;
        break;
      case 'loc':
      case 'location':
        locationSubstr = val;
        break;
      case 'vendor':
        vendorSubstr = val;
        break;
    }
  }

  rest = rest.replaceAll(_structuredTokenRe, ' ');
  final normalized = normalizeProductSearchText(rest);
  final freeTextTokens = normalized.isEmpty
      ? <String>[]
      : normalized.split(' ').where((t) => t.isNotEmpty).toList();

  return ParsedProductQuery(
    filters: ProductSearchFilters(
      stock: stock,
      categorySubstr: categorySubstr,
      companySubstr: companySubstr,
      locationSubstr: locationSubstr,
      vendorSubstr: vendorSubstr,
    ),
    freeTextTokens: freeTextTokens,
  );
}

bool productPassesSearchFilters(ProductModel p, ProductSearchFilters f) {
  if (f.stock != null) {
    switch (f.stock) {
      case 'out':
        if (!p.isOutOfStock) return false;
        break;
      case 'low':
        if (!p.isLowStock) return false;
        break;
      case 'in':
        if (!p.isInStock) return false;
        break;
    }
  }
  if (f.categorySubstr != null && f.categorySubstr!.isNotEmpty) {
    if (!p.categoryWords.toLowerCase().contains(f.categorySubstr!)) {
      return false;
    }
  }
  if (f.companySubstr != null && f.companySubstr!.isNotEmpty) {
    if (!p.company.toLowerCase().contains(f.companySubstr!)) {
      return false;
    }
  }
  if (f.locationSubstr != null && f.locationSubstr!.isNotEmpty) {
    final loc = f.locationSubstr!;
    final any = p.locationQuantities.keys.any(
      (k) => k.toLowerCase().contains(loc),
    );
    if (!any) return false;
  }
  if (f.vendorSubstr != null && f.vendorSubstr!.isNotEmpty) {
    final v = f.vendorSubstr!;
    final pref = p.preferredVendorName.toLowerCase().contains(v);
    final last = p.lastVendorName.toLowerCase().contains(v);
    if (!pref && !last) return false;
  }
  return true;
}

class RankedProductSearchItem {
  const RankedProductSearchItem({required this.product, this.matchHint});

  final ProductModel product;
  final String? matchHint;
}

/// The hint on a list that holds only some of the words typed.
const String _someWords = 'Some words';

// ---------------------------------------------------------------- reading text

const Map<String, String> _units = {
  'kg': 'kg', 'kgs': 'kg', 'kilo': 'kg', 'g': 'g', 'gm': 'g', 'gms': 'g', //
  'gram': 'g', 'grams': 'g', 'l': 'l', 'lt': 'l', 'ltr': 'l', 'litre': 'l',
  'liter': 'l', 'litres': 'l', 'ml': 'ml', 'mm': 'mm', 'cm': 'cm', 'm': 'm',
  'mtr': 'm', 'meter': 'm', 'metre': 'm', 'inch': 'inch', 'inches': 'inch',
  'w': 'w', 'watt': 'w', 'watts': 'w', 'v': 'v', 'volt': 'v', 'a': 'a',
  'amp': 'a', 'mah': 'mah', 'mg': 'mg', 'gb': 'gb', 'mb': 'mb', 'oz': 'oz',
};

final _sized = RegExp(
  '(\\d+(?:\\.\\d+)?)\\s*(${(_units.keys.toList()..sort((a, b) => b.length - a.length)).join('|')})'
  r'(?![a-z0-9])',
);
final _part = RegExp(
  r'\b(half|aadha|adha|aadhi|paav|pav|pao|1/2)\s*(kg|kilo|litre|liter|ltr|l)\b',
);
final _quote = RegExp("['’]");
final _thousands = RegExp(r'(\d),(?=\d{3})');
final _words = RegExp(r'[a-z]+[0-9][a-z0-9]*|[0-9]+(?:\.[0-9]+)?[a-z]*|[a-z]+');

/// Hindi letters with a dot under them, said as "r": "साड़ी" is "saree".
final _flap = RegExp('\u095C|\u0921\u093C');

/// [text] as words that compare: one script, one case, and a size written one
/// way, so that "1 Kg", "1kg" and "1000 gm" are the same word.
List<String> _plainWords(String text) {
  var t = text;
  // Most of a catalogue is plain English and needs none of this.
  if (_beyondEnglish.hasMatch(t)) {
    t = latinDigits(inEnglishLetters(t.replaceAll(_flap, '\u0930')));
  }
  t = t.toLowerCase().replaceAll(_quote, '');
  if (t.contains('½')) t = t.replaceAll('½', ' half ');
  if (t.contains('half') ||
      t.contains('adh') ||
      t.contains('pa') ||
      t.contains('1/2')) {
    t = t.replaceAllMapped(_part, (m) {
      final half = !m[1]!.startsWith('p');
      return '${half ? 500 : 250}${m[2]!.startsWith('k') ? 'g' : 'ml'}';
    });
  }
  if (_digit.hasMatch(t)) {
    t = t.replaceAllMapped(_thousands, (m) => m[1]!).replaceAllMapped(_sized, (
      m,
    ) {
      var amount = m[1]!;
      var unit = _units[m[2]!]!;
      if ((unit == 'g' || unit == 'ml') && double.parse(amount) >= 1000) {
        amount = '${double.parse(amount) / 1000}'.replaceAll(_noPoint, '');
        unit = unit == 'g' ? 'kg' : 'l';
      }
      return '$amount$unit';
    });
  }
  // A name in Tamil or Bengali letters is found as it is written.
  final words = _beyondEnglish.hasMatch(t) ? _anyWords : _words;
  return [for (final m in words.allMatches(t)) m[0]!];
}

final _anyWords = RegExp(
  r'\p{L}[\p{L}\p{M}]*[0-9][\p{L}\p{M}0-9]*|[0-9]+(?:\.[0-9]+)?[\p{L}\p{M}]*|'
  r'\p{L}[\p{L}\p{M}]*',
  unicode: true,
);

final _beyondEnglish = RegExp(r'[^\x00-\x7F]');
final _noPoint = RegExp(r'\.0$');

/// A spelling with long and doubled letters folded, for [goodsWords].
String _loose(String word) {
  final w = word
      .replaceAll('ee', 'i')
      .replaceAll('oo', 'u')
      .replaceAll('w', 'v');
  return w.replaceAllMapped(_doubled, (m) => m[1]!);
}

final _doubled = RegExp(r'([a-z])\1+');

final Map<String, List<String>> _goods = {
  for (final MapEntry(:key, :value) in goodsWords.entries)
    _loose(key): [for (final v in value) ...v.split(' ')],
};

/// Words that are spelled right as they are. One typed in full is not another
/// of them misheard: "Frooti" is not the "Fruit" in a jam.
final Set<String> _spelledRight = {
  for (final brand in knownBrands) brand.toLowerCase(),
};

/// The consonants of a word, to pick which words are worth asking
/// [soundsAlike] about.
String _bones(String word) {
  final out = StringBuffer();
  var last = '';
  for (var i = 0; i < word.length; i++) {
    var c = word[i];
    final next = i + 1 < word.length ? word[i + 1] : '';
    if (c == 'p' && next == 'h') {
      c = 'f';
    } else if (c == 'w') {
      c = 'v';
    } else if (c == 'z') {
      c = 'j';
    } else if (c == 'q') {
      c = 'k';
    } else if (c == 'c' && next != 'h') {
      c = next == 'e' || next == 'i' || next == 'y' ? 's' : 'k';
    }
    if ('aeiouy'.contains(c)) {
      if (i > 0) continue;
      c = 'a';
    } else if (c == 'h' && i > 0) {
      continue;
    }
    if (c != last) out.write(c);
    last = c;
  }
  return out.toString();
}

/// Which letters a word has, one bit each, to leave out at a glance the words
/// that cannot match.
int _letters(String word) {
  var bits = 0;
  for (var i = 0; i < word.length; i++) {
    final c = word.codeUnitAt(i) - 0x61;
    if (c >= 0 && c < 26) bits |= 1 << c;
  }
  return bits;
}

/// Room for [_slipped] to work in, so that a search allocates none.
const int _rowLength = 64;
final List<Uint8List> _rows = List.generate(3, (_) => Uint8List(_rowLength));

/// Whether [a] is [b] with at most [most] letters missed, added, changed or
/// swapped with a neighbour.
bool _slipped(String a, String b, int most) {
  if ((a.length - b.length).abs() > most) return false;
  if (b.length >= _rowLength) return false;
  var before = _rows[0], row = _rows[1], next = _rows[2];
  for (var j = 0; j <= b.length; j++) {
    row[j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    next[0] = i;
    var least = i;
    for (var j = 1; j <= b.length; j++) {
      final same = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1);
      var d = math.min(row[j] + 1, next[j - 1] + 1);
      d = math.min(d, row[j - 1] + (same ? 0 : 1));
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
        d = math.min(d, before[j - 2] + 1);
      }
      next[j] = d;
      least = math.min(least, d);
    }
    if (least > most) return false;
    final spare = before;
    before = row;
    row = next;
    next = spare;
  }
  return row[b.length] <= most;
}

// ------------------------------------------------------------------- the index

/// What one product is searched by. Kept with the product, so a catalogue that
/// changes by one product is not read again from the start.
class _Doc {
  _Doc(ProductModel p)
    : name = _plainWords(p.name),
      byName = p.name.toLowerCase(),
      barcode = compactProductToken(p.barcode),
      fields = [
        ('Company', _shared(p.company)),
        ('Category', _shared(p.categoryWords)),
        ('Size or type', _shared(p.size)),
        (
          'Supplier',
          _shared(
            [
              p.preferredVendorName,
              p.lastVendorName,
              ...p.vendorPrices.keys,
            ].join(' '),
          ),
        ),
        ('Place', _shared(p.locationQuantities.keys.join(' '))),
        ('Description', _shared(p.description)),
      ] {
    var at = 0;
    for (final word in name) {
      starts.add(at);
      at += word.length;
    }
    compact = name.join();
    spaced = name.join(' ');
  }

  final List<String> name;
  final String byName;
  final String barcode;
  final List<(String, List<String>)> fields;
  final List<int> starts = [];
  late final String compact;
  late final String spaced;

  /// Whether [typed] is the name from the start of one of its words, spaces
  /// aside: "parleg", "goodday".
  bool joins(String typed) {
    for (final start in starts) {
      if (compact.startsWith(typed, start)) return true;
    }
    return false;
  }
}

Expando<_Doc> _docs = Expando();

/// The shelves the [_docs] were read with. A product on a small shelf is found by
/// the name of the big one, so other shelves mean reading again.
CategoryTree _docsOn = CategoryTree.now;

/// Brands, categories and suppliers repeat across a catalogue: read once.
final Map<String, List<String>> _read = {};

List<String> _shared(String text) {
  if (text.trim().isEmpty) return const [];
  if (_read.length > 4000) _read.clear();
  return _read[text] ??= _plainWords(text).take(80).toList();
}

/// Every different word of one catalogue, and which of them each product has.
class _Index {
  _Index(List<ProductModel> catalog) : products = List.of(catalog) {
    final ids = <String, int>{};
    Int32List number(List<String> list) {
      final out = Int32List(list.length);
      for (var i = 0; i < list.length; i++) {
        out[i] = ids.putIfAbsent(list[i], () {
          words.add(list[i]);
          return words.length - 1;
        });
      }
      return out;
    }

    for (final p in products) {
      final doc = _docs[p] ??= _Doc(p);
      docs.add(doc);
      names.add(number(doc.name));
      fields.add([for (final (_, list) in doc.fields) number(list)]);
    }
    for (final word in words) {
      final plain = !_digit.hasMatch(word);
      lettersOnly.add(plain);
      bones.add(plain ? _bones(word) : '');
      letters.add(_letters(word));
    }
    final byName = List.generate(docs.length, (i) => i)
      ..sort((a, b) {
        final c = docs[a].byName.length - docs[b].byName.length;
        return c != 0 ? c : docs[a].byName.compareTo(docs[b].byName);
      });
    for (var place = 0; place < byName.length; place++) {
      places[byName[place]] = place;
    }
  }

  final List<ProductModel> products;
  final List<_Doc> docs = [];
  final List<Int32List> names = [];
  final List<List<Int32List>> fields = [];
  final List<String> words = [];
  final List<bool> lettersOnly = [];
  final List<String> bones = [];
  final List<int> letters = [];

  /// Where each product comes among equals: shorter names first, then A to Z.
  late final Int32List places = Int32List(products.length);

  bool holds(List<ProductModel> catalog) {
    if (catalog.length != products.length) return false;
    for (var i = 0; i < products.length; i++) {
      if (!identical(catalog[i], products[i])) return false;
    }
    return true;
  }

  /// The last few catalogues searched: the counter and the list hold their own.
  static final List<_Index> _kept = [];

  static _Index of(List<ProductModel> catalog) {
    if (!identical(_docsOn, CategoryTree.now)) {
      _docsOn = CategoryTree.now;
      _docs = Expando();
      _kept.clear();
    }
    for (final index in _kept) {
      if (index.holds(catalog)) return index;
    }
    final index = _Index(catalog);
    if (_kept.length >= 3) _kept.removeAt(0);
    _kept.add(index);
    return index;
  }
}

final _digit = RegExp(r'[0-9]');
final _packCode = RegExp(r'^\d{8,}$');

// ------------------------------------------------------------------- the query

// How a typed word matched, best first. A cost is the kind times [_step], plus
// a little for being less sure.
const int _whole = 0, _start = 1, _inside = 2, _joined = 3;
const int _sound = 4, _slip = 5, _step = 16;

/// One typed word, and everything else it may be called.
class _Word {
  _Word(this.typed, {this.last = false, this.also = const []});

  final String typed;

  /// The last word is still being typed.
  final bool last;

  /// Other names for it: a Hindi word's English one, a brand's spelling.
  final List<String> also;

  /// [typed] as a number, when it is one.
  late final double? figure = double.tryParse(typed);

  /// A Hindi word for goods is complete as it stands: "haldi" is not the
  /// start of "Haldiram".
  late final bool goods = _goods.containsKey(_loose(typed));

  /// The cost against every word of [index], 0 where there is none. Worked out
  /// once a search, however many products share a word.
  Uint8List costs(_Index index) {
    final out = Uint8List(index.words.length);
    final number = _digit.hasMatch(typed);
    final bones = number ? '' : _bones(typed);
    final most = typed.length >= 8 ? 2 : 1;
    final right = _spelledRight.contains(typed);
    final has = _letters(typed);
    final other = {...also, for (final a in also) '${a}s'};
    for (var i = 0; i < out.length; i++) {
      final word = index.words[i];
      // Letters typed that the word does not have.
      var lacks = has & ~index.letters[i];
      final all = lacks == 0;
      int? cost;
      if (all && word == typed) {
        cost = _whole * _step;
      } else if (all && word.startsWith(typed)) {
        cost = _start * _step + (last && !goods ? 0 : 3);
      } else if (other.contains(word)) {
        cost = _whole * _step + 4;
      } else if (number) {
        // A number that is nearly the same is something else.
      } else if (all && typed.length >= 3 && word.contains(typed)) {
        cost = _inside * _step;
      } else if (typed.length >= 3 &&
          index.lettersOnly[i] &&
          !(right && _spelledRight.contains(word))) {
        if (index.bones[i] == bones &&
            // Three letters sound like too much else.
            soundsAlike(typed, word) >= (typed.length == 3 ? 0.99 : 0.85)) {
          cost = _sound * _step;
        } else if (typed.length >= 4 &&
            word.length >= 4 &&
            (typed.length > 5 || word[0] == typed[0])) {
          // Each slip brings in at most one letter the word lacks.
          for (var n = 0; n < most; n++) {
            lacks &= lacks - 1;
          }
          if (lacks == 0 && _slipped(typed, word, most)) cost = _slip * _step;
        }
      }
      if (cost != null) out[i] = cost + 1;
    }
    return out;
  }
}

/// The free text of a query, read once.
class _Query {
  _Query(List<String> tokens) {
    final raw = tokens.join(' ');
    code = compactProductToken(raw);
    final hindi = <String, String>{};
    for (final token in tokens) {
      if (!_hindiLetter.hasMatch(token)) continue;
      // The brand's own spelling, where it sounds like one: "मैगी" is Maggi.
      final said = _plainWords(token);
      final spelled = _plainWords(nameFrom(token));
      if (said.length == 1 && spelled.length == 1) {
        hindi[said.single] = spelled.single;
      }
    }
    final typed = _plainWords(raw);
    text = typed.join(' ');
    compact = typed.join();
    for (var i = 0; i < typed.length; i++) {
      var word = typed[i];
      var also = _goods[_loose(word)];
      if (i + 1 < typed.length) {
        // "chai patti" is one thing.
        final both = _goods[_loose('$word ${typed[i + 1]}')];
        if (both != null) {
          word = '$word${typed[++i]}';
          also = both;
        }
      }
      words.add(
        _Word(
          word,
          last: i == typed.length - 1,
          also: [
            ...?also,
            ?hindi[word],
            // "पारले जी" is Parle-G.
            if (i > 0 && typed[i - 1] == 'parle' && word == 'ji') 'g',
          ],
        ),
      );
    }
    // A code off a pack, typed or scanned, with or without its spaces.
    pack = _packCode.hasMatch(code) && !_hindiLetter.hasMatch(raw);
  }

  static final _hindiLetter = RegExp('[\u0900-\u097F]');

  /// The query with only its letters and digits, to compare with barcodes.
  late final String code;
  late final String text;
  late final String compact;
  late final bool pack;
  final List<_Word> words = [];
}

// ------------------------------------------------------------------- ranking

// Where a product stands, best first.
const int _isCode = 0, _isName = 1, _beginsName = 2, _inOrder = 3;
const int _inName = 4, _isJoined = 5, _soundsSame = 6, _oneSlip = 7;
const int _inField = 8;

class _Hit {
  _Hit(this.product, this.tier, this.cost, this.hint);

  final ProductModel product;
  final int tier;
  final int cost;
  final String hint;

  /// Tier, cost, in stock before finished, then [_Index.places], as one number.
  late final int rank;
}

/// Where product [i] stands for [query], and how many of its words are missing.
(_Hit?, int) _judge(
  _Index index,
  int i,
  ProductModel p,
  _Query query,
  List<Uint8List> costs,
) {
  final doc = index.docs[i];
  if (doc.barcode.isNotEmpty && doc.barcode == query.code) {
    return (_Hit(p, _isCode, 0, 'Barcode'), 0);
  }
  // Part of a code: all of it for a pack's, only if nothing better otherwise.
  final inCode =
      query.code.length >= 3 &&
      _digit.hasMatch(query.code) &&
      doc.barcode.contains(query.code);
  if (query.pack && inCode) {
    return (_Hit(p, _beginsName, 0, 'Barcode'), 0);
  }

  final name = index.names[i];
  var tier = _inName, sum = 0, missed = 0, from = 0, fieldAt = 0;
  var ordered = true, nameOnly = true;
  var hint = 'Name';
  for (var w = 0; w < query.words.length; w++) {
    final word = query.words[w];
    final table = costs[w];
    var best = 255, at = -1;
    for (var j = 0; j < name.length; j++) {
      final c = table[name[j]];
      if (c != 0 && c - 1 < best) best = c - 1;
      // In the order typed: the first such word after the one before.
      if (at < 0 && j >= from && c != 0 && (c - 1) ~/ _step <= _start) at = j;
    }
    if (at < 0) {
      ordered = false;
    } else {
      from = at + 1;
    }
    if (best >= _joined * _step &&
        word.typed.length >= 4 &&
        !query.pack &&
        doc.joins(word.typed)) {
      best = _joined * _step;
    }
    if (best < 255) {
      // A code is only ever itself.
      if (query.pack && best > 0) return (null, query.words.length);
      final kind = best ~/ _step;
      final stands = switch (kind) {
        _joined => _isJoined,
        _sound => _soundsSame,
        _slip => _oneSlip,
        _ => _inName,
      };
      tier = math.max(tier, stands);
      sum += best;
      continue;
    }

    // Not in the name: brand, category, size, supplier, place, description.
    var found = -1;
    if (!query.pack) {
      final fields = index.fields[i];
      for (var f = 0; f < fields.length && found < 0; f++) {
        for (final id in fields[f]) {
          final c = table[id];
          if (c != 0 && (c - 1) ~/ _step <= _start) {
            found = f;
            sum += c - 1;
            break;
          }
        }
      }
      if (found < 0 && _isFigure(p, word.figure)) found = doc.fields.length;
    }
    if (found < 0) {
      missed++;
      continue;
    }
    nameOnly = false;
    if (_inField + found > fieldAt) {
      fieldAt = _inField + found;
      hint = found < doc.fields.length
          ? doc.fields[found].$1
          : (word.figure == p.quantity ? 'Stock' : 'Price');
    }
  }

  if (nameOnly && missed == 0) {
    if (ordered && tier == _inName) tier = _inOrder;
    // The words run together, or a gap typed where the name has none.
    if (tier > _isJoined && !query.pack && doc.joins(query.compact)) {
      tier = _isJoined;
    }
    if (doc.spaced == query.text || doc.compact == query.compact) {
      tier = _isName;
      sum = 0;
    } else if (tier == _inOrder &&
        doc.spaced.startsWith(query.text) &&
        !(query.words.last.goods && sum > 0)) {
      tier = _beginsName;
    }
    // Among guesses, the one whose name begins with what was meant.
    if (tier >= _soundsSame && (name.isEmpty || costs.first[name[0]] == 0)) {
      sum++;
    }
  }
  // Nothing by its words, but the whole of it is here run together.
  if (missed > 0 &&
      !query.pack &&
      query.compact.length >= 4 &&
      doc.joins(query.compact)) {
    return (_Hit(p, _isJoined, 0, 'Name'), 0);
  }
  if (missed == 0) {
    return (_Hit(p, math.max(tier, fieldAt), sum, hint), 0);
  }
  if (inCode) return (_Hit(p, _inField, 0, 'Barcode'), 0);
  // Worth showing as a partial answer only on the strength of its name.
  return nameOnly ? (_Hit(p, tier, sum, _someWords), missed) : (null, 2);
}

/// Whether a typed number is this product's price or count. Never its cost: a
/// helper who may not see that could find it by trying numbers.
bool _isFigure(ProductModel p, double? n) {
  return n != null && n > 0 && (n == p.sellingPrice || n == p.quantity);
}

/// Applies [parsed] to [catalog], ranks by relevance, returns top [limit] items.
///
/// Every word typed must match something. When no product has them all, those
/// missing just one are listed, and say so in their hint.
List<RankedProductSearchItem> searchProductsRanked(
  List<ProductModel> catalog,
  String query, {
  int limit = 50,
  ParsedProductQuery? parsed,
}) {
  final pq = parsed ?? parseProductSearchQuery(query);
  final asked = _Query(pq.freeTextTokens);

  if (asked.words.isEmpty && asked.code.isEmpty) {
    // Signs alone ("--") are a search for nothing, not for everything.
    if (pq.freeTextTokens.isNotEmpty) return const [];
    final filtered =
        catalog.where((p) => productPassesSearchFilters(p, pq.filters)).toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return [
      for (final p in filtered.take(limit)) RankedProductSearchItem(product: p),
    ];
  }

  final index = _Index.of(catalog);
  final costs = [for (final w in asked.words) w.costs(index)];
  final all = <_Hit>[], most = <_Hit>[];
  for (var i = 0; i < index.products.length; i++) {
    final p = index.products[i];
    if (!productPassesSearchFilters(p, pq.filters)) continue;
    final (hit, missed) = _judge(index, i, p, asked, costs);
    if (hit == null) continue;
    hit.rank =
        ((hit.tier * 4096 + hit.cost) * 2 + (p.isOutOfStock ? 1 : 0)) *
            1000000 +
        index.places[i];
    if (missed == 0) {
      all.add(hit);
    } else if (missed == 1 && asked.words.length > 1) {
      most.add(hit);
    }
  }
  final hits = (all.isEmpty ? most : all)
    ..sort((a, b) => a.rank.compareTo(b.rank));
  return [
    for (final h in hits.take(limit))
      RankedProductSearchItem(product: h.product, matchHint: h.hint),
  ];
}
