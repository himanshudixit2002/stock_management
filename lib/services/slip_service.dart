import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/name_slip.dart';
import '../models/product_model.dart' show kUnassignedHoldLocation;
import '../models/stock_hold_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/error_helpers.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/stock_places.dart';
import '../utils/unit_conversion.dart' show sameLabel;
import 'cost_at_sale.dart';

/// Goods that could not be tied up or let go, in words for the person who stands
/// before them. Nothing was saved.
class SlipException implements UserFacingException {
  const SlipException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// One thing to tie up.
class SlipGoods {
  const SlipGoods({
    required this.productId,
    required this.name,
    required this.quantity,
    this.unit = '',
    this.price,
  });

  final String productId;
  final String name;
  final int quantity;

  /// What [quantity] was counted in. The product may count in another unit since.
  final String unit;

  /// Of one piece. It stays on the slip, also when the price changes.
  final double? price;
}

/// A slip that is being written.
class SlipDraft {
  const SlipDraft({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.goods,
    this.customerPhone = '',
    this.onto,
    this.place = '',
    this.until,
    this.note = '',
  });

  /// Made on the device before the first press, so that a second one finds it.
  final String id;

  /// The slip these goods go on, when that person has one already.
  final NameSlip? onto;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final List<SlipGoods> goods;

  /// Where they are tied up. What this place lacks is kept where it lies.
  final String place;

  /// The last day they wait for it.
  final DateTime? until;
  final String note;
}

/// What is on a new slip already when its page opens: the goods that lie on the
/// counter, and whose bill it was.
class TieStart {
  const TieStart({
    required this.goods,
    this.customerId = '',
    this.name = '',
    this.phone = '',
    this.onTied,
  });

  final List<SlipGoods> goods;
  final String customerId;
  final String name;
  final String phone;

  /// Once they are tied up. The bill they came from is not needed any more.
  final void Function()? onTied;
}

/// Ties goods up for a person, and lets them go again.
///
/// Every step is one transaction over all lines of a slip, and reads each of them
/// again inside it. The lines have ids made of the slip's own, so tying a second
/// time finds the first.
class SlipService {
  SlipService({required this.companyId, FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _firestore;

  /// Each of them is read and written in one go.
  static const int maxLines = 100;

  DocumentReference<Map<String, dynamic>> get _shop =>
      _firestore.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> _collection(String name) =>
      _shop.collection(name);

  CollectionReference<Map<String, dynamic>> get _holds =>
      _collection('stockHolds');

  /// For a slip that is about to be written, without a round trip.
  String newId() => _holds.doc().id;

  /// Where [many] pieces are tied up: in [first] as far as they are free there,
  /// and what is missing where the most are. Null when the shop has not so many.
  static Map<String, int>? placesFor(
    Map<String, int> places,
    Map<String, int> kept,
    String first,
    int many,
  ) {
    final now = {...kept};
    final found = <String, int>{};
    var left = many;
    final others =
        [
          for (final place in places.keys)
            if (place != first && isShelf(place)) place,
        ]..sort(
          (a, b) => freeAtPlace(
            places,
            now,
            b,
          ).compareTo(freeAtPlace(places, now, a)),
        );
    for (final place in [if (first.isNotEmpty) first, ...others]) {
      final take = math.min(left, freeAtPlace(places, now, place));
      if (take <= 0) continue;
      found[place] = take;
      now[place] = (now[place] ?? 0) + take;
      left -= take;
    }
    return left > 0 ? null : found;
  }

  /// Ties [draft] up. The goods stay in the stock, and nobody else is sold them.
  Future<void> tie(
    SlipDraft draft, {
    required String userId,
    required String userName,
  }) async {
    final goods = [
      for (final line in draft.goods)
        if (line.quantity > 0 && line.productId.isNotEmpty) line,
    ];
    if (draft.customerName.trim().isEmpty) {
      throw const SlipException('Whose is it? Write a name.');
    }
    if (goods.isEmpty) {
      throw const SlipException('Put something on the slip first.');
    }
    if (goods.length > maxLines) {
      throw const SlipException(
        'One slip holds $maxLines different things. Make two.',
      );
    }
    if (whyNoShelf(draft.place) case final why?) throw SlipException(why);
    final slipId = draft.onto?.id ?? draft.id;

    await _run((txn) async {
      final first = _holds.doc(_lineId(draft.id, 0));
      if ((await txn.get(first)).exists) return null;
      final before = draft.onto == null
          ? const <StockHoldModel>[]
          : [
              for (final line in await _readLines(
                txn,
                draft.onto!.lines.map(_id),
              ))
                if (line.isOpen) line,
            ];
      if (draft.onto != null && before.isEmpty) {
        return const SlipException(
          'The other goods of this slip were handed out or put back meanwhile. '
          'Make a new slip.',
        );
      }
      final until = draft.until ?? draft.onto?.until;
      final products = await _readProducts(txn, {
        for (final line in goods) line.productId,
      });
      final kept = {
        for (final MapEntry(key: id, value: data) in products.entries)
          id: countsOf(data['heldLocationQuantities']),
      };
      final now = DateTime.now();
      final lines = <StockHoldModel>[];
      final short = <String>[];
      for (final line in goods) {
        final data = products[line.productId];
        if (data == null) {
          return SlipException(
            '${line.name} is not in your products now. Take it off the slip.',
          );
        }
        final name = safeString(data['name'], line.name);
        final unit = _unitOf(data);
        if (line.unit.isNotEmpty && !sameLabel(line.unit, unit)) {
          return SlipException(
            '$name is now counted in $unit, not ${line.unit}. Check how many.',
          );
        }
        final held = kept[line.productId]!;
        final stored = countsOf(data['locationQuantities']);
        // Stock that has no place yet is kept without one.
        final where = stored.isEmpty
            ? (safeInt(data['quantity']) - _sum(held) >= line.quantity
                  ? {kUnassignedHoldLocation: line.quantity}
                  : null)
            : placesFor(
                stored,
                held,
                PlaceNames.now.of(draft.place.trim()),
                line.quantity,
              );
        if (where == null) {
          final free = stored.isEmpty
              ? safeInt(data['quantity']) - _sum(held)
              : freeOnShelves(stored, held);
          short.add(_tooFew(name, unit, math.max(0, free), held));
          continue;
        }
        for (final MapEntry(key: place, value: many) in where.entries) {
          held[place] = (held[place] ?? 0) + many;
          lines.add(
            StockHoldModel(
              id: _lineId(draft.id, lines.length),
              productId: line.productId,
              productName: name,
              location: place == kUnassignedHoldLocation ? '' : place,
              quantity: many,
              sourceType: StockHoldSourceType.slip,
              sourceId: slipId,
              challanNumber: draft.onto?.code ?? NameSlip.codeOf(slipId),
              customerId: draft.customerId,
              customerName: draft.customerName.trim(),
              customerPhone: draft.customerPhone.trim(),
              price: line.price,
              // An app from before shows this in place of the name.
              reason: draft.customerName.trim(),
              notes: draft.note.trim(),
              createdBy: userId,
              createdByName: userName,
              createdAt: now,
              updatedAt: now,
              expiresAt: until,
            ),
          );
        }
      }
      if (short.isNotEmpty) {
        return SlipException(
          [
            ...short.take(3),
            if (short.length > 3) 'And ${short.length - 3} more.',
          ].join('\n'),
        );
      }

      // One bundle waits till one day.
      for (final line in before) {
        if (line.expiresAt == until) continue;
        txn.update(_holds.doc(line.id), {
          'expiresAt': until == null ? null : Timestamp.fromDate(until),
          'updatedAt': Timestamp.fromDate(now),
        });
      }
      for (final line in lines) {
        txn.set(_holds.doc(line.id), line.toMap());
        _writeHistory(
          txn,
          line,
          type: TransactionType.hold,
          many: line.quantity,
          reason: 'Kept aside for ${line.customerName}',
          now: now,
          userId: userId,
          userName: userName,
        );
      }
      for (final MapEntry(key: id, value: held) in kept.entries) {
        _writeKept(txn, id, held, now);
      }
      _writeAudit(
        txn,
        slipId,
        draft.customerName,
        action: 'slip_tied',
        pieces: lines.fold(0, (all, l) => all + l.quantity),
        now: now,
        userId: userId,
        userName: userName,
      );
      return null;
    });
  }

  /// Puts back what is still kept on [slip], or only as many of a line as [only]
  /// says, by its id. Anybody can be sold it again.
  ///
  /// Gives back how many went, by line, to [keepAgain] them.
  Future<Map<String, int>> putBack(
    NameSlip slip, {
    Map<String, int>? only,
    required String userId,
    required String userName,
  }) async {
    final went = <String, int>{};
    await _run((txn) async {
      went.clear();
      final lines = await _readLines(txn, only?.keys ?? slip.lines.map(_id));
      final products = await _readProducts(txn, {
        for (final line in lines) line.productId,
      });
      final kept = {
        for (final MapEntry(key: id, value: data) in products.entries)
          id: countsOf(data['heldLocationQuantities']),
      };
      final now = DateTime.now();
      for (final line in lines) {
        final many = math.min(
          line.remainingQuantity,
          only?[line.id] ?? line.remainingQuantity,
        );
        if (many <= 0) continue;
        went[line.id] = many;
        // The product may be deleted. Its slip can still be let go.
        if (kept[line.productId] case final held?) {
          _take(held, _bucket(line), many);
        }
        _writeLine(
          txn,
          line.copyWith(releasedQuantity: line.releasedQuantity + many),
          now,
        );
        _writeHistory(
          txn,
          line,
          type: TransactionType.holdRelease,
          many: many,
          reason: 'Put back, was kept for ${slip.name}',
          now: now,
          userId: userId,
          userName: userName,
        );
      }
      if (went.isEmpty) return null;
      for (final MapEntry(key: id, value: held) in kept.entries) {
        _writeKept(txn, id, held, now);
      }
      _writeAudit(
        txn,
        slip.id,
        slip.name,
        action: 'slip_put_back',
        pieces: _sum(went),
        now: now,
        userId: userId,
        userName: userName,
      );
      return null;
    });
    return went;
  }

  /// Takes [putBack] back: ties up again what it gave, as long as nobody has
  /// bought it since.
  Future<void> keepAgain(
    NameSlip slip,
    Map<String, int> went, {
    required String userId,
    required String userName,
  }) => _run((txn) async {
    final lines = await _readLines(txn, went.keys);
    final products = await _readProducts(txn, {
      for (final line in lines) line.productId,
    });
    final kept = {
      for (final MapEntry(key: id, value: data) in products.entries)
        id: countsOf(data['heldLocationQuantities']),
    };
    final now = DateTime.now();
    var again = 0;
    for (final line in lines) {
      final many = math.min(went[line.id] ?? 0, line.releasedQuantity);
      final data = products[line.productId];
      if (many <= 0 || data == null) continue;
      final held = kept[line.productId]!;
      final stored = countsOf(data['locationQuantities']);
      final free = line.hasLocation
          ? freeAtPlace(stored, held, line.location)
          : stored.isEmpty
          ? safeInt(data['quantity']) - _sum(held)
          : freeOnShelves(stored, held);
      if (free < many) {
        return SlipException(
          'Some of ${line.productName} is sold already, so this cannot be '
          'undone.',
        );
      }
      again += many;
      held[_bucket(line)] = (held[_bucket(line)] ?? 0) + many;
      _writeLine(
        txn,
        line.copyWith(releasedQuantity: line.releasedQuantity - many),
        now,
      );
      _writeHistory(
        txn,
        line,
        type: TransactionType.hold,
        many: many,
        reason: 'Kept aside again for ${slip.name}',
        now: now,
        userId: userId,
        userName: userName,
      );
    }
    if (again == 0) return null;
    for (final MapEntry(key: id, value: held) in kept.entries) {
      _writeKept(txn, id, held, now);
    }
    _writeAudit(
      txn,
      slip.id,
      slip.name,
      action: 'slip_tied_again',
      pieces: again,
      now: now,
      userId: userId,
      userName: userName,
    );
    return null;
  });

  /// They came and took it, and no bill is written here. The goods leave the
  /// stock. What is kept in no place leaves from [place].
  Future<void> handOver(
    NameSlip slip, {
    String place = '',
    Map<String, int>? only,
    required String userId,
    required String userName,
  }) => _run((txn) async {
    final lines = await _readLines(txn, only?.keys ?? slip.lines.map(_id));
    final products = await _readProducts(txn, {
      for (final line in lines) line.productId,
    });
    final usual = PlaceNames.now.of(place.trim());
    final kept = {
      for (final MapEntry(key: id, value: data) in products.entries)
        id: countsOf(data['heldLocationQuantities']),
    };
    final stock = {
      for (final MapEntry(key: id, value: data) in products.entries)
        id: placesBeforeAdding(data, usual),
    };
    final now = DateTime.now();
    var gone = 0;
    for (final line in lines) {
      final many = math.min(
        line.remainingQuantity,
        only?[line.id] ?? line.remainingQuantity,
      );
      if (many <= 0) continue;
      final data = products[line.productId];
      if (data == null) {
        return SlipException(
          '${line.productName} is not in your products any more. Put it back '
          'instead.',
        );
      }
      final from = line.hasLocation ? line.location : usual;
      if (from.isEmpty) return const SlipException('Choose the place.');
      if (whyNoShelf(from) case final why?) return SlipException(why);
      final held = kept[line.productId]!;
      _take(held, _bucket(line), many);
      // What is kept there for somebody else stays.
      final free = freeAtPlace(stock[line.productId]!, held, from);
      if (free < many) {
        return SlipException(
          free <= 0
              ? '${line.productName}: nothing in $from can go. Count it again.'
              : '${line.productName}: only $free ${_unitOf(data)} can leave '
                    '$from.',
        );
      }
      _take(stock[line.productId]!, from, many);
      gone += many;
      _writeLine(
        txn,
        line.copyWith(consumedQuantity: line.consumedQuantity + many),
        now,
        by: (userId, userName),
      );
      _writeHistory(
        txn,
        line,
        type: TransactionType.stockOut,
        many: many,
        place: from,
        cost: CostAtSale.snapshotFromCostPrice(
          data['costPrice'] == null ? null : safeDouble(data['costPrice']),
        ),
        reason: 'Given to ${slip.name}, was kept aside',
        now: now,
        userId: userId,
        userName: userName,
      );
    }
    if (gone == 0) {
      return const SlipException('Nothing is kept on this slip any more.');
    }
    for (final MapEntry(key: id, value: held) in kept.entries) {
      _writeKept(txn, id, held, now, places: stock[id]);
    }
    _writeAudit(
      txn,
      slip.id,
      slip.name,
      action: 'slip_handed_over',
      pieces: gone,
      now: now,
      userId: userId,
      userName: userName,
    );
    return null;
  });

  /// Makes a slip of what was kept aside before there were slips, and gives its id:
  /// a bill can only name a slip. Nothing else changes on it.
  Future<String> asSlip(NameSlip slip) async {
    if (slip.isSlip || slip.isOrder) return slip.id;
    final id = slip.lines.first.id;
    final batch = _firestore.batch();
    for (final line in slip.lines) {
      batch.update(_holds.doc(line.id), {
        'sourceType': 'slip',
        'sourceId': id,
        'updatedAt': Timestamp.now(),
      });
    }
    await batch.commit();
    return id;
  }

  /// Writes another day or another note on every line of [slip], or who told them
  /// that it waits. An ordinary change, so it works without internet.
  Future<void> change(
    NameSlip slip, {
    DateTime? until,
    bool noDay = false,
    String? note,
    String? remindedBy,
  }) {
    final batch = _firestore.batch();
    for (final line in slip.lines) {
      batch.update(_holds.doc(line.id), {
        if (until != null) 'expiresAt': Timestamp.fromDate(until),
        if (noDay) 'expiresAt': null,
        'notes': ?note?.trim(),
        if (remindedBy != null) ...{
          'remindedAt': Timestamp.now(),
          'remindedByName': remindedBy,
        },
        'updatedAt': Timestamp.now(),
      });
    }
    return batch.commit();
  }

  // --- Pieces of the above ---------------------------------------------------

  static String _lineId(String slipId, int line) => '$slipId-$line';
  static String _id(StockHoldModel line) => line.id;
  static String _bucket(StockHoldModel line) =>
      line.hasLocation ? line.location : kUnassignedHoldLocation;

  static String _unitOf(Map<String, dynamic> product) =>
      safeString(product['baseUnit'], safeString(product['unit'], 'pcs'));

  static int _sum(Map<String, int> counts) =>
      counts.values.fold(0, (all, n) => all + n);

  static void _take(Map<String, int> counts, String place, int many) {
    final left = (counts[place] ?? 0) - many;
    left > 0 ? counts[place] = left : counts.remove(place);
  }

  static String _tooFew(
    String name,
    String unit,
    int free,
    Map<String, int> held,
  ) {
    final others = _sum(held);
    return [
      free == 0 ? '$name: none is free' : '$name: only $free $unit are free',
      if (others > 0) ', $others are kept for others',
      '.',
    ].join();
  }

  Future<Map<String, Map<String, dynamic>>> _readProducts(
    Transaction txn,
    Set<String> ids,
  ) async {
    final docs = await Future.wait([
      for (final id in ids) txn.get(_collection('products').doc(id)),
    ]);
    await PlaceNames.learn(txn, _shop, [for (final doc in docs) doc.data()]);
    return {
      for (final doc in docs)
        if (doc.data() case final data?) doc.id: data,
    };
  }

  Future<List<StockHoldModel>> _readLines(
    Transaction txn,
    Iterable<String> ids,
  ) async {
    final docs = await Future.wait([
      for (final id in ids) txn.get(_holds.doc(id)),
    ]);
    return [
      for (final doc in docs)
        if (doc.data() case final data?) StockHoldModel.fromMap(data, doc.id),
    ];
  }

  void _writeKept(
    Transaction txn,
    String productId,
    Map<String, int> held,
    DateTime now, {
    Map<String, int>? places,
  }) => txn.update(_collection('products').doc(productId), {
    if (places != null) ...{
      'quantity': _sum(places),
      'locationQuantities': places,
    },
    'heldQuantity': _sum(held),
    'heldLocationQuantities': held,
    'updatedAt': Timestamp.fromDate(now),
  });

  void _writeLine(
    Transaction txn,
    StockHoldModel line,
    DateTime now, {
    (String, String)? by,
  }) => txn.update(_holds.doc(line.id), {
    'releasedQuantity': line.releasedQuantity,
    'consumedQuantity': line.consumedQuantity,
    'status': line.remainingQuantity > 0
        ? (line.consumedQuantity > 0 ? 'partially_consumed' : 'active')
        : line.consumedQuantity > 0
        ? 'consumed'
        : 'released',
    'updatedAt': Timestamp.fromDate(now),
    if (by case (final id, final name)) ...{
      'lastConsumedBy': id,
      'lastConsumedByName': name,
    },
  });

  void _writeHistory(
    Transaction txn,
    StockHoldModel line, {
    required TransactionType type,
    required int many,
    required String reason,
    required DateTime now,
    required String userId,
    required String userName,
    String? place,
    double? cost,
  }) => txn.set(
    _collection('transactions').doc(),
    StockTransactionModel(
      id: '',
      productId: line.productId,
      productName: line.productName,
      type: type,
      quantity: many,
      location: place ?? line.location,
      reason: reason,
      userId: userId,
      userName: userName,
      date: now,
      unitCostAtSale: cost,
    ).toMap(),
  );

  void _writeAudit(
    Transaction txn,
    String slipId,
    String name, {
    required String action,
    required int pieces,
    required DateTime now,
    required String userId,
    required String userName,
  }) {
    final ref = _collection('auditLogs').doc();
    txn.set(
      ref,
      AuditLogModel(
        id: ref.id,
        action: action,
        entityType: 'StockHold',
        entityId: slipId,
        entityName: name,
        userId: userId,
        userName: userName,
        changes: {'units': pieces},
        timestamp: now,
      ).toMap(),
    );
  }

  /// Problems come back as values and are thrown out here. One that is thrown
  /// inside a transaction crosses into JavaScript on the web and loses its type on
  /// the way back.
  Future<void> _run(
    Future<SlipException?> Function(Transaction txn) work,
  ) async {
    if (companyId.isEmpty) {
      throw const SlipException(
        'Your shop is still loading. Try again in a moment.',
      );
    }
    final failure = await _firestore.runTransaction<SlipException?>(work);
    if (failure != null) throw failure;
  }
}
