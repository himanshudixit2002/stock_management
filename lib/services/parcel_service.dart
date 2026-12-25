import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/transfer_order_model.dart';
import '../utils/date_formats.dart';
import '../utils/error_helpers.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/stock_places.dart';
import '../utils/unit_conversion.dart' show sameLabel;
import 'cost_at_sale.dart';

/// A parcel that could not be sent or opened, in words for the person who stands
/// beside it. Nothing was saved.
class ParcelException implements UserFacingException {
  const ParcelException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Somebody did something with this parcel since it was looked at.
class ParcelChangedException extends ParcelException {
  ParcelChangedException(this.parcel) : super(_words(parcel));

  /// As it is now. Null when it is not there any more.
  final TransferOrderModel? parcel;

  static String _words(TransferOrderModel? parcel) {
    if (parcel == null) return 'This parcel is not there any more.';
    final last = parcel.openings.lastOrNull;
    final who = last?.byName ?? parcel.receivedByName;
    final at = last?.at ?? parcel.receivedAt;
    final when = at == null ? '' : ' at ${AppDates.time.format(at)}';
    return switch (parcel.status) {
      TransferOrderStatus.draft => 'This parcel is not sent yet.',
      TransferOrderStatus.cancelled =>
        'This parcel was taken back to ${parcel.fromLocation}.',
      TransferOrderStatus.received =>
        '${who.isEmpty ? 'Somebody' : who} opened this parcel already$when.',
      TransferOrderStatus.dispatched =>
        last == null
            ? 'This parcel was changed on another phone. Look at it again.'
            : '${who.isEmpty ? 'Somebody' : who} took in a part of this '
                  'parcel$when. Look at it again.',
    };
  }
}

/// One of the goods of which there is not enough to go.
class ParcelShortage {
  const ParcelShortage({
    required this.productId,
    required this.name,
    required this.unit,
    required this.asked,
    required this.free,
    required this.kept,
  });

  final String productId;
  final String name;
  final String unit;
  final int asked;
  final int free;

  /// How many more stand there, kept aside for somebody.
  final int kept;
}

/// There is less than was packed. Nothing was saved.
class ParcelShortException extends ParcelException {
  ParcelShortException(this.place, this.short) : super(_words(place, short));

  final String place;
  final List<ParcelShortage> short;

  static String _words(String place, List<ParcelShortage> short) => [
    for (final s in short.take(3))
      [
        s.free <= 0
            ? '${s.name}: none can leave $place'
            : '${s.name}: only ${s.free} ${s.unit} can leave $place',
        if (s.kept > 0) ', ${s.kept} ${s.kept == 1 ? 'is' : 'are'} kept aside',
        '.',
      ].join(),
    if (short.length > 3) 'And ${short.length - 3} more.',
  ].join('\n');
}

/// What somebody at the other end says about one of the goods. What is not
/// accounted for comes later.
class ParcelAnswer {
  const ParcelAnswer({
    this.came = 0,
    this.back = 0,
    this.broken = 0,
    this.lost = 0,
  });

  /// All that was on the way is there.
  ParcelAnswer.all(TransferOrderLine line) : this(came: line.inTransitQuantity);

  final int came;

  /// Not in the parcel: it still stands where it was packed.
  final int back;
  final int broken;
  final int lost;

  int get settled => back + broken + lost;
  bool get saysNothing => came <= 0 && settled <= 0;

  /// How many of [onTheWay] are still to come.
  int laterOf(int onTheWay) => math.max(0, onTheWay - came - settled);

  Map<String, dynamic> toMap() => {
    'came': came,
    'back': back,
    'broken': broken,
    'lost': lost,
  };

  factory ParcelAnswer.fromMap(Map<String, dynamic> map) => ParcelAnswer(
    came: safeInt(map['came']),
    back: safeInt(map['back']),
    broken: safeInt(map['broken']),
    lost: safeInt(map['lost']),
  );
}

class ParcelResult {
  const ParcelResult({
    required this.parcel,
    this.stock = const {},
    this.alreadySaved = false,
  });

  /// As it is stored now.
  final TransferOrderModel parcel;

  /// Stock by place of every product in it, for the lists on this phone.
  final Map<String, Map<String, int>> stock;

  /// It had gone through before: the answer to the first try was lost, or the
  /// button was pressed twice. Nothing was written this time.
  final bool alreadySaved;
}

/// Sends goods from one place of the shop to another, and takes them in there.
///
/// Every step is one transaction, and reads the parcel again inside it. What was
/// on the screen may be old: two phones could send the same parcel twice, and the
/// second one to open it wrote over what the first had counted.
///
/// A parcel and each opening of it have an id made on the device. Sending one a
/// second time finds the first and writes nothing, so a retry is safe, and so is
/// sending what waited for the internet.
///
/// Nothing is ever left on the road without a parcel. What did not come is still
/// on its way, went back, or is written down as broken or lost with what it had
/// cost.
class ParcelService {
  ParcelService({required this.companyId, FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _firestore;

  /// Each of them is read and written in one go.
  static const int maxLines = 200;

  static const String brokenReason = 'Broken on the way';
  static const String lostReason = 'Lost on the way';

  DocumentReference<Map<String, dynamic>> get _shop =>
      _firestore.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> _collection(String name) =>
      _shop.collection(name);

  CollectionReference<Map<String, dynamic>> get _parcels =>
      _collection('transferOrders');

  /// For a parcel or for one opening of it. Made up front, without a round trip.
  String newId() => _parcels.doc().id;

  // --- Sending ---------------------------------------------------------------

  /// Sends [parcel], which may have been packed before, under its own id.
  ///
  /// With `parcel.direct` the goods are there already, and never were on the way.
  ///
  /// [goodsAlreadyGone] is for one that was sent without internet: the goods have
  /// left, so a wrong count here is put right instead of refusing it.
  Future<ParcelResult> send(
    TransferOrderModel parcel, {
    required String userId,
    required String userName,
    bool goodsAlreadyGone = false,
  }) async {
    final lines = _packed(parcel);
    // As this phone knows them now. The parcel itself answers with the names of
    // the moment, and those are read in between.
    final chosen = (parcel.fromLocation.trim(), parcel.toLocation.trim());

    return _run((txn) async {
      final ref = _parcels.doc(parcel.id);
      final stored = _read(await txn.get(ref));
      if (stored != null && stored.status != TransferOrderStatus.draft) {
        return stored.status == TransferOrderStatus.cancelled
            ? _Outcome.failed(ParcelChangedException(stored))
            : _Outcome.done(ParcelResult(parcel: stored, alreadySaved: true));
      }
      final products = await _readProducts(txn, lines);
      final (from, to) = _ends(parcel);
      if (!goodsAlreadyGone) {
        if (_whyNotTo(chosen) case final why?) {
          return _Outcome.failed(ParcelException(why));
        }
      }
      final shelves = <String, _Shelf>{};
      final short = <ParcelShortage>[];
      final sent = <TransferOrderLine>[];
      for (final line in lines) {
        final data = products[line.productId];
        if (data == null) {
          if (!goodsAlreadyGone) {
            return _Outcome.failed(
              ParcelException(
                '${line.productName} is not in your products now. Take it out '
                'of the parcel.',
              ),
            );
          }
          sent.add(line);
          continue;
        }
        final shelf = shelves[line.productId] ??= _Shelf(data, unplaced: from);
        if (line.unit.isNotEmpty && !sameLabel(line.unit, shelf.unit)) {
          return _Outcome.failed(
            ParcelException(
              '${shelf.name} is now counted in ${shelf.unit}, not ${line.unit}. '
              'Check how many.',
            ),
          );
        }
        final free = shelf.freeAt(from);
        if (free < line.quantity) {
          if (!goodsAlreadyGone) {
            short.add(
              ParcelShortage(
                productId: line.productId,
                name: shelf.name,
                unit: shelf.unit,
                asked: line.quantity,
                free: free,
                kept: math.max(0, shelf.at(from) - free),
              ),
            );
            continue;
          }
          shelf.correct(from, line.quantity - free);
        }
        shelf.move(from, parcel.direct ? to : roadPlace, line.quantity);
        sent.add(
          line.copyWith(
            dispatchedQuantity: line.quantity,
            receivedQuantity: parcel.direct ? line.quantity : 0,
          ),
        );
      }
      if (short.isNotEmpty) {
        return _Outcome.failed(ParcelShortException(from, short));
      }

      final now = DateTime.now();
      final left = parcel.dispatchedAt ?? now;
      final saved = TransferOrderModel(
        id: parcel.id,
        referenceNumber: parcel.referenceNumber,
        fromLocation: from,
        toLocation: to,
        status: parcel.direct
            ? TransferOrderStatus.received
            : TransferOrderStatus.dispatched,
        lines: sent,
        notes: parcel.notes,
        carrier: parcel.carrier,
        trackingReference: parcel.trackingReference,
        direct: parcel.direct,
        expectedAt: parcel.expectedAt,
        dispatchedAt: left,
        dispatchedBy: userId,
        dispatchedByName: userName,
        receivedAt: parcel.direct ? left : null,
        receivedBy: parcel.direct ? userId : '',
        receivedByName: parcel.direct ? userName : '',
        createdBy: stored?.createdBy ?? userId,
        createdByName: stored?.createdByName ?? userName,
        createdAt: stored?.createdAt ?? left,
        updatedAt: now,
      );
      _writeParcel(txn, ref, saved, isNew: stored == null);
      _writeShelves(
        txn,
        shelves,
        reason: _reasonOf(saved),
        at: left,
        now: now,
        userId: userId,
        userName: userName,
      );
      _writeAudit(
        txn,
        saved,
        action: saved.direct ? 'transfer' : 'transfer_dispatch',
        pieces: saved.totalDispatched,
        now: now,
        userId: userId,
        userName: userName,
      );
      return _Outcome.done(
        ParcelResult(parcel: saved, stock: _stockOf(shelves)),
      );
    });
  }

  /// Keeps a packed parcel for later. No goods move.
  Future<ParcelResult> pack(
    TransferOrderModel parcel, {
    required String userId,
    required String userName,
  }) async {
    final lines = _packed(parcel);
    return _run((txn) async {
      final ref = _parcels.doc(parcel.id);
      final stored = _read(await txn.get(ref));
      // A form left open while somebody else sent the parcel turned it back into
      // one that was only packed, and it could be sent a second time.
      if (stored != null && stored.status != TransferOrderStatus.draft) {
        return _Outcome.failed(
          stored.status == TransferOrderStatus.dispatched &&
                  stored.openings.isEmpty
              ? ParcelException(
                  '${stored.dispatchedByName.isEmpty ? 'Somebody' : stored.dispatchedByName} '
                  'sent this parcel already. It cannot be changed now.',
                )
              : ParcelChangedException(stored),
        );
      }
      final now = DateTime.now();
      final saved = TransferOrderModel(
        id: parcel.id,
        referenceNumber: parcel.referenceNumber,
        fromLocation: parcel.fromLocation.trim(),
        toLocation: parcel.toLocation.trim(),
        lines: [
          for (final line in lines)
            line.copyWith(dispatchedQuantity: 0, receivedQuantity: 0),
        ],
        notes: parcel.notes,
        carrier: parcel.carrier,
        trackingReference: parcel.trackingReference,
        expectedAt: parcel.expectedAt,
        createdBy: stored?.createdBy ?? userId,
        createdByName: stored?.createdByName ?? userName,
        createdAt: stored?.createdAt ?? now,
        updatedAt: now,
      );
      _writeParcel(txn, ref, saved, isNew: stored == null);
      return _Outcome.done(ParcelResult(parcel: saved));
    });
  }

  /// Calls [parcelId] back: what is on the way returns to where it left, and one
  /// that was only packed is unpacked. Also undoes one that was there at once.
  Future<ParcelResult> takeBack(
    String parcelId, {
    required String userId,
    required String userName,
  }) => _run((txn) async {
    final ref = _parcels.doc(parcelId);
    final stored = _read(await txn.get(ref));
    if (stored == null) return _Outcome.failed(ParcelChangedException(null));
    if (stored.status == TransferOrderStatus.cancelled) {
      return _Outcome.done(ParcelResult(parcel: stored, alreadySaved: true));
    }
    // Next door it was there at once, and nobody opened it.
    final there =
        stored.direct && stored.status == TransferOrderStatus.received;
    if (!there && !stored.canCancel) {
      return const _Outcome.failed(
        ParcelException(
          'Some of this parcel is taken in already, so it cannot go back.',
        ),
      );
    }

    final products = await _readProducts(txn, stored.lines);
    final (from, to) = _ends(stored);
    final shelves = <String, _Shelf>{};
    for (final line in stored.lines) {
      final data = products[line.productId];
      final many = line.dispatchedQuantity;
      // One that was deleted has no stock to put back.
      if (data == null || many <= 0) continue;
      final shelf = shelves[line.productId] ??= _Shelf(data, unplaced: from);
      if (there) {
        if (shelf.freeAt(to) < many) {
          return _Outcome.failed(
            ParcelException(
              'Some of ${shelf.name} has left $to already, so it cannot go '
              'back.',
            ),
          );
        }
        shelf.move(to, from, many);
      } else {
        shelf.move(roadPlace, from, math.min(many, shelf.at(roadPlace)));
      }
    }

    final now = DateTime.now();
    final saved = stored.copyWith(
      status: TransferOrderStatus.cancelled,
      lines: [
        for (final line in stored.lines)
          line.copyWith(dispatchedQuantity: 0, receivedQuantity: 0),
      ],
      updatedAt: now,
    );
    txn.update(ref, {
      'status': TransferOrderModel.statusToString(saved.status),
      'lines': [for (final line in saved.lines) line.toMap()],
      'updatedAt': Timestamp.fromDate(now),
    });
    _writeShelves(
      txn,
      shelves,
      reason: '${_reasonOf(stored)}, taken back',
      at: now,
      now: now,
      userId: userId,
      userName: userName,
    );
    _writeAudit(
      txn,
      stored,
      action: 'transfer_cancel',
      pieces: stored.totalDispatched,
      now: now,
      userId: userId,
      userName: userName,
    );
    return _Outcome.done(ParcelResult(parcel: saved, stock: _stockOf(shelves)));
  });

  /// What the stock of the goods in [sent] will be by place, for a parcel that is
  /// not in the books yet. [stockNow] knows what it is now.
  static Map<String, Map<String, int>> stockAfter(
    TransferOrderModel sent,
    Map<String, int>? Function(String productId) stockNow,
  ) {
    final after = <String, Map<String, int>>{};
    for (final line in sent.lines) {
      final now = after[line.productId] ?? stockNow(line.productId);
      if (now == null) continue;
      final to = sent.direct ? sent.toLocation : roadPlace;
      final left = math.max(0, (now[sent.fromLocation] ?? 0) - line.quantity);
      after[line.productId] = {
        ...now,
        sent.fromLocation: left,
        to: (now[to] ?? 0) + line.quantity,
      }..removeWhere((_, many) => many <= 0);
    }
    return after;
  }

  // --- Opening ---------------------------------------------------------------

  /// Takes in what came of [seen], and settles what did not.
  ///
  /// [answers] says for each line, by its number, how many came and what became
  /// of the others. A line without an answer has not come yet.
  Future<ParcelResult> open(
    TransferOrderModel seen, {
    required String openingId,
    required Map<int, ParcelAnswer> answers,
    required String userId,
    required String userName,
    DateTime? at,
  }) => _run((txn) async {
    final ref = _parcels.doc(seen.id);
    final stored = _read(await txn.get(ref));
    if (stored == null) return _Outcome.failed(ParcelChangedException(null));
    if (stored.openings.any((o) => o.id == openingId)) {
      return _Outcome.done(ParcelResult(parcel: stored, alreadySaved: true));
    }
    if (stored.status != TransferOrderStatus.dispatched ||
        !_sameOnTheWay(stored, seen)) {
      return _Outcome.failed(ParcelChangedException(stored));
    }
    final said = {
      for (final MapEntry(key: i, value: answer) in answers.entries)
        if (i >= 0 && i < stored.lines.length && !answer.saysNothing)
          if (stored.lines[i].inTransitQuantity > 0) i: answer,
    };
    if (said.isEmpty) {
      return const _Outcome.failed(ParcelException('Write how many came.'));
    }

    final products = await _readProducts(txn, [
      for (final i in said.keys) stored.lines[i],
    ]);
    final (from, to) = _ends(stored);
    final shelves = <String, _Shelf>{};
    final lines = [...stored.lines];
    var clean = true;
    for (final MapEntry(key: i, value: answer) in said.entries) {
      final line = lines[i];
      final onTheWay = line.inTransitQuantity;
      final fromParcel = math.min(answer.came, onTheWay);
      final extra = answer.came - fromParcel;
      if (fromParcel + answer.settled > onTheWay) {
        return _Outcome.failed(
          ParcelException(
            '${line.productName}: only $onTheWay were on the way. Check what '
            'you wrote.',
          ),
        );
      }
      if (answer.settled > 0 || extra > 0) clean = false;
      lines[i] = line.copyWith(
        dispatchedQuantity: line.dispatchedQuantity - answer.back + extra,
        receivedQuantity: line.receivedQuantity + answer.came,
        backQuantity: line.backQuantity + answer.back,
        brokenQuantity: line.brokenQuantity + answer.broken,
        lostQuantity: line.lostQuantity + answer.lost,
      );

      final data = products[line.productId];
      // One that was deleted meanwhile has no stock. The parcel can be closed.
      if (data == null) continue;
      final shelf = shelves[line.productId] ??= _Shelf(data, unplaced: to);
      // What somebody counted is true, also when the books have fewer on the way:
      // an app from before could sell out of a parcel.
      clean &= shelf.arrive(to, fromParcel);
      if (extra > 0) {
        final spare = math.min(extra, shelf.freeAt(from));
        shelf
          ..move(from, to, spare)
          ..correct(to, extra - spare);
      }
      shelf
        ..arrive(from, answer.back)
        ..writeOff(answer.broken, brokenReason)
        ..writeOff(answer.lost, lostReason);
    }

    final now = DateTime.now();
    final opened = at ?? now;
    final closed = lines.every((l) => l.inTransitQuantity == 0);
    final opening = ParcelOpening(
      id: openingId,
      at: opened,
      by: userId,
      byName: userName,
      came: {
        for (final MapEntry(key: i, value: answer) in said.entries)
          if (answer.came > 0) i: answer.came,
      },
      settled: !clean,
    );
    final saved = stored.copyWith(
      status: closed ? TransferOrderStatus.received : null,
      lines: lines,
      openings: [...stored.openings, opening],
      receivedAt: closed ? opened : null,
      receivedBy: closed ? userId : null,
      receivedByName: closed ? userName : null,
      updatedAt: now,
    );
    txn.update(ref, {
      'lines': [for (final line in saved.lines) line.toMap()],
      'openings': [for (final o in saved.openings) o.toMap()],
      'updatedAt': Timestamp.fromDate(now),
      if (closed) ...{
        'status': TransferOrderModel.statusToString(saved.status),
        'receivedAt': Timestamp.fromDate(opened),
        'receivedBy': userId,
        'receivedByName': userName,
      },
    });
    _writeShelves(
      txn,
      shelves,
      reason: _reasonOf(stored),
      at: opened,
      now: now,
      userId: userId,
      userName: userName,
    );
    _writeAudit(
      txn,
      stored,
      action: 'transfer_receive',
      pieces: opening.came.values.fold(0, (a, b) => a + b),
      now: now,
      userId: userId,
      userName: userName,
      more: {
        for (final (name, many) in [
          ('back', saved.totalBack - stored.totalBack),
          ('broken', saved.totalBroken - stored.totalBroken),
          ('lost', saved.totalLost - stored.totalLost),
        ])
          if (many > 0) name: many,
      },
    );
    return _Outcome.done(ParcelResult(parcel: saved, stock: _stockOf(shelves)));
  });

  /// Undoes the last opening of [parcelId], for a slip of the finger: the goods
  /// are on the way again. Not when something was written off, and not when some
  /// of them have left the shelf since.
  Future<ParcelResult> closeAgain(
    String parcelId,
    String openingId, {
    required String userId,
    required String userName,
  }) => _run((txn) async {
    final ref = _parcels.doc(parcelId);
    final stored = _read(await txn.get(ref));
    if (stored == null) return _Outcome.failed(ParcelChangedException(null));
    if (stored.openings.every((o) => o.id != openingId)) {
      return _Outcome.done(ParcelResult(parcel: stored, alreadySaved: true));
    }
    final last = stored.openings.last;
    if (last.id != openingId || last.settled) {
      return const _Outcome.failed(
        ParcelException('This cannot be undone any more.'),
      );
    }

    final products = await _readProducts(txn, [
      for (final i in last.came.keys)
        if (i < stored.lines.length) stored.lines[i],
    ]);
    final (_, to) = _ends(stored);
    final shelves = <String, _Shelf>{};
    final lines = [...stored.lines];
    for (final MapEntry(key: i, value: came) in last.came.entries) {
      if (i >= lines.length) continue;
      final line = lines[i];
      lines[i] = line.copyWith(receivedQuantity: line.receivedQuantity - came);
      final data = products[line.productId];
      if (data == null) continue;
      final shelf = shelves[line.productId] ??= _Shelf(data, unplaced: to);
      if (shelf.freeAt(to) < came) {
        return _Outcome.failed(
          ParcelException(
            'Some of ${shelf.name} has left $to already, so this cannot be '
            'undone.',
          ),
        );
      }
      shelf.move(to, roadPlace, came);
    }

    final now = DateTime.now();
    final saved = TransferOrderModel.fromMap({
      ...stored
          .copyWith(
            status: TransferOrderStatus.dispatched,
            lines: lines,
            openings: stored.openings.sublist(0, stored.openings.length - 1),
            receivedBy: '',
            receivedByName: '',
            updatedAt: now,
          )
          .toMap(),
      'receivedAt': null,
    }, parcelId);
    _writeParcel(txn, ref, saved, isNew: false);
    _writeShelves(
      txn,
      shelves,
      reason: '${_reasonOf(stored)}, not opened after all',
      at: now,
      now: now,
      userId: userId,
      userName: userName,
    );
    return _Outcome.done(ParcelResult(parcel: saved, stock: _stockOf(shelves)));
  });

  // --- Pieces on no parcel ---------------------------------------------------

  /// Pieces that are counted as on the way although no parcel has them, by
  /// product. "No more will come" used to close a parcel and leave them there for
  /// ever: in the stock, and on no shelf.
  static Map<String, int> strays(
    Map<String, int> onTheRoad,
    Iterable<TransferOrderModel> parcels,
  ) {
    final left = {...onTheRoad};
    for (final parcel in parcels) {
      if (parcel.status != TransferOrderStatus.dispatched) continue;
      for (final line in parcel.lines) {
        final many = left[line.productId];
        if (many != null) left[line.productId] = many - line.inTransitQuantity;
      }
    }
    return left..removeWhere((_, many) => many <= 0);
  }

  /// Settles [quantity] pieces that are on no parcel: they stand in [place], or
  /// with none they are lost.
  Future<Map<String, Map<String, int>>> settleStrays({
    required String productId,
    required int quantity,
    String? place,
    required String userId,
    required String userName,
  }) async {
    if (quantity <= 0) return const {};
    if (place != null && (place.trim().isEmpty || !isShelf(place))) {
      throw const ParcelException('Choose a place.');
    }
    // A query is not part of a transaction. When a parcel leaves or arrives in
    // between, the number on the road changes, and the parcels are read again.
    for (var attempt = 0; attempt < 3; attempt++) {
      final product = _collection('products').doc(productId);
      final road = _onRoad((await product.get()).data());
      final open = await _parcels
          .where(
            'status',
            isEqualTo: TransferOrderModel.statusToString(
              TransferOrderStatus.dispatched,
            ),
          )
          .get();
      final free =
          strays(
            {productId: road},
            [
              for (final doc in open.docs)
                TransferOrderModel.fromMap(doc.data(), doc.id),
            ],
          )[productId] ??
          0;
      if (free < quantity) {
        throw ParcelException(
          free == 0
              ? 'These pieces are settled already.'
              : 'Only $free of them are on no parcel now.',
        );
      }
      final stock = await _firestore.runTransaction<Map<String, int>?>((
        txn,
      ) async {
        final data = (await txn.get(product)).data();
        if (data == null || _onRoad(data) != road) return null;
        final shelf = _Shelf(data, unplaced: place ?? roadPlace);
        if (place == null) {
          shelf.writeOff(quantity, lostReason);
        } else {
          shelf.move(roadPlace, place.trim(), quantity);
        }
        final now = DateTime.now();
        _writeShelves(
          txn,
          {productId: shelf},
          reason: 'Was on no parcel',
          at: now,
          now: now,
          userId: userId,
          userName: userName,
        );
        return shelf.places;
      });
      if (stock != null) return {productId: stock};
    }
    throw const ParcelException(
      'Somebody is changing this product now. Try again.',
    );
  }

  static int _onRoad(Map<String, dynamic>? product) =>
      safeInt(safeMap(product?['locationQuantities'])[roadPlace]);

  // --- Pieces of the above ---------------------------------------------------

  static List<TransferOrderLine> _packed(TransferOrderModel parcel) {
    final (from, to) = (parcel.fromLocation.trim(), parcel.toLocation.trim());
    if (from.isEmpty || to.isEmpty) {
      throw const ParcelException('Choose both places.');
    }
    if (from == to) throw const ParcelException('Choose two different places.');
    if (whyNoShelf(from) ?? whyNoShelf(to) case final why?) {
      throw ParcelException(why);
    }
    final lines = [
      for (final line in parcel.lines)
        if (line.quantity > 0 && line.productId.isNotEmpty) line,
    ];
    if (lines.isEmpty) {
      throw const ParcelException('Put something in the parcel first.');
    }
    if (lines.length > maxLines) {
      throw const ParcelException(
        'One parcel holds $maxLines different things. Make two.',
      );
    }
    return lines;
  }

  /// Where the goods of [parcel] stand now, at either end: a place may have
  /// another name since, or be closed.
  static (String from, String to) _ends(TransferOrderModel parcel) => (
    PlaceNames.now.of(parcel.fromLocation.trim()),
    PlaceNames.now.of(parcel.toLocation.trim()),
  );

  /// Why nothing can be sent that way, when one of the two was closed and the
  /// phone had not heard of it. Nobody stands in a closed place to open a parcel.
  static String? _whyNotTo((String from, String to) chosen) {
    final names = PlaceNames.now;
    final (from, to) = chosen;
    return names.whyClosed(to) ??
        (names.of(from) == names.of(to) ? names.whyClosed(from) : null);
  }

  static bool _sameOnTheWay(TransferOrderModel a, TransferOrderModel b) =>
      a.lines.length == b.lines.length &&
      Iterable<int>.generate(a.lines.length).every(
        (i) =>
            a.lines[i].productId == b.lines[i].productId &&
            a.lines[i].inTransitQuantity == b.lines[i].inTransitQuantity,
      );

  static TransferOrderModel? _read(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) => switch (doc.data()) {
    null => null,
    final data => TransferOrderModel.fromMap(data, doc.id),
  };

  /// "Parcel 4821", as it stands in the stock history.
  static String _reasonOf(TransferOrderModel parcel) =>
      parcel.direct ? 'Moved to ${parcel.toLocation}' : 'Parcel ${parcel.code}';

  /// Read side by side. One at a time, a load of twenty waited for twenty round
  /// trips.
  ///
  /// The names of the places are read with them, always: a parcel goes from one
  /// to another, and nothing in the goods tells that the other was closed.
  Future<Map<String, Map<String, dynamic>>> _readProducts(
    Transaction txn,
    List<TransferOrderLine> lines,
  ) async {
    final found = <String, Map<String, dynamic>>{};
    final ids = {
      for (final line in lines)
        if (line.productId.isNotEmpty) line.productId,
    }.toList();
    const together = 20;
    for (var i = 0; i < ids.length; i += together) {
      final docs = await Future.wait([
        for (final id in ids.skip(i).take(together))
          txn.get(_collection('products').doc(id)),
      ]);
      for (final doc in docs) {
        if (doc.data() case final data?) found[doc.id] = data;
      }
    }
    await PlaceNames.learn(txn, _shop, found.values, always: true);
    return found;
  }

  static Map<String, Map<String, int>> _stockOf(Map<String, _Shelf> shelves) =>
      {for (final MapEntry(:key, :value) in shelves.entries) key: value.places};

  void _writeParcel(
    Transaction txn,
    DocumentReference<Map<String, dynamic>> ref,
    TransferOrderModel parcel, {
    required bool isNew,
  }) {
    if (isNew) {
      txn.set(ref, parcel.toMap());
      return;
    }
    txn.update(ref, {
      // A day that was taken off, or an opening that was undone, is gone here too.
      for (final field in const [
        'expectedAt',
        'dispatchedAt',
        'receivedAt',
        'openings',
        'direct',
      ])
        field: FieldValue.delete(),
      ...parcel.toMap(),
    });
  }

  void _writeShelves(
    Transaction txn,
    Map<String, _Shelf> shelves, {
    required String reason,
    required DateTime at,
    required DateTime now,
    required String userId,
    required String userName,
  }) {
    for (final MapEntry(key: id, value: shelf) in shelves.entries) {
      if (shelf.changes.isEmpty) continue;
      txn.update(_collection('products').doc(id), {
        'quantity': shelf.places.values.fold<int>(0, (a, b) => a + b),
        'locationQuantities': shelf.places,
        'updatedAt': Timestamp.fromDate(now),
      });
      for (final change in shelf.changes) {
        txn.set(
          _collection('transactions').doc(),
          StockTransactionModel(
            id: '',
            productId: id,
            productName: shelf.name,
            type: change.type,
            quantity: change.quantity,
            quantityDelta: change.type == TransactionType.adjustment
                ? change.quantity
                : null,
            location: change.place,
            reason: change.reason ?? reason,
            userId: userId,
            userName: userName,
            date: at,
            unitCostAtSale: change.type == TransactionType.damage
                ? shelf.cost
                : null,
          ).toMap(),
        );
      }
    }
  }

  void _writeAudit(
    Transaction txn,
    TransferOrderModel parcel, {
    required String action,
    required int pieces,
    required DateTime now,
    required String userId,
    required String userName,
    Map<String, Object> more = const {},
  }) {
    final ref = _collection('auditLogs').doc();
    txn.set(
      ref,
      AuditLogModel(
        id: ref.id,
        action: action,
        entityType: 'TransferOrder',
        entityId: parcel.id,
        entityName: '${parcel.fromLocation} → ${parcel.toLocation}',
        userId: userId,
        userName: userName,
        changes: {
          'parcel': parcel.code,
          'units': pieces,
          'lines': parcel.lines.length,
          ...more,
        },
        timestamp: now,
      ).toMap(),
    );
  }

  /// Problems come back as values and are thrown out here. One that is thrown
  /// inside a transaction crosses into JavaScript on the web and loses its type on
  /// the way back.
  Future<ParcelResult> _run(
    Future<_Outcome> Function(Transaction txn) work,
  ) async {
    if (companyId.isEmpty) {
      throw const ParcelException(
        'Your shop is still loading. Try again in a moment.',
      );
    }
    final outcome = await _firestore.runTransaction<_Outcome>(work);
    if (outcome.failure case final failure?) throw failure;
    return outcome.result!;
  }
}

/// The stock of one product while something happens to it, and what has to be
/// written about that.
class _Shelf {
  _Shelf(this._data, {required String unplaced})
    : places = placesBeforeAdding(_data, unplaced),
      _kept = countsOf(_data['heldLocationQuantities']);

  final Map<String, dynamic> _data;
  final Map<String, int> places;
  final Map<String, int> _kept;
  final changes = <_Change>[];

  String get name => safeString(_data['name'], 'This product');
  String get unit =>
      safeString(_data['baseUnit'], safeString(_data['unit'], 'pcs'));
  double? get cost => CostAtSale.snapshotFromCostPrice(
    _data['costPrice'] == null ? null : safeDouble(_data['costPrice']),
  );

  int at(String place) => places[place] ?? 0;
  int freeAt(String place) => freeAtPlace(places, _kept, place);

  void _add(String place, int many) {
    final now = at(place) + many;
    if (now > 0) {
      places[place] = now;
    } else {
      places.remove(place);
    }
  }

  void move(String from, String to, int many) {
    if (many <= 0) return;
    _add(from, -many);
    _add(to, many);
    changes.add(_Change(TransactionType.transfer, many, '$from → $to'));
  }

  /// [many] came off the road to [place]. False when the books had fewer there:
  /// the others are entered as found.
  bool arrive(String place, int many) {
    if (many <= 0) return true;
    final known = math.min(many, at(roadPlace));
    move(roadPlace, place, known);
    correct(place, many - known);
    return known == many;
  }

  /// More stand at [place] than the books said.
  void correct(String place, int many) {
    if (many <= 0) return;
    _add(place, many);
    changes.add(
      _Change(
        TransactionType.adjustment,
        many,
        place,
        reason: 'Count corrected with a parcel',
      ),
    );
  }

  /// [many] will never come. Only what the books still have on the way is a loss:
  /// what was sold out of the parcel before is written down already.
  void writeOff(int many, String reason) {
    final known = math.min(many, at(roadPlace));
    if (known <= 0) return;
    _add(roadPlace, -known);
    changes.add(
      _Change(TransactionType.damage, known, roadPlace, reason: reason),
    );
  }
}

class _Change {
  const _Change(this.type, this.quantity, this.place, {this.reason});

  final TransactionType type;
  final int quantity;
  final String place;
  final String? reason;
}

class _Outcome {
  const _Outcome.done(ParcelResult this.result) : failure = null;
  const _Outcome.failed(ParcelException this.failure) : result = null;

  final ParcelResult? result;
  final ParcelException? failure;
}
