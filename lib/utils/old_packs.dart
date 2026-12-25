import 'dart:math' as math;

import '../models/next_price.dart';
import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';

/// A product whose old packs, with a lower MRP on them, are sold first.
class OldPacks {
  const OldPacks(this.product, this.next, this.left);

  final ProductModel product;
  final NextPrice next;

  /// How many old ones should be left: what there was, less what was sold since.
  /// The app cannot look at the shelf, so it asks and never changes a price by
  /// itself.
  final int left;

  bool get finished => left <= 0;

  /// The new packs say so already, because somebody wrote the new MRP by hand.
  static bool _isPast(ProductModel p, NextPrice next) =>
      p.mrp >= next.mrp - 0.005 && p.sellingPrice >= next.selling - 0.005;

  static OldPacks? of(
    ProductModel product,
    Iterable<StockTransactionModel> history,
  ) {
    final next = product.nextPrice;
    if (next == null || _isPast(product, next)) return null;
    var sold = 0;
    for (final t in history) {
      if (t.productId != product.id || !t.date.isAfter(next.since)) continue;
      sold += t.type == TransactionType.damage ? t.quantity : t.wentOut;
    }
    return OldPacks(
      product,
      next,
      // With none at all in the shop there are no old ones either.
      math.max(0, math.min(next.old - sold, product.shelfQuantity)),
    );
  }

  static List<OldPacks> all(
    Iterable<ProductModel> products,
    Iterable<StockTransactionModel> history,
  ) {
    final waiting = [
      for (final p in products)
        if (p.nextPrice != null) p,
    ];
    if (waiting.isEmpty) return const [];
    final rows = history.toList();
    return [for (final p in waiting) ?of(p, rows)];
  }

  /// The ids of those that should be gone, for `ProductTidy`.
  static Set<String> gone(
    Iterable<ProductModel> products,
    Iterable<StockTransactionModel> history,
  ) => {
    for (final packs in all(products, history))
      if (packs.finished) packs.product.id,
  };

  /// For Home: products whose old packs should be sold by now, in words, with
  /// how many there are. Null when there is nothing to ask. "Fix your list"
  /// asks about each of them.
  static ({int count, String words})? toAsk(
    Iterable<ProductModel> products,
    Iterable<StockTransactionModel> history,
  ) {
    final done = [
      for (final packs in all(products, history))
        if (packs.finished) packs,
    ];
    return switch (done.length) {
      0 => null,
      1 => (
        count: 1,
        words: 'The old ${done.single.product.name} should be finished',
      ),
      final n => (count: n, words: 'The old packs of $n products are finished'),
    };
  }
}

/// Whether [selling] is more than the packs on the shelf say, so that it cannot
/// be asked for them.
bool oldPacksWait(ProductModel p, double selling) =>
    p.mrp > 0 && p.shelfQuantity > 0 && selling > p.mrp + 0.005;
