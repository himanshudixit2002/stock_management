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

/// Everyday goods: the shelf they stand on, what stands there, and what else a
/// shop calls that shelf.
///
/// Only for a first guess. On the first day there is nothing to learn from, and
/// that is when every product still has to be put somewhere. The names of the
/// shelves are the starter categories of the shops (`shop_type_presets.dart`);
/// what they were called before is among the others, since shops go on using it.
const _usual = <({String shelf, Set<String> goods, Set<String> alsoCalled})>[
  (
    shelf: 'Atta & dal',
    goods: {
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
      'sooji',
      'rava',
      'poha',
      'wheat',
      'rajma',
      'chana',
      'chawal',
      'namak',
      'chini',
      'cheeni',
      'gur',
      'jaggery',
      'moong',
      'toor',
      'urad',
      'masoor',
      'basmati',
      'aashirvaad',
      'sabudana',
      'आटा',
      'चावल',
      'दाल',
      'नमक',
      'चीनी',
    },
    alsoCalled: {
      'staples',
      'staple',
      'grocery',
      'groceries',
      'ration',
      'grains',
      'grain',
      'kirana',
    },
  ),
  (
    shelf: 'Oil & masala',
    goods: {
      'oil',
      'ghee',
      'masala',
      'spice',
      'haldi',
      'turmeric',
      'mirch',
      'chilli',
      'jeera',
      'dhaniya',
      'coriander',
      'elaichi',
      'hing',
      'mustard',
      'fortune',
      'saffola',
      'dhara',
      'sundrop',
      'everest',
      'mdh',
      'catch',
      'तेल',
      'मसाला',
      'घी',
    },
    alsoCalled: {'staples', 'staple', 'grocery', 'ration', 'spices', 'spice'},
  ),
  (
    shelf: 'Biscuits & namkeen',
    goods: {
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
      'haldirams',
      'yippee',
      'cadbury',
      'kitkat',
      'munch',
      'pasta',
      'mixture',
      'बिस्कुट',
      'नमकीन',
    },
    alsoCalled: {'snacks', 'snack', 'confectionery', 'sweets', 'eatables'},
  ),
  (
    shelf: 'Tea & cold drinks',
    goods: {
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
    alsoCalled: {'beverages', 'beverage', 'drinks', 'cold'},
  ),
  (
    shelf: 'Milk & bread',
    goods: {
      'milk',
      'curd',
      'dahi',
      'paneer',
      'butter',
      'cheese',
      'ghee',
      'bread',
      'bun',
      'egg',
      'eggs',
      'cake',
      'pastry',
      'pav',
      'दूध',
    },
    alsoCalled: {'dairy', 'bakery'},
  ),
  (
    shelf: 'Soap & shampoo',
    goods: {
      'soap',
      'shampoo',
      'conditioner',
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
      'hair',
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
      'parachute',
      'साबुन',
    },
    alsoCalled: {
      'personal',
      'toiletries',
      'cosmetics',
      'skin',
      'beauty',
      'care',
    },
  ),
  (
    shelf: 'Washing & cleaning',
    goods: {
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
      'scrubber',
      'bucket',
    },
    alsoCalled: {'household', 'home'},
  ),
  (
    shelf: 'Pooja',
    goods: {
      'agarbatti',
      'dhoop',
      'camphor',
      'kapoor',
      'diya',
      'candle',
      'matchbox',
      'incense',
      'pooja',
      'puja',
      'kumkum',
      'अगरबत्ती',
    },
    alsoCalled: {'puja', 'household', 'home'},
  ),
  (
    shelf: 'Baby',
    goods: {'diaper', 'diapers', 'cerelac', 'baby', 'pampers', 'huggies'},
    alsoCalled: {'kids'},
  ),
  (
    shelf: 'Tablets',
    goods: {
      'tablet',
      'tablets',
      'capsule',
      'capsules',
      'paracetamol',
      'dolo',
      'crocin',
    },
    alsoCalled: {'medicines', 'medicine'},
  ),
  (
    shelf: 'Syrups',
    goods: {'syrup', 'tonic', 'suspension'},
    alsoCalled: {'medicines', 'medicine'},
  ),
  (
    shelf: 'Creams & drops',
    goods: {'ointment', 'balm', 'drops', 'gel'},
    alsoCalled: {'medicines', 'medicine', 'otc'},
  ),
  (
    shelf: 'Bandage & surgical',
    goods: {
      'bandage',
      'gauze',
      'cotton',
      'mask',
      'gloves',
      'syringe',
      'needle',
      'thermometer',
    },
    alsoCalled: {'surgical'},
  ),
  (
    shelf: 'Vegetables & fruit',
    goods: {
      'potato',
      'onion',
      'tomato',
      'fruit',
      'vegetable',
      'banana',
      'apple',
      'mango',
      'lemon',
    },
    alsoCalled: {'sabzi'},
  ),
  (
    shelf: 'Mobiles',
    goods: {'phone', 'mobile', 'smartphone', 'iphone'},
    alsoCalled: {'phones'},
  ),
  (
    shelf: 'Chargers & cables',
    goods: {'charger', 'cable', 'adapter', 'usb', 'powerbank'},
    alsoCalled: {'accessories'},
  ),
  (
    shelf: 'Earphones & speakers',
    goods: {
      'earphone',
      'earphones',
      'headphone',
      'headphones',
      'speaker',
      'earbuds',
    },
    alsoCalled: {'audio'},
  ),
  (
    shelf: 'Wires & switches',
    goods: {
      'bulb',
      'led',
      'switch',
      'wire',
      'socket',
      'fan',
      'plug',
      'holder',
      'mcb',
    },
    alsoCalled: {'electrical', 'electricals'},
  ),
  (
    shelf: 'Pipes & taps',
    goods: {'pipe', 'tap', 'valve', 'pvc', 'elbow'},
    alsoCalled: {'plumbing', 'fittings', 'sanitary'},
  ),
  (
    shelf: 'Nails & screws',
    goods: {'screw', 'nail', 'bolt', 'nut', 'washer', 'hinge'},
    alsoCalled: {'fasteners'},
  ),
  (
    shelf: 'Tools',
    goods: {'hammer', 'drill', 'spanner', 'plier', 'screwdriver'},
    alsoCalled: {'tool'},
  ),
  (
    shelf: 'Paint',
    goods: {'paint', 'primer', 'putty', 'brush'},
    alsoCalled: {'paints'},
  ),
  (
    shelf: 'Pens & pencils',
    goods: {'pen', 'pencil', 'marker', 'eraser', 'sharpener', 'crayon'},
    alsoCalled: {'stationery'},
  ),
  (
    shelf: 'Notebooks',
    goods: {'notebook', 'register', 'diary', 'copy'},
    alsoCalled: {'stationery'},
  ),
  (
    shelf: 'Toys',
    goods: {'toy', 'toys', 'doll', 'puzzle'},
    alsoCalled: {'games'},
  ),
  (
    shelf: 'Footwear',
    goods: {'shoe', 'shoes', 'sandal', 'slipper', 'chappal'},
    alsoCalled: {'shoes'},
  ),
  (
    shelf: 'Women',
    goods: {'saree', 'kurti', 'dupatta', 'legging'},
    alsoCalled: {'ladies'},
  ),
  (
    shelf: 'Men',
    goods: {'shirt', 'trouser', 'jeans', 'kurta'},
    alsoCalled: {'gents'},
  ),
];

/// The shelf a product usually stands on, by its name: "Biscuits & namkeen" for
/// "Parle-G 70g". The last word that says something wins, as in "tea biscuit".
/// Null when the name says nothing.
String? usualShelfOf(String name) {
  final words = _wordsOf(name).toList();
  // Hair oil is no cooking oil, and face cream no ice cream.
  if (words.any(const {'hair', 'face', 'body', 'skin'}.contains)) {
    return 'Soap & shampoo';
  }
  for (final word in words.reversed) {
    for (final group in _usual) {
      if (group.goods.contains(word)) return group.shelf;
    }
  }
  return null;
}

/// The categories [name] most likely belongs to, best first.
///
/// For many names at once use [ShelfGuess], which reads the shop's list once.
List<CategoryModel> likelyCategories(
  String name,
  Iterable<ProductModel> products,
  Iterable<CategoryModel> categories, {
  int limit = 3,
}) => ShelfGuess(products, categories).likely(name, limit: limit);

/// Guesses which category a product belongs to.
///
/// Learned from the shop's own list: if every other chai is under Beverages, so
/// is this one. Before there is a list, from what is [_usual]. A category whose
/// own name is in the product's name counts too.
class ShelfGuess {
  ShelfGuess(
    Iterable<ProductModel> products,
    Iterable<CategoryModel> categories,
  ) : _categories = categories.toList() {
    for (final p in products) {
      if (p.categoryId.isEmpty) continue;
      for (final word in _wordsOf(p.name)) {
        final by = _seen[word] ??= {};
        by[p.categoryId] = (by[p.categoryId] ?? 0) + 1;
      }
    }
  }

  final List<CategoryModel> _categories;

  /// How often each word is in the names of a category's products.
  final Map<String, Map<String, int>> _seen = {};

  List<CategoryModel> likely(String name, {int limit = 3}) {
    final votes = _votes(name);
    final ranked = [
      for (final c in _categories)
        if ((votes[c.id] ?? 0) > 0) c,
    ]..sort((a, b) => votes[b.id]!.compareTo(votes[a.id]!));
    return ranked.take(limit).toList();
  }

  /// The one it belongs to, when nothing else comes near. For putting goods away
  /// many at a time, where nobody looks at each.
  CategoryModel? clearly(String name) {
    final votes = _votes(name);
    CategoryModel? best;
    var most = 0.0, next = 0.0;
    for (final c in _categories) {
      final n = votes[c.id] ?? 0;
      if (n > most) {
        (best, next, most) = (c, most, n);
      } else if (n > next) {
        next = n;
      }
    }
    return most >= .4 && most >= next * 1.5 ? best : null;
  }

  Map<String, double> _votes(String name) {
    final words = _wordsOf(name);
    final votes = <String, double>{};
    if (words.isEmpty) return votes;
    void vote(String category, double weight) =>
        votes[category] = (votes[category] ?? 0) + weight;
    for (final word in words) {
      _seen[word]?.forEach((id, times) => vote(id, times / words.length));
    }
    for (final group in _usual) {
      if (words.intersection(group.goods).isEmpty) continue;
      final names = {..._wordsOf(group.shelf), ...group.alsoCalled};
      for (final c in _categories) {
        // Weaker than what this shop has done before, so its own way wins.
        if (_wordsOf(c.name).intersection(names).isNotEmpty) vote(c.id, .4);
      }
    }
    for (final c in _categories) {
      final said = _wordsOf(
        c.name,
      ).any((w) => words.any((t) => t == w || '${t}s' == w || t == '${w}s'));
      if (said) vote(c.id, 2);
    }
    return votes;
  }
}
