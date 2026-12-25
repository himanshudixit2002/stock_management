import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../utils/category_tree.dart';
import '../../utils/product_search.dart';

/// One way of narrowing the products on show: a category, or one of the lists
/// the counter builds for itself.
class PosSection {
  const PosSection(this.id, this.label);

  static const best = '#best';
  static const favourites = '#favourites';
  static const all = '#all';

  final String id;
  final String label;
}

/// What the cashier typed, with any quantity in front: `3*milk` is three.
class PosQuery {
  const PosQuery(this.text, [this.quantity = 1]);

  factory PosQuery.parse(String raw) {
    final match = _withQuantity.firstMatch(raw.trim());
    if (match == null) return PosQuery(raw.trim());
    final quantity = int.parse(match.group(1)!);
    return PosQuery(match.group(2)!.trim(), quantity < 1 ? 1 : quantity);
  }

  static final _withQuantity = RegExp(r'^(\d{1,4})\s*\*\s*(.*)$');

  final String text;
  final int quantity;

  /// Long runs of digits are codes off a packet, not part of a name.
  bool get looksLikeCode => RegExp(r'^[0-9\-]{6,}$').hasMatch(text);
}

/// The products a counter can sell, grouped for quick picking.
class PosCatalog {
  PosCatalog({
    required this.products,
    Set<String> favourites = const {},
    Map<String, int> billsByProduct = const {},
  }) : _byId = {for (final p in products) p.id: p} {
    _best = products.where((p) => (billsByProduct[p.id] ?? 0) > 0).toList()
      ..sort((a, b) {
        final bills = billsByProduct[b.id]!.compareTo(billsByProduct[a.id]!);
        return bills != 0 ? bills : _byName(a, b);
      });
    if (_best.length > _bestLimit) _best = _best.sublist(0, _bestLimit);
    _favourites = products.where((p) => favourites.contains(p.id)).toList()
      ..sort(_byName);
    _all = [...products]..sort(_byName);
    for (final product in _all) {
      final name = product.bigCategoryName.trim();
      if (name.isEmpty) continue;
      _byCategory.putIfAbsent(name, () => []).add(product);
    }
  }

  static const _bestLimit = 24;

  /// Fewer than this is not a pattern yet, only the last few sales.
  static const _bestMinimum = 6;

  final List<ProductModel> products;
  final Map<String, ProductModel> _byId;
  late List<ProductModel> _best;
  late final List<ProductModel> _favourites;
  late final List<ProductModel> _all;
  final Map<String, List<ProductModel>> _byCategory = {};

  static int _byName(ProductModel a, ProductModel b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  ProductModel? byId(String id) => _byId[id];

  bool get hasBestSellers => _best.length >= _bestMinimum;

  late final List<PosSection> sections = [
    if (hasBestSellers) const PosSection(PosSection.best, 'Best sellers'),
    if (_favourites.isNotEmpty)
      const PosSection(PosSection.favourites, 'Favourites'),
    const PosSection(PosSection.all, 'All'),
    for (final name in _byCategory.keys.toList()..sort())
      PosSection(name, name),
  ];

  List<ProductModel> inSection(String id) => switch (id) {
    PosSection.best => hasBestSellers ? _best : _all,
    PosSection.favourites => _favourites.isEmpty ? _all : _favourites,
    PosSection.all => _all,
    _ => _byCategory[id] ?? _all,
  };

  String? _searched;
  List<ProductModel> _found = const [];

  static const _shownMatches = 60;

  /// Best matches first. The last answer is kept, because the list is redrawn
  /// on every change to the bill.
  List<ProductModel> search(String text) {
    if (text != _searched) {
      _searched = text;
      _found = _direct(text);
      // Ranking by similarity reads every word of every product. It forgives
      // spelling mistakes, so it is worth it when nothing matched as typed.
      if (_found.isEmpty) {
        _found = rankedProductsByBarcodeOrName(
          products,
          text,
          limit: _shownMatches,
        );
      }
    }
    return _found;
  }

  late final List<(ProductModel, String, String, String)> _index = [
    for (final p in _all)
      (
        p,
        p.name.toLowerCase(),
        compactProductToken(p.barcode),
        '${p.company} ${p.categoryWords} ${p.size}'.toLowerCase(),
      ),
  ];

  /// Products containing everything that was typed, in the order a cashier
  /// expects: the name starting with it, then a word in the name, then
  /// anywhere in the name, the barcode, and last the brand or category.
  List<ProductModel> _direct(String text) {
    final query = normalizeProductSearchText(text);
    if (query.isEmpty) return const [];
    final words = query.split(' ');
    final digits = compactProductToken(query);
    final ranks = List.generate(5, (_) => <ProductModel>[]);
    for (final (product, name, barcode, rest) in _index) {
      final int rank;
      if (name.startsWith(query)) {
        rank = 0;
      } else if (name.contains(' $query')) {
        rank = 1;
      } else if (words.every(name.contains)) {
        rank = 2;
      } else if (digits.length >= 3 && barcode.contains(digits)) {
        rank = 3;
      } else if (words.every((w) => name.contains(w) || rest.contains(w))) {
        rank = 4;
      } else {
        continue;
      }
      ranks[rank].add(product);
    }
    return ranks.expand((r) => r).take(_shownMatches).toList();
  }

  /// Every product carrying [code]. More than one means the same barcode was
  /// given to several products.
  List<ProductModel> withCode(String code) =>
      products.where((p) => productMatchesBarcodeScan(p, code)).toList();

  /// On how many bills each product appeared in the last [days].
  ///
  /// Bills rather than units: one customer buying forty of something says less
  /// about the next customer than forty customers buying one.
  static Map<String, int> billsPerProduct(
    Iterable<InvoiceModel> invoices, {
    required DateTime now,
    int days = 30,
  }) {
    final since = now.subtract(Duration(days: days));
    final counts = <String, int>{};
    for (final invoice in invoices) {
      if (!invoice.isSales || invoice.isDraft || invoice.isCancelled) continue;
      if (invoice.invoiceDate.isBefore(since)) continue;
      for (final id in {for (final item in invoice.items) item.productId}) {
        if (id.isNotEmpty) counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return counts;
  }
}
