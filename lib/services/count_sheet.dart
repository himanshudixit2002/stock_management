import 'package:flutter/foundation.dart';

import '../models/product_model.dart';
import '../models/stock_take_model.dart';
import '../utils/stock_places.dart';
import 'stock_count_service.dart';

/// One count while somebody is counting: what was written for each product, and
/// how many there should be at this moment.
///
/// Others may count on the same list, and the shop goes on selling, so both come
/// in from outside: [merge] and [shelfIs].
class CountSheet extends ChangeNotifier {
  CountSheet(
    this._take, {
    this.by = '',
    this.usualPlace = '',
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  StockTakeModel _take;

  /// Who is counting here.
  final String by;

  /// Where stock goes when nobody has said where.
  final String usualPlace;
  final DateTime Function() _clock;

  ShelfNow? _shelf;

  /// Written here, and not known to be kept yet.
  final Map<String, StockTakeItem> _mine = {};

  StockTakeModel get take => _take;
  List<StockTakeItem> get items => _take.items;
  int get counted => _take.countedItems;
  int get left => items.length - counted;
  int get wrong => _take.wrongItems;

  /// What still has to be kept.
  List<StockTakeItem> get unsent => _mine.values.toList();

  ProductModel? productOf(StockTakeItem item) =>
      _shelf?.products[item.productId];

  /// How many the app has in this place now. Null before that is known.
  int? stockNow(StockTakeItem item) => switch (productOf(item)) {
    final product? => StockCountService.stockIn(
      product,
      _take.locationFilter.trim(),
    ),
    null => null,
  };

  /// How many there should be: what was there when it was counted, or for one
  /// that is not counted yet, what is there now.
  int shouldBe(StockTakeItem item) =>
      item.counted ? item.shouldBe : stockNow(item) ?? item.expectedQty;

  /// How many came in since it was counted, or went out when below zero.
  int movedSince(StockTakeItem item) => !item.counted || item.applied
      ? 0
      : (stockNow(item) ?? item.shouldBe) - item.shouldBe;

  /// How many of them lie in a bundle with a name on it.
  int keptAside(StockTakeItem item) {
    final product = productOf(item);
    if (product == null) return 0;
    final place = _take.locationFilter.trim();
    return place.isEmpty
        ? onShelves(product.heldLocationQuantities)
        : product.heldLocationQuantities[place] ?? 0;
  }

  /// [count] pieces were counted, or null: not counted after all.
  void write(String productId, int? count) {
    final at = items.indexWhere((i) => i.productId == productId);
    if (at < 0) return;
    final item = items[at];
    if (count == (item.counted ? item.countedQty : null)) return;
    final line = count == null
        ? item.withoutCount()
        : item.withCount(
            count,
            stockThen: stockNow(item) ?? item.expectedQty,
            at: _clock(),
            by: by,
            place: _placeOf(item),
            offline: !(_shelf?.live ?? false),
          );
    _mine[productId] = line;
    _put([for (final (i, old) in items.indexed) i == at ? line : old]);
  }

  /// In a count of the whole shop: where this product stands.
  String _placeOf(StockTakeItem item) {
    if (_take.locationFilter.trim().isNotEmpty) return '';
    final shelves = productOf(item)?.shelves.keys ?? const <String>[];
    return shelves.length == 1 ? shelves.single : usualPlace;
  }

  /// Found on the shelf, and not on the list.
  void add(ProductModel product) {
    if (items.any((i) => i.productId == product.id)) return;
    final line = StockTakeItem(
      productId: product.id,
      productName: product.name,
      expectedQty: StockCountService.stockIn(
        product,
        _take.locationFilter.trim(),
      ),
    );
    _mine[product.id] = line;
    _put([...items, line]);
  }

  /// The count as the database has it now.
  void merge(StockTakeModel fresh) {
    if (fresh.isDone) {
      _take = fresh;
    } else {
      final known = {for (final item in fresh.items) item.productId};
      _take = fresh.copyWith(
        items: [
          for (final item in fresh.items) _mine[item.productId] ?? item,
          for (final item in _mine.values)
            if (!known.contains(item.productId)) item,
        ],
      );
    }
    notifyListeners();
  }

  void shelfIs(ShelfNow now) {
    _shelf = now;
    notifyListeners();
  }

  /// [lines] have reached the server.
  void kept(Iterable<StockTakeItem> lines) {
    for (final line in lines) {
      if (identical(_mine[line.productId], line)) _mine.remove(line.productId);
    }
  }

  /// Numbers written here that are not in the count somebody else has saved.
  List<StockTakeItem> get tooLate => !_take.isDone
      ? const []
      : [
          for (final line in _mine.values)
            if (line.counted &&
                !_take.items.any(
                  (i) =>
                      i.productId == line.productId &&
                      i.countedAt?.millisecondsSinceEpoch ==
                          line.countedAt?.millisecondsSinceEpoch,
                ))
              line,
        ];

  void _put(List<StockTakeItem> items) {
    _take = _take.copyWith(items: items);
    notifyListeners();
  }
}
