import '../models/category_model.dart';
import '../models/product_model.dart';
import '../utils/category_tree.dart';
import '../utils/name_order.dart';
import '../utils/product_hints.dart';
import '../utils/same_name.dart';

/// What a wall of shelves is ordered by: what the goods are, or who makes them.
enum ShelfKind { category, company }

/// One shelf: a category or a company, with what stands on it.
class Shelf {
  Shelf({
    required this.id,
    required this.name,
    this.own = const [],
    this.small = const [],
    this.inside = '',
    this.note = '',
  });

  /// The id of the category. A company has only its name.
  final String id;
  final String name;

  /// What stands on it and on none of its small shelves. What sells most in
  /// front.
  final List<ProductModel> own;

  /// "Cream", "Glucose" and "Salty" on "Biscuits".
  final List<Shelf> small;

  /// For a small one, the id of the big one.
  final String inside;
  final String note;

  /// All that stands on it, on its small shelves too.
  late final List<ProductModel> goods = small.isEmpty
      ? own
      : [...own, for (final shelf in small) ...shelf.own];

  bool get isSmall => inside.isNotEmpty;

  /// Nothing on it, and no small shelf hangs on it either.
  bool get isEmpty => own.isEmpty && small.isEmpty;

  /// How many of its goods are nearly finished.
  int get low => goods.where((p) => p.needsReorder).length;

  /// For what fits nowhere: "General", "Other". Its goods may well have a shelf
  /// of their own by now.
  bool get isMixed => _mixed.contains(name.trim().toLowerCase());

  static const _mixed = {
    'general', 'other', 'others', 'misc', 'miscellaneous', 'mixed', //
    'no category',
  };
}

/// "14 of them could go on Biscuits": goods without a shelf, and where they
/// could stand.
class ShelfIdea {
  const ShelfIdea({required this.name, required this.goods, this.shelf});

  /// Null for a shelf the shop does not have yet.
  final Shelf? shelf;
  final String name;
  final List<ProductModel> goods;
}

/// All shelves of a shop, seen by [kind].
class Shelves {
  Shelves._(this.kind, this.big, this.loose, this._categories);

  /// By category. [sells]: how many of a product go in a day.
  factory Shelves.byCategory(
    Iterable<CategoryModel> categories,
    Iterable<ProductModel> products, {
    double Function(ProductModel product)? sells,
  }) {
    final on = {for (final c in categories) c.id: <ProductModel>[]};
    final loose = <ProductModel>[];
    for (final p in products) {
      // A category somebody deleted on another phone is none.
      (on[p.categoryId] ?? loose).add(p);
    }
    final tree = CategoryTree(categories);
    Shelf shelf(CategoryModel c, {List<Shelf> small = const []}) => Shelf(
      id: c.id,
      name: c.name,
      note: c.description,
      inside: tree.parentOf(c.id)?.id ?? '',
      own: _inFront(on[c.id]!, sells),
      small: small,
    );
    return Shelves._(
      ShelfKind.category,
      [
        for (final c in tree.inOrder)
          if (!tree.isSmall(c.id))
            shelf(c, small: [for (final s in tree.smallOf(c.id)) shelf(s)]),
      ],
      _inFront(loose, sells),
      categories.toList(),
    );
  }

  /// By company. A name that only stands on products is a shelf as well.
  factory Shelves.byCompany(
    Iterable<String> companies,
    Iterable<ProductModel> products, {
    double Function(ProductModel product)? sells,
  }) {
    final on = {for (final name in companies) name: <ProductModel>[]};
    final loose = <ProductModel>[];
    for (final p in products) {
      final name = p.company.trim();
      name.isEmpty ? loose.add(p) : (on[name] ??= []).add(p);
    }
    return Shelves._(
      ShelfKind.company,
      [
        for (final MapEntry(key: name, value: goods) in on.entries)
          Shelf(id: name, name: name, own: _inFront(goods, sells)),
      ]..sort((a, b) => compareNames(a.name, b.name)),
      _inFront(loose, sells),
      const [],
    );
  }

  static List<ProductModel> _inFront(
    List<ProductModel> goods,
    double Function(ProductModel product)? sells,
  ) {
    final speed = {for (final p in goods) p.id: sells?.call(p) ?? 0.0};
    return goods..sort((a, b) {
      final order = speed[b.id]!.compareTo(speed[a.id]!);
      return order != 0 ? order : compareNames(a.name, b.name);
    });
  }

  final ShelfKind kind;

  /// By name, those with nothing on them too. Small ones are inside of these.
  final List<Shelf> big;

  /// Goods on no shelf.
  final List<ProductModel> loose;
  final List<CategoryModel> _categories;

  /// The small ones too, each behind its big one.
  late final List<Shelf> all = [
    for (final shelf in big) ...[shelf, ...shelf.small],
  ];

  /// The boards on the wall.
  late final List<Shelf> full = [
    for (final shelf in big)
      if (!shelf.isEmpty) shelf,
  ];
  late final List<Shelf> empty = [
    for (final shelf in all)
      if (shelf.isEmpty) shelf,
  ];

  late final Map<String, Shelf> _byId = {for (final s in all) s.id: s};
  Shelf? operator [](String id) => _byId[id];

  /// The big one of a small one.
  Shelf? bigOf(Shelf shelf) => shelf.isSmall ? this[shelf.inside] : null;

  /// Shelves that look like one and the same, the fuller one first.
  late final List<(Shelf, Shelf)> twins = () {
    final byName = {for (final shelf in all) shelf.name: shelf};
    return [
      for (final (a, b) in lookalikes([
        for (final shelf in all) shelf.name,
      ], goods: kind == ShelfKind.category))
        if ((byName[a], byName[b]) case (final x?, final y?)
            // "Biscuit" on "Biscuits" was put there.
            when x.inside != y.id && y.inside != x.id)
          x.goods.length >= y.goods.length ? (x, y) : (y, x),
    ];
  }();

  /// Where the loose goods could stand, the most at once first. Goods on a shelf
  /// for everything ("General") are looked at as well.
  late final List<ShelfIdea> ideas = kind == ShelfKind.category
      ? _byKind()
      : _byMaker();

  /// Goods on other shelves, or on none, that could stand on [shelf] by their
  /// name. For a shelf that was made just now.
  List<ProductModel> fitting(Shelf shelf) {
    final others = [
      ...loose,
      for (final other in all)
        // What stands on its small shelves is on it already.
        if (other.id != shelf.id && other.inside != shelf.id) ...other.own,
    ];
    if (kind == ShelfKind.company) {
      return [
        for (final p in others)
          if (_hasMaker(p.name, shelf.name)) p,
      ];
    }
    final category = _categories.where((c) => c.id == shelf.id).firstOrNull;
    if (category == null) return const [];
    final guess = ShelfGuess(const [], [category]);
    return [
      for (final p in others)
        if (guess.likely(p.name, limit: 1).isNotEmpty) p,
    ];
  }

  List<ShelfIdea> _byKind() {
    final mixed = {
      for (final shelf in all)
        if (shelf.isMixed) shelf.id,
    };
    final guess = ShelfGuess([
      for (final shelf in all)
        if (!mixed.contains(shelf.id)) ...shelf.own,
    ], _categories.where((c) => !mixed.contains(c.id)));
    final to = <String, List<ProductModel>>{};
    final fresh = <String, List<ProductModel>>{};
    for (final p in [
      ...loose,
      for (final shelf in all)
        if (mixed.contains(shelf.id)) ...shelf.own,
    ]) {
      if (guess.clearly(p.name) case final category?) {
        (to[category.id] ??= []).add(p);
      } else if (guess.likely(p.name, limit: 1).isEmpty) {
        if (usualShelfOf(p.name) case final name?) (fresh[name] ??= []).add(p);
      }
    }
    return _biggestFirst([
      for (final MapEntry(key: id, value: goods) in to.entries)
        ShelfIdea(shelf: this[id], name: this[id]!.name, goods: goods),
      // A new shelf is worth it from two on.
      for (final MapEntry(key: name, value: goods) in fresh.entries)
        if (goods.length > 1) ShelfIdea(name: name, goods: goods),
    ]);
  }

  /// Goods with the name of one of the shop's companies in their own.
  List<ShelfIdea> _byMaker() {
    final to = <Shelf, List<ProductModel>>{};
    for (final p in loose) {
      Shelf? found;
      for (final shelf in all) {
        if (!_hasMaker(p.name, shelf.name)) continue;
        // "Tata Tea" goes before "Tata".
        if (found == null || shelf.name.length > found.name.length) {
          found = shelf;
        }
      }
      if (found != null) (to[found] ??= []).add(p);
    }
    return _biggestFirst([
      for (final MapEntry(key: shelf, value: goods) in to.entries)
        ShelfIdea(shelf: shelf, name: shelf.name, goods: goods),
    ]);
  }

  /// Whether the name of a product has the name of a company in it, as whole
  /// words: "Tata Salt" has Tata, "Statanic" has not.
  static bool _hasMaker(String product, String company) {
    final maker = company.toLowerCase().replaceAll(_signs, ' ').trim();
    if (maker.length < 2) return false;
    final name = product.toLowerCase().replaceAll(_signs, ' ');
    return ' $name '.contains(' $maker ');
  }

  static final _signs = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

  static List<ShelfIdea> _biggestFirst(List<ShelfIdea> ideas) =>
      ideas..sort((a, b) {
        final order = b.goods.length.compareTo(a.goods.length);
        return order != 0 ? order : compareNames(a.name, b.name);
      });
}
