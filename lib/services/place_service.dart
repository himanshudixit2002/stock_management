import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/stock_hold_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/transfer_order_model.dart';
import '../utils/error_helpers.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/racks.dart';

/// How many goods and pieces were brought over, and how many goods had to stay.
typedef PlaceMoved = ({int goods, int pieces, int stayed});

/// Something about a place that cannot be done now, in words for a person.
/// Nothing was saved.
class PlaceException implements UserFacingException {
  const PlaceException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

typedef _Doc = DocumentSnapshot<Map<String, dynamic>>;
typedef _Ref = DocumentReference<Map<String, dynamic>>;

/// Gives places other names, closes them and opens them again, without losing a
/// piece.
///
/// A new name holds from the moment it is said: it stands in the shop's settings,
/// and [PlaceNames] reads everything by it. Writing the goods anew comes after
/// that, forty at a time. Until it is done, and if it never is, nothing is wrong,
/// so it can stop anywhere and go on tomorrow or on another phone.
class PlaceService {
  PlaceService({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  static const int perStep = 40;

  /// Writes that one commit may hold is 500.
  static const int _writes = 400;

  /// What a closed place had, in the audit log: which goods, how many, and whose
  /// slips. Without a time, so the audit page never loads it.
  static const _part = 'closedPart';
  static const _back = 'back_';

  _Ref get _shop => _db.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _shop.collection(name);

  // --- What the places are called ---------------------------------------------

  /// From now on [from] is called [to], for everybody.
  Future<void> rename(
    String from,
    String to, {
    required String userId,
    required String userName,
  }) => _change((txn, settings, places) {
    if (!places.contains(from)) return _gone(from);
    if (places.contains(to)) return 'You have $to already.';
    // [to] is no old name any more, whoever was called so once.
    final old = {...safeMap(settings['oldPlaceNames'])}..remove(to);
    final closed = {...safeMap(settings['closedPlaces'])};
    final wasClosed = closed.remove(to) != null;
    txn.update(_shop, {
      'settings.locations': [
        for (final place in places) place == from ? to : place,
      ],
      if (settings['mainPlace'] == from) 'settings.mainPlace': to,
      'settings.oldPlaceNames': {...old, from: to},
      if (wasClosed) 'settings.closedPlaces': closed,
      'settings.goodsToWrite': true,
    });
    _log(txn, 'rename_place', to, userId, userName, {'was': from});
    return null;
  });

  /// Closes [place], in which [pieces] lie. From now on they are in [to], and
  /// whatever still names [place] finds it there.
  Future<void> close(
    String place,
    String to, {
    int pieces = 0,
    required String userId,
    required String userName,
  }) async {
    if (await _isCounted(place)) {
      throw PlaceException(
        'A count of $place is not finished. Finish it first, or delete it.',
      );
    }
    await _change((txn, settings, places) {
      if (!places.contains(place)) return _gone(place);
      if (place == to || !places.contains(to)) return _gone(to);
      if (settings['placeComesBack'] != null) return _comesBack;
      final main = settings['mainPlace'] == place;
      final closed = ClosedPlace(
        name: place,
        id: _col('auditLogs').doc().id,
        to: to,
        at: DateTime.now(),
        byName: userName,
        pieces: pieces,
        wasMain: main,
        spot: places.indexOf(place),
      );
      txn.update(_shop, {
        'settings.locations': [
          for (final other in places)
            if (other != place) other,
        ],
        if (main) 'settings.mainPlace': to,
        'settings.oldPlaceNames': {
          for (final MapEntry(:key, :value) in safeMap(
            settings['oldPlaceNames'],
          ).entries)
            if (key != to) key: value,
          place: to,
        },
        'settings.closedPlaces': {
          ...safeMap(settings['closedPlaces']),
          place: closed.toMap(),
        },
        'settings.goodsToWrite': true,
      });
      _log(txn, 'close_place', place, userId, userName, {'to': to});
      return null;
    });
  }

  /// Opens a closed place again. Its goods come back with [bringBack], or stay
  /// where they are when [goods] is false.
  Future<void> openAgain(
    String place, {
    bool goods = true,
    required String userId,
    required String userName,
  }) => _change((txn, settings, places) {
    final closed = {...safeMap(settings['closedPlaces'])};
    if (places.contains(place) || closed[place] == null) {
      return '$place is open already.';
    }
    if (settings['placeComesBack'] != null) return _comesBack;
    final was = ClosedPlace.fromMap(place, safeMap(closed.remove(place)));
    final old = {...safeMap(settings['oldPlaceNames'])}..remove(place);
    final names = PlaceNames.from({...settings, 'oldPlaceNames': old});
    final home = names.of(was.to);
    final spot = was.spot < 0
        ? places.length
        : math.min(was.spot, places.length);
    txn.update(_shop, {
      'settings.locations': [...places.take(spot), place, ...places.skip(spot)],
      if (was.wasMain && settings['mainPlace'] == home)
        'settings.mainPlace': place,
      'settings.oldPlaceNames': old,
      'settings.closedPlaces': closed,
      if (goods)
        'settings.placeComesBack': {'place': place, 'id': was.id, 'from': home},
    });
    _log(txn, 'open_place', place, userId, userName, {'from': home});
    return null;
  });

  /// [name] is a new place now, and not what another one was called once.
  Future<void> forgetName(String name) => _change((txn, settings, places) {
    final old = {...safeMap(settings['oldPlaceNames'])};
    final closed = {...safeMap(settings['closedPlaces'])};
    final had = old.remove(name) != null;
    if (closed.remove(name) == null && !had) return null;
    txn.update(_shop, {
      'settings.oldPlaceNames': old,
      'settings.closedPlaces': closed,
    });
    return null;
  });

  static String _gone(String place) =>
      'There is no place called $place any more. Look at your places again.';
  static const _comesBack =
      'The goods of another place are still coming back. Wait until they are '
      'there.';

  /// Changes the settings of the shop, from what they are at this moment.
  /// [change] gives back why it cannot be done.
  Future<void> _change(
    String? Function(
      Transaction txn,
      Map<String, dynamic> settings,
      List<String> places,
    )
    change,
  ) async {
    // As a value: thrown inside, it would lose its type in a browser.
    final why = await _db.runTransaction<String?>((txn) async {
      final settings = safeMap((await txn.get(_shop)).data()?['settings']);
      return change(txn, settings, [
        if (settings['locations'] case final List<dynamic> places)
          for (final place in places) '$place',
      ]);
    });
    if (why != null) throw PlaceException(why);
  }

  void _log(
    Transaction txn,
    String action,
    String place,
    String userId,
    String userName,
    Map<String, Object> changes,
  ) {
    final ref = _col('auditLogs').doc();
    txn.set(
      ref,
      AuditLogModel(
        id: ref.id,
        action: action,
        entityType: 'Place',
        entityName: place,
        userId: userId,
        userName: userName,
        changes: changes,
        timestamp: DateTime.now(),
      ).toMap(),
    );
  }

  /// Whether somebody is counting [place]. The app says how many there should be:
  /// once its goods stand with those of another place, that is the sum of both,
  /// and whoever goes on counting the one would write the other off.
  Future<bool> _isCounted(String place) async {
    final counts = await _col(
      'stockTakes',
    ).where('status', whereIn: ['draft', 'inProgress']).get();
    return counts.docs.any(
      (doc) =>
          PlaceNames.now.of(safeString(doc.data()['locationFilter'])) == place,
    );
  }

  // --- Writing the goods anew -------------------------------------------------

  /// Writes [productIds] anew, each under the names its places have today, with
  /// its slips and racks. What came over from a closed place gets a line in the
  /// history, and is noted for [bringBack].
  ///
  /// Asking twice does no harm: a product that has no old name is left alone.
  /// False from [goOn] stops it after the step that runs; [onStep] says which are
  /// done.
  Future<PlaceMoved> writeAnew(
    Iterable<String> productIds, {
    required String userId,
    required String userName,
    void Function(List<String> part, int done, int all)? onStep,
    bool Function()? goOn,
  }) async {
    final ids = productIds.toSet().toList()..sort();
    onStep?.call(const [], 0, ids.length);
    final slips = await _openSlips();
    var (goods, pieces, done) = (0, 0, 0);
    for (final part in _parts(ids, slips)) {
      if (goOn?.call() == false) {
        return (goods: goods, pieces: pieces, stayed: ids.length - done);
      }
      final step = await _writeStep(part, slips, userId, userName);
      goods += step.goods;
      pieces += step.pieces;
      done += part.length;
      onStep?.call(part, done, ids.length);
    }
    // Their product was written anew before them, by a sale.
    final others = [
      for (final id in slips.keys)
        if (!ids.contains(id)) id,
    ];
    for (final part in _parts(others, slips)) {
      if (goOn?.call() == false)
        return (goods: goods, pieces: pieces, stayed: 0);
      await _writeStep(part, slips, userId, userName);
    }
    await _allowed(() => _shelvesAnew(userId));
    await _allowed(_parcelsAnew);
    await _allowed(_countsAnew);
    await _shop.update({'settings.goodsToWrite': FieldValue.delete()});
    return (goods: goods, pieces: pieces, stayed: 0);
  }

  /// The slips of goods that are kept aside now under an old name, by product.
  /// None for somebody who may not see or change them: they are read by the new
  /// name all the same.
  Future<Map<String, List<_Ref>>> _openSlips() async {
    final byProduct = <String, List<_Ref>>{};
    await _allowed(() async {
      final slips = await _col(
        'stockHolds',
      ).where('status', whereIn: ['active', 'partially_consumed']).get();
      for (final doc in slips.docs) {
        if (!PlaceNames.now.isOld(safeString(doc.data()['location']))) continue;
        (byProduct[safeString(doc.data()['productId'])] ??= []).add(
          doc.reference,
        );
      }
    });
    return byProduct;
  }

  /// Not everybody who may change places may change everything that names one.
  static Future<void> _allowed(Future<void> Function() step) async {
    try {
      await step();
    } catch (e) {
      if (!isDenied(e)) rethrow;
    }
  }

  /// In a browser an error from inside a transaction has lost its type.
  static bool isDenied(Object error) => error is FirebaseException
      ? error.code == 'permission-denied'
      : '$error'.contains('permission-denied');

  /// [ids] in parts that fit into one commit.
  static Iterable<List<String>> _parts(
    List<String> ids,
    Map<String, List<_Ref>> slips,
  ) sync* {
    var part = <String>[];
    var writes = 0;
    for (final id in ids) {
      final own = 2 + (slips[id]?.length ?? 0);
      if (part.length == perStep || part.isNotEmpty && writes + own > _writes) {
        yield part;
        part = [];
        writes = 0;
      }
      part.add(id);
      writes += own;
    }
    if (part.isNotEmpty) yield part;
  }

  Future<PlaceMoved> _writeStep(
    List<String> ids,
    Map<String, List<_Ref>> slips,
    String userId,
    String userName,
  ) async {
    try {
      return await _writeProducts(ids, slips, userId, userName);
    } catch (e) {
      // Who may read slips and not change them.
      final some = ids.any((id) => slips[id]?.isNotEmpty ?? false);
      if (!isDenied(e) || !some) rethrow;
      return _writeProducts(ids, const {}, userId, userName);
    }
  }

  Future<PlaceMoved> _writeProducts(
    List<String> ids,
    Map<String, List<_Ref>> slips,
    String userId,
    String userName,
  ) => _db.runTransaction<PlaceMoved>((txn) async {
    // Somebody can have given it a third name since, or opened it again.
    await PlaceNames.learn(txn, _shop, const [], always: true);
    final names = PlaceNames.now;
    final products = await Future.wait([
      for (final id in ids) txn.get(_col('products').doc(id)),
    ]);
    final kept = await Future.wait([
      for (final id in ids)
        for (final slip in slips[id] ?? const <_Ref>[]) txn.get(slip),
    ]);
    final now = DateTime.now();
    final stamp = Timestamp.fromDate(now);
    final parts = <String, _Part>{};
    _Part? partOf(String stored) {
      final closed = names.closed[names.said(stored)];
      return closed == null ? null : parts[closed.id] ??= _Part();
    }

    for (final slip in kept) {
      final place = safeString(slip.data()?['location']);
      if (!names.isOld(place)) continue;
      txn.update(slip.reference, {
        'location': names.of(place),
        'updatedAt': stamp,
      });
      partOf(
        place,
      )?.of(safeString(slip.data()!['productId'])).slips.add(slip.id);
    }

    var (goods, pieces) = (0, 0);
    for (final product in products) {
      final data = product.data();
      if (data == null) continue;
      final lies = safeMap(data['locationQuantities']);
      final held = safeMap(data['heldLocationQuantities']);
      final racks = racksFrom(data['racks']);
      if (![...lies.keys, ...held.keys, ...racks.keys].any(names.isOld)) {
        continue;
      }
      // The whole map, since a name can have a dot in it. How many there are in
      // all does not change.
      txn.update(product.reference, {
        'locationQuantities': countsOf(lies),
        if (held.isNotEmpty) 'heldLocationQuantities': countsOf(held),
        if (racks.isNotEmpty) 'racks': names.racks(racks),
        'updatedAt': stamp,
      });
      for (final MapEntry(key: place, value: rack) in racks.entries) {
        if (names.isOld(place)) partOf(place)?.of(product.id).rack = rack;
      }
      var moved = 0;
      lies.forEach((place, value) {
        final count = safeInt(value);
        final part = names.isOld(place) && count > 0 ? partOf(place) : null;
        // With a new name nothing was carried anywhere.
        if (part == null) return;
        part.of(product.id).pieces += count;
        moved += count;
        _line(
          txn,
          product,
          count,
          from: names.said(place),
          to: names.of(place),
          reason: '${names.said(place)} was closed',
          userId: userId,
          userName: userName,
          at: now,
        );
      });
      if (moved == 0) continue;
      goods++;
      pieces += moved;
    }
    parts.forEach(
      (id, part) =>
          txn.set(_col('auditLogs').doc(), part.toMap(id, userId, stamp)),
    );
    return (goods: goods, pieces: pieces, stayed: 0);
  });

  void _line(
    Transaction txn,
    _Doc product,
    int count, {
    required String from,
    required String to,
    required String reason,
    required String userId,
    required String userName,
    required DateTime at,
  }) => txn.set(
    _col('transactions').doc(),
    StockTransactionModel(
      id: '',
      productId: product.id,
      productName: safeString(product.data()?['name']),
      type: TransactionType.transfer,
      quantity: count,
      location: '$from → $to',
      reason: reason,
      userId: userId,
      userName: userName,
      date: at,
    ).toMap(),
  );

  /// The racks that were said for a whole shelf.
  Future<void> _shelvesAnew(String userId) async {
    final shelves = [
      for (final doc in (await _col('categories').get()).docs)
        if (racksFrom(doc.data()['racks']).keys.any(PlaceNames.now.isOld))
          doc.reference,
    ];
    for (var at = 0; at < shelves.length; at += 100) {
      await _db.runTransaction<void>((txn) async {
        final docs = await Future.wait([
          for (final shelf in shelves.skip(at).take(100)) txn.get(shelf),
        ]);
        final names = PlaceNames.now;
        final now = Timestamp.now();
        final parts = <String, _Part>{};
        for (final doc in docs) {
          final racks = racksFrom(doc.data()?['racks']);
          final old = racks.keys.where(names.isOld).toList();
          if (old.isEmpty) continue;
          txn.update(doc.reference, {
            'racks': names.racks(racks),
            'updatedAt': now,
          });
          for (final place in old) {
            final closed = names.closed[names.said(place)];
            if (closed == null) continue;
            (parts[closed.id] ??= _Part()).shelves[doc.id] = racks[place]!;
          }
        }
        parts.forEach(
          (id, part) =>
              txn.set(_col('auditLogs').doc(), part.toMap(id, userId, now)),
        );
      });
    }
  }

  /// Parcels that are open. They arrive all the same, but a new place can be
  /// called what this one was called. One to or from a closed place keeps its
  /// name, for the day that place opens again.
  Future<void> _parcelsAnew() async {
    final names = PlaceNames.now;
    final open = await _col(
      'transferOrders',
    ).where('status', whereIn: ['draft', 'dispatched']).get();
    for (final doc in open.docs) {
      final parcel = TransferOrderModel.fromMap(doc.data(), doc.id);
      final packed = parcel.status == TransferOrderStatus.draft;
      final fields = {
        for (final end in const ['fromLocation', 'toLocation'])
          if (safeString(doc.data()[end]) case final place
              when names.isOld(place) && names.said(place) != place)
            end: names.said(place),
        // From a place to itself. Nothing has left yet.
        if (packed && parcel.fromLocation == parcel.toLocation)
          'status': TransferOrderModel.statusToString(
            TransferOrderStatus.cancelled,
          ),
      };
      if (fields.isEmpty) continue;
      await doc.reference.update({...fields, 'updatedAt': Timestamp.now()});
    }
  }

  Future<void> _countsAnew() async {
    final names = PlaceNames.now;
    final open = await _col(
      'stockTakes',
    ).where('status', whereIn: ['draft', 'inProgress']).get();
    for (final doc in open.docs) {
      final place = safeString(doc.data()['locationFilter']);
      if (!names.isOld(place)) continue;
      await doc.reference.update({'locationFilter': names.of(place)});
    }
  }

  // --- Open again -------------------------------------------------------------

  /// Brings back to [place] what it had when it was closed, noted under [id].
  /// [from] is where that went. What was sold since stays sold: `stayed` counts
  /// the goods of which fewer came back.
  Future<PlaceMoved> bringBack({
    required String place,
    required String id,
    required String from,
    required String userId,
    required String userName,
    void Function(int done, int all)? onStep,
    bool Function()? goOn,
  }) async {
    final parts = (await _col(
      'auditLogs',
    ).where(_part, isEqualTo: id).get()).docs;
    int goodsIn(_Doc part) => _Part.fromMap(safeMap(part.data())).goods.length;
    final all = parts.fold(0, (sum, part) => sum + goodsIn(part));
    var (goods, pieces, stayed, done) = (0, 0, 0, 0);
    onStep?.call(done, all);
    for (final (i, part) in parts.indexed) {
      if (goOn?.call() == false) break;
      final step = await _backStep(part, place, from, userId, userName);
      goods += step.goods;
      pieces += step.pieces;
      stayed += step.stayed;
      onStep?.call(done += goodsIn(part), all);
      if (i + 1 < parts.length) continue;
      await _shop.update({'settings.placeComesBack': FieldValue.delete()});
    }
    if (parts.isEmpty) {
      await _shop.update({'settings.placeComesBack': FieldValue.delete()});
    }
    return (goods: goods, pieces: pieces, stayed: stayed);
  }

  Future<PlaceMoved> _backStep(
    _Doc part,
    String place,
    String from,
    String userId,
    String userName,
  ) => _db.runTransaction<PlaceMoved>((txn) async {
    final mark = _col('auditLogs').doc('$_back${part.id}');
    if ((await txn.get(mark)).exists) return (goods: 0, pieces: 0, stayed: 0);
    await PlaceNames.learn(txn, _shop, const [], always: true);
    final home = PlaceNames.now.of(from);
    final had = _Part.fromMap(safeMap(part.data()));
    final products = await Future.wait([
      for (final id in had.goods.keys) txn.get(_col('products').doc(id)),
    ]);
    final slips = {
      for (final slip in await Future.wait([
        for (final one in had.goods.values)
          for (final id in one.slips) txn.get(_col('stockHolds').doc(id)),
      ]))
        slip.id: slip,
    };
    final shelves = await Future.wait([
      for (final id in had.shelves.keys) txn.get(_col('categories').doc(id)),
    ]);
    final now = DateTime.now();
    final stamp = Timestamp.fromDate(now);
    var (goods, pieces, stayed) = (0, 0, 0);
    for (final product in products) {
      final data = product.data();
      if (data == null) continue;
      final was = had.goods[product.id]!;
      final lies = countsOf(data['locationQuantities']);
      final held = countsOf(data['heldLocationQuantities']);
      var kept = 0;
      for (final id in was.slips) {
        final slip = slips[id]!;
        if (slip.data() == null) continue;
        final line = StockHoldModel.fromMap(slip.data()!, id);
        if (!line.isOpen || line.location != home) continue;
        kept += line.remainingQuantity;
        txn.update(slip.reference, {'location': place, 'updatedAt': stamp});
      }
      // Counted in another unit since: nobody can say how many of them it were.
      final counted = data['unitsConvertedAt'];
      final same = counted is! Timestamp || counted.compareTo(had.at) <= 0;
      final int wanted = same ? math.max(was.pieces, kept) : kept;
      final free = math.max(0, (lies[home] ?? 0) - (held[home] ?? 0));
      final int back = kept + math.min(wanted - kept, free);
      _carry(held, home, place, kept);
      _carry(lies, home, place, back);
      final racks = racksFrom(data['racks']);
      txn.update(product.reference, {
        'locationQuantities': lies,
        if (kept > 0) 'heldLocationQuantities': held,
        if (was.rack.isNotEmpty && racks[place] == null)
          'racks': {...racks, place: was.rack},
        'updatedAt': stamp,
      });
      if (back < was.pieces) stayed++;
      if (back <= 0) continue;
      goods++;
      pieces += back;
      _line(
        txn,
        product,
        back,
        from: home,
        to: place,
        reason: '$place is open again',
        userId: userId,
        userName: userName,
        at: now,
      );
    }
    for (final shelf in shelves) {
      final racks = racksFrom(shelf.data()?['racks']);
      if (!shelf.exists || racks[place] != null) continue;
      txn.update(shelf.reference, {
        'racks': {...racks, place: had.shelves[shelf.id]},
        'updatedAt': stamp,
      });
    }
    txn.set(mark, {'userId': userId, 'of': part.id});
    return (goods: goods, pieces: pieces, stayed: stayed);
  });

  static void _carry(Map<String, int> counts, String from, String to, int n) {
    if (n <= 0) return;
    final left = (counts[from] ?? 0) - n;
    left > 0 ? counts[from] = left : counts.remove(from);
    counts[to] = (counts[to] ?? 0) + n;
  }

  // --- Goods in a place the shop does not have ----------------------------------

  /// The ids of the goods that lie at [place], or are kept aside there.
  Future<Set<String>> goodsAt(String place) async {
    final found = await Future.wait([
      for (final field in ['locationQuantities', 'heldLocationQuantities'])
        _col(
          'products',
        ).where(FieldPath([field, place]), isGreaterThanOrEqualTo: 0).get(),
    ]);
    return {
      for (final page in found)
        for (final doc in page.docs) doc.id,
    };
  }

  /// The slips of goods kept aside at [place], by product. Null for somebody who
  /// may not see them.
  Future<Map<String, List<_Ref>>?> _slipsAt(String place) async {
    try {
      final slips = await _col(
        'stockHolds',
      ).where('location', isEqualTo: place).get();
      final byProduct = <String, List<_Ref>>{};
      for (final doc in slips.docs) {
        (byProduct[safeString(doc.data()['productId'])] ??= []).add(
          doc.reference,
        );
      }
      return byProduct;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  /// Moves all goods from [from], which is none of the shop's places, to [to],
  /// with those kept aside and their slips, each with a line in the history.
  ///
  /// What was sold from there in the meantime is not brought back: each step
  /// counts again what lies there now. A step that was cut off is done by asking
  /// once more.
  Future<PlaceMoved> moveAll({
    required String from,
    required String to,
    required String userId,
    required String userName,
    String reason = '',
    void Function(int done, int all)? onStep,
  }) async {
    if (from.isEmpty || to.isEmpty || from == to) {
      throw ArgumentError('two different places are needed');
    }
    final ids = (await goodsAt(from)).toList()..sort();
    final slips = await _slipsAt(from);
    var (goods, pieces, stayed) = (0, 0, 0);
    for (var at = 0; at < ids.length; at += perStep) {
      final part = ids.sublist(at, math.min(at + perStep, ids.length));
      final step = await _db.runTransaction<PlaceMoved>((txn) async {
        final products = await Future.wait([
          for (final id in part) txn.get(_col('products').doc(id)),
        ]);
        final kept = await Future.wait([
          for (final id in part)
            for (final slip in slips?[id] ?? const <_Ref>[]) txn.get(slip),
        ]);
        final now = DateTime.now();
        var (goods, pieces, stayed) = (0, 0, 0);
        for (final product in products) {
          final data = product.data();
          if (data == null) continue;
          final lies = countsOf(data['locationQuantities']);
          final held = countsOf(data['heldLocationQuantities']);
          final here = lies.remove(from) ?? 0;
          final heldHere = held.remove(from) ?? 0;
          if (heldHere > 0 && slips == null) {
            // Their slips would go on naming the old place.
            stayed++;
            continue;
          }
          if (here > 0) lies[to] = (lies[to] ?? 0) + here;
          if (heldHere > 0) held[to] = (held[to] ?? 0) + heldHere;
          txn.update(product.reference, {
            'locationQuantities': lies,
            if (heldHere > 0) 'heldLocationQuantities': held,
            'updatedAt': Timestamp.fromDate(now),
          });
          if (here <= 0) continue;
          goods++;
          pieces += here;
          _line(
            txn,
            product,
            here,
            from: from,
            to: to,
            reason: reason,
            userId: userId,
            userName: userName,
            at: now,
          );
        }
        for (final slip in kept) {
          if (slip.data()?['location'] != from) continue;
          txn.update(slip.reference, {
            'location': to,
            'updatedAt': Timestamp.fromDate(now),
          });
        }
        return (goods: goods, pieces: pieces, stayed: stayed);
      });
      goods += step.goods;
      pieces += step.pieces;
      stayed += step.stayed;
      onStep?.call(math.min(at + perStep, ids.length), ids.length);
    }
    return (goods: goods, pieces: pieces, stayed: stayed);
  }
}

/// What one step of a closing took over: of each product how many pieces, the
/// slips on them and its own rack, and the racks of whole shelves.
class _Part {
  _Part({Timestamp? at}) : at = at ?? Timestamp.now();

  factory _Part.fromMap(Map<String, dynamic> map) {
    final at = map['at'];
    final part = _Part(at: at is Timestamp ? at : null);
    safeMap(map['goods']).forEach((id, value) {
      final one = safeMap(value);
      part.of(id)
        ..pieces = safeInt(one['n'])
        ..rack = safeString(one['rack'])
        ..slips.addAll([
          for (final slip in (one['slips'] as List?) ?? const []) '$slip',
        ]);
    });
    safeMap(
      map['shelves'],
    ).forEach((id, rack) => part.shelves[id] = safeString(rack));
    return part;
  }

  final Timestamp at;
  final Map<String, _Had> goods = {};
  final Map<String, String> shelves = {};

  _Had of(String productId) => goods[productId] ??= _Had();

  Map<String, dynamic> toMap(String id, String userId, Timestamp at) => {
    PlaceService._part: id,
    'userId': userId,
    'at': at,
    if (goods.isNotEmpty)
      'goods': {
        for (final MapEntry(key: product, value: had) in goods.entries)
          product: {
            'n': had.pieces,
            if (had.rack.isNotEmpty) 'rack': had.rack,
            if (had.slips.isNotEmpty) 'slips': had.slips,
          },
      },
    if (shelves.isNotEmpty) 'shelves': shelves,
  };
}

class _Had {
  int pieces = 0;
  String rack = '';
  final List<String> slips = [];
}
