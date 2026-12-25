import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/delivery.dart';
import '../models/goods_draft.dart';
import '../models/goods_in.dart';
import '../services/database_service.dart';
import '../services/goods_draft_store.dart';
import '../services/goods_in_service.dart';
import '../services/offline_queue_service.dart';
import '../utils/error_helpers.dart';
import '../utils/json_timestamps.dart';
import '../utils/parse_helpers.dart';
import 'pos_sync_provider.dart';

/// Goods that came in while there was no connection, waiting on this device.
class WaitingGoods {
  const WaitingGoods({required this.goods, required this.error});

  final GoodsIn goods;

  /// Why they could not go in, in words. Empty while they only wait.
  final String error;

  bool get needsAttention => error.isNotEmpty;
}

/// What became of a delivery.
class GoodsOutcome {
  const GoodsOutcome(this.goods, [this.result]);

  final GoodsIn goods;

  /// Null while it waits on this device for the internet.
  final GoodsInResult? result;

  bool get isWaiting => result == null;
}

/// New stock and other new values of products, by product id.
typedef OnNewStock =
    void Function(
      Map<String, Map<String, int>> stock,
      Map<String, Map<String, Object?>> fields,
    );

/// The deliveries of the shop: puts them in, online or not, sends the ones that
/// waited, and knows on which something is left to do.
class GoodsInProvider extends ChangeNotifier {
  GoodsInProvider({
    OfflineQueueService? queue,
    GoodsInService Function(String companyId)? serviceFor,
    this.replyLimit = const Duration(seconds: 12),
  }) : _queue = queue ?? OfflineQueueService(),
       _serviceFor =
           serviceFor ??
           ((companyId) => GoodsInService(
             companyId: companyId,
             plan: DatabaseService().plan,
           ));

  static const operation = 'goodsIn';

  final OfflineQueueService _queue;
  final GoodsInService Function(String companyId) _serviceFor;

  /// How long somebody waits on a bad line before the goods are kept on the
  /// device instead. Safe to cut short: what did arrive is found by its id.
  final Duration replyLimit;

  /// Told which products to load again, when a delivery that waited is in.
  /// Something new in it was on no list until then.
  void Function(Set<String> productIds)? onSent;

  String _companyId = '';
  String _userId = '';
  String _userName = '';
  bool _mayMakeBills = false;
  bool _seesCosts = false;
  PosSyncProvider? _sync;
  List<WaitingGoods> _waiting = const [];
  List<Delivery> _toFinish = const [];
  List<GoodsDraft> _drafts = const [];

  List<WaitingGoods> get waiting => _waiting;

  /// Deliveries on which something is left to do, for whoever may see prices:
  /// "Raju put in Sharma's goods. Write the prices."
  List<Delivery> get toFinish => _toFinish;

  /// Lists that were begun on this device and are not in stock yet, the latest
  /// first.
  List<GoodsDraft> get drafts => _drafts;
  bool get isOnline => _sync?.isOnline ?? true;

  /// Counts what was done to deliveries that are in, for the lists that show them.
  int get changes => _changes;
  int _changes = 0;
  GoodsInService get service => _serviceFor(_companyId);

  // --- Life ----------------------------------------------------------------

  /// Shares the queue of [sync], which knows whether there is a connection.
  void attach(PosSyncProvider sync) {
    if (identical(sync, _sync)) return;
    _sync?.removeListener(_refreshSoon);
    _sync = sync
      ..alsoSend(operation, _send)
      ..addListener(_refreshSoon);
  }

  void initialize({
    required String companyId,
    required String userId,
    required String userName,
    bool mayMakeBills = false,
    bool seesCosts = false,
  }) {
    final moved = companyId != _companyId;
    _companyId = companyId;
    _userId = userId;
    _userName = userName;
    _mayMakeBills = mayMakeBills;
    _seesCosts = seesCosts;
    if (moved) {
      _waiting = const [];
      _toFinish = const [];
      _drafts = const [];
    }
    _refreshSoon();
    unawaited(loadToFinish());
    unawaited(loadDrafts());
  }

  /// Looks again which lists were begun here. The page says when it changed one.
  Future<void> loadDrafts() async {
    final (companyId, userId) = (_companyId, _userId);
    if (companyId.isEmpty) return;
    final drafts = await const GoodsDraftStore().load(companyId, userId);
    if (companyId != _companyId || userId != _userId) return;
    _drafts = [
      for (final draft in drafts)
        if (!draft.finishes && draft.things > 0) draft,
    ];
    _notify();
  }

  void reset() {
    _companyId = '';
    _userId = '';
    _userName = '';
    _mayMakeBills = false;
    _seesCosts = false;
    _waiting = const [];
    _toFinish = const [];
    _drafts = const [];
    _notify();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _sync?.removeListener(_refreshSoon);
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // --- Putting in ----------------------------------------------------------

  /// Puts [goods] in, or keeps them on this device when the shop cannot be
  /// reached. Throws only when they did not go in and are not kept either.
  ///
  /// They are kept before the first try and let go after it. The app can be
  /// closed in the middle, and what was half in goes on the next time.
  ///
  /// [onKept] is told once they are safe on the device, so the list they were
  /// typed in can be let go. [again] is for an order on which more has come since
  /// it was opened. [stockNow] is what the list on the screen has of the products,
  /// to work out what it shows while the delivery waits.
  Future<GoodsOutcome> putIn(
    GoodsIn goods, {
    bool again = false,
    OnNewStock? onStock,
    Map<String, Map<String, dynamic>> stockNow = const {},
    void Function()? onKept,
  }) async {
    final companyId = _companyId;
    Object? cannotKeep;
    try {
      await _queue.enqueue(
        QueuedMutation(
          id: goods.id,
          companyId: companyId,
          operation: operation,
          payload: {'goods': documentToJson(goods.toMap()), 'again': again},
          createdAt: goods.at,
        ),
      );
      onKept?.call();
    } catch (error) {
      // A full phone must not stop a delivery that can go in right now.
      cannotKeep = error;
    }
    if (isOnline) {
      try {
        final result = await _post(goods, companyId, again: again);
        await _queue.remove(goods.id);
        onStock?.call(result.stock, result.fields);
        _changes++;
        _refreshSoon();
        return GoodsOutcome(goods, result);
      } catch (error) {
        if (!PosSyncProvider.isConnectionError(error)) {
          await _queue.remove(goods.id);
          _refreshSoon();
          rethrow;
        }
      }
    }
    if (cannotKeep != null) throw cannotKeep;
    await _refresh();
    _sync?.tryAgainSoon();
    final (:stock, :fields) = _after(goods, stockNow);
    onStock?.call(stock, fields);
    return GoodsOutcome(goods);
  }

  Future<GoodsInResult> _post(
    GoodsIn goods,
    String companyId, {
    required bool again,
    bool nobodyToAsk = false,
  }) => _serviceFor(companyId)
      .post(
        goods,
        userId: _userId,
        userName: _userName,
        mayMakeBill: _mayMakeBills,
        again: again,
        nobodyToAsk: nobodyToAsk,
      )
      // Something new costs a step each, and so does every hundred things.
      .timeout(
        replyLimit * (1 + goods.newThings.length ~/ 4 + goods.things ~/ 100),
      );

  /// What the list on the screen shows of [goods] until they are sent.
  static ({
    Map<String, Map<String, int>> stock,
    Map<String, Map<String, Object?>> fields,
  })
  _after(GoodsIn goods, Map<String, Map<String, dynamic>> stockNow) {
    final stock = <String, Map<String, int>>{};
    final fields = <String, Map<String, Object?>>{};
    for (final MapEntry(key: id, value: now) in stockNow.entries) {
      final lines = [
        for (final line in goods.lines)
          if (line.productId == id) line,
      ];
      if (lines.isEmpty) continue;
      final effect = GoodsInService.effectOn(now, lines, goods);
      if (effect.put.isNotEmpty) stock[id] = effect.places;
      if (effect.fields.isNotEmpty) fields[id] = effect.fields;
    }
    return (stock: stock, fields: fields);
  }

  // --- What waited ---------------------------------------------------------

  Future<void> _send(QueuedMutation item) async {
    try {
      final result = await _post(
        _goodsOf(item),
        item.companyId,
        again: safeBool(item.payload['again']),
        nobodyToAsk: true,
      );
      if (item.companyId == _companyId) _tell(result);
    } catch (error) {
      if (PosSyncProvider.isConnectionError(error)) rethrow;
      throw GoodsInException(
        friendlyError(error, fallback: 'These goods could not go in.'),
      );
    }
  }

  /// Tries a delivery that was refused once more, on a person's word: [again]
  /// says that it is another van and not the same one.
  Future<GoodsInResult> sendNow(String id, {bool again = false}) async {
    final waiting = _waiting.firstWhere((w) => w.goods.id == id);
    final result = await _post(waiting.goods, _companyId, again: again);
    await _queue.remove(id);
    await _refresh();
    _tell(result);
    return result;
  }

  /// Lets go of a delivery that waits, because it is in already or was wrong. Gives
  /// back what keeps it after all.
  Future<Future<void> Function()> forget(String id) async {
    final all = await _queue.loadForCompany(_companyId);
    final gone = all.where((item) => item.id == id).firstOrNull;
    await _queue.remove(id);
    await _refresh();
    return () async {
      if (gone != null) await _queue.enqueue(gone);
      await _refresh();
    };
  }

  void _tell(GoodsInResult result) {
    onSent?.call({...result.stock.keys, ...result.reload});
    if (result.leftOut.isNotEmpty || result.billLeft) unawaited(loadToFinish());
  }

  static GoodsIn _goodsOf(QueuedMutation item) =>
      GoodsIn.fromMap(safeMap(documentFromJson(item.payload['goods'])));

  void _refreshSoon() => unawaited(_refresh());

  Future<void> _refresh() async {
    final companyId = _companyId;
    if (companyId.isEmpty) return;
    final items = await _queue.loadForCompany(companyId);
    if (companyId != _companyId) return;
    final waiting = [
      for (final item in items)
        if (item.operation == operation)
          WaitingGoods(goods: _goodsOf(item), error: item.lastError),
    ];
    if (waiting.isEmpty && _waiting.isEmpty) return;
    _waiting = waiting;
    _notify();
  }

  // --- Afterwards ----------------------------------------------------------

  /// Looks again for deliveries on which something is left to do.
  Future<void> loadToFinish() async {
    final companyId = _companyId;
    if (companyId.isEmpty || !_seesCosts) return;
    try {
      final open = await _serviceFor(companyId).book.toFinish();
      if (companyId != _companyId) return;
      if (open.isEmpty && _toFinish.isEmpty) return;
      _toFinish = open;
      _notify();
    } catch (_) {
      // It is only a reminder. The list of deliveries says it too.
    }
  }

  /// Takes [delivery] back. See [GoodsInService.takeBack].
  Future<TakenBack> takeBack(
    Delivery delivery, {
    bool whatIsLeft = false,
  }) async {
    final done = await service
        .takeBack(
          delivery,
          userId: _userId,
          userName: _userName,
          whatIsLeft: whatIsLeft,
        )
        .timeout(replyLimit * 2);
    _changes++;
    _notify();
    unawaited(loadToFinish());
    return done;
  }

  /// Writes what was left open on [delivery]. See [GoodsInService.finish].
  Future<GoodsInResult> finish(Delivery delivery, GoodsIn goods) async {
    final done = await service
        .finish(
          delivery,
          goods,
          userId: _userId,
          userName: _userName,
          mayMakeBill: _mayMakeBills,
        )
        .timeout(replyLimit * 2);
    _toFinish = [
      for (final open in _toFinish)
        if (open.id != delivery.id) open,
    ];
    _changes++;
    _notify();
    return done;
  }
}
