import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/price_history_model.dart';
import '../services/change_book.dart';
import '../services/database_service.dart';
import '../utils/error_helpers.dart';

/// What was changed on products: many at once, and single prices.
///
/// Read when a page asks for it. The latest 500 prices used to be loaded on every
/// start of the app, for everybody, and only one page showed them.
class PriceHistoryProvider extends ChangeNotifier {
  /// [database] is for tests.
  PriceHistoryProvider({DatabaseService? database})
    : _database = database ?? DatabaseService();

  final DatabaseService _database;

  List<ProductChange> _changes = const [];
  List<PriceHistoryModel> _single = const [];
  DocumentSnapshot<Map<String, dynamic>>? _last;
  bool _loaded = false;
  bool _more = false;
  int _many = _page;
  String? _errorMessage;

  static const int _page = 20;

  ChangeBook get book => ChangeBook(
    companyId: _database.companyId,
    firestore: _database.firestore,
  );

  /// Changes to many products, the latest first.
  List<ProductChange> get changes => _changes;
  bool get hasMoreChanges => _changes.length >= _many;

  /// Prices that were changed one at a time, the latest first.
  List<PriceHistoryModel> get history => _single;
  bool get hasMore => _last != null;

  bool get isLoading => !_loaded && _errorMessage == null;
  bool get isLoadingMore => _more;
  String? get errorMessage => _errorMessage;

  void reset() {
    _changes = const [];
    _single = const [];
    _last = null;
    _loaded = _more = false;
    _many = _page;
    _errorMessage = null;
    notifyListeners();
  }

  void initialize({required String companyId}) {
    _database.setCompanyId(companyId);
    reset();
  }

  /// Reads both lists, from the beginning.
  Future<void> open() async {
    if (_database.companyId.isEmpty) return;
    _errorMessage = null;
    try {
      final (changes, single) = await (
        book.latest(limit: _many),
        _database.getSinglePriceChanges(),
      ).wait;
      _changes = changes;
      _single = single.rows;
      _last = single.last;
      _loaded = true;
    } catch (e) {
      _errorMessage = friendlyError(
        e is ParallelWaitError
            ? e.errors.$1?.error ?? e.errors.$2?.error ?? e
            : e,
        fallback: 'Could not load what was changed.',
      );
    }
    notifyListeners();
  }

  Future<void> moreChanges() async {
    _many += _page;
    await _reading(() async => _changes = await book.latest(limit: _many));
  }

  Future<void> morePrices() async {
    final last = _last;
    if (last == null) return;
    await _reading(() async {
      final next = await _database.getSinglePriceChanges(after: last);
      _single = [..._single, ...next.rows];
      _last = next.last;
    });
  }

  Future<void> _reading(Future<void> Function() read) async {
    if (_more) return;
    _more = true;
    notifyListeners();
    try {
      await read();
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not load what was changed.',
      );
    }
    _more = false;
    notifyListeners();
  }

  /// Every price one product had, the latest first.
  Future<List<PriceHistoryModel>> pricesOf(String productId) =>
      _database.getPricesOf(productId);

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
