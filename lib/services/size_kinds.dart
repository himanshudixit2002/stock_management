import '../models/category_model.dart';
import '../models/product_model.dart';
import '../utils/name_order.dart';
import '../utils/same_name.dart';

/// Sizes that are none: "Namkeen", "Cold drinks", "Tea & coffee".
///
/// The field was called "Sub-category" once, so many shops wrote down there what
/// belongs on a small shelf of its category. This finds them, and where they
/// belong. The shop is asked once; nothing here decides by itself.
class SizeKinds {
  const SizeKinds._(this.kinds);

  final List<SizeKind> kinds;

  int get goods => kinds.fold(0, (sum, kind) => sum + kind.goods.length);

  /// Null when the sizes of this shop look like sizes.
  static SizeKinds? of(
    Iterable<CategoryModel> categories,
    Iterable<ProductModel> products,
  ) {
    final names = {for (final c in categories) c.id: c.name};
    final bySize = <String, List<ProductModel>>{};
    var sized = 0;
    for (final p in products) {
      final size = p.size.trim();
      if (size.isEmpty) continue;
      sized++;
      (bySize[size] ??= []).add(p);
    }
    final kindly = {
      for (final MapEntry(key: size, value: goods) in bySize.entries)
        if (isKind(size)) size: goods,
    };
    final many = kindly.values.fold(0, (sum, goods) => sum + goods.length);
    if (kindly.length < 2 || many < 4 || many < sized * .7) return null;

    final kinds = <SizeKind>[];
    for (final MapEntry(key: size, value: goods) in kindly.entries) {
      // There is a shelf called so already. Which of the two is meant, only a
      // person knows.
      if (names.values.any((name) => sameLetters(name, size))) continue;
      final by = <String, List<ProductModel>>{};
      for (final p in goods) {
        final on = names.containsKey(p.categoryId) ? p.categoryId : '';
        (by[on] ??= []).add(p);
      }
      // A small shelf hangs on one big one. The few that stand elsewhere keep
      // what they have.
      final MapEntry(key: on, value: most) = by.entries.reduce(
        (a, b) => b.value.length > a.value.length ? b : a,
      );
      if (most.length < goods.length * .8) continue;
      kinds.add(SizeKind(size, on: on, goods: most));
    }
    if (kinds.length < 2) return null;
    return SizeKinds._(kinds..sort((a, b) => compareNames(a.name, b.name)));
  }

  /// Whether [size] names a kind of thing: no figure in it, and none of the words
  /// for how big, which colour, what of or how packed.
  static bool isKind(String size) {
    final words = size
        .toLowerCase()
        .split(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty || words.join().length < 3) return false;
    return words.every(
      (w) => !w.contains(RegExp(r'[0-9]')) && !_sizes.contains(w),
    );
  }

  static final _sizes = {
    // how big
    ...'s m l xs xl xxl xxxl small medium large big extra free size standard'
        .split(' '),
    ...'regular normal full half quarter mini jumbo family single double king'
        .split(' '),
    ...'queen long short tall wide slim chota chhota bada badi none na'.split(
      ' ',
    ),
    // which colour
    ...'red blue green black white yellow pink orange brown grey gray silver'
        .split(' '),
    ...'gold golden purple maroon navy beige colour color multicolour multicolor'
        .split(' '),
    ...'assorted mixed lal neela hara kala safed peela'.split(' '),
    // for whom, what of
    ...'men women boys girls kids unisex cotton silk steel plastic wood wooden'
        .split(' '),
    ...'glass metal brass copper leather'.split(' '),
    // how packed
    ...'pack packet box bottle loose pouch sachet can jar tin tube strip bag'
        .split(' '),
    ...'dozen piece pieces pcs set pair roll bundle carton refill'.split(' '),
  };
}

/// One of them: the name, its goods, and the category they stand on now.
class SizeKind {
  const SizeKind(this.name, {required this.on, required this.goods});

  final String name;

  /// The id of the big shelf. Empty when they stand on none: then the kind
  /// becomes a shelf of its own.
  final String on;
  final List<ProductModel> goods;
}
