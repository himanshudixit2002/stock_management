import '../models/category_model.dart';
import '../models/product_model.dart';
import 'name_order.dart';

/// Words that say how much, not what: "500", "ml", "pack".
final _measure = RegExp(
  r'^(\d+.*|ml|ltr|lt|l|gm|g|kg|mg|pcs|pc|pack|packet|box|small|medium|large|big|new|of|and|the|with)$',
);

/// Looked up for every product on every letter typed, so they are kept.
final Map<String, Set<String>> _known = {};

Set<String> _wordsOf(String name) {
  if (_known.length > 20000) _known.clear();
  return _known[name] ??= _split(name);
}

Set<String> _split(String name) => {
  for (final w in name.toLowerCase().split(RegExp(r'[^a-z0-9\u0900-\u097f]+')))
    if (w.length > 1 && !_measure.hasMatch(w)) w,
};

/// Products already in the list that look like [name], closest first.
///
/// Adding the same item twice under a slightly different name splits its stock
/// in two, and people only find out when the count is wrong.
List<ProductModel> productsLike(
  String name,
  Iterable<ProductModel> products, {
  String excludeId = '',
  int limit = 3,
}) {
  final typed = name.trim().toLowerCase();
  final words = _wordsOf(name);
  if (typed.length < 3 || words.isEmpty) return const [];
  final found = <(ProductModel, double)>[];
  for (final p in products) {
    if (p.id == excludeId) continue;
    final theirs = _wordsOf(p.name);
    if (theirs.isEmpty) continue;
    final shared = words.intersection(theirs).length;
    // While the last word is still being typed: "masala ch" is "masala chai".
    final starts = p.name.toLowerCase().startsWith(typed);
    final score = starts
        ? 1.0
        : shared /
              (words.length > theirs.length ? words.length : theirs.length);
    if (score >= 0.6) found.add((p, score));
  }
  found.sort((a, b) {
    final order = b.$2.compareTo(a.$2);
    return order != 0 ? order : compareNames(a.$1.name, b.$1.name);
  });
  return [for (final f in found.take(limit)) f.$1];
}

/// Everyday goods, and what the category they go in is usually called.
///
/// Only for a first guess: on the first day there is nothing to learn from, and
/// that is when every product still has to be put somewhere. The names on the
/// right include the starter categories of each kind of shop.
const _usual = <(Set<String>, Set<String>)>[
  (
    {
      'salt',
      'sugar',
      'rice',
      'dal',
      'daal',
      'atta',
      'flour',
      'maida',
      'besan',
      'suji',
      'rava',
      'poha',
      'oil',
      'ghee',
      'masala',
      'spice',
      'haldi',
      'mirch',
      'jeera',
      'wheat',
      'rajma',
      'chana',
      'chawal',
      'namak',
      'chini',
      'gur',
      'jaggery',
      'aashirvaad',
      'fortune',
      'saffola',
      'everest',
      'mdh',
      'आटा',
      'चावल',
      'दाल',
      'नमक',
      'चीनी',
      'तेल',
    },
    {'staples', 'staple', 'grocery', 'ration', 'grains', 'masala', 'spices'},
  ),
  (
    {
      'biscuit',
      'biscuits',
      'cookie',
      'cookies',
      'chips',
      'namkeen',
      'wafer',
      'bhujia',
      'kurkure',
      'noodles',
      'maggi',
      'chocolate',
      'toffee',
      'candy',
      'rusk',
      'papad',
      'popcorn',
      'peanut',
      'peanuts',
      'sweet',
      'parle',
      'britannia',
      'oreo',
      'lays',
      'bingo',
      'haldiram',
      'yippee',
      'cadbury',
      'kitkat',
      'munch',
      'बिस्कुट',
    },
    {'snacks', 'snack', 'biscuits', 'confectionery', 'sweets', 'namkeen'},
  ),
  (
    {
      'tea',
      'chai',
      'coffee',
      'juice',
      'cola',
      'coke',
      'pepsi',
      'sprite',
      'soda',
      'drink',
      'water',
      'sharbat',
      'lassi',
      'beer',
      'nescafe',
      'bru',
      'horlicks',
      'bournvita',
      'boost',
      'frooti',
      'maaza',
      'fanta',
      'limca',
      'thums',
      'bisleri',
      'चाय',
    },
    {'beverages', 'beverage', 'drinks', 'cold', 'tea'},
  ),
  (
    {'milk', 'curd', 'dahi', 'paneer', 'butter', 'cheese', 'ghee', 'दूध'},
    {'dairy', 'milk'},
  ),
  (
    {
      'soap',
      'shampoo',
      'toothpaste',
      'toothbrush',
      'lotion',
      'cream',
      'facewash',
      'deo',
      'talc',
      'razor',
      'sanitary',
      'handwash',
      'colgate',
      'pepsodent',
      'sensodyne',
      'closeup',
      'lifebuoy',
      'lux',
      'dove',
      'ponds',
      'nivea',
      'vaseline',
      'gillette',
      'whisper',
      'stayfree',
      'साबुन',
    },
    {'personal', 'toiletries', 'cosmetics', 'skin', 'beauty'},
  ),
  (
    {
      'detergent',
      'surf',
      'cleaner',
      'phenyl',
      'harpic',
      'broom',
      'mop',
      'dishwash',
      'vim',
      'bleach',
      'rin',
      'tide',
      'ariel',
      'nirma',
      'lizol',
      'domex',
      'colin',
      'odonil',
      'goodknight',
      'pril',
      'agarbatti',
      'matchbox',
      'bucket',
    },
    {'household', 'cleaning', 'home'},
  ),
  (
    {'tablet', 'tablets', 'capsule', 'capsules', 'paracetamol', 'dolo'},
    {'tablets', 'medicines', 'medicine'},
  ),
  ({'syrup', 'tonic', 'suspension'}, {'syrups', 'medicines', 'medicine'}),
  ({'diaper', 'diapers', 'cerelac', 'baby'}, {'baby', 'kids'}),
  (
    {'charger', 'cable', 'adapter', 'usb'},
    {'chargers', 'cables', 'accessories'},
  ),
  ({'earphone', 'earphones', 'headphone', 'speaker', 'earbuds'}, {'audio'}),
  ({'phone', 'mobile', 'smartphone'}, {'mobiles', 'mobile', 'phones'}),
  ({'bulb', 'led', 'switch', 'wire', 'socket', 'fan'}, {'electrical'}),
  ({'pipe', 'tap', 'valve', 'pvc', 'elbow'}, {'plumbing', 'fittings'}),
  ({'screw', 'nail', 'bolt', 'nut', 'washer'}, {'fasteners'}),
  ({'hammer', 'drill', 'spanner', 'plier', 'screwdriver'}, {'tools'}),
  ({'paint', 'primer', 'putty'}, {'paint', 'paints'}),
  ({'pen', 'pencil', 'marker', 'eraser'}, {'pens', 'pencils', 'stationery'}),
  ({'notebook', 'register', 'diary'}, {'notebooks', 'stationery'}),
  ({'shoe', 'shoes', 'sandal', 'slipper', 'chappal'}, {'footwear'}),
  ({'saree', 'kurti', 'dupatta', 'legging'}, {'women'}),
  ({'bread', 'bun', 'cake', 'pastry'}, {'bakery'}),
  (
    {'potato', 'onion', 'tomato', 'fruit', 'vegetable'},
    {'vegetables', 'fruit'},
  ),
];

/// The categories [name] most likely belongs to, best first.
///
/// Learned from the shop's own list: if every other chai is under Beverages, so
/// is this one. Before there is a list, from what is [_usual]. A category whose own name is in the product's name counts too.
List<CategoryModel> likelyCategories(
  String name,
  Iterable<ProductModel> products,
  Iterable<CategoryModel> categories, {
  int limit = 3,
}) {
  final words = _wordsOf(name);
  if (words.isEmpty) return const [];
  final votes = <String, double>{};
  for (final p in products) {
    if (p.categoryId.isEmpty) continue;
    final shared = words.intersection(_wordsOf(p.name)).length;
    if (shared == 0) continue;
    votes[p.categoryId] = (votes[p.categoryId] ?? 0) + shared / words.length;
  }
  for (final (things, kinds) in _usual) {
    if (words.intersection(things).isEmpty) continue;
    for (final c in categories) {
      // Weaker than what this shop has done before, so its own way wins.
      if (_wordsOf(c.name).intersection(kinds).isNotEmpty) {
        votes[c.id] = (votes[c.id] ?? 0) + 0.4;
      }
    }
  }
  for (final c in categories) {
    final own = _wordsOf(c.name);
    final said = own.any(
      (w) => words.any((t) => t == w || '${t}s' == w || t == '${w}s'),
    );
    if (said) votes[c.id] = (votes[c.id] ?? 0) + 2;
  }
  final ranked = [
    for (final c in categories)
      if ((votes[c.id] ?? 0) > 0) c,
  ]..sort((a, b) => votes[b.id]!.compareTo(votes[a.id]!));
  return ranked.take(limit).toList();
}
