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
/// are the same product; "Lux Velvet" is not.
const Set<String> _generic = {
  'biscuit', 'biscuits', 'soap', 'noodles', 'noodle', 'powder', 'pack', //
  'packet', 'pouch', 'bottle', 'new', 'original', 'the', 'and', 'with', 'of',
  'brand', 'cream', 'drink', 'cold', 'chips', 'snack', 'snacks', 'namkeen',
  'shampoo', 'toothpaste', 'detergent', 'oil', 'loose', 'fresh', 'pure',
  'premium', 'minute', 'instant', 'gluco', 'glucose', 'bar', 'box', 'jar',
};
const double _genericWeight = 0.25;

/// What a product is called, ready to be compared.
class NameKey {
  NameKey(String name, {String brand = ''})
    : words = _split('$brand ${PackSize.strip(name)}');

  final Set<String> words;

  static Set<String> _split(String text) {
    final parts = text
        .toLowerCase()
        .split(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true))
        .where((w) => w.isNotEmpty);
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

const double _sameName = 0.7;

/// Whether two sightings are of one product.
bool isSameProduct(ShopScanItem a, ShopScanItem b) {
  if (a.barcode.isNotEmpty && b.barcode.isNotEmpty) {
    return a.barcode == b.barcode;
  }
  final (sizeA, sizeB) = (_sizeOf(a), _sizeOf(b));
  if (sizeA != null && sizeB != null && !sizeA.matches(sizeB)) return false;
  final sizeKnown = sizeA != null && sizeB != null;
  if (!sizeKnown && a.mrp != null && b.mrp != null && a.mrp != b.mrp) {
    return false;
  }
  return NameKey(
        a.name,
        brand: a.brand,
      ).likeness(NameKey(b.name, brand: b.brand)) >=
      _sameName;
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
  final key = NameKey(item.name, brand: item.brand);
  final fits = <int>[];
  for (var i = 0; i < found.length; i++) {
    final other = found[i];
    if (item.photoId.isNotEmpty && other.photoId.isNotEmpty) continue;
    if (item.barcode.isNotEmpty && other.barcode.isNotEmpty) continue;
    final (a, b) = (_sizeOf(item), _sizeOf(other));
    if (a != null && b != null && !a.matches(b)) continue;
    final otherKey = NameKey(other.name, brand: other.brand);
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
            key: NameKey(p.name, brand: p.company),
            size: PackSize.find(p.name) ?? PackSize.find(p.size),
          ),
      ];

  final List<({ProductModel product, NameKey key, PackSize? size})> _entries;

  /// The product [item] already is, or null.
  ProductModel? find(ShopScanItem item) {
    if (item.barcode.isNotEmpty) {
      for (final e in _entries) {
        if (productMatchesBarcodeScan(e.product, item.barcode)) {
          return e.product;
        }
      }
    }
    final key = NameKey(item.name, brand: item.brand);
    final size = _sizeOf(item);
    ProductModel? best;
    var bestLikeness = 0.0;
    for (final e in _entries) {
      if (size != null && e.size != null && !size.matches(e.size!)) continue;
      final likeness = key.likeness(e.key);
      if (likeness > bestLikeness) {
        best = e.product;
        bestLikeness = likeness;
      }
    }
    return bestLikeness >= _sameName ? best : null;
  }
}
