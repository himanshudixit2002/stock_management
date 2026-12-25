import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/plan_limits.dart';
import '../models/audit_log_model.dart';
import '../models/company_plan_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import '../models/return_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/bill_places.dart' show GoodsAtPlace;
import '../utils/error_helpers.dart';
import '../utils/give_back.dart';
import '../utils/khata.dart' show billAfter, toPaise;
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/stock_places.dart';
import '../utils/take_out.dart';
import '../utils/unit_conversion.dart' show sameLabel;
import 'bill_numbers.dart';
import 'khata_service.dart' show KeptMoney;

/// Why goods could not be laid aside or handed over, in words for the person who
/// stands beside them. Nothing was written.
class GiveBackException implements UserFacingException {
  const GiveBackException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// One thing that is taken off its shelf and laid on the pile.
class ToGiveBack {
  const ToGiveBack({
    required this.id,
    required this.productId,
    required this.name,
    required this.quantity,
    required this.why,
    this.note = '',
    this.place = '',
    this.unit = '',
  });

  /// Made on the device, once for each press on the button. Sent a second time it
  /// finds the first.
  final String id;
  final String productId;
  final String name;
  final int quantity;
  final BackWhy why;
  final String note;
  final String place;

  /// What one piece was called when it was counted.
  final String unit;
}

/// Goods of a pile that a supplier takes along, and what they give for them.
class TheyTook {
  const TheyTook({
    required this.id,
    required this.supplierId,
    required this.supplierName,
    required this.pieces,
    this.gave = Gave.open,
    this.amount = 0,
    this.method = 'cash',
    this.place = '',
    this.bill,
    this.supplierGstin = '',
    this.counter = '',
    this.onPaper = true,
  });

  /// Made on the device, see [GiveBackService.newId]. It is the id of the visit,
  /// and of the note and the money slip that belong to it.
  final String id;
  final String supplierId;
  final String supplierName;

  /// How many of which line. A line that is not named stays on the pile.
  final Map<String, int> pieces;
  final Gave gave;

  /// For [Gave.less] and [Gave.money].
  final double amount;
  final String method;

  /// Where the new ones go, for [Gave.goods].
  final String place;

  /// The bill the goods were charged on, as far as this device knows. It is read
  /// again.
  final InvoiceModel? bill;
  final String supplierGstin;

  /// The till shift the money came into.
  final String counter;

  /// Writes the note and the khata. False in a shop that keeps no bills in here:
  /// then it is only written down what they gave.
  final bool onPaper;
}

/// What became of the stock, to show it at once.
typedef StockNow = Map<String, Map<String, int>>;

/// The goods that wait for a supplier's van, and what the van took.
///
/// Broken, old and wrong goods used to leave the shop twice: once as damage and
/// once more as a return. Here a thing leaves its shelf when it is laid on the pile
/// and never again. The pile is a return that is not finished (see
/// [ReturnModel.isPile]), one for each supplier. Each time they take something it
/// becomes a return of its own, with what they gave: less to pay, money, or new
/// ones. Until somebody says that, nothing about money changes: a promise is no
/// money.
class GiveBackService {
  GiveBackService({
    required this.companyId,
    FirebaseFirestore? firestore,
    this.plan = const CompanyPlan(),
  }) : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final CompanyPlan plan;
  final FirebaseFirestore _db;

  static const _visit = 'took_';

  /// Whether [bill] is the note of a visit. It goes when the visit is taken back,
  /// and not by itself: the page of the supplier would still say that they gave
  /// something.
  static bool madeNote(InvoiceModel bill) => bill.id.startsWith(_visit);

  DocumentReference<Map<String, dynamic>> get _company =>
      _db.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _company.collection(name);

  /// An id for a visit, or for a line of the pile, without a round trip.
  String newId() => '$_visit${_col('returns').doc().id}';
  String newLineId() => 's:${_col('returns').doc().id}';

  // --- Onto the pile -------------------------------------------------------

  /// Takes [things] off their shelves and lays them on the pile of a supplier.
  /// Gives the stock as it is then.
  ///
  /// [startPlace] is for a product that has pieces and no place.
  Future<StockNow> layDown({
    required String supplierId,
    required String supplierName,
    required List<ToGiveBack> things,
    required String startPlace,
    required String userId,
    required String userName,
  }) => _run((txn) async {
    if (supplierId.isEmpty) {
      return _Outcome.failed('Choose the supplier first.');
    }
    if (things.isEmpty || things.any((t) => t.quantity <= 0)) {
      return _Outcome.failed('Write how many first.');
    }
    final pile = await PileInHand.read(
      txn,
      _company,
      supplierId: supplierId,
      supplierName: supplierName,
    );
    if (things.every((thing) => pile.has(thing.id))) {
      return const _Outcome.done({});
    }
    final products = await _products(txn, {
      for (final t in things) t.productId,
    });
    final counts = <String, Map<String, int>>{};
    for (final thing in things) {
      final data = products[thing.productId];
      if (data == null) {
        return _Outcome.failed('${thing.name} is not in your products now.');
      }
      if (_countedAnew(data, thing.unit) case final why?) {
        return _Outcome.failed(why);
      }
      final now = counts[thing.productId] ??= placesBeforeAdding(
        data,
        startPlace,
      );
      final place = shelfOr(thing.place, startPlace);
      final free = freeAtPlace(
        now,
        countsOf(data['heldLocationQuantities']),
        place,
      );
      if (free < thing.quantity) {
        return _Outcome.failed(
          'Only $free of ${thing.name} can leave $place now.',
        );
      }
      now[place] = now[place]! - thing.quantity;
      if (now[place] == 0) now.remove(place);
    }

    final at = DateTime.now();
    for (final MapEntry(key: id, value: places) in counts.entries) {
      _putStock(txn, id, places, at);
    }
    for (final thing in things) {
      _row(
        txn,
        type: TransactionType.stockOut,
        item: ReturnItem(
          productId: thing.productId,
          productName: thing.name,
          quantity: thing.quantity,
          price: _costOf(products[thing.productId]),
        ),
        place: shelfOr(thing.place, startPlace),
        // The reports know these words: nobody bought it.
        reason: 'Back to the supplier, ${thing.why.label.toLowerCase()}',
        supplier: (supplierId, supplierName),
        userId: userId,
        userName: userName,
        at: at,
      );
    }
    pile
      ..add([
        for (final thing in things)
          ReturnItem(
            productId: thing.productId,
            productName: thing.name,
            quantity: thing.quantity,
            condition: thing.why.stored,
            reason: thing.note.trim(),
            lineId: thing.id,
            place: shelfOr(thing.place, startPlace),
            unit: thing.unit,
            since: at,
            byName: userName,
          ),
      ])
      ..write(txn, userId: userId, userName: userName, at: at);
    return _Outcome.done(counts);
  });

  // --- Off it, and not to them ----------------------------------------------

  /// It does not go back to them after all. [pieces] of line [lineId] stand on
  /// their shelf again, or with [throwAway] they are gone, and that is a loss.
  Future<StockNow> takeOff({
    required String supplierId,
    required String supplierName,
    required String lineId,
    required int pieces,
    required String startPlace,
    required String userId,
    required String userName,
    bool throwAway = false,
  }) => _run((txn) async {
    final pile = await PileInHand.read(
      txn,
      _company,
      supplierId: supplierId,
      supplierName: supplierName,
    );
    final line = pile.line(lineId);
    if (line == null) return _Outcome.failed(_notThere);
    if (pieces <= 0 || pieces > line.quantity) {
      return _Outcome.failed('Only ${line.quantity} are on the pile.');
    }
    final some = line.copyWith(quantity: pieces);
    final at = DateTime.now();
    final place = shelfOr(line.place, startPlace);
    if (throwAway) {
      final product = (await _products(txn, {line.productId}))[line.productId];
      if (!line.isMissing) {
        _loss(
          txn,
          some.copyWith(price: line.price ?? _costOf(product)),
          place: place,
          why: 'Thrown away, ${_whyOf(line)}',
          userId: userId,
          userName: userName,
          at: at,
        );
      }
      pile
        ..take(lineId, pieces)
        ..write(txn, userId: userId, userName: userName, at: at);
      return const _Outcome.done({});
    }
    final data = (await _products(txn, {line.productId}))[line.productId];
    if (data == null) {
      return _Outcome.failed(
        '${line.productName} is not in your products now.',
      );
    }
    if (_countedAnew(data, line.unit) case final why?) {
      return _Outcome.failed(why);
    }
    final counts = placesBeforeAdding(data, place);
    counts[place] = (counts[place] ?? 0) + pieces;
    _putStock(txn, line.productId, counts, at);
    _row(
      txn,
      type: TransactionType.stockIn,
      item: some,
      place: place,
      // Reports pass by what was taken back: nothing was bought.
      reason: '${StockTransactionModel.undoReason}, back on the shelf',
      supplier: (supplierId, supplierName),
      userId: userId,
      userName: userName,
      at: at,
    );
    pile
      ..take(lineId, pieces)
      ..write(txn, userId: userId, userName: userName, at: at);
    return _Outcome.done({line.productId: counts});
  });

  // --- They took them -------------------------------------------------------

  /// The supplier takes goods of the pile along, and gives [TheyTook.gave] for
  /// them. With [Gave.open] that is said later, see [settle].
  Future<StockNow> theyTook(
    TheyTook ask, {
    required String startPlace,
    required String userId,
    required String userName,
  }) => _run((txn) async {
    final ref = _col('returns').doc(ask.id);
    if ((await txn.get(ref)).exists) return const _Outcome.done({});
    final pile = await PileInHand.read(
      txn,
      _company,
      supplierId: ask.supplierId,
      supplierName: ask.supplierName,
    );
    final taken = <ReturnItem>[];
    for (final MapEntry(key: id, value: many) in ask.pieces.entries) {
      if (many <= 0) continue;
      final line = pile.line(id);
      if (line == null || line.quantity < many) {
        return _Outcome.failed(_notThere);
      }
      taken.add(line.copyWith(quantity: many));
    }
    if (taken.isEmpty) {
      return _Outcome.failed('Choose what they took first.');
    }
    final at = DateTime.now();
    final visit = ReturnModel(
      id: ask.id,
      type: ReturnType.vendorReturn,
      vendorId: ask.supplierId,
      vendorName: ask.supplierName,
      items: taken,
      status: ReturnStatus.approved,
      stockAppliedLines: [for (var i = 0; i < taken.length; i++) i],
      isPile: true,
      takenAt: at,
      takenByName: userName,
      createdBy: userId,
      createdByName: userName,
      createdAt: at,
      updatedAt: at,
    );
    final given = await _given(txn, visit, ask, startPlace, at);
    if (given.problem case final problem?) return _Outcome.of(problem);
    final stock = given.write(userId, userName);
    for (final item in taken) {
      pile.take(item.lineId, item.quantity);
    }
    pile.write(txn, userId: userId, userName: userName, at: at);
    txn.set(ref, given.visit.toMap());
    _log(txn, 'supplier_took_back', given.visit, userId, userName, at);
    return _Outcome.done(stock);
  });

  /// What they gave for goods they had taken before, [visitId].
  Future<StockNow> settle(
    String visitId,
    TheyTook ask, {
    required String startPlace,
    required String userId,
    required String userName,
  }) => _run((txn) async {
    final ref = _col('returns').doc(visitId);
    final data = (await txn.get(ref)).data();
    if (data == null) return _Outcome.failed(_notThere);
    final visit = ReturnModel.fromMap(data, visitId);
    // Said a moment ago, here or on another phone.
    if (visit.status != ReturnStatus.approved) return const _Outcome.done({});
    final at = DateTime.now();
    final given = await _given(txn, visit, ask, startPlace, at);
    if (given.problem case final problem?) return _Outcome.of(problem);
    final stock = given.write(userId, userName);
    txn.set(ref, given.visit.copyWith(updatedAt: at).toMap());
    _log(txn, 'supplier_gave', given.visit, userId, userName, at);
    return _Outcome.done(stock);
  });

  /// Reads what [ask] gives for [visit], and gives back how to write it. Every
  /// read of a transaction stands before its first write.
  Future<_Given> _given(
    Transaction txn,
    ReturnModel visit,
    TheyTook ask,
    String startPlace,
    DateTime at,
  ) async {
    switch (ask.gave) {
      case Gave.open:
        return _Given(visit, (_, _) => const {});

      case Gave.nothing:
        final products = await _products(txn, {
          for (final item in visit.items) item.productId,
        });
        return _Given(
          visit.copyWith(status: ReturnStatus.processed, gave: ask.gave),
          (userId, userName) {
            for (final item in visit.items) {
              // What never came was never the shop's.
              if (item.isMissing) continue;
              _loss(
                txn,
                item.copyWith(
                  price: item.price ?? _costOf(products[item.productId]),
                ),
                place: shelfOr(item.place, startPlace),
                why: 'The supplier gave nothing for it',
                userId: userId,
                userName: userName,
                at: at,
              );
            }
            return const {};
          },
        );

      case Gave.goods:
        final place = shelfOr(ask.place, startPlace);
        if (place.isEmpty) return _Given.not('Choose where they go.');
        final products = await _products(txn, {
          for (final item in visit.items) item.productId,
        });
        final counts = <String, Map<String, int>>{};
        for (final item in visit.items) {
          final data = products[item.productId];
          if (data == null) {
            return _Given.not(
              '${item.productName} is not in your products now.',
            );
          }
          if (_countedAnew(data, item.unit) case final why?) {
            return _Given.not(why);
          }
          final now = counts[item.productId] ??= placesBeforeAdding(
            data,
            place,
          );
          now[place] = (now[place] ?? 0) + item.quantity;
        }
        return _Given(
          visit.copyWith(
            status: ReturnStatus.processed,
            gave: ask.gave,
            place: place,
          ),
          (userId, userName) {
            counts.forEach((id, places) => _putStock(txn, id, places, at));
            for (final item in visit.items) {
              _row(
                txn,
                type: TransactionType.stockIn,
                item: item,
                place: place,
                reason: 'New ones for what went back',
                supplier: (visit.vendorId, visit.vendorName),
                userId: userId,
                userName: userName,
                at: at,
              );
            }
            return counts;
          },
        );

      case Gave.less || Gave.money when !ask.onPaper:
        return _Given(
          visit.copyWith(
            status: ReturnStatus.processed,
            gave: ask.gave,
            refundAmount: math.max(0, toPaise(ask.amount)) / 100,
          ),
          (_, _) => const {},
        );

      case Gave.less || Gave.money:
        return _money(txn, visit, ask, at);
    }
  }

  Future<_Given> _money(
    Transaction txn,
    ReturnModel visit,
    TheyTook ask,
    DateTime at,
  ) async {
    final amount = toPaise(ask.amount) / 100;
    if (amount <= 0) return _Given.not('Write an amount above 0.');
    final company = (await txn.get(_company)).data() ?? const {};
    if (_full(company) case final full?) return _Given._not(full);
    final numbers = await BillNumbers.read(txn, _company, company: company);
    final billRef = ask.bill == null
        ? null
        : _col('invoices').doc(ask.bill!.id);
    final stored = billRef == null ? null : (await txn.get(billRef)).data();
    final bill = switch (stored) {
      final data? => InvoiceModel.fromMap(data, billRef!.id),
      null => null,
    };
    final counts = bill != null && !bill.isCancelled && !bill.isDraft;
    final kept = await KeptMoney.read(txn, _company, visit.vendorId);
    final offBill = ask.gave == Gave.less && counts
        ? math.min(amount, bill.outstanding)
        : 0.0;
    final done = visit.copyWith(
      status: ReturnStatus.processed,
      gave: ask.gave,
      refundAmount: amount,
      method: ask.gave == Gave.money ? ask.method : '',
    );
    return _Given(done, (userId, userName) {
      final worth = BackWorth(bills: [if (counts) bill], costOf: (_) => 0);
      final number = numbers.take(
        txn,
        InvoiceType.debitNote,
        prefix: BillNumbers.debitNotePrefix,
      );
      final note = noteForGoods(
        id: visit.id,
        bill: counts ? bill : null,
        visit: visit,
        amount: amount,
        offBill: offBill,
        worthOf: worth.of,
        number: number,
        userId: userId,
        userName: userName,
        now: at,
      );
      txn
        ..set(
          _col('invoices').doc(note.id),
          (note.vendorGstin.isEmpty && ask.supplierGstin.isNotEmpty
                  ? note.copyWith(vendorGstin: ask.supplierGstin)
                  : note)
              .toMap(),
        )
        ..update(_company, {
          'counts.${PlanLimitKeys.invoices}': FieldValue.increment(1),
        });
      if (offBill > 0) {
        final credited =
            (toPaise(bill!.creditedAmount) + toPaise(offBill)) / 100;
        final next = billAfter(
          bill.copyWith(creditedAmount: credited),
          now: at,
        );
        txn.update(billRef!, {
          'creditedAmount': credited,
          'amountDue': next.amountDue,
          'status': next.status.name,
          'linkedCreditNoteId': note.id,
          'updatedAt': Timestamp.fromDate(at),
        });
      }
      if (ask.gave == Gave.less) {
        // More than that bill has open: they owe it to the shop.
        kept.put(
          txn,
          amount: amount - offBill,
          noteId: note.id,
          partyName: visit.vendorName,
          userId: userId,
          side: KhataSide.supplier,
        );
      } else {
        // What the note leaves with them is what they hand over now.
        txn.set(
          _col('receipts').doc(visit.id),
          ReceiptModel(
            id: visit.id,
            partyId: visit.vendorId,
            side: KhataSide.supplier,
            kind: ReceiptKind.givenBack,
            partyName: visit.vendorName,
            date: at,
            amount: amount,
            ways: [MoneyWay(ask.method, amount)],
            takenBy: userId,
            takenByName: userName,
            sentBy: userId,
            registerSessionId: ask.counter,
            note: 'For goods that went back',
            createdAt: at,
          ).toMap(),
        );
      }
      return const {};
    });
  }

  // --- It was a mistake -----------------------------------------------------

  /// Takes the visit [visitId] back: the goods lie on the pile again, and what was
  /// given for them is not given any more.
  Future<StockNow> undo(
    String visitId, {
    required String userId,
    required String userName,
  }) => _run((txn) async {
    final ref = _col('returns').doc(visitId);
    final data = (await txn.get(ref)).data();
    if (data == null) return _Outcome.failed(_notThere);
    final visit = ReturnModel.fromMap(data, visitId);
    if (visit.status == ReturnStatus.rejected) return const _Outcome.done({});
    if (visit.gave == Gave.nothing) {
      return _Outcome.failed(
        'It is written down as a loss already, so it cannot be taken back.',
      );
    }
    final pile = await PileInHand.read(
      txn,
      _company,
      supplierId: visit.vendorId,
      supplierName: visit.vendorName,
    );
    final at = DateTime.now();
    var stock = const <String, Map<String, int>>{};
    void Function()? back;
    switch (visit.gave) {
      case Gave.open || Gave.nothing:
        break;
      case Gave.goods:
        final out = await _newOnesOut(txn, visit);
        if (out == null) {
          return _Outcome.failed(
            'Some of the new ones are sold already, so this cannot be taken '
            'back.',
          );
        }
        stock = {for (final (id, counts, _) in out) id: counts};
        back = () {
          for (final (id, counts, moves) in out) {
            _putStock(txn, id, counts, at);
            for (final move in moves) {
              _row(
                txn,
                type: TransactionType.stockOut,
                item: ReturnItem(
                  productId: id,
                  productName: visit.items
                      .firstWhere((i) => i.productId == id)
                      .productName,
                  quantity: move.quantity,
                ),
                place: move.place,
                reason: '${StockTransactionModel.undoReason}, no new ones came',
                supplier: (visit.vendorId, visit.vendorName),
                userId: userId,
                userName: userName,
                at: at,
              );
            }
          }
        };
      case Gave.less || Gave.money:
        final money = await _moneyBack(txn, visit, userId, userName, at);
        if (money.problem case final problem?) return _Outcome.of(problem);
        back = money.write;
    }
    back?.call();
    pile
      ..add(visit.items)
      ..write(txn, userId: userId, userName: userName, at: at);
    // Never deleted: the history says that it was there, and that it was wrong.
    txn.update(ref, {
      'status': 'rejected',
      'refundAmount': 0,
      'updatedAt': Timestamp.fromDate(at),
    });
    _log(txn, 'supplier_took_back_undone', visit, userId, userName, at);
    return _Outcome.done(stock);
  });

  /// The new ones leave again, from where they were put. Null when they are sold.
  Future<List<(String, Map<String, int>, List<GoodsAtPlace>)>?> _newOnesOut(
    Transaction txn,
    ReturnModel visit,
  ) async {
    final many = <String, int>{};
    for (final item in visit.items) {
      many[item.productId] = (many[item.productId] ?? 0) + item.quantity;
    }
    final products = await _products(txn, many.keys.toSet());
    final out = <(String, Map<String, int>, List<GoodsAtPlace>)>[];
    for (final MapEntry(key: id, value: n) in many.entries) {
      final data = products[id];
      if (data == null) continue;
      final left = takeOut(data, [
        (productId: id, place: visit.place, quantity: n),
      ], startPlace: visit.place);
      if (left == null) return null;
      out.add((id, left.counts, left.moves));
    }
    return out;
  }

  Future<({Exception? problem, void Function() write})> _moneyBack(
    Transaction txn,
    ReturnModel visit,
    String userId,
    String userName,
    DateTime at,
  ) async {
    final noteRef = _col('invoices').doc(visit.id);
    final slipRef = _col('receipts').doc(visit.id);
    final khataRef = _col('khata').doc(visit.vendorId);
    final note = switch ((await txn.get(noteRef)).data()) {
      final data? => InvoiceModel.fromMap(data, visit.id),
      null => null,
    };
    if (note == null || note.isCancelled) {
      return (problem: null, write: () {});
    }
    final billRef = note.creditedInvoiceId.isEmpty
        ? null
        : _col('invoices').doc(note.creditedInvoiceId);
    final bill = switch (billRef == null
        ? null
        : (await txn.get(billRef)).data()) {
      final data? => InvoiceModel.fromMap(data, billRef!.id),
      null => null,
    };
    final slip = visit.gave != Gave.money
        ? null
        : switch ((await txn.get(slipRef)).data()) {
            final data? => ReceiptModel.fromMap(data, visit.id),
            null => null,
          };
    final khata = switch ((await txn.get(khataRef)).data()) {
      final data? => KhataModel.fromMap(data, visit.vendorId),
      null => null,
    };
    final stays = toPaise(note.amountPaid);
    final offBill = toPaise(note.grandTotal) - stays;
    // The slip was struck through before: then the money of the note has stayed
    // with them, and goes from there.
    final fromKept = slip != null && slip.stands ? 0 : stays;
    if (fromKept > toPaise(khata?.freeKept ?? 0)) {
      return (
        problem: const GiveBackException(
          'What they gave was used for a later bill, so this cannot be taken '
          'back.',
        ),
        write: () {},
      );
    }
    return (
      problem: null,
      write: () {
        txn.update(noteRef, {
          'status': InvoiceStatus.cancelled.name,
          'updatedAt': Timestamp.fromDate(at),
        });
        if (offBill > 0 && bill != null && !bill.isCancelled) {
          final credited =
              math.max(0, toPaise(bill.creditedAmount) - offBill) / 100;
          final next = billAfter(
            bill.copyWith(creditedAmount: credited),
            now: at,
          );
          txn.update(billRef!, {
            'creditedAmount': credited,
            'amountDue': next.amountDue,
            'status': next.status.name,
            'updatedAt': Timestamp.fromDate(at),
          });
        }
        if (fromKept > 0) {
          txn.update(khataRef, {
            'kept': (toPaise(khata!.kept) - fromKept) / 100,
            'updatedAt': Timestamp.fromDate(at),
            'updatedBy': userId,
          });
        }
        if (slip != null && slip.stands) {
          txn.update(slipRef, {
            'state': ReceiptState.takenBack.name,
            'stateAt': Timestamp.fromDate(at),
            'stateBy': userId,
            'stateByName': userName,
            'why': 'The goods did not go back',
          });
        }
      },
    );
  }

  // --- Small things ---------------------------------------------------------

  static const _notThere =
      'The pile has just changed. Somebody else may have written it down '
      'already. Look once more.';

  static String _whyOf(ReturnItem item) =>
      (BackWhy.of(item.condition)?.label ?? item.reason).toLowerCase();

  static double? _costOf(Map<String, dynamic>? product) =>
      switch (safeDouble(product?['costPrice'])) {
        > 0 && final cost => cost,
        _ => null,
      };

  /// What was one box when it was laid down is 24 pieces if the product is counted
  /// in pieces since.
  static String? _countedAnew(Map<String, dynamic> product, String unit) {
    final now = safeString(product['baseUnit'], safeString(product['unit']));
    return unit.isEmpty || now.isEmpty || sameLabel(now, unit)
        ? null
        : '${safeString(product['name'])} is counted in $now now, not in $unit. '
              'Change its stock by hand.';
  }

  PlanLimitException? _full(Map<String, dynamic> company) {
    const key = PlanLimitKeys.invoices;
    final limit = plan.limitFor(key);
    final used = safeMap(company['counts'])[key];
    return limit != null &&
            used is num &&
            PlanLimits.check(plan, key, used.toInt()).isBlocked
        ? PlanLimitException(key: key, limit: limit, planLabel: plan.label)
        : null;
  }

  Future<Map<String, Map<String, dynamic>>> _products(
    Transaction txn,
    Set<String> ids,
  ) async {
    final snaps = await Future.wait([
      for (final id in ids) txn.get(_col('products').doc(id)),
    ]);
    final found = {for (final snap in snaps) snap.id: ?snap.data()};
    await PlaceNames.learn(txn, _company, found.values);
    return found;
  }

  void _putStock(
    Transaction txn,
    String productId,
    Map<String, int> counts,
    DateTime at,
  ) => txn.update(_col('products').doc(productId), {
    'quantity': piecesIn(counts),
    'locationQuantities': counts,
    'updatedAt': Timestamp.fromDate(at),
  });

  void _row(
    Transaction txn, {
    required TransactionType type,
    required ReturnItem item,
    required String place,
    required String reason,
    required (String, String) supplier,
    required String userId,
    required String userName,
    required DateTime at,
  }) => txn.set(
    _col('transactions').doc(),
    StockTransactionModel(
      id: '',
      productId: item.productId,
      productName: item.productName,
      type: type,
      quantity: item.quantity,
      location: place,
      reason: reason,
      userId: userId,
      userName: userName,
      date: at,
      vendorId: supplier.$1,
      vendorName: supplier.$2,
      unitCostAtSale: item.price,
    ).toMap(),
  );

  /// Writes goods down as lost that left their shelf before. They come onto the
  /// books and go off again in one step, as with what a customer brings back
  /// broken: the stock stays as it is, and the reports know what was lost.
  void _loss(
    Transaction txn,
    ReturnItem item, {
    required String place,
    required String why,
    required String userId,
    required String userName,
    required DateTime at,
  }) {
    for (final (type, reason) in [
      (
        TransactionType.stockIn,
        '${StockTransactionModel.undoReason}, did not go back',
      ),
      (TransactionType.damage, why),
    ]) {
      _row(
        txn,
        type: type,
        item: item,
        place: place,
        reason: reason,
        supplier: ('', ''),
        userId: userId,
        userName: userName,
        at: at,
      );
    }
  }

  void _log(
    Transaction txn,
    String action,
    ReturnModel visit,
    String userId,
    String userName,
    DateTime at,
  ) => txn.set(
    _col('auditLogs').doc(),
    AuditLogModel(
      id: '',
      action: action,
      entityType: 'Vendor',
      entityId: visit.vendorId,
      entityName: visit.vendorName,
      userId: userId,
      userName: userName,
      changes: {
        'returnId': visit.id,
        'pieces': visit.pieces,
        if (visit.gave != Gave.open) 'gave': visit.gave.name,
        if (visit.refundAmount > 0) 'amount': visit.refundAmount,
      },
      timestamp: at,
    ).toMap(),
  );

  /// Problems come back as values and are thrown out here: an exception thrown
  /// inside a transaction loses its type and its words on the web.
  Future<StockNow> _run(Future<_Outcome> Function(Transaction txn) work) async {
    if (companyId.isEmpty) {
      throw const GiveBackException(
        'Your shop is still loading. Try again in a moment.',
      );
    }
    final outcome = await _db.runTransaction<_Outcome>(work);
    if (outcome.problem case final problem?) throw problem;
    return outcome.stock;
  }
}

/// The pile of one supplier inside a transaction, also in that of somebody else: a
/// delivery with a broken piece writes its goods and this together, or neither.
///
/// Read it with the other reads, before the first write.
class PileInHand {
  PileInHand._(
    this._ref,
    this._began,
    this._stored,
    this._items,
    this._supplier,
  );

  static Future<PileInHand> read(
    Transaction txn,
    DocumentReference<Map<String, dynamic>> company, {
    required String supplierId,
    required String supplierName,
  }) async {
    for (var number = 1; ; number++) {
      final ref = company
          .collection('returns')
          .doc(pileIdOf(supplierId, number: number));
      final data = (await txn.get(ref)).data();
      final stored = data == null ? null : ReturnModel.fromMap(data, ref.id);
      // An app from before can finish it like any other return. Then it is done,
      // and stays in the list as it is: the next thing begins a new one.
      if (stored != null && !_isOpen(stored)) continue;
      return PileInHand._(
        ref,
        data?['createdAt'],
        stored,
        [...?stored?.items],
        (supplierId, supplierName),
      );
    }
  }

  static bool _isOpen(ReturnModel pile) =>
      pile.status == ReturnStatus.pending ||
      pile.status == ReturnStatus.approved;

  final DocumentReference<Map<String, dynamic>> _ref;

  /// As it is stored: a browser would write the time back less exactly.
  final Object? _began;
  final ReturnModel? _stored;
  final List<ReturnItem> _items;
  final (String, String) _supplier;

  bool has(String lineId) => line(lineId) != null;
  ReturnItem? line(String lineId) =>
      _items.where((item) => item.lineId == lineId).firstOrNull;

  /// Lays [items] down. A line that is there already grows, for goods that come
  /// back onto it.
  void add(Iterable<ReturnItem> items) {
    for (final item in items) {
      if (item.quantity <= 0) continue;
      final at = _items.indexWhere((i) => i.lineId == item.lineId);
      if (at < 0) {
        _items.add(item);
      } else {
        _items[at] = _items[at].copyWith(
          quantity: _items[at].quantity + item.quantity,
        );
      }
    }
  }

  /// Lays [items] down, and says whether that changed something. Those that are
  /// there already are of the same delivery, sent a second time.
  bool addAll(Iterable<ReturnItem> items) {
    final fresh = [
      for (final item in items)
        if (!has(item.lineId)) item,
    ];
    add(fresh);
    return fresh.isNotEmpty;
  }

  void take(String lineId, int pieces) {
    final at = _items.indexWhere((i) => i.lineId == lineId);
    if (at < 0) return;
    final left = _items[at].quantity - pieces;
    left > 0
        ? _items[at] = _items[at].copyWith(quantity: left)
        : _items.removeAt(at);
  }

  /// What delivery [id] laid here goes: it was taken back as a whole.
  bool takeDelivery(String id) {
    final before = _items.length;
    _items.removeWhere((item) => isOfDelivery(item, id));
    return _items.length != before;
  }

  /// Writes the prices of a delivery on its lines, when they are known later.
  bool priceDelivery(String id, Map<String, double> prices) {
    var changed = false;
    for (final (i, item) in _items.indexed) {
      final price = prices[item.productId];
      if (price == null || price == item.price || !isOfDelivery(item, id)) {
        continue;
      }
      _items[i] = item.copyWith(price: price);
      changed = true;
    }
    return changed;
  }

  /// Once, after the last change.
  void write(
    Transaction txn, {
    required String userId,
    required String userName,
    required DateTime at,
  }) {
    final stored = _stored;
    txn.set(_ref, {
      ...ReturnModel(
        id: _ref.id,
        type: ReturnType.vendorReturn,
        vendorId: _supplier.$1,
        vendorName: _supplier.$2,
        items: _items,
        stockAppliedLines: [for (var i = 0; i < _items.length; i++) i],
        isPile: true,
        createdBy: stored?.createdBy ?? userId,
        createdByName: stored?.createdByName ?? userName,
        createdAt: at,
        updatedAt: at,
      ).toMap(),
      'createdAt': ?_began,
    });
  }
}

/// What a visit becomes, and how to write what was given for it.
class _Given {
  _Given(ReturnModel this._visit, this.write) : problem = null;
  const _Given._not(Exception this.problem) : _visit = null, write = _nothing;
  _Given.not(String why) : this._not(GiveBackException(why));

  final Exception? problem;
  final ReturnModel? _visit;
  ReturnModel get visit => _visit!;
  final StockNow Function(String userId, String userName) write;

  static StockNow _nothing(String _, String _) => const {};
}

class _Outcome {
  const _Outcome.done(this.stock) : problem = null;
  const _Outcome.of(Exception this.problem) : stock = const {};
  _Outcome.failed(String why) : this.of(GiveBackException(why));

  final StockNow stock;
  final Exception? problem;
}
