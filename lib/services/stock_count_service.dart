import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/product_model.dart';
import '../models/stock_take_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/kept_words.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/stock_places.dart';

/// Knows for whom pieces of a product are kept in a place, to say their names.
typedef KeptForWhom = List<KeptFor> Function(String productId, String place);

/// The products on a count as they are right now.
class ShelfNow {
  const ShelfNow(this.products, {required this.live});

  final Map<String, ProductModel> products;

  /// Straight from the server. Without internet it is what this device
  /// remembers, and another phone may have sold some since.
  final bool live;
}

/// How saving a count went, or taking it back.
class CountOutcome {
  const CountOutcome({
    required this.take,
    this.corrected = 0,
    this.stuck = const [],
    this.stock = const {},
    this.interrupted,
  });

  /// The count as it stands now.
  final StockTakeModel take;

  /// Products whose stock was changed.
  final int corrected;

  /// What could not be written, and why. The count stays open for these.
  final List<(StockTakeItem item, String why)> stuck;

  /// Stock by place of every product that was touched, to show at once.
  final Map<String, Map<String, int>> stock;

  /// The error that stopped it in the middle. What was written stays written,
  /// and a second try goes on from there.
  final Object? interrupted;

  bool get isDone => stuck.isEmpty && interrupted == null;
}

/// Keeps what is counted, and puts it into the stock.
///
/// A count used to set the stock to the number that was counted. So what was
/// sold between counting and saving came back onto the shelf, and what nobody
/// had counted became nothing. Now every number keeps what the app had at the
/// moment of counting, and only the difference is written: 10 there, 12 in the
/// app, 3 sold in the meantime, and the stock goes from 9 to 7.
class StockCountService {
  StockCountService({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  /// Changes sent at the same time. One after the other took 20 seconds for 60
  /// wrong numbers on a phone.
  static const int _atOnce = 6;

  /// Up to here only the products on the count are listened to.
  static const int _wholeFrom = 600;

  /// A write waits for the server for as long as it takes.
  static const _patience = Duration(seconds: 12);

  DocumentReference<Map<String, dynamic>> get _shop =>
      _db.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _shop.collection(name);
  DocumentReference<Map<String, dynamic>> _doc(String takeId) =>
      _col('stockTakes').doc(takeId);

  /// The products of a count, and again whenever one of them is sold or comes
  /// in, so that "should be" is right while the shop is open.
  Stream<ShelfNow> watch(Iterable<String> productIds) {
    final ids = productIds.where((id) => id.isNotEmpty).toSet().toList();
    final parts = <Query<Map<String, dynamic>>>[
      if (ids.length > _wholeFrom)
        _col('products')
      else
        for (var i = 0; i < ids.length; i += 30)
          _col('products').where(
            FieldPath.documentId,
            whereIn: ids.sublist(i, math.min(i + 30, ids.length)),
          ),
    ];
    final found = List.filled(parts.length, const <String, ProductModel>{});
    final live = List.filled(parts.length, false);
    final listening = <StreamSubscription<Object?>>[];
    late final StreamController<ShelfNow> out;
    out = StreamController(
      onListen: () {
        for (final (i, part) in parts.indexed) {
          final goods = part.snapshots(includeMetadataChanges: true).asyncMap((
            snap,
          ) async {
            await PlaceNames.learnNow(_shop, [
              for (final doc in snap.docs) doc.data(),
            ]);
            return snap;
          });
          listening.add(
            goods.listen((snap) {
              found[i] = {
                for (final doc in snap.docs)
                  doc.id: ProductModel.fromMap(doc.data(), doc.id),
              };
              live[i] = !snap.metadata.isFromCache;
              out.add(
                ShelfNow({
                  for (final some in found) ...some,
                }, live: live.every((is_) => is_)),
              );
            }, onError: out.addError),
          );
        }
      },
      onCancel: () => Future.wait([for (final l in listening) l.cancel()]),
    );
    return out.stream;
  }

  /// An id for a new count, made on the device: a godown may have no internet.
  String newId() => _col('stockTakes').doc().id;

  Future<void> begin(StockTakeModel take) => _doc(take.id).set(take.toMap());

  /// Keeps the numbers of [lines], and nobody else's.
  ///
  /// Waits for the server, so without internet it does not come back until the
  /// line does. It is on the device at once.
  Future<void> keep(
    String takeId,
    Iterable<StockTakeItem> lines, {
    bool begins = false,
  }) => _doc(takeId).update({
    // Never without need: sent late, it would open a finished count again.
    if (begins) 'status': 'inProgress',
    for (final line in lines)
      FieldPath([StockTakeModel.typedField, line.productId]): line.toMap(),
  });

  /// Writes the numbers into the list as well, for a phone with an app from
  /// before 25 December 2026. Nothing hangs on it.
  Future<void> fold(String takeId) => _db.runTransaction((txn) async {
    final now = await txn.get(_doc(takeId));
    if (!now.exists) return;
    final take = StockTakeModel.fromMap(now.data()!, now.id);
    if (take.isDone) return;
    txn.update(_doc(takeId), {'items': _maps(take.items)});
  });

  static List<Map<String, dynamic>> _maps(List<StockTakeItem> items) => [
    for (final item in items) item.toMap(),
  ];

  /// Puts what was counted into the stock, and closes the count.
  ///
  /// [mine] are numbers that may not have reached the server yet. Goods nobody
  /// counted stay as they are. [usualPlace] is where stock goes when nobody has
  /// said where.
  Future<CountOutcome> finish(
    StockTakeModel take, {
    Iterable<StockTakeItem> mine = const [],
    required String usualPlace,
    required String userId,
    required String userName,
    void Function(int done, int all)? onStep,
    KeptForWhom? keptFor,
  }) async {
    if (mine.isNotEmpty) await keep(take.id, mine).timeout(_patience);
    final written = <String, _Written>{};
    final stock = <String, Map<String, int>>{};

    // Another phone may add numbers while these are being written, so it goes
    // round until there is nothing new.
    for (var tour = 0; tour < 5; tour++) {
      final now = await _fresh(take.id);
      if (now.isDone) return CountOutcome(take: now, stock: stock);
      final open = [
        for (final item in now.items)
          if (item.counted && !item.applied && !written.containsKey(_key(item)))
            item,
      ];
      for (var from = 0; from < open.length; from += _atOnce) {
        final part = open.sublist(from, math.min(from + _atOnce, open.length));
        Object? broke;
        await Future.wait([
          for (final item in part)
            _correct(
              now,
              item,
              usualPlace: usualPlace,
              userId: userId,
              userName: userName,
              keptFor: keptFor,
            ).then<void>(
              (done) {
                written[_key(item)] = done;
                if (done.places case final places?) {
                  stock[item.productId] = places;
                }
              },
              onError: (Object e) {
                broke ??= e;
              },
            ),
        ]);
        if (broke case final error?) {
          return CountOutcome(
            take: await _markWritten(now, written),
            corrected: _corrected(written),
            stock: stock,
            interrupted: error,
          );
        }
        onStep?.call(from + part.length, open.length);
      }

      final stuck = [
        for (final item in now.items)
          if (written[_key(item)]?.stuck case final why?) (item, why),
      ];
      if (stuck.isNotEmpty) {
        return CountOutcome(
          take: await _markWritten(now, written),
          corrected: _corrected(written),
          stuck: stuck,
          stock: stock,
        );
      }

      final closed = await _close(take.id, written, userName);
      if (closed != null) {
        return CountOutcome(
          take: closed,
          corrected: _corrected(written),
          stock: stock,
        );
      }
    }
    throw Exception('Somebody is still counting here. Try again in a moment.');
  }

  static int _corrected(Map<String, _Written> written) =>
      written.values.where((w) => w.change != 0).length;

  /// As the server has it, without what this device only remembers.
  Future<StockTakeModel> _fresh(String takeId) async {
    final data = await _db.runTransaction((txn) async {
      // The place may have got another name while it was counted.
      await PlaceNames.learn(txn, _shop, const [], always: true);
      return (await txn.get(_doc(takeId))).data();
    });
    if (data == null) throw Exception('This count was deleted.');
    return StockTakeModel.fromMap(data, takeId);
  }

  /// One number of one round. Typed anew, it is another one.
  static String _key(StockTakeItem item) =>
      '${item.productId}_${item.countedAt?.millisecondsSinceEpoch ?? 0}';

  static StockTakeItem _after(StockTakeItem item, _Written? done) =>
      done == null || done.stuck != null
      ? item
      : item.copyWith(
          applied: true,
          written: item.written + done.change,
          expectedQty: done.base,
          stockThen: done.base,
          variance: item.countedQty - done.base,
          offline: false,
          place: done.place,
        );

  /// Marks what is in the stock, for a count that stays open.
  Future<StockTakeModel> _markWritten(
    StockTakeModel take,
    Map<String, _Written> written,
  ) async {
    final marked = take.copyWith(
      items: [
        for (final item in take.items)
          item.counted ? _after(item, written[_key(item)]) : item,
      ],
    );
    try {
      await keep(take.id, [
        for (final item in take.items)
          if (written[_key(item)] case final done? when done.stuck == null)
            _after(item, done),
      ]).timeout(_patience);
    } catch (_) {
      // The line went away. The marks in the log are enough to go on from.
    }
    return marked;
  }

  /// Null when somebody typed another number in the meantime.
  Future<StockTakeModel?> _close(
    String takeId,
    Map<String, _Written> written,
    String userName,
  ) => _db.runTransaction((txn) async {
    final data = (await txn.get(_doc(takeId))).data();
    if (data == null) return null;
    final take = StockTakeModel.fromMap(data, takeId);
    if (take.isDone) return take;
    if (take.items.any(
      (i) => i.counted && !i.applied && !written.containsKey(_key(i)),
    )) {
      return null;
    }
    final done = take.copyWith(
      status: StockTakeStatus.completed,
      completedAt: DateTime.now(),
      completedByName: userName,
      items: [
        for (final item in take.items)
          item.counted
              ? _after(item, written[_key(item)])
              // Older app versions read 0 with a difference as "all missing".
              : item.copyWith(variance: 0),
      ],
    );
    txn.update(_doc(takeId), {
      'status': 'completed',
      'completedAt': Timestamp.fromDate(done.completedAt!),
      'completedByName': userName,
      'items': _maps(done.items),
      StockTakeModel.typedField: FieldValue.delete(),
    });
    return done;
  });

  /// Writes the difference of one product, once.
  Future<_Written> _correct(
    StockTakeModel take,
    StockTakeItem item, {
    required String usualPlace,
    required String userId,
    required String userName,
    KeptForWhom? keptFor,
  }) async {
    final only = take.locationFilter.trim();
    final place = only.isNotEmpty
        ? only
        : item.place.isNotEmpty
        ? item.place
        : usualPlace;
    var base = item.shouldBe;
    if (item.offline && item.countedAt != null) {
      base =
          await _stockAt(item.productId, only, item.countedAt!) ??
          item.shouldBe;
    }
    final change = item.countedQty - base;
    if (change == 0) return _Written(base: base, place: place);
    return _write(
      marker: 'count_${take.id}_${take.round}_${_key(item)}',
      item: item,
      base: base,
      change: change,
      place: place,
      only: only.isNotEmpty,
      reason: 'Count: ${take.name}',
      countedAt: item.countedAt ?? take.startedAt,
      userId: userId,
      userName: userName,
      keptFor: keptFor,
    );
  }

  Future<_Written> _write({
    required String marker,
    required StockTakeItem item,
    required int base,
    required int change,
    required String place,
    required bool only,
    required String reason,
    required DateTime? countedAt,
    required String userId,
    required String userName,
    KeptForWhom? keptFor,
  }) => _db.runTransaction((txn) async {
    final markerRef = _col('auditLogs').doc(marker);
    final before = await txn.get(markerRef);
    final productRef = _col('products').doc(item.productId);
    final snap = await txn.get(productRef);
    if (!snap.exists) return _Written(base: base, place: place);
    final data = snap.data()!;
    await PlaceNames.learn(txn, _shop, [data]);
    final here = PlaceNames.now.of(place);
    final places = placesBeforeAdding(data, here);
    // It had gone through, and only the answer was lost.
    if (before.exists) {
      return _Written(
        base: base,
        place: here,
        change: safeInt(safeMap(before.data()?['changes'])['adjustmentDelta']),
        places: places,
      );
    }
    final unit = safeString(data['baseUnit'], safeString(data['unit'], 'pcs'));
    final convertedAt = data['unitsConvertedAt'];
    if (countedAt != null &&
        convertedAt is Timestamp &&
        countedAt.isBefore(convertedAt.toDate())) {
      return _Written.stuck('It is counted in $unit now. Count it again.');
    }

    final (:next, :moves) = settle(places, here, change, only: only);
    final kept = countsOf(data['heldLocationQuantities']);
    if (KeptShortException.after(places, next, kept, unit: unit)
        case final short?) {
      return _Written.stuck(
        short.wordsFor(keptFor?.call(item.productId, short.place) ?? const []),
      );
    }
    final name = safeString(data['name'], item.productName);
    final now = DateTime.now();
    final total = next.values.fold(0, (a, b) => a + b);
    final done = moves.values.fold(0, (a, b) => a + b);
    if (done == 0) return _Written(base: base, place: here, places: places);
    for (final MapEntry(key: at, value: by) in moves.entries) {
      if (by == 0) continue;
      txn.set(
        _col('transactions').doc(),
        StockTransactionModel(
          id: '',
          productId: item.productId,
          productName: name,
          type: TransactionType.adjustment,
          quantity: by.abs(),
          quantityDelta: by,
          location: at,
          reason: reason,
          userId: userId,
          userName: userName,
          date: now,
        ).toMap(),
      );
    }
    txn.set(
      markerRef,
      AuditLogModel(
        id: marker,
        action: 'adjustment',
        entityType: 'Product',
        entityId: item.productId,
        entityName: name,
        userId: userId,
        userName: userName,
        changes: {
          'adjustmentDelta': done,
          'location': moves.keys.join(', '),
          'reason': reason,
        },
        timestamp: now,
      ).toMap(),
    );
    txn.update(productRef, {
      'locationQuantities': next,
      'quantity': total,
      'updatedAt': Timestamp.fromDate(now),
    });
    return _Written(base: base, place: here, change: done, places: next);
  });

  /// Opens a finished count again and gives the stock back what it changed. The
  /// numbers are all still there, to put one right and save anew.
  Future<CountOutcome> takeBack(
    StockTakeModel take, {
    required String usualPlace,
    required String userId,
    required String userName,
    KeptForWhom? keptFor,
  }) async {
    final now = await _fresh(take.id);
    if (!now.isDone) return CountOutcome(take: now);
    final only = now.locationFilter.trim();
    final changed = now.items.where((i) => i.written != 0).toList();
    final given = <String, _Written>{};
    for (var from = 0; from < changed.length; from += _atOnce) {
      await Future.wait([
        for (final item in changed.skip(from).take(_atOnce))
          _write(
            marker: 'uncount_${now.id}_${now.round}_${_key(item)}',
            item: item,
            base: item.shouldBe,
            change: -item.written,
            place: only.isNotEmpty
                ? only
                : item.place.isNotEmpty
                ? item.place
                : usualPlace,
            only: only.isNotEmpty,
            reason: '${StockTransactionModel.undoReason} count: ${now.name}',
            countedAt: now.completedAt,
            userId: userId,
            userName: userName,
            keptFor: keptFor,
          ).then((done) => given[item.productId] = done),
      ]);
    }
    final open = now.copyWith(
      status: StockTakeStatus.inProgress,
      round: now.round + 1,
      items: [
        for (final item in now.items)
          // What could not be given back stays marked as written.
          given[item.productId]?.stuck != null
              ? item
              : item.copyWith(applied: false, written: 0),
      ],
    );
    await _db.runTransaction((txn) async {
      final snap = await txn.get(_doc(now.id));
      if (safeInt(snap.data()?['round']) != now.round) return;
      txn.update(_doc(now.id), {
        'status': 'inProgress',
        'round': open.round,
        'completedAt': FieldValue.delete(),
        'completedByName': FieldValue.delete(),
        'items': _maps(open.items),
        StockTakeModel.typedField: FieldValue.delete(),
      });
    });
    return CountOutcome(
      take: open,
      corrected: _corrected(given),
      stuck: [
        for (final item in now.items)
          if (given[item.productId]?.stuck case final why?) (item, why),
      ],
      stock: {
        for (final MapEntry(:key, :value) in given.entries) key: ?value.places,
      },
    );
  }

  /// What was in a place at [at], from the history. Null when nobody can say.
  Future<int?> _stockAt(String productId, String place, DateTime at) async {
    const server = GetOptions(source: Source.server);
    final product = _col('products').doc(productId);
    int amount(DocumentSnapshot<Map<String, dynamic>> snap) {
      final places = placesBeforeAdding(snap.data(), place);
      return place.isEmpty ? onShelves(places) : places[place] ?? 0;
    }

    // Read before and after the history. A sale in between would be in one of
    // them only, and the sum wrong by it.
    for (var i = 0; i < 3; i++) {
      final before = amount(await product.get(server));
      final moves = await _col('transactions')
          .where('productId', isEqualTo: productId)
          .where('date', isGreaterThan: Timestamp.fromDate(at))
          .orderBy('date', descending: true)
          .get(server);
      if (amount(await product.get(server)) != before) continue;
      return moves.docs.fold<int>(
        before,
        (left, doc) =>
            left -
            StockTransactionModel.fromMap(doc.data(), doc.id).effectOn(place),
      );
    }
    return null;
  }

  /// How many of [product] stand in [place], or on any shelf when that is empty.
  /// What came with an import has no place, and is taken to stand here.
  static int stockIn(ProductModel product, String place) {
    final somewhere = product.locationQuantities.values.any((n) => n > 0);
    return !somewhere
        ? product.quantity
        : place.isEmpty
        ? product.shelfQuantity
        : math.max(0, product.locationQuantities[place] ?? 0);
  }

  /// [change] put to a product: to [place] first. What that does not have is
  /// taken from the fullest of the others, unless the count was for [only] that
  /// place. Never below nothing.
  static ({Map<String, int> next, Map<String, int> moves}) settle(
    Map<String, int> places,
    String place,
    int change, {
    required bool only,
  }) {
    final next = {...places};
    final moves = <String, int>{};
    var left = change;
    void put(String at) {
      final had = next[at] ?? 0;
      final by = math.max(-had, left);
      if (by == 0) return;
      if (had + by == 0) {
        next.remove(at);
      } else {
        next[at] = had + by;
      }
      moves[at] = by;
      left -= by;
    }

    put(place);
    if (left < 0 && !only) {
      final others = places.keys.where((p) => p != place && isShelf(p)).toList()
        ..sort((a, b) => places[b]! - places[a]!);
      for (final other in others) {
        if (left == 0) break;
        put(other);
      }
    }
    return (next: next, moves: moves);
  }
}

/// What became of one number.
class _Written {
  const _Written({
    required this.base,
    required this.place,
    this.change = 0,
    this.places,
  }) : stuck = null;

  const _Written.stuck(String this.stuck)
    : base = 0,
      place = '',
      change = 0,
      places = null;

  /// What was there when it was counted.
  final int base;
  final String place;
  final int change;
  final Map<String, int>? places;
  final String? stuck;
}
