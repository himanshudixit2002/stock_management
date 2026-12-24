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

/// The categories [name] most likely belongs to, best first.
///
/// Learned from the shop's own list: if every other chai is under Beverages, so
/// is this one. A category whose own name is in the product's name counts too.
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
