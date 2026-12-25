import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/price_history_model.dart';
import '../models/product_model.dart';
import '../models/user_model.dart';
import '../services/change_book.dart';
import '../services/database_service.dart';
import '../services/shelf_book.dart';
import '../services/stats_cache.dart';
import '../utils/category_tree.dart';
import '../utils/error_helpers.dart';
import '../utils/name_order.dart';
import '../utils/product_search.dart';
import '../utils/stock_places.dart';

/// The orders a product list can be shown in.
abstract final class ProductSort {
  static const name = 'name';
  static const stockLow = 'quantity';
  static const stockHigh = 'quantity_desc';
  static const priceLow = 'price';
  static const priceHigh = 'price_desc';
  static const newest = 'newest';
  static const sellsMost = 'sells_most';
}

class ProductProvider extends ChangeNotifier {
  /// [database] is for tests.
  ProductProvider({DatabaseService? database})
    : _databaseService = database ?? DatabaseService();

  final DatabaseService _databaseService;
  final StatsCache _statsCache = StatsCache();

  /// Shared in-flight analytics load so [search] can await the same future as [initialize].
  Future<void>? _analyticsInFlight;

  /// Last-known counters seeded from [StatsCache] so Home can show real numbers
  /// the instant the shell paints — before the first Firestore page returns.
  /// Cleared as soon as authoritative data (even an empty result) arrives.
  int? _seedTotal;
  int? _seedLowStock;
  int? _seedOutOfStock;

  bool get _hasLiveProducts => _analyticsSource.isNotEmpty;

  /// True when Home has *something* real to show (live data or a cached seed),
  /// so stat tiles can render numbers instead of skeletons.
  bool get hasSeededStats =>
      _hasLiveProducts ||
      _seedTotal != null ||
      _seedLowStock != null ||
      _seedOutOfStock != null;

  String get companyId => _databaseService.companyId;

  List<ProductModel> _products = [];
  List<ProductModel> _filteredProducts = [];
  List<ProductModel> _lowStockProducts = [];
  // Starts true so the Home shell shows skeletons (not a "0" flash) on the
  // fast web path, before [initialize] has run. Cleared after the first page.
  bool _isLoading = true;
  String? _errorMessage;
  String? _warningMessage;
  String _searchQuery = '';
  String? _selectedCategoryId;
  String? _selectedLocation;
  String? _selectedCompany;
  String? _selectedSize;
  String? _selectedStockStatus;
  String? _selectedVendorId;
  String _sortBy = ProductSort.name;

  /// How many of each product sell in a day, for [ProductSort.sellsMost].
  Map<String, double> _perDay = const {};
  DateTime? _filterStartDate;
  DateTime? _filterEndDate;

  DocumentSnapshot? _lastDoc;
  bool _hasMoreProducts = true;
  bool _isLoadingMore = false;

  List<ProductModel>? _searchResults;
  List<ProductModel>? _searchResultsRaw;
  bool _isSearching = false;
  int _searchGeneration = 0;

  // --- Analytics (full product set for Dashboard/Reports) ---
  List<ProductModel>? _analyticsProducts;
  bool _isLoadingAnalytics = false;
  DateTime? _analyticsFetchedAt;
  static const int _analyticsCacheMinutes = 2;

  List<ProductModel> get _analyticsSource => _analyticsProducts ?? _products;
  bool get isLoadingAnalytics => _isLoadingAnalytics;
  bool get isAnalyticsLoaded => _analyticsProducts != null;
  DateTime? get analyticsFetchedAt => _analyticsFetchedAt;

  /// Full product set for Dashboard/Reports. Use this for analytics displays.
  ///
  /// Falls back to the paginated [_products] when the analytics pass has not
  /// run, so this is "the best we have", not "the whole catalog". Anything that
  /// must not miss a product — duplicate detection on import, matching on
  /// update, a bulk edit's selection list — has to await [fullCatalog] instead.
  List<ProductModel> get analyticsProducts => _analyticsSource;

  /// The whole catalog, loading it first if only a page is in memory.
  ///
  /// [allProducts] is one page of [DatabaseService.productsPageSize] (200), and
  /// `initialize()` drops back to a page every time it runs. Several screens
  /// read it as though it were everything: Excel import matched incoming rows
  /// against it to decide insert-vs-update, so a workspace past its first page
  /// created duplicates instead of updating; "Download for update" handed back
  /// a spreadsheet of the first 200 only; and the bulk editors could not select
  /// a product beyond that page.
  Future<List<ProductModel>> fullCatalog() async {
    await loadAnalytics();
    return _analyticsSource;
  }

  /// Whether [analyticsProducts] is currently the whole catalog rather than a
  /// page. Screens that read it during `build` gate on this.
  bool get isFullCatalogLoaded => _analyticsProducts != null;

  /// The rest could not be loaded, and what is here only stands in for it.
  /// Nothing may be called "all" then.
  bool get isOnlyPart => _onlyPart;
  bool _onlyPart = false;

  /// Some products are not in [analyticsProducts]: the rest is still coming, or it
  /// did not come. What is not found there may be in the shop all the same.
  bool get someAreMissing =>
      isOnlyPart || !isFullCatalogLoaded && hasMoreProducts;

  // --- Analytics cache ---
  Map<String, List<ProductModel>>? _cachedProductsByCategory;
  Map<String, int>? _cachedProductCountByCategory;
  Map<String, int>? _cachedLowStockByCategory;
  Map<String, int>? _cachedOutOfStockByCategory;
  List<ProductModel>? _cachedTopProductsByQuantity;
  Map<String, int>? _cachedLocationBreakdown;
  Map<String, int>? _cachedQuantityByLocation;
  Map<String, int>? _cachedQuantityByCategory;
  double? _cachedInventoryHealthScore;
  int? _cachedOutOfStockCount;
  int? _cachedLowStockCount;
  Map<String, List<ProductModel>>? _cachedProductsByVendor;
  Map<String, int>? _cachedCountByCategoryId;
  Map<String, int>? _cachedPiecesByPlace;

  void _invalidateAnalytics() {
    _facetCache.clear();
    _cachedProductsByCategory = null;
    _cachedProductCountByCategory = null;
    _cachedLowStockByCategory = null;
    _cachedOutOfStockByCategory = null;
    _cachedTopProductsByQuantity = null;
    _cachedLocationBreakdown = null;
    _cachedQuantityByLocation = null;
    _cachedQuantityByCategory = null;
    _cachedInventoryHealthScore = null;
    _cachedOutOfStockCount = null;
    _cachedLowStockCount = null;
    _cachedProductsByVendor = null;
    _cachedCountByCategoryId = null;
    _cachedPiecesByPlace = null;
  }

  List<ProductModel> get products => _searchResults ?? _filteredProducts;
  bool get isSearching => _isSearching;
  bool get isInSearchMode => _searchResults != null;
  List<ProductModel> get allProducts => _products;
  List<ProductModel> get lowStockProducts {
    if (_analyticsProducts != null) {
      return _analyticsProducts!.where((p) => p.needsReorder).toList();
    }
    return _lowStockProducts;
  }

  bool get isLoading => _isLoading;
  bool get hasMoreProducts => _hasMoreProducts;
  bool get isLoadingMore => _isLoadingMore;
  String? get errorMessage => _errorMessage;
  String? get warningMessage => _warningMessage;

  void setWarning(String message) {
    _warningMessage = message;
    notifyListeners();
  }

  void clearWarning() {
    _warningMessage = null;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  String get searchQuery => _searchQuery;
  String? get selectedCategoryId => _selectedCategoryId;
  String? get selectedLocation => _selectedLocation;
  String? get selectedCompany => _selectedCompany;
  String? get selectedSize => _selectedSize;
  String? get selectedStockStatus => _selectedStockStatus;
  String? get selectedVendorId => _selectedVendorId;
  String get sortBy => _sortBy;
  DateTime? get filterStartDate => _filterStartDate;
  DateTime? get filterEndDate => _filterEndDate;

  /// Distinct values collected from the catalog (and optionally the current
  /// search hits) for the filter sheets.
  ///
  /// These are read on every build of a filter sheet, so results are memoized
  /// against the *identity* of the two source lists. Both are replaced whole
  /// whenever they change, so an identity hit means the answer is still valid —
  /// no extra invalidation bookkeeping to keep in sync.
  final Map<String, (List<ProductModel>?, List<ProductModel>?, List<String>)>
  _facetCache = {};

  List<String> _facet(
    String key, {
    required bool includeSearchHits,
    required void Function(Set<String> into, ProductModel p) collect,
  }) {
    final source = _analyticsSource;
    final searchHits = includeSearchHits ? _searchResultsRaw : null;
    final cached = _facetCache[key];
    if (cached != null &&
        identical(cached.$1, source) &&
        identical(cached.$2, searchHits)) {
      return cached.$3;
    }
    final values = <String>{};
    for (final p in source) {
      collect(values, p);
    }
    if (searchHits != null) {
      for (final p in searchHits) {
        collect(values, p);
      }
    }
    final result = values.toList()..sort();
    _facetCache[key] = (source, searchHits, result);
    return result;
  }

  static void _collectStockedLocations(Set<String> into, ProductModel p) {
    into.addAll(p.shelves.keys);
  }

  static void _collectCompany(Set<String> into, ProductModel p) {
    if (p.company.isNotEmpty) into.add(p.company);
  }

  static void _collectSize(Set<String> into, ProductModel p) {
    if (p.size.isNotEmpty) into.add(p.size);
  }

  List<String> get availableLocations => _facet(
    'locations',
    includeSearchHits: false,
    collect: _collectStockedLocations,
  );

  /// Companies from products when Settings are empty. Includes search results.
  List<String> get availableCompaniesFromProducts =>
      _facet('companies', includeSearchHits: true, collect: _collectCompany);

  /// Sizes from products when Settings are empty. Includes search results.
  List<String> get availableSizesFromProducts =>
      _facet('sizes', includeSearchHits: true, collect: _collectSize);

  /// Locations from products when Settings are empty. Includes search results.
  List<String> get availableLocationsFromProducts => _facet(
    'locations+search',
    includeSearchHits: true,
    collect: _collectStockedLocations,
  );

  int get activeFilterCount {
    int count = 0;
    if (_selectedCategoryId != null) count++;
    if (_selectedCompany != null) count++;
    if (_selectedSize != null) count++;
    if (_selectedLocation != null) count++;
    if (_selectedStockStatus != null) count++;
    if (_selectedVendorId != null) count++;
    if (_filterStartDate != null || _filterEndDate != null) count++;
    return count;
  }

  bool get hasActiveFilters => activeFilterCount > 0 || _searchQuery.isNotEmpty;

  void filterByDateRange(DateTime? start, DateTime? end) {
    _filterStartDate = start;
    _filterEndDate = end;
    _applyFilters();
    notifyListeners();
  }

  void reset() {
    _products = [];
    _filteredProducts = [];
    _lowStockProducts = [];
    _isLoading = false;
    _errorMessage = null;
    _searchQuery = '';
    _selectedCategoryId = null;
    _selectedLocation = null;
    _selectedCompany = null;
    _selectedSize = null;
    _selectedStockStatus = null;
    _selectedVendorId = null;
    _sortBy = ProductSort.name;
    _filterStartDate = null;
    _filterEndDate = null;
    _lastDoc = null;
    _hasMoreProducts = true;
    _isLoadingMore = false;
    _searchResults = null;
    _searchResultsRaw = null;
    _isSearching = false;
    _searchGeneration = 0;
    _analyticsProducts = null;
    _onlyPart = false;
    _isLoadingAnalytics = false;
    _analyticsFetchedAt = null;
    _seedTotal = null;
    _seedLowStock = null;
    _seedOutOfStock = null;
    _invalidateAnalytics();
    notifyListeners();
  }

  /// Puts [products] in place as if the whole catalogue had just arrived, so
  /// tests go through the real filtering, sorting and counting.
  @visibleForTesting
  void debugLoad(List<ProductModel> products) {
    _products = products;
    _analyticsProducts = products;
    _hasMoreProducts = false;
    _isLoading = false;
    _afterLocalCatalogChange();
  }

  /// Loads the first product page quickly.
  ///
  /// [loadFullCatalog] controls whether the full-catalog analytics fetch is
  /// kicked off here. During staggered startup the shell schedules analytics in
  /// a later background phase (so Home is never blocked on the full catalog),
  /// so it passes `false`. Manual refreshes pass `true` to refresh everything.
  Future<void> initialize({
    required String companyId,
    bool loadFullCatalog = true,
  }) async {
    _databaseService.setCompanyId(companyId);

    _errorMessage = null;
    _products = [];
    _analyticsProducts = null;
    _onlyPart = false;
    _analyticsFetchedAt = null;
    _lastDoc = null;
    _hasMoreProducts = true;
    _isLoading = true;

    // Seed last-known counters so the Home shell shows real numbers before the
    // first page returns. Reconciled (and cleared) the moment data arrives.
    final cached = await _statsCache.readProductStats(companyId);
    if (cached != null) {
      _seedTotal = cached.total;
      _seedLowStock = cached.lowStock;
      _seedOutOfStock = cached.outOfStock;
    }
    notifyListeners();

    try {
      // Load first page quickly for immediate UI rendering.
      final result = await _databaseService
          .getProductsPage(limit: DatabaseService.productsPageSize)
          .timeout(const Duration(seconds: 15));
      _products = result.products;
      _lastDoc = result.lastDoc;
      _hasMoreProducts = result.hasMore;
      _lowStockProducts = _products.where((p) => p.needsReorder).toList();
      // Authoritative page data is in — stop using the seed fallback.
      _seedTotal = null;
      _seedLowStock = null;
      _seedOutOfStock = null;
      _invalidateAnalytics();
      _applyFilters();
      if (!_hasMoreProducts) {
        // The first page *was* the whole catalog, so the analytics pass that
        // follows would re-read every one of these documents. Adopt the page
        // as the analytics set instead — most workspaces then load their
        // products exactly once per startup.
        _analyticsProducts = _products;
        _analyticsFetchedAt = DateTime.now();
        _lastDoc = null;
        unawaited(
          _statsCache.saveProductStats(
            companyId,
            total: _products.length,
            lowStock: _products.where((p) => p.isLowStock).length,
            outOfStock: _products.where((p) => p.isOutOfStock).length,
          ),
        );
      }
    } catch (error) {
      _errorMessage = friendlyError(
        error,
        fallback: 'Could not load products.',
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    // Full product set for accurate analytics. Non-blocking — dashboard/reports
    // use _analyticsSource which falls back to the first page until it arrives.
    if (loadFullCatalog) loadAnalytics();
  }

  Future<void> loadMoreProducts() async {
    // The whole of it was asked for once and did not come. "Show more" did
    // nothing after that.
    if (_onlyPart) return loadAnalytics(force: true);
    // Skip if full dataset already loaded via loadAnalytics().
    if (_analyticsProducts != null) return;
    if (!_hasMoreProducts || _isLoadingMore || _lastDoc == null) return;

    _isLoadingMore = true;
    notifyListeners();

    try {
      final result = await _databaseService.getProductsPage(
        limit: DatabaseService.productsPageSize,
        startAfter: _lastDoc,
      );
      // If analytics loaded while we were fetching, skip merging to avoid dupes.
      if (_analyticsProducts != null) return;
      _products = [..._products, ...result.products];
      _lowStockProducts = _products.where((p) => p.needsReorder).toList();
      _lastDoc = result.lastDoc;
      _hasMoreProducts = result.hasMore;
      _invalidateAnalytics();
      _applyFilters();
    } catch (error) {
      _errorMessage = friendlyError(
        error,
        fallback: 'Could not load more products.',
      );
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  /// Loads everything anew. What was searched for is searched for again: the
  /// words are still in the box, and the whole shop under them was taken for
  /// what they had found.
  Future<void> refreshProducts() async {
    final words = _searchQuery;
    _searchQuery = '';
    _searchResults = null;
    _searchResultsRaw = null;
    _lastDoc = null;
    _hasMoreProducts = true;
    _analyticsProducts = null;
    _analyticsFetchedAt = null;
    await initialize(companyId: _databaseService.companyId);
    if (words.isNotEmpty && _searchQuery.isEmpty) await search(words);
  }

  /// Re-fetches only the given products and patches them in place so stock/hold
  /// changes reflect immediately — without resetting the whole list (which
  /// flickers, loses pagination/scroll, and can briefly drop a held product
  /// that lives beyond the first page). Call this after hold / unhold /
  /// dispatch operations so the products page updates instantly.
  Future<void> refreshProductsByIds(Iterable<String> ids) async {
    final unique = ids.where((id) => id.isNotEmpty).toSet();
    if (unique.isEmpty) return;

    // Fetched in parallel — these are independent document reads, and doing
    // them one at a time made a multi-product patch as slow as its round trips.
    // Individual failures are tolerated: patch whatever we could refresh.
    final results = await Future.wait(
      unique.map(
        (id) => _databaseService.getProduct(id).catchError((Object _) => null),
      ),
    );
    final fetched = results.whereType<ProductModel>().toList();
    if (fetched.isEmpty) return;

    final byId = {for (final p in fetched) p.id: p};
    List<ProductModel> patch(List<ProductModel> list) =>
        list.map((p) => byId[p.id] ?? p).toList();

    _products = patch(_products);
    if (_analyticsProducts != null) {
      _analyticsProducts = patch(_analyticsProducts!);
    }
    if (_searchResultsRaw != null) {
      _searchResultsRaw = patch(_searchResultsRaw!);
    }
    if (_searchResults != null) {
      _searchResults = patch(_searchResults!);
    }
    _afterLocalCatalogChange();
  }

  /// Pulls a freshly created product into the loaded lists.
  ///
  /// Falls back to a full reload while pagination is still active: the new row
  /// could also arrive in a later page, and inserting it locally as well would
  /// duplicate it. Once the full catalog is loaded (the normal steady state)
  /// there are no further pages, so a local insert is safe and avoids
  /// re-fetching everything for a single add.
  Future<void> _insertProductById(String id) async {
    if (id.isEmpty || _analyticsProducts == null) {
      await refreshProducts();
      return;
    }
    ProductModel? product;
    try {
      product = await _databaseService.getProduct(id);
    } catch (_) {
      // Fall back to a reload if the read-back fails.
    }
    if (product == null) {
      await refreshProducts();
      return;
    }
    _products = [..._products, product];
    _analyticsProducts = [...?_analyticsProducts, product];
    _afterLocalCatalogChange();
  }

  /// Shows products that were changed or made somewhere else in the app, like the
  /// new ones that came with a delivery.
  Future<void> bringIn(Iterable<String> ids) async {
    final known = {for (final p in _analyticsSource) p.id};
    final wanted = ids.where((id) => id.isNotEmpty).toSet();
    await refreshProductsByIds(wanted.where(known.contains));
    for (final id in wanted.difference(known)) {
      await _insertProductById(id);
    }
  }

  /// Drops a deleted product from every loaded list. Safe regardless of
  /// pagination — removing an id can never duplicate a row.
  void _removeProductLocally(String productId) {
    bool notIt(ProductModel p) => p.id != productId;
    _products = _products.where(notIt).toList();
    if (_analyticsProducts != null) {
      _analyticsProducts = _analyticsProducts!.where(notIt).toList();
    }
    if (_searchResultsRaw != null) {
      _searchResultsRaw = _searchResultsRaw!.where(notIt).toList();
    }
    if (_searchResults != null) {
      _searchResults = _searchResults!.where(notIt).toList();
    }
    _afterLocalCatalogChange();
  }

  /// Recomputes the derived lists and republishes after an in-place edit.
  void _afterLocalCatalogChange() {
    _lowStockProducts = _products.where((p) => p.needsReorder).toList();
    _invalidateAnalytics();
    _applyFilters();
    notifyListeners();
  }

  /// Clears analytics cache so next loadAnalytics fetches fresh data.
  /// Call after stock operations (in/out/transfer/damage) to keep counts accurate.
  void invalidateAnalytics() {
    _analyticsProducts = null;
    _analyticsFetchedAt = null;
    _invalidateAnalytics();
    notifyListeners();
  }

  /// Applies stock counts already known from a write, so a sale shows at once
  /// without reading the catalogue again. The counter used to reload every
  /// product twice per sale.
  void applyStock(Map<String, Map<String, int>> locationsByProduct) {
    if (locationsByProduct.isEmpty) return;
    ProductModel patch(ProductModel product) {
      final counts = locationsByProduct[product.id];
      return counts == null
          ? product
          : product.copyWith(
              quantity: counts.values.fold<int>(0, (a, b) => a + b),
              locationQuantities: counts,
            );
    }

    final whole = identical(_products, _analyticsProducts);
    _products = _products.map(patch).toList();
    _analyticsProducts = whole
        ? _products
        : _analyticsProducts?.map(patch).toList();
    _lowStockProducts = _products.where((p) => p.needsReorder).toList();
    _invalidateAnalytics();
    _applyFilters();
    notifyListeners();
  }

  /// The products that still name a place by what it was called before.
  List<String> get withOldPlace => [
    for (final p in _analyticsSource)
      if (p.hasOldPlace) p.id,
  ];

  /// [ids] are written anew under the names of today, so they are here too. How
  /// many there are of each has not changed.
  void takeNewPlaces(Set<String> ids) {
    ProductModel patch(ProductModel p) =>
        ids.contains(p.id) && p.hasOldPlace ? p.copyWith() : p;
    List<ProductModel> all(List<ProductModel> list) => list.map(patch).toList();
    final whole = identical(_products, _analyticsProducts);
    _products = all(_products);
    _analyticsProducts = whole
        ? _products
        : switch (_analyticsProducts) {
            final list? => all(list),
            null => null,
          };
    _searchResultsRaw = switch (_searchResultsRaw) {
      final list? => all(list),
      null => null,
    };
    _searchResults = switch (_searchResults) {
      final list? => all(list),
      null => null,
    };
    _afterLocalCatalogChange();
  }

  /// A place has another name now. The lists are the same, and everything that
  /// was worked out from them by place is not.
  void readPlacesAnew() => _afterLocalCatalogChange();

  /// Shows new values of some fields in every loaded list, without reading the
  /// catalogue again.
  ///
  /// After a change to many products all of them used to be loaded anew. The list
  /// was empty for a moment and back at its top, and it had forgotten what was
  /// searched for while the words still stood in the box: the next "All" meant
  /// the whole shop.
  void applyFields(Map<String, Map<String, Object?>> changes) {
    if (changes.isEmpty) return;
    ProductModel patch(ProductModel product) {
      final fields = changes[product.id];
      return fields == null
          ? product
          : ProductModel.fromMap({...product.toMap(), ...fields}, product.id);
    }

    List<ProductModel> all(List<ProductModel> list) => list.map(patch).toList();
    _products = all(_products);
    _analyticsProducts = switch (_analyticsProducts) {
      final list? => all(list),
      null => null,
    };
    _searchResultsRaw = switch (_searchResultsRaw) {
      final list? => all(list),
      null => null,
    };
    _searchResults = switch (_searchResults) {
      final list? => all(list),
      null => null,
    };
    _afterLocalCatalogChange();
  }

  /// Says that [product] is finished, whatever the app counts, or with [by] null
  /// that it is not. It stands on the list to buy with the name of who said it.
  ///
  /// It shows at once and is sent when there is internet: at the counter nobody
  /// waits for a server to say what the shelf shows.
  Future<bool> sayFinished(
    ProductModel product, {
    required UserModel? by,
  }) async {
    final now = by == null ? null : Timestamp.now();
    Map<String, Object?> said(Object? at, String? id, String? name) => {
      'finishedAt': at,
      'finishedBy': id,
      'finishedByName': name,
    };
    final before = product.finishedAt;
    applyFields({product.id: said(now, by?.uid, by?.name)});
    try {
      await _databaseService.patchProducts({
        product.id: {
          for (final MapEntry(:key, :value) in said(
            now,
            by?.uid,
            by?.name,
          ).entries)
            key: value ?? FieldValue.delete(),
        },
      });
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not write this down.');
      applyFields({
        product.id: said(
          before == null ? null : Timestamp.fromDate(before),
          product.finishedBy,
          product.finishedByName,
        ),
      });
      return false;
    }
  }

  /// What was changed for many products at once.
  ChangeBook get changeBook => ChangeBook(
    companyId: _databaseService.companyId,
    firestore: _databaseService.firestore,
  );

  /// Changes many products in one go, in a way that can be put back. See
  /// [ChangeBook.change]. Null when it did not work; [errorMessage] says why,
  /// also when only the first part of it went through.
  Future<ChangeOutcome?> changeMany({
    required String kind,
    required String title,
    required Iterable<String> productIds,
    required Map<String, Object?>? Function(String id, Map<String, dynamic> now)
    next,
    required String userId,
    required String userName,
    String? changeId,
    void Function(int done, int all)? onStep,
  }) => _changing(
    () => changeBook.change(
      kind: kind,
      title: title,
      productIds: productIds,
      next: next,
      userId: userId,
      userName: userName,
      changeId: changeId,
      onStep: onStep,
    ),
  );

  /// Gives the products of a change what they had before it.
  Future<ChangeOutcome?> putBackChange(
    String changeId, {
    required String userId,
    required String userName,
  }) => _changing(() async {
    // With the shelf the goods stood on, when that is gone since. For all other
    // changes it does what the book does.
    final book = ShelfBook(
      companyId: _databaseService.companyId,
      firestore: _databaseService.firestore,
    );
    final back = await book.putBack(
      changeId,
      userId: userId,
      userName: userName,
    );
    return back.goods;
  });

  Future<ChangeOutcome?> _changing(
    Future<ChangeOutcome> Function() change,
  ) async {
    _errorMessage = null;
    try {
      final done = await change();
      if (done.interrupted case final error?) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not change all of them.',
        );
      }
      applyFields(done.changed);
      for (final id in done.returned) {
        await _insertProductById(id);
      }
      return done;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not change products.');
      notifyListeners();
      return null;
    }
  }

  /// Fetches the full product set for accurate analytics/reports.
  /// Cached for 2 minutes to avoid redundant fetches.
  /// Called automatically by initialize() and manually after stock operations.
  /// Loads the full catalog used for analytics.
  ///
  /// Pass [force] to bypass the time-based cache. That matters after something
  /// outside this provider changes stock — the AI assistant writes to Firestore
  /// directly, and without a forced reload the change is real but the app keeps
  /// showing the cached quantity.
  Future<void> loadAnalytics({bool force = false}) async {
    // On the fast startup path the Home shell can mount (and request analytics)
    // before this provider has been scoped to a company. Bail out quietly —
    // the staggered init's background phase calls this again once bound.
    if (_databaseService.companyId.isEmpty) return;
    final now = DateTime.now();
    if (!force &&
        _analyticsProducts != null &&
        _analyticsFetchedAt != null &&
        now.difference(_analyticsFetchedAt!).inMinutes <
            _analyticsCacheMinutes) {
      return;
    }
    if (force) _analyticsFetchedAt = null;

    _analyticsInFlight ??= _loadAnalyticsBody().whenComplete(() {
      _analyticsInFlight = null;
    });
    await _analyticsInFlight!;
  }

  Future<void> _loadAnalyticsBody() async {
    final loadForCompany = _databaseService.companyId;
    _isLoadingAnalytics = true;
    notifyListeners();
    try {
      final products = await _databaseService.getAllProductsOnce().timeout(
        const Duration(seconds: 15),
      );
      if (_databaseService.companyId != loadForCompany) return;
      _products = products;
      _analyticsProducts = products;
      _onlyPart = false;
      _analyticsFetchedAt = DateTime.now();
      _lowStockProducts = products.where((p) => p.needsReorder).toList();
      _lastDoc = null;
      _hasMoreProducts = false;
      _seedTotal = null;
      _seedLowStock = null;
      _seedOutOfStock = null;
      _invalidateAnalytics();
      // Persist authoritative counters so the next cold start can paint them
      // before Firestore returns. Fire-and-forget; never blocks the UI.
      unawaited(
        _statsCache.saveProductStats(
          loadForCompany,
          total: products.length,
          lowStock: products.where((p) => p.isLowStock).length,
          outOfStock: products.where((p) => p.isOutOfStock).length,
        ),
      );
    } catch (e) {
      if (_databaseService.companyId != loadForCompany) return;
      // Fall back to whatever is already loaded so dashboard isn't empty.
      // Always set _analyticsProducts so isAnalyticsLoaded becomes true and
      // the UI stops showing loading spinners.
      _analyticsProducts = List.from(_products);
      _onlyPart = _hasMoreProducts;
      _invalidateAnalytics();
    } finally {
      _isLoadingAnalytics = false;
      if (_databaseService.companyId == loadForCompany) {
        _applyFilters();
      }
      notifyListeners();
    }
  }

  Future<void> search(String query) async {
    if (_searchQuery == query) return;
    _searchQuery = query;
    _searchResults = null;
    _searchResultsRaw = null;
    _searchGeneration++;
    final generation = _searchGeneration;
    _applyFilters();
    if (_searchQuery.length >= 2) {
      _isSearching = true;
      notifyListeners();
      try {
        _errorMessage = null;
        await loadAnalytics();
        if (_searchGeneration != generation) return;

        final catalog = analyticsProducts;
        // All of them. It used to stop at 150 without a word: filters then
        // looked only among those, and "pick all" left the rest out.
        final ranked = searchProductsRanked(
          catalog,
          _searchQuery,
          limit: catalog.length,
        );
        if (_searchGeneration != generation) return;

        final results = ranked.map((r) => r.product).toList();
        _searchResultsRaw = results;
        _searchResults = _applyNonSearchFilters(results);
        _applySortToSearchResultsIfNeeded();
      } catch (e) {
        if (_searchGeneration != generation) return;
        _searchResultsRaw = [];
        _searchResults = [];
        _errorMessage = friendlyError(e, fallback: 'Search failed.');
      } finally {
        if (_searchGeneration == generation) {
          _isSearching = false;
          notifyListeners();
        }
      }
    } else {
      notifyListeners();
    }
  }

  List<ProductModel> _applyNonSearchFilters(Iterable<ProductModel> input) {
    Iterable<ProductModel> result = input;
    if (_selectedCategoryId != null) {
      // Whoever asks for "Biscuits" means its small shelves too.
      final within = CategoryTree.now.within(_selectedCategoryId!);
      result = result.where((p) => within.contains(p.categoryId));
    }
    if (_selectedCompany != null) {
      final companyLower = _selectedCompany!.toLowerCase();
      result = result.where((p) => p.company.toLowerCase() == companyLower);
    }
    if (_selectedSize != null) {
      final sizeLower = _selectedSize!.toLowerCase();
      result = result.where((p) => p.size.toLowerCase() == sizeLower);
    }
    if (_selectedLocation != null) {
      final locLower = _selectedLocation!.toLowerCase();
      result = result.where(
        (p) => p.locationQuantities.entries.any(
          (e) => e.key.toLowerCase() == locLower && e.value > 0,
        ),
      );
    }
    if (_selectedStockStatus != null) {
      switch (_selectedStockStatus) {
        case 'in_stock':
          result = result.where((p) => p.isInStock);
          break;
        case 'low_stock':
          result = result.where((p) => p.isLowStock);
          break;
        case 'out_of_stock':
          result = result.where((p) => p.isOutOfStock);
          break;
      }
    }
    if (_selectedVendorId != null) {
      result = result.where(
        (p) =>
            p.preferredVendorId == _selectedVendorId ||
            p.lastVendorId == _selectedVendorId,
      );
    }
    if (_filterStartDate != null) {
      final start = DateTime(
        _filterStartDate!.year,
        _filterStartDate!.month,
        _filterStartDate!.day,
      );
      result = result.where((p) => !p.createdAt.isBefore(start));
    }
    if (_filterEndDate != null) {
      final endExclusive = DateTime(
        _filterEndDate!.year,
        _filterEndDate!.month,
        _filterEndDate!.day + 1,
      );
      result = result.where((p) => p.createdAt.isBefore(endExclusive));
    }
    return result.toList();
  }

  static int _byName(ProductModel a, ProductModel b) =>
      compareNames(a.name, b.name);

  /// [order], with names deciding between equals so rows never swap places.
  static Comparator<ProductModel> _then(Comparator<ProductModel> order) =>
      (a, b) {
        final first = order(a, b);
        return first != 0 ? first : _byName(a, b);
      };

  void _sortProductList(List<ProductModel> list) {
    switch (_sortBy) {
      case ProductSort.stockLow:
        list.sort(_then((a, b) => a.availableQuantity - b.availableQuantity));
      case ProductSort.stockHigh:
        list.sort(_then((a, b) => b.availableQuantity - a.availableQuantity));
      case ProductSort.priceLow:
        list.sort(_then((a, b) => a.sellingPrice.compareTo(b.sellingPrice)));
      case ProductSort.priceHigh:
        list.sort(_then((a, b) => b.sellingPrice.compareTo(a.sellingPrice)));
      case ProductSort.newest:
        list.sort(_then((a, b) => b.createdAt.compareTo(a.createdAt)));
      case ProductSort.sellsMost:
        double sells(ProductModel p) => _perDay[p.id] ?? 0;
        list.sort(_then((a, b) => sells(b).compareTo(sells(a))));
      default:
        list.sort(_byName);
    }
  }

  /// Search results are ranked by relevance when sort is [name]; other sorts reorder hits.
  void _applySortToSearchResultsIfNeeded() {
    if (_searchResults == null || _searchResults!.isEmpty) return;
    if (_sortBy != ProductSort.name) {
      _sortProductList(_searchResults!);
    }
  }

  void filterByCategory(String? categoryId) {
    if (_selectedCategoryId == categoryId) return;
    _selectedCategoryId = categoryId;
    _applyFilters();
    notifyListeners();
  }

  void filterByCompany(String? company) {
    if (_selectedCompany == company) return;
    _selectedCompany = company;
    _applyFilters();
    notifyListeners();
  }

  void filterBySize(String? size) {
    if (_selectedSize == size) return;
    _selectedSize = size;
    _applyFilters();
    notifyListeners();
  }

  void filterByLocation(String? location) {
    if (_selectedLocation == location) return;
    _selectedLocation = location;
    _applyFilters();
    notifyListeners();
  }

  void filterByStockStatus(String? status) {
    if (_selectedStockStatus == status) return;
    _selectedStockStatus = status;
    _applyFilters();
    notifyListeners();
  }

  void filterByVendor(String? vendorId) {
    if (_selectedVendorId == vendorId) return;
    _selectedVendorId = vendorId;
    _applyFilters();
    notifyListeners();
  }

  Map<String, List<ProductModel>> get productsByVendor {
    if (_cachedProductsByVendor != null) return _cachedProductsByVendor!;
    final map = <String, List<ProductModel>>{};
    for (final p in _analyticsSource) {
      if (p.preferredVendorId.isNotEmpty) {
        final key = p.preferredVendorName.isNotEmpty
            ? p.preferredVendorName
            : p.preferredVendorId;
        map.putIfAbsent(key, () => []).add(p);
      }
    }
    _cachedProductsByVendor = map;
    return map;
  }

  /// [perDay] is only read for [ProductSort.sellsMost].
  void sortProducts(String sortBy, {Map<String, double> perDay = const {}}) {
    if (_sortBy == sortBy && sortBy != ProductSort.sellsMost) return;
    _sortBy = sortBy;
    _perDay = perDay;
    _applyFilters();
    notifyListeners();
  }

  void clearFilters() {
    _searchQuery = '';
    _searchResults = null;
    _searchResultsRaw = null;
    _selectedCategoryId = null;
    _selectedCompany = null;
    _selectedSize = null;
    _selectedLocation = null;
    _selectedStockStatus = null;
    _selectedVendorId = null;
    _filterStartDate = null;
    _filterEndDate = null;
    _applyFilters();
    notifyListeners();
  }

  /// True when [p] matches the free-text query typed into the products search
  /// field. Kept separate from [_applyNonSearchFilters] because server-ranked
  /// search results have already been matched and must not be re-filtered.
  bool _matchesQuery(ProductModel p, String query) =>
      p.name.toLowerCase().contains(query) ||
      p.categoryWords.toLowerCase().contains(query) ||
      p.company.toLowerCase().contains(query) ||
      p.size.toLowerCase().contains(query) ||
      p.locations.any((l) => l.toLowerCase().contains(query)) ||
      p.description.toLowerCase().contains(query);

  void _applyFilters() {
    Iterable<ProductModel> result = _analyticsSource;

    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      result = result.where((p) => _matchesQuery(p, query));
    }

    final filtered = _applyNonSearchFilters(result);

    // When server search results exist, apply non-search filters to them
    // instead of replacing with local data.
    if (_searchResultsRaw != null && _searchQuery.length >= 2) {
      _searchResults = _applyNonSearchFilters(_searchResultsRaw!);
      _applySortToSearchResultsIfNeeded();
    }

    _sortProductList(filtered);
    _filteredProducts = filtered;
  }

  Future<bool> addProduct(ProductModel product) async =>
      await createProduct(product) != null;

  /// Adds [product] and returns its id, or null when it could not be saved.
  /// See [DatabaseService.addProduct] for [recordOpeningStock].
  Future<String?> createProduct(
    ProductModel product, {
    bool recordOpeningStock = false,
  }) async {
    try {
      _errorMessage = null;
      final id = await _databaseService.addProduct(
        product,
        recordOpeningStock: recordOpeningStock,
      );
      // A new product is not in any loaded list yet, so pull just this one in
      // rather than re-fetching the whole catalog (which drops pagination and
      // flashes the list empty).
      await _insertProductById(id);
      return id;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not add product.');
      notifyListeners();
      return null;
    }
  }

  /// Saves an edit. With [original], only the fields changed since it are
  /// written — see [DatabaseService.updateProduct].
  Future<bool> updateProduct(
    ProductModel product, {
    ProductModel? original,
  }) async {
    try {
      _errorMessage = null;
      final before = original ?? productById(product.id);
      await _databaseService.updateProduct(product, original: original);
      _notePrices(
        {product.id: ?before},
        {product.id: (product.costPrice, product.sellingPrice, product.mrp)},
        userId: product.updatedBy,
        userName: product.updatedByName,
      );
      await refreshProductsByIds([product.id]);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not update product.');
      notifyListeners();
      return false;
    }
  }

  /// Writes down what a price was before it changed.
  ///
  /// Price changes had a page of their own and nothing on it: only prices that
  /// came in with a supplier's bill were ever recorded. Not waited for, and a
  /// failure is let go, since the price itself is saved by then.
  void _notePrices(
    Map<String, ProductModel> before,
    Map<String, (double cost, double selling, double mrp)> after, {
    required String userId,
    required String userName,
  }) {
    if (userId.isEmpty) return;
    final now = DateTime.now();
    final changes = <PriceHistoryModel>[];
    after.forEach((id, prices) {
      final was = before[id];
      if (was == null) return;
      for (final (field, old, next) in [
        ('costPrice', was.costPrice, prices.$1),
        ('sellingPrice', was.sellingPrice, prices.$2),
        ('mrp', was.mrp, prices.$3),
      ]) {
        if ((next - old).abs() < 0.001) continue;
        changes.add(
          PriceHistoryModel(
            id: '',
            productId: id,
            productName: was.name,
            field: field,
            oldValue: old,
            newValue: next,
            changedBy: userId,
            changedByName: userName,
            timestamp: now,
          ),
        );
      }
    });
    if (changes.isEmpty) return;
    unawaited(
      _databaseService.addPriceHistories(changes).catchError((Object e) {
        debugPrint('Could not write down a price change: $e');
      }),
    );
  }

  /// True when it is gone. [undoDelete] brings the last one back.
  Future<bool> deleteProduct(
    String productId, {
    required String userId,
    required String userName,
  }) async {
    try {
      _errorMessage = null;
      _lastDeletion = await _databaseService.deleteProduct(
        productId,
        userId: userId,
        userName: userName,
      );
      _removeProductLocally(productId);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not delete product.');
      notifyListeners();
      return false;
    }
  }

  String? _lastDeletion;

  /// Brings the product back that was deleted last, with its stock and all.
  Future<bool> undoDelete({
    required String userId,
    required String userName,
  }) async {
    final last = _lastDeletion;
    if (last == null) return false;
    final back = await putBackChange(last, userId: userId, userName: userName);
    return back != null;
  }

  Future<int> bulkAddProducts(
    List<ProductModel> products, {
    required String userId,
    required String userName,
  }) async {
    _errorMessage = null;
    try {
      final productsWithAudit = products
          .map((p) => p.copyWith(createdBy: userId, createdByName: userName))
          .toList();
      final count = await _databaseService.bulkAddProducts(productsWithAudit);
      // Reload so newly imported products (and updated counts) appear without a
      // manual refresh — matching the add/edit/delete and bulkUpdate paths.
      await refreshProducts();
      return count;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not import products.');
      notifyListeners();
      rethrow;
    }
  }

  /// Applies edits to many products.
  ///
  /// [includeStock] is for the Excel import only, where the merged quantity is
  /// the intended new value. Everything else (bulk edit, the Excel *update*
  /// screen) must leave it false so a stale snapshot cannot revert stock
  /// movements or zero reservations made since it was loaded.
  Future<int> bulkUpdateProducts(
    List<ProductModel> products, {
    required String userId,
    required String userName,
    bool includeStock = false,
  }) async {
    _errorMessage = null;
    try {
      final now = DateTime.now();
      final productsWithAudit = products
          .map(
            (p) => p.copyWith(
              updatedBy: userId,
              updatedByName: userName,
              updatedAt: now,
            ),
          )
          .toList();
      final before = {for (final p in products) p.id: ?productById(p.id)};
      final count = await _databaseService.bulkUpdateProducts(
        productsWithAudit,
        includeStock: includeStock,
      );
      _notePrices(
        before,
        {for (final p in products) p.id: (p.costPrice, p.sellingPrice, p.mrp)},
        userId: userId,
        userName: userName,
      );
      await refreshProducts();
      return count;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not update products.');
      notifyListeners();
      rethrow;
    }
  }

  // --- Dashboard stats (use _analyticsSource for correct totals) ---
  // While no live products are loaded yet, fall back to the cached seed so the
  // Home shell shows real numbers immediately, then reconciles when data lands.
  int get totalProducts =>
      _hasLiveProducts ? _analyticsSource.length : (_seedTotal ?? 0);

  int get lowStockCount {
    if (!_hasLiveProducts) return _seedLowStock ?? 0;
    return _cachedLowStockCount ??= _analyticsSource
        .where((p) => p.isLowStock)
        .length;
  }

  int get outOfStockCount {
    if (!_hasLiveProducts) return _seedOutOfStock ?? 0;
    if (_cachedOutOfStockCount != null) {
      return _cachedOutOfStockCount!;
    }
    _cachedOutOfStockCount = _analyticsSource
        .where((p) => p.isOutOfStock)
        .length;
    return _cachedOutOfStockCount!;
  }

  /// The product with [id] as last loaded, or null.
  ///
  /// Looks through everything in memory. [allProducts] alone is one page until
  /// the whole catalogue has arrived, and the product page called anything past
  /// it "not found".
  ProductModel? productById(String id) {
    if (id.isEmpty) return null;
    for (final list in [_analyticsSource, _products, ?_searchResultsRaw]) {
      for (final p in list) {
        if (p.id == id) return p;
      }
    }
    return null;
  }

  /// How many pieces lie under each name of a place.
  Map<String, int> get piecesByPlace => _cachedPiecesByPlace ??= () {
    final pieces = <String, int>{};
    for (final p in _analyticsSource) {
      for (final MapEntry(key: place, value: count)
          in p.locationQuantities.entries) {
        if (count > 0) pieces[place] = (pieces[place] ?? 0) + count;
      }
    }
    return pieces;
  }();

  /// How many products are in each category, by category id.
  Map<String, int> get countByCategoryId => _cachedCountByCategoryId ??= () {
    final counts = <String, int>{};
    for (final p in _analyticsSource) {
      counts[p.categoryId] = (counts[p.categoryId] ?? 0) + 1;
    }
    return counts;
  }();

  // --- Category analytics (cached) ---

  Map<String, List<ProductModel>> get productsByCategory {
    if (_cachedProductsByCategory != null) {
      return _cachedProductsByCategory!;
    }
    final map = <String, List<ProductModel>>{};
    for (final p in _analyticsSource) {
      final cat = p.categoryName.isNotEmpty ? p.categoryName : 'No category';
      map.putIfAbsent(cat, () => []).add(p);
    }
    _cachedProductsByCategory = map;
    return map;
  }

  Map<String, int> get productCountByCategory {
    if (_cachedProductCountByCategory != null) {
      return _cachedProductCountByCategory!;
    }
    _cachedProductCountByCategory = productsByCategory.map(
      (key, value) => MapEntry(key, value.length),
    );
    return _cachedProductCountByCategory!;
  }

  Map<String, int> get lowStockByCategory {
    if (_cachedLowStockByCategory != null) {
      return _cachedLowStockByCategory!;
    }
    final map = <String, int>{};
    for (final entry in productsByCategory.entries) {
      map[entry.key] = entry.value.where((p) => p.isLowStock).length;
    }
    _cachedLowStockByCategory = map;
    return map;
  }

  Map<String, int> get outOfStockByCategory {
    if (_cachedOutOfStockByCategory != null) {
      return _cachedOutOfStockByCategory!;
    }
    final map = <String, int>{};
    for (final entry in productsByCategory.entries) {
      map[entry.key] = entry.value.where((p) => p.isOutOfStock).length;
    }
    _cachedOutOfStockByCategory = map;
    return map;
  }

  List<ProductModel> get topProductsByQuantity {
    if (_cachedTopProductsByQuantity != null) {
      return _cachedTopProductsByQuantity!;
    }
    final sorted = List<ProductModel>.from(_analyticsSource)
      ..sort((a, b) => b.quantity.compareTo(a.quantity));
    _cachedTopProductsByQuantity = sorted.take(10).toList();
    return _cachedTopProductsByQuantity!;
  }

  Map<String, int> get locationBreakdown {
    if (_cachedLocationBreakdown != null) {
      return _cachedLocationBreakdown!;
    }
    final map = <String, int>{};
    for (final p in _analyticsSource) {
      for (final entry in p.locationQuantities.entries) {
        if (entry.value > 0) map[entry.key] = (map[entry.key] ?? 0) + 1;
      }
    }
    _cachedLocationBreakdown = map;
    return map;
  }

  Map<String, int> get quantityByLocation {
    if (_cachedQuantityByLocation != null) {
      return _cachedQuantityByLocation!;
    }
    final map = <String, int>{};
    for (final p in _analyticsSource) {
      for (final entry in p.locationQuantities.entries) {
        if (entry.value > 0) {
          final place = placeWords(entry.key);
          map[place] = (map[place] ?? 0) + entry.value;
        }
      }
    }
    _cachedQuantityByLocation = map;
    return map;
  }

  /// On-hand quantity summed per category (uncategorized products roll up
  /// under 'General'), for the analytics charts.
  Map<String, int> get quantityByCategory {
    if (_cachedQuantityByCategory != null) return _cachedQuantityByCategory!;
    final map = <String, int>{};
    for (final p in _analyticsSource) {
      if (p.quantity <= 0) continue;
      final key = p.categoryName.isNotEmpty ? p.categoryName : 'General';
      map[key] = (map[key] ?? 0) + p.quantity;
    }
    return _cachedQuantityByCategory = map;
  }

  double get inventoryHealthScore {
    if (_cachedInventoryHealthScore != null) {
      return _cachedInventoryHealthScore!;
    }
    if (_analyticsSource.isEmpty) {
      _cachedInventoryHealthScore = 100.0;
      return 100.0;
    }
    final oos = outOfStockCount;
    final ls = lowStockCount;
    final penalty = (oos * 10.0 + ls * 3.0) / _analyticsSource.length;
    _cachedInventoryHealthScore = (100.0 - penalty * 10).clamp(0.0, 100.0);
    return _cachedInventoryHealthScore!;
  }

  String get healthLabel {
    final score = inventoryHealthScore;
    if (score >= 80) return 'Good';
    if (score >= 50) return 'Warning';
    return 'Very low';
  }
}
