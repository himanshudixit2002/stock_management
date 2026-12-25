/// One product from many sightings.
///
/// A walk past a shelf shows the same packet in four photos and names it once.
/// This makes that one entry with everything known about it, and is careful in
/// the other direction too: a 500 g and a 1 kg packet are two products, and so
/// are two packs with different MRPs whose sizes could not be read.
library;

import 'dart:math' as math;

import '../../models/product_model.dart';
import '../../models/shop_scan_item.dart';
import '../../utils/product_search.dart';
import 'spoken_value.dart';

/// "100 g", "0.1 kg" and "100gm" as the same thing.
class PackSize {
  const PackSize(this.amount, this.kind);

  /// In grams, millilitres or pieces.
  final double amount;
  final String kind;

  static final RegExp _pattern = RegExp(
    r'(\d+(?:\.\d+)?)\s*(kilograms?|kgs?|kilo|grams?|gms?|gm|g|'
    r'litres?|liters?|ltrs?|lt|l|millilitres?|ml|pieces?|pcs?|nos?|n|u|'
    r'tablets?|tabs?)\b',
    caseSensitive: false,
  );

  /// The first size written anywhere in [text], or null.
  static PackSize? find(String text) {
    final match = _pattern.firstMatch(text);
    if (match == null) return null;
    final amount = double.parse(match[1]!);
    final unit = match[2]!.toLowerCase();
    if (amount <= 0) return null;
    if (unit.startsWith('k')) return PackSize(amount * 1000, 'g');
    if (unit.startsWith('g')) return PackSize(amount, 'g');
    if (unit.startsWith('ml') || unit.startsWith('milli')) {
      return PackSize(amount, 'ml');
    }
    if (unit.startsWith('l')) return PackSize(amount * 1000, 'ml');
    return PackSize(amount, 'pcs');
  }

  static String strip(String text) =>
      text.replaceAll(_pattern, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  bool matches(PackSize other) =>
      kind == other.kind &&
      (amount - other.amount).abs() <= 0.01 * math.max(amount, other.amount);
}

/// Words that say what a thing is, not which one it is. "Lux Soap" and "Lux"
/// are the same product; "Lux Velvet" is not. Makers too: "Parachute" and
/// "Marico Parachute" are one bottle.
const Set<String> _generic = {
  'biscuit', 'biscuits', 'soap', 'noodles', 'noodle', 'powder', 'pack', //
  'packet', 'pouch', 'bottle', 'new', 'original', 'the', 'and', 'with', 'of',
  'brand', 'cream', 'drink', 'cold', 'chips', 'snack', 'snacks', 'namkeen',
  'shampoo', 'toothpaste', 'detergent', 'oil', 'loose', 'fresh', 'pure',
  'premium', 'minute', 'instant', 'gluco', 'glucose', 'bar', 'box', 'jar',
  'cookie', 'cookies', 'health', 'pasteurised', 'pasteurized', 'refined',
  'iodised', 'iodized', 'chocolate', 'liquid', 'india', 'indias',
  'hul', 'unilever', 'hindustan', 'nestle', 'itc', 'marico', 'pidilite',
  'pepsico', 'mondelez', 'reckitt', 'ltd', 'limited', 'foods',
};
const double _genericWeight = 0.25;

/// What kind of thing it is, where one brand makes several. A bar is not the
/// powder, whatever else the two names share.
const Set<String> _forms = {
  'soap', 'bar', 'powder', 'liquid', 'gel', 'shampoo', 'conditioner', //
  'lotion', 'cream', 'oil', 'spray', 'handwash', 'toothpaste', 'toothbrush',
  'biscuit', 'biscuits', 'noodles', 'cake', 'chips', 'refill', 'cleaner',
};

/// The same thing in Hindi and in English: "Tata Namak" is "Tata Salt".
const Map<String, String> _inEnglish = {
  'namak': 'salt', 'cheeni': 'sugar', 'chini': 'sugar', 'chawal': 'rice', //
  'doodh': 'milk', 'dudh': 'milk', 'tel': 'oil', 'sabun': 'soap',
  'chai': 'tea', 'chay': 'tea', 'aata': 'atta', 'daal': 'dal',
  'haldi': 'turmeric', 'mirchi': 'chilli', 'mirch': 'chilli',
  'chili': 'chilli', 'dhaniya': 'coriander', 'dhania': 'coriander',
  'jeera': 'cumin', 'jira': 'cumin', 'makkhan': 'butter', 'dahi': 'curd',
  'anda': 'egg', 'eggs': 'egg', 'shahad': 'honey', 'biskut': 'biscuit',
  'bhujiya': 'bhujia', 'machis': 'matchbox', 'maachis': 'matchbox',
  'arhar': 'toor', 'tuvar': 'toor', 'tur': 'toor',
  // One and many of the same thing.
  'biscuits': 'biscuit', 'soaps': 'soap', 'noodle': 'noodles',
  'cakes': 'cake', 'creams': 'cream', 'oils': 'oil', 'cookies': 'cookie',
};

/// What a product is called, ready to be compared.
class NameKey {
  NameKey(String name, {String brand = ''})
    : words = _split('$brand ${PackSize.strip(name)}');

  final Set<String> words;

  static Set<String> _split(String text) {
    final parts = text
        .toLowerCase()
        // "Lay's", "Haldiram's"
        .replaceAll(RegExp("['’]"), '')
        .replaceAll(RegExp(r'\b2[ -]minutes?\b'), ' ')
        .split(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true))
        .where((w) => w.isNotEmpty)
        .map((w) => _inEnglish[w] ?? w);
    final out = <String>[];
    for (final part in parts) {
      // "Parle-G", "Parle G" and "ParleG" are one name.
      if (part.length == 1 && out.isNotEmpty && !_isFigure(part)) {
        out[out.length - 1] += part;
      } else {
        out.add(part);
      }
    }
    // "Parle Parle-G": the brand said twice adds nothing.
    final words = out.toSet();
    return {
      for (final w in words)
        if (!words.any(
          (other) =>
              other != w && other.length == w.length + 1 && other.startsWith(w),
        ))
          w,
    };
  }

  static bool _isFigure(String s) => int.tryParse(s) != null;

  static double _weight(String word) =>
      _generic.contains(word) ? _genericWeight : 1;

  Iterable<String> get _telling => words.where((w) => !_generic.contains(w));

  static bool _alike(String a, String b) {
    if (a == b) return true;
    // A dropped letter is a misspelling ("Exel"). A changed one in a short
    // word is usually another word ("coke", "cake").
    final shorter = math.min(a.length, b.length);
    // One bar and many bars. "XS" is not many of "X".
    if (shorter >= 3 && (a == '${b}s' || b == '${a}s')) return true;
    if (shorter < (a.length == b.length ? 6 : 4)) return false;
    return _editsWithinOne(a, b);
  }

  /// How much of the two names is shared, 0 to 1. Generic words count little.
  double likeness(NameKey other) {
    if (words.isEmpty || other.words.isEmpty) return 0;
    var shared = 0.0, all = 0.0;
    final left = other.words.toSet();
    for (final word in words) {
      final match = left.where((w) => _alike(word, w)).firstOrNull;
      all += _weight(word);
      if (match != null) {
        shared += _weight(word);
        left.remove(match);
      }
    }
    for (final word in left) {
      all += _weight(word);
    }
    return shared / all;
  }

  /// Both say what kind of thing they are, and it is not the same kind.
  bool isAnotherKind(NameKey other) {
    final (a, b) = (
      words.intersection(_forms),
      other.words.intersection(_forms),
    );
    return a.isNotEmpty && b.isNotEmpty && a.intersection(b).isEmpty;
  }

  /// Every telling word of this name is also in [other]: "Maggi" said aloud
  /// about "Maggi Masala Noodles".
  bool within(NameKey other) =>
      _telling.isNotEmpty &&
      _telling.every((w) => other.words.any((o) => _alike(w, o)));
}

/// Whether [a] and [b] differ by at most one letter.
bool _editsWithinOne(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  final (short, long) = a.length <= b.length ? (a, b) : (b, a);
  var i = 0;
  while (i < short.length && short[i] == long[i]) {
    i++;
  }
  return short.length == long.length
      ? short.substring(math.min(i + 1, short.length)) ==
            long.substring(math.min(i + 1, long.length))
      : short.substring(i) == long.substring(i + 1);
}

PackSize? _sizeOf(ShopScanItem item) =>
    PackSize.find(item.size) ?? PackSize.find(item.name);

/// Worked out once for each sighting: a long video compares them many times.
final Expando<({NameKey whole, NameKey name})> _keys = Expando();
({NameKey whole, NameKey name}) _keyOf(ShopScanItem item) =>
    _keys[item] ??= _namesOf(item.name, item.brand);
({NameKey whole, NameKey name}) _namesOf(String name, String brand) =>
    (whole: NameKey(name, brand: brand), name: NameKey(name));

const double _sameName = 0.72;

/// Whether two names are of one product. [backed] when the size or the price
/// says so too.
bool _sameNames(
  ({NameKey whole, NameKey name}) a,
  ({NameKey whole, NameKey name}) b, {
  required bool backed,
  required bool clear,
}) {
  if (a.whole.isAnotherKind(b.whole)) return false;
  var likeness = a.whole.likeness(b.whole);
  // "Thums Up" by Thums Up and by Coca-Cola: when the brand is the name, the
  // other brand is only its maker.
  if (likeness < 1 && (_isItsBrand(a) || _isItsBrand(b))) {
    likeness = math.max(likeness, a.name.likeness(b.name));
  }
  final (short, long) = a.whole.words.length <= b.whole.words.length
      ? (a.whole, b.whole)
      : (b.whole, a.whole);
  // "Dairy Milk" and "Dairy Milk Silk": the word more may be the whole
  // difference, or only a word that was hidden in one of the photos.
  if (short.within(long) && long._telling.length > short._telling.length) {
    return backed && (likeness >= _sameName || !clear && likeness >= 0.5);
  }
  return likeness >= _sameName;
}

/// A name with its maker, taken apart once to be compared with many.
class GoodsName {
  GoodsName(String name, String brand) : _key = _namesOf(name, brand);

  final ({NameKey whole, NameKey name}) _key;

  Set<String> get words => _key.whole.words;

  /// How alike the two are, 0 to 1, or null when they are of two things.
  /// [backed] when the size or the price says so too.
  double? likeness(GoodsName other, {required bool backed}) =>
      _sameNames(_key, other._key, backed: backed, clear: true)
      ? _key.whole.likeness(other._key.whole)
      : null;
}

bool _isItsBrand(({NameKey whole, NameKey name}) key) =>
    key.whole.words.length == key.name.words.length;

/// [item] with what the model heard checked against the owner's own words.
///
/// The model listens and this reads what it wrote down, so a number both agree
/// on can be relied on. Where they differ, both are offered: the model may
/// have taken the size of the pack, or two boxes of 24, for the count.
ShopScanItem checkedAgainstWords(ShopScanItem item) {
  if (item.said.isEmpty) return item;
  final own = readSpoken(item.said);
  final heardPrice = item.price?.source == ScanSource.said ? item.price : null;

  var checked = item;
  final prices = {?heardPrice?.value, ...own.prices, ?own.price};
  if (prices.isNotEmpty && (own.price != null || own.prices.isNotEmpty)) {
    checked = checked.copyWith(
      price: ScanValue(
        prices.first,
        ScanSource.said,
        // Worked out by both, "das ke do" is safe too.
        sure: prices.length == 1 && (heardPrice != null || own.priceSure),
      ),
      priceChoices: prices.length > 1 ? prices.toList() : const [],
    );
  }

  final counts = {?item.stock?.value, ...own.counts, ?own.count};
  if (counts.isNotEmpty && (own.count != null || own.counts.isNotEmpty)) {
    checked = checked.copyWith(
      stock: ScanValue(
        counts.first,
        ScanSource.said,
        sure: counts.length == 1 && (item.stock != null || own.countSure),
      ),
      stockChoices: counts.length > 1 ? counts.toList() : const [],
    );
  }

  if (own.cost case final cost?) {
    checked = checked.copyWith(
      cost: ScanValue(
        cost,
        ScanSource.said,
        sure: item.cost == null || item.cost!.value == cost,
      ),
    );
  }
  return checked;
}

/// Whether two sightings are of one product.
bool isSameProduct(ShopScanItem a, ShopScanItem b) {
  if (a.barcode.isNotEmpty && b.barcode.isNotEmpty) {
    return a.barcode == b.barcode;
  }
  final (sizeA, sizeB) = (_sizeOf(a), _sizeOf(b));
  final sizeKnown = sizeA != null && sizeB != null;
  if (sizeKnown && !sizeA.matches(sizeB)) return false;
  final mrpKnown = a.mrp != null && b.mrp != null;
  if (!sizeKnown && mrpKnown && a.mrp != b.mrp) return false;
  return _sameNames(
    _keyOf(a),
    _keyOf(b),
    backed: sizeKnown || mrpKnown,
    clear: a.nameSure && b.nameSure,
  );
}

/// [found] with [incoming] added: known products gain what they were missing,
/// new ones join the end.
///
/// What the owner has already settled is never reopened by a later photo.
List<ShopScanItem> mergeSightings(
  List<ShopScanItem> found,
  List<ShopScanItem> incoming,
) {
  final result = [...found];
  // Products in the photos first, so words about them have something to join.
  final ordered = [
    ...incoming.where((i) => i.photoId.isNotEmpty),
    ...incoming.where((i) => i.photoId.isEmpty),
  ];
  for (final item in ordered) {
    var at = result.indexWhere((other) => isSameProduct(other, item));
    if (at < 0) at = _spokenAbout(result, item);
    if (at < 0) {
      result.add(item);
    } else {
      result[at] = _join(result[at], item);
    }
  }
  return result;
}

/// The one product [item]'s words fit, when either side was only heard of.
/// Two that fit are a question for the owner, not a choice to make here.
int _spokenAbout(List<ShopScanItem> found, ShopScanItem item) {
  final key = _keyOf(item).whole;
  final fits = <int>[];
  for (var i = 0; i < found.length; i++) {
    final other = found[i];
    if (item.photoId.isNotEmpty && other.photoId.isNotEmpty) continue;
    if (item.barcode.isNotEmpty && other.barcode.isNotEmpty) continue;
    final (a, b) = (_sizeOf(item), _sizeOf(other));
    if (a != null && b != null && !a.matches(b)) continue;
    final otherKey = _keyOf(other).whole;
    final spoken = item.photoId.isEmpty ? key : otherKey;
    final seen = item.photoId.isEmpty ? otherKey : key;
    if (spoken.within(seen)) fits.add(i);
  }
  return fits.length == 1 ? fits.single : -1;
}

ShopScanItem _join(ShopScanItem a, ShopScanItem b) {
  if (a.status != ScanStatus.waiting) return a;

  // The clearer sighting gives the name and the picture.
  final better = !a.nameSure && b.nameSure && b.photoId.isNotEmpty;
  final (lead, other) = better ? (b, a) : (a, b);
  final (price, priceChoices) = _settle<double>(a.price, b.price, [
    ...a.priceChoices,
    ...b.priceChoices,
  ]);
  final (stock, stockChoices) = _settle<int>(a.stock, b.stock, [
    ...a.stockChoices,
    ...b.stockChoices,
  ]);
  final (cost, _) = _settle<double>(a.cost, b.cost, const []);

  String either(String x, String y) => x.isNotEmpty ? x : y;
  final joined = a.copyWith(
    name: lead.name,
    nameSure: a.nameSure || b.nameSure,
    brand: either(lead.brand, other.brand),
    size: either(lead.size, other.size),
    category: either(lead.category, other.category),
    unit: either(lead.unit == 'pcs' ? '' : lead.unit, other.unit),
    price: price,
    mrp: a.mrp ?? b.mrp,
    cost: cost,
    stock: stock,
    priceChoices: priceChoices,
    stockChoices: stockChoices,
    barcode: either(a.barcode, b.barcode),
    visible: math.max(a.visible, b.visible),
    gst: a.gst ?? b.gst,
    said: a.said.isEmpty || a.said == b.said
        ? either(a.said, b.said)
        : b.said.isEmpty
        ? a.said
        : '${a.said} … ${b.said}',
    existingId: either(a.existingId, b.existingId),
  );
  final picture = lead.photoId.isNotEmpty ? lead : other;
  return picture.photoId.isEmpty
      ? joined
      : joined.copyWith(photoId: picture.photoId, box: picture.box);
}

/// How far a value can be relied on, best last.
int _trust(ScanValue<num> v) => switch (v) {
  ScanValue(source: ScanSource.owner) => 3,
  // What the owner said they sell it at beats what the pack allows.
  ScanValue(source: ScanSource.said, sure: true) => 2,
  ScanValue(source: ScanSource.pack) => 1,
  _ => 0,
};

(ScanValue<T>?, List<T>) _settle<T extends num>(
  ScanValue<T>? a,
  ScanValue<T>? b,
  List<T> choices,
) {
  if (a == null || b == null) return (a ?? b, choices);
  if (a.source == ScanSource.owner) return (a, const []);
  if (a.value == b.value) return (_trust(b) > _trust(a) ? b : a, choices);
  if (_trust(a) != _trust(b)) return (_trust(b) > _trust(a) ? b : a, choices);
  return (a, {...choices, a.value, b.value}.toList());
}

/// The catalogue, ready to be looked through for many products.
class CatalogueMatcher {
  CatalogueMatcher(Iterable<ProductModel> products)
    : _entries = [
        for (final p in products)
          (
            product: p,
            key: _namesOf(p.name, p.company),
            size: PackSize.find(p.name) ?? PackSize.find(p.size),
          ),
      ];

  final List<
    ({
      ProductModel product,
      ({NameKey whole, NameKey name}) key,
      PackSize? size,
    })
  >
  _entries;

  /// The answer for each product already looked up. Everything found is asked
  /// about again after every few photos.
  final Map<String, ProductModel?> _known = {};

  /// The product [item] already is, or null.
  ProductModel? find(ShopScanItem item) => _known.putIfAbsent(
    [item.name, item.brand, item.size, item.barcode, item.mrp].join('\n'),
    () => _look(item),
  );

  ProductModel? _look(ShopScanItem item) {
    if (item.barcode.isNotEmpty) {
      for (final e in _entries) {
        if (productMatchesBarcodeScan(e.product, item.barcode)) {
          return e.product;
        }
      }
    }
    final key = _keyOf(item);
    final size = _sizeOf(item);
    ProductModel? best;
    var bestLikeness = 0.0;
    for (final e in _entries) {
      final sizeKnown = size != null && e.size != null;
      if (sizeKnown && !size.matches(e.size!)) continue;
      final likeness = key.whole.likeness(e.key.whole);
      if (likeness <= bestLikeness && bestLikeness > 0) continue;
      if (_sameNames(
        key,
        e.key,
        backed: sizeKnown || item.mrp == e.product.sellingPrice,
        clear: item.nameSure,
      )) {
        best = e.product;
        bestLikeness = likeness;
      }
    }
    return best;
  }
}
