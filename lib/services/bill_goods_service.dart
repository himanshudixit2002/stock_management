import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/company_plan_model.dart' show PlanLimitKeys;
import '../models/invoice_model.dart';
import '../models/price_history_model.dart';
import '../models/purchase_order_model.dart';
import '../models/sales_order_model.dart';
import '../models/stock_hold_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/bill_places.dart';
import '../utils/error_helpers.dart';
import '../utils/order_billing.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/purchase_order_bill_sync.dart';
import '../utils/stock_places.dart';
import '../utils/supplier_prices.dart';
import '../utils/take_out.dart';
import 'bill_numbers.dart';
import 'give_back_service.dart' show GiveBackService;
import 'supplier_order_service.dart' show shortOrderId;
import 'unit_conversion_service.dart' show UnitConversionException;

/// Why a bill could not bring its goods or be taken back, in words for the
/// person who tried. Nothing was written.
class BillGoodsException implements UserFacingException {
  const BillGoodsException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// A supplier's bill cannot take its goods out again: some are sold already.
class GoodsGoneException extends BillGoodsException {
  GoodsGoneException(this.short) : super(_words(short));

  final List<({String name, int brought, int left})> short;

  static String _words(List<({String name, int brought, int left})> short) => [
    for (final s in short.take(3))
      'This bill brought ${s.brought} ${s.name}, and '
          '${s.left <= 0 ? 'none is' : 'only ${s.left} are'} left to take out.',
    if (short.length > 3) 'And ${short.length - 3} more.',
  ].join(' ');
}

/// What a bill did to the stock, or what taking it back did.
class BillGoodsResult {
  const BillGoodsResult({
    this.changed = const {},
    this.movedGoods = false,
    this.missing = const [],
    this.alreadyDone = false,
  });

  /// Products whose stock or price is another now, to load them anew.
  final Set<String> changed;
  final bool movedGoods;

  /// Products of the bill that somebody deleted. Their stock stayed as it is.
  final List<String> missing;

  /// Somebody had done it before, on another phone or with the tap before this
  /// one. Nothing was written now.
  final bool alreadyDone;
}

/// The goods of a bill: bringing a supplier's in, and putting everything back
/// when a bill is cancelled.
///
/// Each is one transaction. Cancelling used to mark the bill first and move the
/// stock afterwards, line by line, at a place called "Main": where there is no
/// such place the goods of a supplier stayed, the goods of a customer turned up
/// on a shelf that does not exist, and the page said "Invoice cancelled".
class BillGoodsService {
  BillGoodsService({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _db.collection('companies').doc(companyId).collection(name);

  /// What the products had before the bill [id] changed their prices. Without a
  /// time, so the audit page never loads it.
  DocumentReference<Map<String, dynamic>> _before(String id) =>
      _col('auditLogs').doc('values_bill_$id');

  // --- A supplier's bill ---------------------------------------------------

  /// Brings in what the supplier's bill [billId] says and makes the bill count.
  /// Until then it is a draft, or it is not there at all: then [paper] is what
  /// stands on it, and it gets its number, with [prefix], in the same step. When
  /// its goods cannot come in, nothing is left behind.
  ///
  /// Writes the stock, the stock history with the supplier's name, the buying
  /// price and its history, what this supplier charged and when, and the order
  /// the bill belongs to. Goods that were received on the order before, or with
  /// the delivery the bill names, come in only once; then the bill brings its
  /// prices and the debt.
  ///
  /// [startPlace] is for lines that do not say where their goods stand.
  /// [costsHaveGst]: the shop writes its buying prices with GST in them.
  /// [mayMoveStock]: this person may change stock. Without that the database
  /// refuses it all, so a bill that brings nothing leaves the products alone.
  Future<BillGoodsResult> takeIn(
    String billId, {
    required InvoiceStatus status,
    required String userId,
    required String userName,
    required String startPlace,
    required bool costsHaveGst,
    bool mayMoveStock = true,
    InvoiceModel? paper,
    String prefix = 'BILL',
  }) => _run((txn) async {
    final billRef = _col('invoices').doc(billId);
    final data = (await txn.get(billRef)).data();
    if (data == null && paper == null) return const _Outcome.failed(_gone);
    final stored = data == null ? null : InvoiceModel.fromMap(data, billId);
    if (stored != null && !stored.isDraft) {
      return const _Outcome.done(BillGoodsResult(alreadyDone: true));
    }
    var bill = paper ?? stored!;
    final numbers = paper != null && _numberOf(paper, stored).isEmpty
        ? await BillNumbers.read(
            txn,
            _db.collection('companies').doc(companyId),
          )
        : null;

    final orderRef = bill.linkedPurchaseOrderId.isEmpty
        ? null
        : _col('purchaseOrders').doc(bill.linkedPurchaseOrderId);
    final orderData = orderRef == null
        ? null
        : (await txn.get(orderRef)).data();
    final order = orderData == null
        ? null
        : PurchaseOrderModel.fromMap(orderData, orderRef!.id);
    if (order?.status == POStatus.cancelled) {
      return const _Outcome.failed(
        BillGoodsException(
          'This order was called off, so nothing came with it. Write the bill '
          'without the order.',
        ),
      );
    }

    final brings =
        bill.deliveryId.isEmpty && (order == null || billBringsGoods(order));
    if (brings && !mayMoveStock) {
      return const _Outcome.failed(
        BillGoodsException(
          'This bill brings goods, and you may not change stock. Ask the owner.',
        ),
      );
    }
    final lines = [
      for (final line in bill.items)
        if (line.productId.isNotEmpty && line.quantity > 0) line,
    ];
    final products = mayMoveStock
        ? await _products(txn, {for (final line in lines) line.productId})
        : const <String, Map<String, dynamic>>{};
    if (brings) {
      for (final line in lines) {
        if (products[line.productId] != null) continue;
        return _Outcome.failed(
          BillGoodsException(
            '${line.productName} is not in your products now. Take it off the '
            'bill to go on.',
          ),
        );
      }
    }

    // Nothing can say no any more.
    if (paper != null) {
      bill = bill.copyWith(
        id: billId,
        invoiceNumber:
            numbers?.take(txn, InvoiceType.purchase, prefix: prefix) ??
            _numberOf(paper, stored),
      );
    }
    String placeOf(InvoiceItem line) => shelfOr(line.location, startPlace);
    final now = DateTime.now();
    final day = bill.supplierBillDate ?? bill.invoiceDate;
    final costs = pieceCosts(
      bill,
      withGst: costsHaveGst,
      free: brings
          ? const {}
          : {
              for (final l in order?.items ?? const <POItem>[])
                l.productId: l.freeQuantity,
            },
    );
    final stock = <String, Map<String, int>>{};
    final before = <String, Object?>{};
    final after = <String, Object?>{};
    for (final MapEntry(key: id, value: product) in products.entries) {
      final own = [
        for (final line in lines)
          if (line.productId == id) line,
      ];
      final patch = <String, Object?>{'updatedAt': Timestamp.fromDate(now)};
      if (brings) {
        final counts = placesBeforeAdding(product, placeOf(own.first));
        for (final line in own) {
          final place = placeOf(line);
          counts[place] = (counts[place] ?? 0) + line.quantity;
          txn.set(
            _col('transactions').doc(),
            StockTransactionModel(
              id: '',
              productId: id,
              productName: line.productName,
              type: TransactionType.stockIn,
              quantity: line.quantity,
              location: place,
              reason: stockReasonOf(bill),
              userId: userId,
              userName: userName,
              date: now,
              vendorId: bill.vendorId,
              vendorName: bill.vendorName,
            ).toMap(),
          );
        }
        stock[id] = counts;
        patch['quantity'] = piecesIn(counts);
        patch['locationQuantities'] = counts;
        if (bill.vendorId.isNotEmpty) {
          patch['lastVendorId'] = bill.vendorId;
          patch['lastVendorName'] = bill.vendorName;
        }
      }
      final prices = supplierPricePatch(
        product,
        supplierId: bill.vendorId,
        cost: costs[id]?.cost,
        charged: costs[id]?.charged,
        day: day,
      );
      if (prices.isNotEmpty) {
        patch.addAll(prices);
        before[id] = _priceState(product, bill.vendorId);
        after[id] = _priceState({...product, ...prices}, bill.vendorId);
      }
      if (prices['costPrice'] case final double cost) {
        txn.set(
          _col('priceHistory').doc(),
          PriceHistoryModel(
            id: '',
            productId: id,
            productName: own.first.productName,
            field: 'costPrice',
            oldValue: safeDouble(product['costPrice']),
            newValue: cost,
            changedBy: userId,
            changedByName: userName,
            timestamp: now,
          ).toMap(),
        );
      }
      if (patch.length > 1) txn.update(_col('products').doc(id), patch);
    }
    if (before.isNotEmpty) {
      txn.set(_before(billId), {
        'userId': userId,
        'bill': billId,
        'before': before,
        'after': after,
      });
    }

    if (order != null) {
      final synced = brings
          ? applyBillReceipt(
              order,
              bill.items,
              now,
              place: lines.isEmpty ? '' : placeOf(lines.first),
            )
          : order.copyWith(updatedAt: now);
      txn.update(orderRef!, synced.copyWith(invoiceId: billId).toMap());
    }
    if (paper == null) {
      txn.update(billRef, {
        'status': status.name,
        'stockDeducted': brings,
        'updatedAt': Timestamp.fromDate(now),
      });
    } else {
      txn.set(
        billRef,
        bill
            .copyWith(status: status, stockDeducted: brings, updatedAt: now)
            .toMap(),
      );
      if (stored == null) {
        txn.set(_db.collection('companies').doc(companyId), {
          'counts': {PlanLimitKeys.invoices: FieldValue.increment(1)},
        }, SetOptions(merge: true));
      }
    }
    _note(
      txn,
      action: 'supplier_bill',
      bill: bill,
      userId: userId,
      userName: userName,
      at: now,
      goods: stock.length,
    );
    return _Outcome.done(
      BillGoodsResult(
        changed: {...stock.keys, ...before.keys},
        movedGoods: brings,
      ),
    );
  });

  /// The number [paper] has already: a draft from before got one at once.
  static String _numberOf(InvoiceModel paper, InvoiceModel? stored) =>
      paper.invoiceNumber.isNotEmpty
      ? paper.invoiceNumber
      : stored?.invoiceNumber ?? '';

  /// Whether the bill [billId] counts by now, or null when nobody can say.
  ///
  /// For an answer that got lost on the way: the goods may be in although the
  /// phone heard of a failure. Only the server knows, not what the phone kept.
  Future<bool?> counts(String billId) async {
    try {
      final bill = await _col(
        'invoices',
      ).doc(billId).get(const GetOptions(source: Source.server));
      return bill.exists && bill.data()!['status'] != InvoiceStatus.draft.name;
    } catch (_) {
      return null;
    }
  }

  // --- Taking a bill back --------------------------------------------------

  /// Cancels the bill [billId]: its goods go back to the places they left from,
  /// a supplier's goods leave again, prices it changed are what they were, and
  /// its order waits for a new one.
  ///
  /// [startPlace] is only asked when nobody knows where the goods stood and
  /// none of the product is left to go by. With [leaveGoods] the stock stays as
  /// it is, for a supplier's bill whose goods are sold ([GoodsGoneException]).
  /// Somebody who may not change stock ([mayMoveStock]) cannot cancel a bill
  /// that moved some.
  ///
  /// The customer of an order still waits for its goods. They are kept aside
  /// again, unless this person may not do that ([mayKeepAside]).
  Future<BillGoodsResult> cancel(
    String billId, {
    required String userId,
    required String userName,
    required String startPlace,
    bool leaveGoods = false,
    bool mayMoveStock = true,
    bool mayKeepAside = false,
  }) async {
    final seen = (await _col('invoices').doc(billId).get()).data();
    if (seen == null) throw _gone;
    // The lines of the history are never changed, so they may be read before.
    // A query cannot be a part of a transaction.
    final bill = InvoiceModel.fromMap(seen, billId);
    final history = bill.stockDeducted && !leaveGoods
        ? await _historyOf(bill)
        : const <StockTransactionModel>[];
    final otherBill = await _otherBillOf(bill);
    return _run(
      (txn) => _cancel(
        txn,
        billId,
        history: history,
        otherBill: otherBill,
        userId: userId,
        userName: userName,
        startPlace: startPlace,
        leaveGoods: leaveGoods,
        mayMoveStock: mayMoveStock,
        mayKeepAside: mayKeepAside,
      ),
    );
  }

  /// Another bill for the same sales order that counts, the newest one.
  Future<String> _otherBillOf(InvoiceModel bill) async {
    if (!bill.isSales || bill.linkedSalesOrderId.isEmpty) return '';
    final found = await _col(
      'invoices',
    ).where('linkedSalesOrderId', isEqualTo: bill.linkedSalesOrderId).get();
    final others = [
      for (final doc in found.docs)
        if (InvoiceModel.fromMap(doc.data(), doc.id) case final other
            when other.id != bill.id &&
                other.isSales &&
                !other.isDraft &&
                !other.isCancelled)
          other,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return others.firstOrNull?.id ?? '';
  }

  Future<_Outcome> _cancel(
    Transaction txn,
    String billId, {
    required List<StockTransactionModel> history,
    required String otherBill,
    required String userId,
    required String userName,
    required String startPlace,
    required bool leaveGoods,
    required bool mayMoveStock,
    required bool mayKeepAside,
  }) async {
    final billRef = _col('invoices').doc(billId);
    final data = (await txn.get(billRef)).data();
    if (data == null) return const _Outcome.failed(_gone);
    final bill = InvoiceModel.fromMap(data, billId);
    if (bill.isCancelled) {
      return const _Outcome.done(BillGoodsResult(alreadyDone: true));
    }
    // By the money and not by the state: a late bill that was paid in part says
    // "late", and its money would be gone from every report.
    if (bill.amountPaid > 0.01) {
      return _Outcome.failed(
        BillGoodsException(
          bill.isPurchase
              ? 'You have paid on this bill, so you cannot cancel it. Give the '
                    'goods back instead.'
              : 'There is money on this bill, so you cannot cancel it. Take '
                    'the goods back and give the money back.',
        ),
      );
    }
    if (GiveBackService.madeNote(bill)) {
      return const _Outcome.failed(
        BillGoodsException(
          'This belongs to goods that a supplier took back. Take that back on '
          'the page of the supplier.',
        ),
      );
    }
    if (bill.isCreditNote && bill.stockDeducted) {
      return const _Outcome.failed(
        BillGoodsException(
          'These goods are back in your stock. When they are taken after all, '
          'make a new bill.',
        ),
      );
    }
    if (bill.creditedAmount > 0.01) {
      return const _Outcome.failed(
        BillGoodsException(
          'A part of this bill was taken back already, so you cannot cancel '
          'it. Take back the rest in the same way.',
        ),
      );
    }

    final moves = bill.stockDeducted && !leaveGoods
        ? placesOfBill(bill, history)
        : const <GoodsAtPlace>[];
    if (moves.isNotEmpty && !mayMoveStock) {
      return const _Outcome.failed(
        BillGoodsException(
          'This bill moved goods, and you may not change stock. Ask the owner '
          'to cancel it.',
        ),
      );
    }
    final prices = bill.isPurchase && mayMoveStock
        ? (await txn.get(_before(billId))).data()
        : null;
    final before = safeMap(prices?['before']);
    final after = safeMap(prices?['after']);
    final products = await _products(txn, {
      for (final move in moves) move.productId,
      ...before.keys,
    });
    // A note that took something off another bill gives it back.
    final sourceRef =
        (bill.isCreditNote || bill.isDebitNote) &&
            bill.creditedInvoiceId.isNotEmpty
        ? _col('invoices').doc(bill.creditedInvoiceId)
        : null;
    final source = sourceRef == null ? null : (await txn.get(sourceRef)).data();
    final orderRef = bill.isSales && bill.linkedSalesOrderId.isNotEmpty
        ? _col('salesOrders').doc(bill.linkedSalesOrderId)
        : bill.isPurchase && bill.linkedPurchaseOrderId.isNotEmpty
        ? _col('purchaseOrders').doc(bill.linkedPurchaseOrderId)
        : null;
    final order = orderRef == null ? null : (await txn.get(orderRef)).data();

    // --- Is it possible? ---------------------------------------------------
    final names = {
      for (final line in bill.items) line.productId: line.productName,
    };
    final costs = {
      for (final line in bill.items) line.productId: line.unitCostAtSale,
    };
    final converted = [
      for (final move in moves)
        if (products[move.productId]?['unitsConvertedAt'] case final at?)
          if (safeTimestamp(at).isAfter(bill.createdAt))
            safeString(products[move.productId]!['name'], 'This product'),
    ];
    if (converted.isNotEmpty) {
      return _Outcome.failed(
        UnitConversionException.convertedSince(converted.toSet().toList()),
      );
    }

    final now = DateTime.now();
    final stock = <String, Map<String, int>>{};
    final rows = <GoodsAtPlace>[];
    final short = <({String name, int brought, int left})>[];
    for (final id in {for (final move in moves) move.productId}) {
      final product = products[id];
      if (product == null) continue;
      final own = [
        for (final move in moves)
          if (move.productId == id) move,
      ];
      if (bill.isPurchase) {
        final out = takeOut(product, own, startPlace: startPlace);
        if (out == null) {
          short.add((
            name: names[id] ?? '',
            brought: own.fold(0, (all, move) => all + move.quantity),
            left: freePiecesOf(product),
          ));
          continue;
        }
        stock[id] = out.counts;
        rows.addAll(out.moves);
      } else {
        final counts = placesBeforeAdding(product, startPlace);
        for (final move in own) {
          final place = shelfOr(move.place, _mainShelf(counts) ?? startPlace);
          counts[place] = (counts[place] ?? 0) + move.quantity;
          rows.add((productId: id, place: place, quantity: move.quantity));
        }
        stock[id] = counts;
      }
    }
    if (short.isNotEmpty) return _Outcome.failed(GoodsGoneException(short));

    final sold = bill.isSales && order != null
        ? SalesOrderModel.fromMap(order, orderRef!.id)
        : null;
    final waiting = sold == null || sold.originInvoiceId == bill.id
        ? null
        : orderWithoutBill(
            sold,
            bill: bill,
            back: rows,
            at: now,
            otherBill: otherBill,
          );
    final keepAgain = !mayKeepAside || waiting?.status != SOStatus.confirmed
        ? const <GoodsAtPlace>[]
        : _stillPromised(before: sold!, after: waiting!, back: rows);

    // --- Write ---------------------------------------------------------------
    for (final row in rows) {
      txn.set(
        _col('transactions').doc(),
        StockTransactionModel(
          id: '',
          productId: row.productId,
          productName: names[row.productId] ?? '',
          type: bill.isPurchase
              ? TransactionType.stockOut
              : TransactionType.stockIn,
          quantity: row.quantity,
          location: row.place,
          reason: 'Cancelled ${stockReasonOf(bill)}',
          userId: userId,
          userName: userName,
          date: now,
          vendorId: bill.vendorId,
          vendorName: bill.vendorName,
          unitCostAtSale: bill.isPurchase ? null : costs[row.productId],
        ).toMap(),
      );
    }
    for (final row in keepAgain) {
      final ref = _col('stockHolds').doc();
      final name = names[row.productId] ?? '';
      final code = shortOrderId(sold!.id);
      final why = 'SO #$code: bill ${bill.invoiceNumber} was cancelled';
      txn.set(
        ref,
        StockHoldModel(
          id: ref.id,
          productId: row.productId,
          productName: name,
          location: row.place,
          quantity: row.quantity,
          sourceType: StockHoldSourceType.salesOrder,
          sourceId: sold.id,
          challanNumber: 'SO-$code',
          reason: why,
          createdBy: userId,
          createdByName: userName,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );
      txn.set(
        _col('transactions').doc(),
        StockTransactionModel(
          id: '',
          productId: row.productId,
          productName: name,
          type: TransactionType.hold,
          quantity: row.quantity,
          location: row.place,
          reason: why,
          userId: userId,
          userName: userName,
          date: now,
        ).toMap(),
      );
    }
    for (final MapEntry(key: id, value: product) in products.entries) {
      final patch = <String, Object?>{'updatedAt': Timestamp.fromDate(now)};
      if (stock[id] case final counts?) {
        patch['quantity'] = piecesIn(counts);
        patch['locationQuantities'] = counts;
      }
      final kept = [
        for (final row in keepAgain)
          if (row.productId == id) row,
      ];
      if (kept.isNotEmpty) {
        final held = countsOf(product['heldLocationQuantities']);
        for (final row in kept) {
          held[row.place] = (held[row.place] ?? 0) + row.quantity;
        }
        patch['heldLocationQuantities'] = held;
        patch['heldQuantity'] = piecesIn(held);
      }
      if (before.containsKey(id)) {
        final old = _oldPrices(
          product,
          supplierId: bill.vendorId,
          before: safeMap(before[id]),
          after: safeMap(after[id]),
        );
        patch.addAll(old);
        if (old['costPrice'] case final double cost) {
          txn.set(
            _col('priceHistory').doc(),
            PriceHistoryModel(
              id: '',
              productId: id,
              productName: safeString(product['name']),
              field: 'costPrice',
              oldValue: safeDouble(product['costPrice']),
              newValue: cost,
              changedBy: userId,
              changedByName: userName,
              timestamp: now,
            ).toMap(),
          );
        }
      }
      if (patch.length > 1) txn.update(_col('products').doc(id), patch);
    }

    if (sourceRef != null && source != null) {
      final credited = math.max(
        0.0,
        safeDouble(source['creditedAmount']) - bill.grandTotal,
      );
      final paid = safeDouble(source['amountPaid']);
      final due = safeDouble(source['grandTotal']) - paid - credited;
      txn.update(sourceRef, {
        'creditedAmount': credited,
        'amountDue': due > 0.01 ? due : 0,
        if (due > 0.01 && source['status'] == InvoiceStatus.paid.name)
          'status': paid > 0.01
              ? InvoiceStatus.partiallyPaid.name
              : InvoiceStatus.sent.name,
        'updatedAt': Timestamp.fromDate(now),
      });
    }
    if (sold != null) {
      final next =
          (waiting ??
                  // Made along with the bill, so it goes with it.
                  sold.copyWith(
                    status: SOStatus.cancelled,
                    invoiceId: '',
                    updatedAt: now,
                  ))
              .toMap();
      txn.update(orderRef!, {
        for (final field in const ['items', 'status', 'invoiceId', 'updatedAt'])
          field: next[field],
      });
    } else if (orderRef != null && order != null) {
      txn.update(
        orderRef,
        _orderWithout(bill, order, orderRef.id, now, goods: moves.isNotEmpty),
      );
    }
    txn.update(billRef, {
      'status': InvoiceStatus.cancelled.name,
      'stockDeducted': false,
      'updatedAt': Timestamp.fromDate(now),
    });
    _note(
      txn,
      action: 'bill_cancelled',
      bill: bill,
      userId: userId,
      userName: userName,
      at: now,
      goods: stock.length,
    );
    return _Outcome.done(
      BillGoodsResult(
        changed: products.keys.toSet(),
        movedGoods: stock.isNotEmpty,
        missing: [
          for (final id in {for (final move in moves) move.productId})
            if (products[id] == null) names[id] ?? '',
        ],
      ),
    );
  }

  /// Which of the goods that are [back] the customer of the order still waits
  /// for. Pieces the bill had over and above the order are for anybody.
  static List<GoodsAtPlace> _stillPromised({
    required SalesOrderModel before,
    required SalesOrderModel after,
    required List<GoodsAtPlace> back,
  }) {
    final open = <String, int>{};
    for (final (i, line) in after.items.indexed) {
      final many = before.items[i].dispatchedQuantity - line.dispatchedQuantity;
      open[line.productId] = (open[line.productId] ?? 0) + many;
    }
    return [
      for (final row in back)
        if (math.min(open[row.productId] ?? 0, row.quantity) case final many
            when many > 0)
          () {
            open[row.productId] = open[row.productId]! - many;
            return (productId: row.productId, place: row.place, quantity: many);
          }(),
    ];
  }

  /// The order of a supplier's cancelled bill. One that was only made along with
  /// the bill goes with it; any other waits for its goods or its bill again.
  static Map<String, dynamic> _orderWithout(
    InvoiceModel bill,
    Map<String, dynamic> stored,
    String id,
    DateTime now, {
    required bool goods,
  }) {
    final order = PurchaseOrderModel.fromMap(stored, id);
    final next = order.originInvoiceId == bill.id
        ? order.copyWith(status: POStatus.cancelled)
        : goods
        ? revertBillReceipt(order, bill.items, now)
        : order;
    return {
      ...next.copyWith(invoiceId: '', updatedAt: now).toMap(),
      if (next.receivedDate == null) 'receivedDate': FieldValue.delete(),
    };
  }

  Future<List<StockTransactionModel>> _historyOf(InvoiceModel bill) async {
    final own = stockReasonOf(bill);
    final (lines, undone) = await (
      _col('transactions')
          .where('reason', isGreaterThanOrEqualTo: own)
          .where('reason', isLessThan: '$own\uf8ff')
          .get(),
      _col('transactions').where('reason', isEqualTo: 'Rolled back $own').get(),
    ).wait;
    // An older bill may have had the same number.
    final from = bill.createdAt.subtract(const Duration(minutes: 5));
    return [
      for (final doc in [...lines.docs, ...undone.docs])
        if (StockTransactionModel.fromMap(doc.data(), doc.id) case final row
            when isStockReasonOf(bill, row.reason) && !row.date.isBefore(from))
          row,
    ];
  }

  Future<Map<String, Map<String, dynamic>>> _products(
    Transaction txn,
    Iterable<String> ids,
  ) async {
    final snaps = await Future.wait([
      for (final id in ids) txn.get(_col('products').doc(id)),
    ]);
    final found = {for (final snap in snaps) snap.id: ?snap.data()};
    await PlaceNames.learn(
      txn,
      _db.collection('companies').doc(companyId),
      found.values,
    );
    return found;
  }

  void _note(
    Transaction txn, {
    required String action,
    required InvoiceModel bill,
    required String userId,
    required String userName,
    required DateTime at,
    required int goods,
  }) {
    final ref = _col('auditLogs').doc();
    txn.set(
      ref,
      AuditLogModel(
        id: ref.id,
        action: action,
        entityType: 'Invoice',
        entityId: bill.id,
        entityName: bill.invoiceNumber,
        userId: userId,
        userName: userName,
        changes: {
          'party': bill.partyName,
          'total': bill.grandTotal,
          'products': goods,
        },
        timestamp: at,
      ).toMap(),
    );
  }

  /// Runs [work] in a transaction. Problems come back as values and are thrown
  /// out here: an exception thrown inside the handler crosses into JavaScript
  /// on the web and loses its type on the way back.
  Future<BillGoodsResult> _run(
    Future<_Outcome> Function(Transaction txn) work,
  ) async {
    final outcome = await _db.runTransaction<_Outcome>(work);
    if (outcome.failure case final failure?) throw failure;
    return outcome.result!;
  }

  static const _gone = BillGoodsException(
    'This bill is not here any more. Someone may have deleted it.',
  );

  /// The shelf where most of it stands.
  static String? _mainShelf(Map<String, int> counts) {
    MapEntry<String, int>? most;
    for (final place in counts.entries) {
      if (!isShelf(place.key)) continue;
      if (most == null || place.value > most.value) most = place;
    }
    return most?.key;
  }

  /// The prices a bill of [supplierId] can change, as [product] has them.
  static Map<String, Object?> _priceState(
    Map<String, dynamic> product,
    String supplierId,
  ) => {
    'cost': safeDouble(product['costPrice']),
    'price': safeMap(product['vendorPrices'])[supplierId],
    'day': safeMap(product['vendorPriceDays'])[supplierId],
  };

  /// [map] with [value] under [key], or without the key when there was none.
  static Map<String, Object?> _with(Object? map, String key, Object? value) => {
    for (final entry in safeMap(map).entries)
      if (entry.key != key) entry.key: entry.value,
    key: ?value,
  };

  /// What to write so that [product] has the prices of [before] again. Only
  /// where it still has those of [after]: whoever set another one since meant
  /// it.
  static Map<String, Object?> _oldPrices(
    Map<String, dynamic> product, {
    required String supplierId,
    required Map<String, dynamic> before,
    required Map<String, dynamic> after,
  }) {
    bool same(Object? a, Object? b) =>
        (safeDouble(a) - safeDouble(b)).abs() < 0.00005;
    final now = _priceState(product, supplierId);
    final ownPrice =
        !same(before['price'], after['price']) || before['day'] != after['day'];
    return {
      if (!same(before['cost'], after['cost']) &&
          same(now['cost'], after['cost']))
        'costPrice': safeDouble(before['cost']),
      if (ownPrice &&
          same(now['price'], after['price']) &&
          now['day'] == after['day']) ...{
        'vendorPrices': _with(
          product['vendorPrices'],
          supplierId,
          before['price'],
        ),
        'vendorPriceDays': _with(
          product['vendorPriceDays'],
          supplierId,
          before['day'],
        ),
      },
    };
  }
}

class _Outcome {
  const _Outcome.done(BillGoodsResult this.result) : failure = null;
  const _Outcome.failed(Exception this.failure) : result = null;

  final BillGoodsResult? result;
  final Exception? failure;
}
