import '../models/product_model.dart';

/// One thing about a product worth putting right.
enum TidyKind {
  /// Sold for less than was paid.
  belowCost,

  /// Sold for more than the price on the pack.
  aboveMrp,
  noPrice,
  noCost,
  noCategory;

  /// Something is wrong, not only missing.
  bool get isMistake => this == TidyKind.belowCost || this == TidyKind.aboveMrp;
}

class TidyTask {
  const TidyTask(this.product, this.kind);

  final ProductModel product;
  final TidyKind kind;

  /// Stays the same while the product is edited, for keys and for "skip".
  String get key => '${product.id}/${kind.name}';
}

/// How complete a product list is, and what to fix first.
class ProductTidy {
  ProductTidy._(this.tasks, this.percent, this.checked);

  /// [pricing] off means the shop does not keep prices at all, so nothing asks
  /// for them.
  factory ProductTidy.of(
    Iterable<ProductModel> products, {
    bool pricing = true,
  }) {
    final byKind = {for (final k in TidyKind.values) k: <TidyTask>[]};
    var have = 0;
    var want = 0;
    var checked = 0;
    for (final p in products) {
      checked++;
      final missing = kindsFor(p, pricing: pricing);
      for (final kind in missing) {
        byKind[kind]!.add(TidyTask(p, kind));
      }
      // A price that is wrong counts like one that is missing, so putting it
      // right moves the ring too.
      for (final (kinds, weight) in [
        if (pricing)
          (const [TidyKind.noPrice, TidyKind.belowCost, TidyKind.aboveMrp], 3),
        if (pricing) (const [TidyKind.noCost], 2),
        (const [TidyKind.noCategory], 1),
      ]) {
        want += weight;
        if (!kinds.any(missing.contains)) have += weight;
      }
    }
    final tasks = [for (final list in byKind.values) ...list];
    final share = want == 0 ? 100 : (have * 100 / want).floor();
    return ProductTidy._(
      tasks,
      // A list is only "100% ready" once nothing is left to do.
      tasks.isEmpty ? 100 : share.clamp(0, 99),
      checked,
    );
  }

  /// Most important first: mistakes, then prices, then the rest.
  final List<TidyTask> tasks;
  final int percent;

  /// How many products were looked at.
  final int checked;

  bool get isDone => tasks.isEmpty;

  int count(TidyKind kind) => tasks.where((t) => t.kind == kind).length;

  /// The kind to talk about: the first that has anything in it.
  TidyKind? get first => tasks.isEmpty ? null : tasks.first.kind;

  static List<TidyKind> kindsFor(ProductModel p, {bool pricing = true}) => [
    if (pricing && p.sellsBelowCost) TidyKind.belowCost,
    if (pricing && p.sellsAboveMrp) TidyKind.aboveMrp,
    if (pricing && !p.hasPrice) TidyKind.noPrice,
    if (pricing && !p.hasCost) TidyKind.noCost,
    if (p.categoryId.isEmpty) TidyKind.noCategory,
  ];
}
