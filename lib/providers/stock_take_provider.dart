import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/stock_take_model.dart';
import '../services/database_service.dart';
import '../services/stock_count_service.dart';
import '../services/unsent_changes.dart';
import '../utils/error_helpers.dart';

class StockTakeProvider extends ChangeNotifier {
  /// [databaseService] is for tests.
  StockTakeProvider({DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService();

  final DatabaseService _databaseService;

  List<StockTakeModel> _open = [];
  List<StockTakeModel>? _all;
  String _companyId = '';
  String? _errorMessage;
  String? _loadError;
  StreamSubscription<Object?>? _openOnes;
  StreamSubscription<Object?>? _everyOne;

  /// The counts, the latest first. Until [open] was called, only those that go
  /// on: that is all the pages outside the list ask for.
  List<StockTakeModel> get stockTakes => _all ?? _open;

  /// The whole list is still on its way.
  bool get isLoading => _all == null && _loadError == null;
  String? get errorMessage => _errorMessage;

  /// Why the list did not arrive. Apart from [errorMessage], which also tells
  /// that a count could not be saved.
  String? get loadError => _loadError;

  StockCountService get counting => StockCountService(
    companyId: _companyId,
    firestore: _databaseService.firestore,
  );

  void reset() {
    _openOnes?.cancel();
    _everyOne?.cancel();
    _openOnes = _everyOne = null;
    _open = [];
    _all = null;
    _companyId = '';
    _errorMessage = null;
    _loadError = null;
    notifyListeners();
  }

  void initialize({required String companyId}) {
    // The page can be faster than the start of the app, after a reload. Begun
    // anew here, its list was thrown away and never came.
    if (_openOnes != null && _companyId == companyId) return;
    reset();
    _companyId = companyId;
    _databaseService.setCompanyId(companyId);
    _openOnes = _databaseService.getStockTakes(open: true).listen(
      (counts) {
        _open = counts;
        notifyListeners();
      },
      // Nothing more comes after an error.
      onError: (Object _) => _openOnes = null,
    );
  }

  /// Loads all of them, once a page shows them. [again] after an error.
  void open(String companyId, {bool again = false}) {
    if (companyId.isEmpty) return;
    if (_everyOne != null && _companyId == companyId && !again) return;
    if (_companyId != companyId) initialize(companyId: companyId);
    _everyOne?.cancel();
    _loadError = null;
    notifyListeners();
    _everyOne = _databaseService.getStockTakes().listen(
      (counts) {
        _all = counts;
        _loadError = null;
        notifyListeners();
      },
      onError: (Object error) {
        _loadError = friendlyError(
          error,
          fallback: 'Could not load the counts.',
        );
        // Nothing more comes after an error, so the next time asks again.
        _everyOne?.cancel();
        _everyOne = null;
        notifyListeners();
      },
    );
  }

  /// The count [id] as the database has it, if it is one of the loaded ones.
  StockTakeModel? byId(String id) =>
      stockTakes.where((take) => take.id == id).firstOrNull;

  /// Begins [count] and gives it back with its id. Null when it could not.
  /// Without internet it begins on this device, and is sent later.
  Future<StockTakeModel?> start(StockTakeModel count) => _try(() async {
    final begun = count.copyWith(id: counting.newId());
    Object? why;
    final kept = await UnsentChanges.instance.keep(
      counting
          .begin(begun)
          .then(
            (_) => true,
            onError: (Object error) {
              why = error;
              return false;
            },
          ),
    );
    if (!kept) throw why ?? StateError('refused');
    return begun;
  }, 'Could not start the count.');

  /// Puts what was counted into the stock. See [StockCountService.finish].
  Future<CountOutcome?> finish(
    StockTakeModel count, {
    Iterable<StockTakeItem> mine = const [],
    required String usualPlace,
    required String userId,
    required String userName,
    void Function(int done, int all)? onStep,
    KeptForWhom? keptFor,
  }) => _try(
    () => counting.finish(
      count,
      mine: mine,
      usualPlace: usualPlace,
      userId: userId,
      userName: userName,
      onStep: onStep,
      keptFor: keptFor,
    ),
    'Could not save the count.',
  );

  /// Gives the stock back what a finished count changed, and opens it again.
  Future<CountOutcome?> takeBack(
    StockTakeModel count, {
    required String usualPlace,
    required String userId,
    required String userName,
    KeptForWhom? keptFor,
  }) => _try(
    () => counting.takeBack(
      count,
      usualPlace: usualPlace,
      userId: userId,
      userName: userName,
      keptFor: keptFor,
    ),
    'Could not take the count back.',
  );

  Future<T?> _try<T>(Future<T> Function() work, String fallback) async {
    _errorMessage = null;
    try {
      return await work();
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: fallback);
      notifyListeners();
      return null;
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _openOnes?.cancel();
    _everyOne?.cancel();
    super.dispose();
  }
}
