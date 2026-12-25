import '../models/category_model.dart';
import '../models/product_model.dart';
import 'name_order.dart';

/// Which small category stands in which big one: "Cream", "Glucose" and "Salty"
/// in "Biscuits".
///
/// A product has one category, the small one if it stands on a small shelf. Who
/// adds up or filters by category asks here for the big one, or "Biscuits" would
/// lose what stands on its small shelves. Two levels, never three.
class CategoryTree {
  CategoryTree(Iterable<CategoryModel> categories)
    : _byId = {for (final c in categories) c.id: c};

  /// The tree of the shop that is open. `CategoryProvider` keeps it, so that sums
  /// and filters far from any screen know it too.
  static CategoryTree now = CategoryTree(const []);

  final Map<String, CategoryModel> _byId;

  /// Null for a category of its own. Also when the big one is gone: an app from
  /// before there were small ones deletes it and knows nothing of them.
  CategoryModel? parentOf(String categoryId) {
    final id = _byId[categoryId]?.parentId ?? '';
    if (id.isEmpty || id == categoryId) return null;
    final parent = _byId[id];
    if (parent == null) return null;
    // Two phones at the same time can make three levels of it.
    final above = _byId[parent.parentId];
    return above == null || above.id == categoryId || above.id == parent.id
        ? parent
        : above;
  }

  bool isSmall(String categoryId) => parentOf(categoryId) != null;

  /// The big category, or itself.
  String bigIdOf(String categoryId) => parentOf(categoryId)?.id ?? categoryId;

  /// The name to add up under.
  String bigNameOf(String categoryId, String name) =>
      parentOf(categoryId)?.name ?? name;

  /// The rack of a category in [place]: its own, or that of the big one.
  String rackOf(String categoryId, String place) =>
      _byId[categoryId]?.racks[place] ??
      parentOf(categoryId)?.racks[place] ??
      '';

  /// The small ones of a big category, by name.
  List<CategoryModel> smallOf(String categoryId) => [
    for (final c in _byId.values)
      if (parentOf(c.id)?.id == categoryId) c,
  ]..sort((a, b) => compareNames(a.name, b.name));

  /// This category and its small ones: whoever asks for "Biscuits" means all.
  Set<String> within(String categoryId) => {
    categoryId,
    for (final c in _byId.values)
      if (parentOf(c.id)?.id == categoryId) c.id,
  };

  /// The big ones by name, each followed by its small ones.
  List<CategoryModel> get inOrder {
    final small = <String, List<CategoryModel>>{};
    final big = <CategoryModel>[];
    for (final c in _byId.values) {
      final parent = parentOf(c.id);
      parent == null ? big.add(c) : (small[parent.id] ??= []).add(c);
    }
    int byName(CategoryModel a, CategoryModel b) =>
        compareNames(a.name, b.name);
    return [
      for (final c in big..sort(byName)) ...[
        c,
        ...?(small[c.id]?..sort(byName)),
      ],
    ];
  }
}

extension BigCategory on ProductModel {
  /// The big category it is counted in.
  String get bigCategoryId => CategoryTree.now.bigIdOf(categoryId);
  String get bigCategoryName =>
      CategoryTree.now.bigNameOf(categoryId, categoryName);

  /// "Biscuits, Cream" for a search and a line under the name.
  String get categoryWords {
    final big = CategoryTree.now.parentOf(categoryId)?.name;
    return big == null ? categoryName : '$big, $categoryName';
  }

  /// Whether it stands on the shelf called [name], or on a small one of it.
  bool isInCategory(String name) =>
      categoryName == name || bigCategoryName == name;
}
