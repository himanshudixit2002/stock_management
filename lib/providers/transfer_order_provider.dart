import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/transfer_order_model.dart';
import '../services/database_service.dart';
import '../services/offline_queue_service.dart';
import '../services/parcel_service.dart';
import '../utils/error_helpers.dart';
import '../utils/json_timestamps.dart';
import '../utils/parse_helpers.dart';
import 'pos_sync_provider.dart';

/// The parcels of the shop: packed, on the way, and those that have arrived.
class TransferOrderProvider extends ChangeNotifier {
  TransferOrderProvider({
    DatabaseService? databaseService,
    ParcelService Function(String companyId)? serviceFor,
    OfflineQueueService? queue,
  }) : _givenDatabase = databaseService,
       _queue = queue ?? OfflineQueueService(),
       _serviceFor =
           serviceFor ?? ((companyId) => ParcelService(companyId: companyId));

  /// What a parcel that was sent without internet is called while it waits.
  static const operation = 'parcel';

  final DatabaseService? _givenDatabase;

  /// Only when it is needed. This provider is made with the app, before the
  /// database is open.
  late final DatabaseService _databaseService =
      _givenDatabase ?? DatabaseService();
  final ParcelService Function(String companyId) _serviceFor;
  final OfflineQueueService _queue;
  PosSyncProvider? _sync;

  /// Parcels that left while there was no internet, and why one could not go into
  /// the books. Empty while it only waits.
  Map<String, String> _waiting = const {};

  String _companyId = '';
  Map<String, TransferOrderModel> _open = const {};
  Map<String, TransferOrderModel> _all = const {};

  /// What this phone did to a parcel, or looked up. The lists may be a moment
  /// behind, and a parcel that was just opened is not among the open ones.
  final Map<String, TransferOrderModel> _own = {};
  List<TransferOrderModel>? _sorted;

  bool _knowsOpen = false;
  bool _isLoading = false;
  bool _isBusy = false;
  String? _loadError;
  String? _errorMessage;
  StreamSubscription? _openOnes;
  StreamSubscription? _latest;

  /// Whether all parcels that are not closed have been heard of. Before that
  /// nobody can say that pieces on the road are in no parcel.
  bool get knowsOpen => _knowsOpen;

  /// All that is known, the newest first.
  List<TransferOrderModel> get orders => _sorted ??= _merge();
  bool get isLoading => _isLoading;
  bool get isBusy => _isBusy;

  bool get isOnline => _sync?.isOnline ?? true;

  /// Whether the parcel [id] is only on this phone yet.
  bool isWaiting(String id) => _waiting.containsKey(id);

  /// Why a parcel that waited could not go into the books, or empty.
  String problemOf(String id) => _waiting[id] ?? '';

  /// Why the list did not arrive.
  String? get loadError => _loadError;

  /// Why the last thing that was tried did not work.
  String? get errorMessage => _errorMessage;

  /// On the way now: the late ones first, then those that left first.
  List<TransferOrderModel> get inTransit => [
    for (final o in orders)
      if (o.status == TransferOrderStatus.dispatched) o,
  ]..sort(_soonest);

  List<TransferOrderModel> get overdue => [
    for (final o in inTransit)
      if (o.isOverdue) o,
  ];

  static int _soonest(TransferOrderModel a, TransferOrderModel b) {
    if (a.isOverdue != b.isOverdue) return a.isOverdue ? -1 : 1;
    return (a.dispatchedAt ?? a.createdAt).compareTo(
      b.dispatchedAt ?? b.createdAt,
    );
  }

  TransferOrderModel? byId(String id) =>
      orders.where((o) => o.id == id).firstOrNull;

  List<TransferOrderModel> _merge() {
    final merged = <String, TransferOrderModel>{};
    for (final known in [_all, _open, _own]) {
      known.forEach((id, order) {
        final other = merged[id];
        if (other == null || !order.updatedAt.isBefore(other.updatedAt)) {
          merged[id] = order;
        }
      });
    }
    return merged.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  void _changed() {
    _sorted = null;
    notifyListeners();
  }

  /// Shares the queue of [sync], which knows whether there is a connection.
  void attach(PosSyncProvider sync) {
    if (identical(sync, _sync)) return;
    _sync?.removeListener(_syncMoved);
    _sync = sync
      ..alsoSend(operation, _sendWaiting)
      ..addListener(_syncMoved);
  }

  void _syncMoved() => unawaited(_refreshWaiting());

  Future<void> _refreshWaiting() async {
    final companyId = _companyId;
    if (companyId.isEmpty) return;
    final items = await _queue.loadForCompany(companyId);
    if (companyId != _companyId) return;
    final waiting = <String, String>{};
    for (final item in items) {
      if (item.operation != operation) continue;
      waiting[item.id] = item.lastError;
      _own[item.id] = _parcelOf(item);
    }
    if (waiting.isEmpty && _waiting.isEmpty) return;
    _waiting = waiting;
    _changed();
  }

  static TransferOrderModel _parcelOf(QueuedMutation item) =>
      TransferOrderModel.fromMap(
        safeMap(documentFromJson(item.payload['parcel'])),
        item.id,
      );

  void reset() {
    _openOnes?.cancel();
    _latest?.cancel();
    _openOnes = _latest = null;
    _companyId = '';
    _open = const {};
    _all = const {};
    _own.clear();
    _knowsOpen = false;
    _waiting = const {};
    _isLoading = false;
    _isBusy = false;
    _loadError = null;
    _errorMessage = null;
    _changed();
  }

  /// Follows the parcels that are not closed yet. A handful of them, from the
  /// start: the counter, the pages of products and Home speak of them.
  void watchOpen({required String companyId}) {
    if (companyId.isEmpty) return;
    if (_companyId == companyId && _openOnes != null) return;
    _bind(companyId);
    _openOnes?.cancel();
    _openOnes = _databaseService.getOpenTransferOrders().listen(
      (orders) {
        _open = {for (final o in orders) o.id: o};
        _knowsOpen = true;
        _changed();
      },
      // Whoever may not see them has nothing to be told about it.
      onError: (Object _) {},
    );
  }

  /// Loads the list with the closed ones too. Once is enough, it stays fresh by
  /// itself.
  void initialize({required String companyId}) {
    if (companyId.isEmpty) return;
    if (_companyId == companyId && _latest != null && _loadError == null) {
      return;
    }
    watchOpen(companyId: companyId);
    _latest?.cancel();
    _isLoading = _all.isEmpty;
    _loadError = null;
    _latest = _databaseService.getTransferOrders().listen(
      (orders) {
        _all = {for (final o in orders) o.id: o};
        _isLoading = false;
        _loadError = null;
        _changed();
      },
      onError: (error) {
        _loadError = friendlyError(
          error,
          fallback: 'Could not load the parcels.',
        );
        _isLoading = false;
        _changed();
      },
    );
  }

  void _bind(String companyId) {
    if (_companyId != companyId) {
      _open = const {};
      _all = const {};
      _own.clear();
      _knowsOpen = false;
      _sorted = null;
    }
    _companyId = companyId;
    _databaseService.setCompanyId(companyId);
    unawaited(_refreshWaiting());
  }

  /// Fetches one that is not among those that are known: an old one, opened from
  /// a link or a code.
  Future<void> look(String id) async {
    if (id.isEmpty || byId(id) != null) return;
    _isLoading = true;
    notifyListeners();
    try {
      final found = await _databaseService.getTransferOrder(id);
      if (found != null) _own[id] = found;
    } catch (e) {
      _loadError = friendlyError(e, fallback: 'Could not load the parcel.');
    }
    _isLoading = false;
    _changed();
  }

  // --- What people do --------------------------------------------------------

  /// For a parcel, or for one opening of it. Made before it is needed, so that a
  /// second press finds the first.
  String newId() => _service.newId();

  ParcelService get _service => _serviceFor(_companyId);

  /// How long somebody waits on a bad line before being told. Pressing again is
  /// safe: a parcel that did arrive is found by its id.
  static const Duration patience = Duration(seconds: 15);

  String get _thereKey => 'parcel_there_v1_$_companyId';

  /// Whether the last goods were at the other place at once. A shop whose godown
  /// is upstairs never has anything on the way, and is not asked again.
  Future<bool> wasThereAtOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_thereKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> rememberThere(bool there) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_thereKey, there);
    } catch (_) {
      // Then it is asked again the next time.
    }
  }

  /// Each gives back null when it did not work, and [errorMessage] says why.
  ///
  /// Goods can leave without internet. The parcel is then kept on this phone and
  /// goes into the books by itself. [stockNow] is what the lists on this phone
  /// have of a product by place, to show meanwhile how it will be.
  Future<ParcelResult?> send(
    TransferOrderModel parcel, {
    required String userId,
    required String userName,
    Map<String, int>? Function(String productId)? stockNow,
  }) => _do(
    () async {
      if (isOnline) {
        try {
          return await _service
              .send(parcel, userId: userId, userName: userName)
              .timeout(patience);
        } catch (error) {
          // It may have arrived all the same. Then the waiting one finds it.
          if (!PosSyncProvider.isConnectionError(error)) rethrow;
        }
      }
      final gone = parcel.asSent(
        at: DateTime.now(),
        userId: userId,
        userName: userName,
      );
      await _queue.enqueue(
        QueuedMutation(
          id: gone.id,
          companyId: _companyId,
          operation: operation,
          payload: {
            'parcel': documentToJson(gone.toMap()),
            'userId': userId,
            'userName': userName,
          },
          createdAt: gone.updatedAt,
        ),
      );
      _waiting = {..._waiting, gone.id: ''};
      _sync?.tryAgainSoon();
      return ParcelResult(
        parcel: gone,
        stock: ParcelService.stockAfter(gone, stockNow ?? (_) => null),
      );
      // Its own limit is inside: after that the parcel still has to be kept.
    },
    'Could not send it.',
    limit: patience * 2,
  );

  Future<void> _sendWaiting(QueuedMutation item) async {
    try {
      final result = await _serviceFor(item.companyId)
          .send(
            _parcelOf(item),
            userId: safeString(item.payload['userId']),
            userName: safeString(item.payload['userName']),
            goodsAlreadyGone: true,
          )
          .timeout(patience * 2);
      if (item.companyId == _companyId) {
        _own[item.id] = result.parcel;
        _changed();
      }
    } catch (error) {
      if (PosSyncProvider.isConnectionError(error)) rethrow;
      throw ParcelException(
        friendlyError(error, fallback: 'This parcel could not be saved.'),
      );
    }
  }

  /// Tries a parcel that waits once more.
  Future<void> tryWaiting() async => _sync?.sendWaiting();

  Future<ParcelResult?> pack(
    TransferOrderModel parcel, {
    required String userId,
    required String userName,
  }) => _do(
    () => _service.pack(parcel, userId: userId, userName: userName),
    'Could not save it.',
  );

  Future<ParcelResult?> open(
    TransferOrderModel seen, {
    required String openingId,
    required Map<int, ParcelAnswer> answers,
    required String userId,
    required String userName,
  }) => _do(
    () => _service.open(
      seen,
      openingId: openingId,
      answers: answers,
      userId: userId,
      userName: userName,
    ),
    'Could not save it.',
  );

  Future<ParcelResult?> closeAgain(
    String parcelId,
    String openingId, {
    required String userId,
    required String userName,
  }) => _do(
    () => _service.closeAgain(
      parcelId,
      openingId,
      userId: userId,
      userName: userName,
    ),
    'Could not undo it.',
  );

  Future<ParcelResult?> takeBack(
    String parcelId, {
    required String userId,
    required String userName,
  }) => _do(() async {
    final waiting = isWaiting(parcelId) ? byId(parcelId) : null;
    if (waiting == null) {
      return _service.takeBack(parcelId, userId: userId, userName: userName);
    }
    // Nobody but this phone has heard of it.
    await _queue.remove(parcelId);
    _waiting = {..._waiting}..remove(parcelId);
    return ParcelResult(
      parcel: waiting.copyWith(status: TransferOrderStatus.cancelled),
      alreadySaved: true,
    );
  }, 'Could not take it back.');

  /// Puts pieces that are in no parcel in [place], or writes them off. Gives back
  /// their stock by place, or null.
  Future<Map<String, Map<String, int>>?> settleStrays({
    required String productId,
    required int quantity,
    String? place,
    required String userId,
    required String userName,
  }) => _try(
    () => _service.settleStrays(
      productId: productId,
      quantity: quantity,
      place: place,
      userId: userId,
      userName: userName,
    ),
    'Could not save it.',
  );

  Future<ParcelResult?> _do(
    Future<ParcelResult> Function() what,
    String fallback, {
    Duration limit = patience,
  }) => _try(
    () async {
      final result = await what();
      _own[result.parcel.id] = result.parcel;
      return result;
    },
    fallback,
    limit: limit,
  );

  Future<T?> _try<T>(
    Future<T> Function() what,
    String fallback, {
    Duration limit = patience,
  }) async {
    if (_isBusy) return null;
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await what().timeout(limit);
    } on ParcelChangedException catch (e) {
      // What it looks like now is shown, and not only said.
      if (e.parcel case final now?) _own[now.id] = now;
      _errorMessage = e.message;
      return null;
    } on TimeoutException {
      _errorMessage =
          'The internet is slow. Press it again. It will not count twice.';
      return null;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: fallback);
      return null;
    } finally {
      _isBusy = false;
      _changed();
    }
  }

  void clearError() {
    _errorMessage = null;
    _loadError = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _sync?.removeListener(_syncMoved);
    _openOnes?.cancel();
    _latest?.cancel();
    super.dispose();
  }
}
