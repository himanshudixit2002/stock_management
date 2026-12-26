import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/plan_limits.dart';
import '../models/audit_log_model.dart';
import '../models/company_plan_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart' show MoneyWay;
import '../models/pos_cart.dart' show roundMoney;
import '../models/return_model.dart';
import '../models/sales_order_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/error_helpers.dart';
import '../utils/give_back.dart' show BackWhy;
import '../utils/gst_helpers.dart';
import '../utils/khata.dart';
import '../utils/order_billing.dart';
import '../utils/order_return_sync.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/sale_refund.dart';
import '../utils/stock_places.dart';
import '../utils/unit_conversion.dart' show sameLabel;
import 'bill_numbers.dart';
import 'bill_origin.dart';
import 'cost_at_sale.dart';
import 'counter_stock_planner.dart';
import 'give_back_service.dart' show PileInHand;
import 'khata_service.dart' show KeptMoney;
import 'next_paper_number.dart';

/// A sale the counter could not save, in words for the person at the till.
class CounterSaleException implements UserFacingException {
  const CounterSaleException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Something on the bill is no longer there to sell. Nothing was saved.
class StockShortException extends CounterSaleException {
  StockShortException(this.shortages) : super(_describe(shortages));

  final List<StockShortage> shortages;

  static String _describe(List<StockShortage> shortages) {
    final lines = [
      for (final s in shortages.take(3))
        if (whyNoShelf(s.location) case final why?)
          '${s.productName}: $why'
        else
          s.available > 0
              ? '${s.productName}: only ${s.available} left at ${s.location}, '
                    'bill has ${s.needed}.${_kept(s, 'more ')}'
              : s.kept > 0
              ? '${s.productName}:${_kept(s, '')}'
              : '${s.productName} is out of stock at ${s.location}.',
      if (shortages.length > 3) 'And ${shortages.length - 3} more.',
    ];
    return lines.join('\n');
  }

  /// Whoever stands at the counter sees the piece lie there.
  static String _kept(StockShortage s, String more) => s.kept <= 0
      ? ''
      : ' ${s.kept} $more${s.kept == 1 ? 'is' : 'are'} there, but kept aside '
            'for somebody.';
}

/// Somebody went on with an unfinished bill while it lay open here too. Nothing
/// was saved.
class DraftChangedException extends CounterSaleException {
  const DraftChangedException()
    : super('Somebody changed this bill meanwhile. Look at it once more.');
}

/// A saved sale.
class CounterSaleResult {
  const CounterSaleResult({
    required this.invoice,
    this.alreadySaved = false,
    this.stock = const {},
    this.corrected = const [],
  });

  /// As stored: its id, its number, and the costs frozen onto its lines.
  final InvoiceModel invoice;

  /// This bill had already gone through, so nothing was written this time. The
  /// reply to the first attempt was lost, or the button was pressed twice.
  final bool alreadySaved;

  /// Stock by location of every product sold, as it stands after the sale.
  final Map<String, Map<String, int>> stock;

  /// Products of which more left than the shop had on paper.
  final List<String> corrected;
}

/// Writes a bill as one Firestore transaction: a sale at the counter, a bill of
/// "New bill", one for an order, a quotation or a schedule, and a draft that is
/// finished.
///
/// The number, the bill, every stock line, the ledger, the money, the usage count
/// and whatever the bill was made from are written together or not at all. They
/// used to be separate writes, some thirty requests for a three-item bill, and a
/// failure between two of them left a draft invoice, a used-up number, and stock
/// that had to be put back by hand if the undo failed as well.
///
/// The number is taken last. Whatever says no before that leaves no hole in the
/// row of numbers.
///
/// Every bill carries an id made on the device before it is saved. Posting it a
/// second time finds the first and returns that, which is what makes a retry or an
/// offline replay safe.
class CounterSaleService {
  CounterSaleService({
    required this.companyId,
    FirebaseFirestore? firestore,
    this.plan = const CompanyPlan(),
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final CompanyPlan plan;
  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> get _company =>
      _firestore.collection('companies').doc(companyId);

  CollectionReference<Map<String, dynamic>> _collection(String name) =>
      _company.collection(name);

  /// A fresh id for a bill. Made up front, without a round trip.
  String newId() => _collection('invoices').doc().id;

  /// Saves [invoice] as [saleId], giving it the next number of its kind. One it
  /// has already, from a draft of before, it keeps.
  ///
  /// Only a customer's bill moves goods. A delivery slip, a bill before the sale
  /// and a note to a supplier are paper, and get a number and no more.
  ///
  /// [actingUserId] is whoever is signed in now. It can differ from the
  /// cashier on the invoice when a bill made offline is sent later.
  ///
  /// [createSalesOrder] writes the linked dispatched order some workspaces
  /// keep for traceability. Pass it only for someone allowed to create one:
  /// the rules refuse the whole sale otherwise, which is why the default Staff
  /// role could not complete a single sale.
  ///
  /// [allowShortStock] sells units the records do not show, entering them as a
  /// count correction first.
  ///
  /// [goodsAlreadyGone] is for a bill made offline. The sale has happened, so a
  /// product deleted or re-counted since moves no stock instead of keeping the
  /// money off the books.
  ///
  /// [origin] is what the bill is made from. It is written in the same step.
  ///
  /// [useKept] pays that much with money the shop holds for this customer, out of
  /// the deposit of name slip [keptSlipId] when there is one. Not a rupee less:
  /// when somebody used it in between, nothing is written.
  ///
  /// With [fromDraft] the bill lies there already, unfinished. [draftSeen] is when
  /// it was last changed as far as this device knows: when somebody went on with
  /// it since, theirs is not written over.
  Future<CounterSaleResult> post({
    required InvoiceModel invoice,
    required String saleId,
    required String invoicePrefix,
    required String defaultLocation,
    required String actingUserId,
    required String actingUserName,
    bool createSalesOrder = false,
    bool allowShortStock = false,
    bool goodsAlreadyGone = false,
    BillOrigin? origin,
    double useKept = 0,
    String keptSlipId = '',
    bool fromDraft = false,
    DateTime? draftSeen,
    String action = 'counter_sale',
  }) async {
    if (companyId.isEmpty) {
      throw const CounterSaleException(
        'Your business is still loading. Try again in a moment.',
      );
    }
    if (invoice.items.isEmpty) {
      throw const CounterSaleException('Add at least one item to the bill.');
    }
    await origin?.prepare();

    // Problems come back as values and are thrown out here. An exception
    // thrown inside the handler crosses into JavaScript on the web build and
    // loses its type on the way back.
    final outcome = await _firestore.runTransaction<_Outcome>((txn) async {
      final markerRef = _collection('auditLogs').doc('sale_$saleId');
      final marker = await txn.get(markerRef);
      if (marker.exists) {
        return _Outcome.saved(
          safeString(safeMap(marker.data()?['changes'])['number']),
        );
      }

      final billRef = _collection('invoices').doc(saleId);
      final draft = fromDraft ? (await txn.get(billRef)).data() : null;
      // Finished on another phone in the meantime.
      if (draft != null && draft['status'] != InvoiceStatus.draft.name) {
        return _Outcome.saved(safeString(draft['invoiceNumber']));
      }
      if (_changedSince(draft, draftSeen)) {
        return const _Outcome.failed(DraftChangedException());
      }
      final problem = await origin?.read(txn);
      if (problem != null) return _Outcome.failed(problem);

      final needsCompany =
          plan.limitFor(PlanLimitKeys.invoices) != null ||
          plan.limitFor(PlanLimitKeys.salesOrders) != null ||
          // It counts every new order, so one made on another device in this moment
          // is noticed, and this takes the number after it.
          createSalesOrder;
      final company = needsCompany ? (await txn.get(_company)).data() : null;
      final numbers = await BillNumbers.read(txn, _company, company: company);
      // Asked while the rest is read, so that nobody at the counter waits for it. And
      // not before what every new order changes was read: when another till is
      // quicker, all of this starts again.
      final nextOrder = createSalesOrder
          ? nextPaperNumber(_collection('salesOrders'))
          : null;

      final counts = safeMap(company?['counts']);
      // A draft was counted when it was put down.
      if (draft == null && _atLimit(PlanLimitKeys.invoices, counts)) {
        return _Outcome.failed(
          PlanLimitException(
            key: PlanLimitKeys.invoices,
            limit: plan.limitFor(PlanLimitKeys.invoices)!,
            planLabel: plan.label,
          ),
        );
      }

      final theirs = useKept > 0 || keptSlipId.isNotEmpty
          ? await KeptMoney.read(txn, _company, invoice.customerId)
          : null;
      if (theirs != null && useKept > 0) {
        final has = keptSlipId.isEmpty
            ? theirs.free
            : theirs.depositOf(keptSlipId);
        if (toPaise(has) < toPaise(useKept)) {
          return _Outcome.failed(
            CounterSaleException(
              has <= 0
                  ? 'You hold no money of ${invoice.customerName} any more. '
                        'Look at the bill once more.'
                  : 'You hold less money of ${invoice.customerName} by now. '
                        'Look at the bill once more.',
            ),
          );
        }
      }

      // --- Read every product on the bill ---------------------------------
      final lines = withSentBefore(invoice.items, origin?.sentBefore);
      final kept = origin?.kept ?? const <String, Map<String, int>>{};
      final lent = origin?.lent ?? const <String, Map<String, int>>{};
      // Goods of a draft that left although it was never finished stay gone.
      final moves = invoice.isSales && draft?['stockDeducted'] != true;
      final byProduct = <String, List<InvoiceItem>>{};
      for (final item in lines) {
        if (!moves || item.productId.isEmpty || item.moved <= 0) continue;
        byProduct.putIfAbsent(item.productId, () => []).add(item);
      }
      final products = invoice.isSales
          ? await _readAll(
              txn,
              {
                for (final item in lines)
                  if (item.productId.isNotEmpty) item.productId,
                ...kept.keys,
              },
              from: {
                for (final item in lines)
                  if (moves && item.moved > 0)
                    shelfOr(item.location, defaultLocation.trim()),
              },
            )
          : const <String, Map<String, dynamic>>{};
      // A bill that waited for the internet knows its places by the names they
      // had when it was made.
      if (goodsAlreadyGone) {
        await PlaceNames.learn(txn, _company, const [], always: true);
      }
      final location = defaultLocation.trim().isEmpty
          ? 'Main'
          : PlaceNames.now.of(defaultLocation.trim());

      final plans = <String, ProductStockPlan>{};
      final shortages = <StockShortage>[];
      for (final MapEntry(key: id, value: lines) in byProduct.entries) {
        final data = products[id];
        final name = lines.first.productName;
        if (data == null) {
          if (goodsAlreadyGone) continue;
          return _Outcome.failed(
            CounterSaleException(
              '$name is not in your products now. Remove it from the bill to go on.',
            ),
          );
        }
        final convertedAt = data['unitsConvertedAt'];
        final liveUnit = safeString(
          data['baseUnit'],
          safeString(data['unit'], 'pcs'),
        );
        if (convertedAt != null && !sameLabel(liveUnit, lines.first.unit)) {
          if (goodsAlreadyGone) continue;
          return _Outcome.failed(
            CounterSaleException(
              '$name is now counted in $liveUnit. Remove it from the bill and '
              'add it again.',
            ),
          );
        }
        final planned = planCounterStock(
          productId: id,
          productName: name,
          productData: data,
          demands: [
            for (final line in lines)
              StockDemand(location: line.location, quantity: line.moved),
          ],
          defaultLocation: location,
          allowShort: allowShortStock || goodsAlreadyGone,
          own: kept[id] ?? const {},
          lent: lent[id] ?? const {},
        );
        shortages.addAll(planned.shortages);
        plans[id] = planned;
      }
      if (shortages.isNotEmpty) {
        return _Outcome.failed(StockShortException(shortages));
      }

      // --- Write ------------------------------------------------------------
      final now = DateTime.now();
      final given = invoice.hasTemporaryNumber ? '' : invoice.invoiceNumber;
      final earlier = given.trim().isNotEmpty
          ? given.trim()
          : safeString(draft?['invoiceNumber']).trim();
      final number = earlier.isNotEmpty
          ? earlier
          : numbers.take(txn, invoice.invoiceType, prefix: invoicePrefix);

      final moved = {
        for (final MapEntry(key: id, value: planned) in plans.entries)
          id: {for (final m in planned.movements) m.location: m.quantity},
      };
      final items = [
        for (final item in lines)
          if (products[item.productId] case final product?)
            item.copyWith(
              unitCostAtSale:
                  item.unitCostAtSale ??
                  origin?.costOf(item.productId) ??
                  CostAtSale.snapshotFromCostPrice(
                    safeDouble(product['costPrice']),
                  ),
              // Where it left from, to put it back there.
              location: _leftFrom(item, moved[item.productId], location),
            )
          else
            item,
      ];

      final withOrder =
          createSalesOrder &&
          byProduct.isNotEmpty &&
          !_atLimit(PlanLimitKeys.salesOrders, counts);
      final orderRef = withOrder ? _collection('salesOrders').doc() : null;

      final made = invoice.copyWith(
        id: saleId,
        invoiceNumber: number,
        items: items,
        linkedSalesOrderId: orderRef?.id,
        stockDeducted: plans.isNotEmpty || draft?['stockDeducted'] == true,
        updatedAt: now,
      );
      final keptUsed = {
        for (final MapEntry(key: id, value: planned) in plans.entries)
          if (planned.keptUsed.isNotEmpty) id: planned.keptUsed,
      };
      final fromKept = theirs?.use(
        txn,
        amount: useKept < made.outstanding ? useKept : made.outstanding,
        paymentId: 'pay-$saleId-kept',
        userId: actingUserId,
        slipId: keptSlipId,
        slipIsDone: _allGone(kept, keptUsed),
        billId: saleId,
        at: now,
      );
      final saved = fromKept == null
          ? made
          : billAfter(made, add: [fromKept], now: now);
      txn.set(billRef, {...saved.toMap(), ..._begun(draft)});
      if (orderRef != null) {
        txn.set(
          orderRef,
          _orderFor(
            saved,
            orderRef.id,
            now,
          ).copyWith(number: await nextOrder).toMap(),
        );
      }

      final freed = origin?.freed(saved, moved, keptUsed) ?? const {};
      for (final MapEntry(key: id, value: planned) in plans.entries) {
        final lines = byProduct[id]!;
        final places = freed[id];
        txn.update(_collection('products').doc(id), {
          'quantity': planned.quantity,
          'locationQuantities': planned.locationQuantities,
          if (planned.keptUsed.isNotEmpty ||
              planned.lentUsed.isNotEmpty ||
              places != null)
            ..._keptAfter(planned.kept, places),
          'updatedAt': Timestamp.fromDate(now),
        });
        for (final move in planned.movements) {
          if (move.correction > 0) {
            txn.set(
              _collection('transactions').doc(),
              StockTransactionModel(
                id: '',
                productId: id,
                productName: lines.first.productName,
                type: TransactionType.adjustment,
                quantity: move.correction,
                quantityDelta: move.correction,
                location: move.location,
                reason: 'Count corrected at sale, INV #$number',
                userId: actingUserId,
                userName: actingUserName,
                date: now,
              ).toMap(),
            );
          }
          txn.set(
            _collection('transactions').doc(),
            StockTransactionModel(
              id: '',
              productId: id,
              productName: lines.first.productName,
              type: TransactionType.stockOut,
              quantity: move.quantity,
              location: move.location,
              reason: 'INV #$number',
              userId: invoice.createdBy.isEmpty
                  ? actingUserId
                  : invoice.createdBy,
              userName: invoice.createdByName.isEmpty
                  ? actingUserName
                  : invoice.createdByName,
              date: now,
              unitCostAtSale: items
                  .firstWhere((item) => item.productId == id)
                  .unitCostAtSale,
            ).toMap(),
          );
        }
      }
      // Kept for the order, and not on this bill.
      for (final MapEntry(key: id, value: places) in freed.entries) {
        if (plans.containsKey(id) || products[id] == null) continue;
        txn.update(_collection('products').doc(id), {
          ..._keptAfter(
            countsOf(products[id]!['heldLocationQuantities']),
            places,
          ),
          'updatedAt': Timestamp.fromDate(now),
        });
      }
      origin?.write(
        txn,
        MadeBill(
          bill: saved,
          moved: moved,
          keptUsed: keptUsed,
          lentUsed: {
            for (final MapEntry(key: id, value: planned) in plans.entries)
              if (planned.lentUsed.isNotEmpty) id: planned.lentUsed,
          },
          freed: freed,
          at: now,
          userId: actingUserId,
          userName: actingUserName,
        ),
      );

      if (draft == null || withOrder) {
        txn.update(_company, {
          if (draft == null)
            'counts.${PlanLimitKeys.invoices}': FieldValue.increment(1),
          if (withOrder)
            'counts.${PlanLimitKeys.salesOrders}': FieldValue.increment(1),
        });
      }

      // Doubles as the record that this bill went through. Every member can
      // read the audit log and nobody can change it, so it works for a cashier
      // who may not open invoices, and a second attempt cannot overwrite it.
      txn.set(
        markerRef,
        AuditLogModel(
          id: markerRef.id,
          action: action,
          entityType: 'Invoice',
          entityId: saleId,
          entityName: number,
          userId: actingUserId,
          userName: actingUserName,
          changes: {
            'number': number,
            'total': saved.grandTotal,
            'items': saved.items.length,
            'soldBy': saved.createdByName,
          },
          timestamp: now,
        ).toMap(),
      );

      return _Outcome.posted(
        CounterSaleResult(
          invoice: saved,
          stock: {
            for (final MapEntry(:key, :value) in plans.entries)
              key: value.locationQuantities,
          },
          corrected: [
            for (final MapEntry(key: id, value: planned) in plans.entries)
              if (planned.movements.any((move) => move.correction > 0))
                byProduct[id]!.first.productName,
          ],
        ),
      );
    });

    final failure = outcome.failure;
    if (failure != null) throw failure;
    final posted = outcome.posted;
    if (posted != null) return posted;
    return CounterSaleResult(
      invoice: await _savedCopy(invoice, saleId, outcome.savedNumber!),
      alreadySaved: true,
    );
  }

  /// Puts [draft] down unfinished, to go on with it another time.
  ///
  /// It has no number yet, moves no goods, and nobody owes anything on it. What it
  /// is made from does not know of it, but for a schedule: its bill of the day is
  /// this one, and [origin] moves it on.
  ///
  /// One that lies there already is looked at first: another phone may have made
  /// the bill of it, or have gone on with it since it was [seen] here.
  Future<void> putDown(
    InvoiceModel draft, {
    bool isNew = true,
    DateTime? seen,
    BillOrigin? origin,
  }) async {
    final ref = _collection('invoices').doc(draft.id);
    final more = {
      'counts': {PlanLimitKeys.invoices: FieldValue.increment(1)},
    };
    if (isNew && origin == null) {
      // A batch waits on the device when there is no internet.
      final batch = _firestore.batch()
        ..set(ref, draft.toMap())
        ..set(_company, more, SetOptions(merge: true));
      return batch.commit();
    }
    await origin?.prepare();
    final problem = await _firestore.runTransaction<Exception?>((txn) async {
      final stored = isNew ? null : (await txn.get(ref)).data();
      if (stored != null && stored['status'] != InvoiceStatus.draft.name) {
        return CounterSaleException(
          'This bill is made already: ${safeString(stored['invoiceNumber'])}.',
        );
      }
      if (_changedSince(stored, seen)) return const DraftChangedException();
      final problem = await origin?.read(txn);
      if (problem != null) return problem;
      txn.set(ref, {...draft.toMap(), ..._begun(stored)});
      if (stored == null) txn.set(_company, more, SetOptions(merge: true));
      origin?.write(
        txn,
        MadeBill(
          bill: draft,
          moved: const {},
          keptUsed: const {},
          freed: const {},
          at: DateTime.now(),
          userId: draft.createdBy,
          userName: draft.createdByName,
        ),
      );
      return null;
    });
    if (problem != null) throw problem;
  }

  /// Whether nothing of [kept] is left once [used] is gone.
  static bool _allGone(
    Map<String, Map<String, int>> kept,
    Map<String, Map<String, int>> used,
  ) => kept.entries.every(
    (goods) => goods.value.entries.every(
      (place) => (used[goods.key]?[place.key] ?? 0) >= place.value,
    ),
  );

  /// Who began a bill and when, as it is stored. A browser counts in thousandths of
  /// a second and a phone finer, so the time read and written back is another one,
  /// and firestore.rules lets nobody change it.
  static Map<String, dynamic> _begun(Map<String, dynamic>? draft) => {
    for (final field in const ['createdBy', 'createdByName', 'createdAt'])
      field: ?draft?[field],
  };

  static bool _changedSince(Map<String, dynamic>? draft, DateTime? seen) =>
      draft != null &&
      seen != null &&
      !safeTimestamp(draft['updatedAt']).isAtSameMomentAs(seen);

  /// The place to write on [item]: where it left from, or most of it.
  static String? _leftFrom(
    InvoiceItem item,
    Map<String, int>? places,
    String usual,
  ) {
    if (item.moved <= 0) return null;
    final named = item.location.trim().isEmpty ? usual : item.location.trim();
    if (places == null || places.isEmpty || places.containsKey(named)) {
      return named;
    }
    return places.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// What is kept aside of a product, after some of it is [free] again.
  static Map<String, Object> _keptAfter(
    Map<String, int> kept,
    Map<String, int>? free,
  ) {
    final left = {
      for (final MapEntry(key: place, value: many) in kept.entries)
        if (many - (free?[place] ?? 0) > 0) place: many - (free?[place] ?? 0),
    };
    return {
      'heldLocationQuantities': left,
      'heldQuantity': left.values.fold<int>(0, (all, many) => all + many),
    };
  }

  /// Takes goods back against [source] and returns the credit note.
  ///
  /// The credit note, the stock, the money, the balance of the bill, its order and
  /// the return it was asked for with are one transaction. The rest of the app
  /// could not take back a paid bill: a credit note there may only cover what is
  /// still unpaid, and a return put the stock back and said nothing of the money.
  ///
  /// [source] is the copy the refund was worked out from. If the stored bill has
  /// been credited or paid since, nothing is written and the caller has to look
  /// again.
  ///
  /// With [keep] the money is not handed over by [method]: it stays with the shop
  /// for the next bill of this customer.
  ///
  /// The goods go back to [place], or where that is empty to where each left
  /// from. [broken] says of which line of the bill how many pieces cannot be sold
  /// again: they come onto the books and are written off in the same step, so that
  /// the loss is counted.
  ///
  /// [asked] is the return this finishes. What stands on it and is not on the bill
  /// comes in without any money.
  ///
  /// Broken goods of a product in [goesBack] are no loss: that supplier takes them
  /// back, and they wait on the pile for the next van.
  Future<InvoiceModel> refund({
    required InvoiceModel source,
    required RefundQuote quote,
    required String refundId,
    required String method,
    required String defaultLocation,
    required String userId,
    required String userName,
    Map<int, int> broken = const {},
    Map<String, ({String id, String name})> goesBack = const {},
    String place = '',
    bool keep = false,
    String reason = '',
    String registerSessionId = '',
    bool updateOrder = false,
    ReturnModel? asked,
  }) async {
    if (quote.isEmpty) {
      throw const CounterSaleException('Choose what is coming back.');
    }
    if (keep && source.customerId.isEmpty) {
      throw const CounterSaleException(
        'Nobody knows whose money it is. Give it back.',
      );
    }
    final outcome = await _firestore.runTransaction<_Outcome>((txn) async {
      final markerRef = _collection('auditLogs').doc('refund_$refundId');
      final marker = await txn.get(markerRef);
      if (marker.exists) {
        return _Outcome.saved(
          safeString(safeMap(marker.data()?['changes'])['number']),
        );
      }

      final sourceRef = _collection('invoices').doc(source.id);
      final stored = (await txn.get(sourceRef)).data();
      if (stored == null) {
        return const _Outcome.failed(
          CounterSaleException('This bill no longer exists.'),
        );
      }
      final live = InvoiceModel.fromMap(stored, source.id);
      if (live.isCancelled || live.isDraft || !live.isSales) {
        return const _Outcome.failed(
          CounterSaleException('This bill cannot be refunded.'),
        );
      }
      if ((live.creditedAmount - source.creditedAmount).abs() > 0.005 ||
          (live.amountPaid - source.amountPaid).abs() > 0.005) {
        return const _Outcome.failed(
          CounterSaleException(
            'Somebody else has changed this bill just now. Look again what is '
            'left of it.',
          ),
        );
      }

      final numbers = await BillNumbers.read(txn, _company);
      final theirs = keep
          ? await KeptMoney.read(txn, _company, source.customerId)
          : null;

      final askedRef = asked == null
          ? null
          : _collection('returns').doc(asked.id);
      final waiting = askedRef == null
          ? null
          : (await txn.get(askedRef)).data();
      final moved = <String, int>{};
      if (askedRef != null) {
        final now = waiting == null
            ? null
            : ReturnModel.fromMap(waiting, askedRef.id);
        // An app from before moved the goods line by line, and stopped half way.
        for (final i in now?.stockAppliedLines ?? const <int>[]) {
          final item = now!.items.elementAtOrNull(i);
          if (item == null) continue;
          moved[item.productId] = (moved[item.productId] ?? 0) + item.quantity;
        }
        if (now == null || now.status != ReturnStatus.approved) {
          return _Outcome.failed(
            CounterSaleException(
              now?.status == ReturnStatus.processed
                  ? 'This return is done already.'
                  : 'This return is not agreed on any more. Look at it again.',
            ),
          );
        }
      }

      final orderRef = updateOrder && live.linkedSalesOrderId.isNotEmpty
          ? _collection('salesOrders').doc(live.linkedSalesOrderId)
          : null;
      final order = orderRef == null ? null : (await txn.get(orderRef)).data();

      final back = [
        for (final (i, item) in quote.items.indexed)
          (
            item: item,
            broken: math.min(
              item.quantity,
              broken[quote.indexes.elementAtOrNull(i)] ?? 0,
            ),
          ),
        if (asked != null) ..._notOnBill(asked, quote.items),
      ];
      final returned = <String, List<({InvoiceItem item, int broken})>>{};
      for (final (:item, :broken) in back) {
        final id = item.productId;
        if (id.isEmpty) continue;
        final here = moved[id] ?? 0;
        final many = item.quantity > here ? item.quantity - here : 0;
        moved[id] = here - (item.quantity - many);
        if (many <= 0) continue;
        returned.putIfAbsent(id, () => []).add((
          item: item.copyWith(quantity: many),
          broken: math.min(broken, many),
        ));
      }
      final products = await _readAll(txn, returned.keys);
      for (final MapEntry(key: id, value: goods) in returned.entries) {
        // Broken goods are only written down. Without the product nobody can.
        if (goods.every((one) => one.broken == one.item.quantity)) continue;
        final data = products[id];
        final name = goods.first.item.productName;
        if (data == null) {
          return _Outcome.failed(
            CounterSaleException(
              '$name is not in your products now. Say that it does not go back on '
              'the shelf to go on.',
            ),
          );
        }
        final converted = data['unitsConvertedAt'];
        if (converted != null &&
            safeTimestamp(converted).isAfter(source.createdAt)) {
          return _Outcome.failed(
            CounterSaleException(
              '$name is counted in another unit now. Say that it does not go back '
              'on the shelf, and change its stock by hand.',
            ),
          );
        }
      }

      final piles = <String, PileInHand>{};
      for (final MapEntry(key: id, value: goods) in returned.entries) {
        final supplier = goesBack[id];
        if (supplier == null ||
            products[id] == null ||
            piles.containsKey(supplier.id) ||
            goods.every((one) => one.broken == 0)) {
          continue;
        }
        piles[supplier.id] = await PileInHand.read(
          txn,
          _company,
          supplierId: supplier.id,
          supplierName: supplier.name,
        );
      }

      final now = DateTime.now();
      final number = numbers.take(
        txn,
        InvoiceType.creditNote,
        prefix: BillNumbers.creditNotePrefix,
      );
      final movesStock = products.isNotEmpty;

      final gst = GstHelpers.splitTax(
        quote.totalTax,
        isInterState: source.isInterState,
      );
      final note = InvoiceModel(
        id: refundId,
        invoiceType: InvoiceType.creditNote,
        invoiceNumber: number,
        customerId: source.customerId,
        customerName: source.customerName,
        customerPhone: source.customerPhone,
        customerAddress: source.customerAddress,
        customerGstin: source.customerGstin,
        placeOfSupply: source.placeOfSupply,
        status: InvoiceStatus.sent,
        items: quote.items,
        taxLabel: source.taxLabel,
        subtotal: quote.subtotal,
        totalDiscount: quote.totalDiscount,
        invoiceDiscount: quote.invoiceDiscount,
        roundOff: quote.roundOff,
        totalTax: quote.totalTax,
        cgstTotal: gst.cgst,
        sgstTotal: gst.sgst,
        igstTotal: gst.igst,
        isInterState: source.isInterState,
        taxEnabled: source.taxEnabled,
        taxInclusive: source.taxInclusive,
        currencyCode: source.currencyCode,
        grandTotal: quote.total,
        amountPaid: quote.moneyBack,
        // Money out. The till's cash-up and the day book both read a credit
        // note's payments that way round, and pass by what was only kept.
        payments: [
          if (quote.moneyBack > 0)
            PaymentRecord(
              id: 'refund-$refundId',
              amount: quote.moneyBack,
              date: now,
              method: keep ? MoneyWay.advance : method,
            ),
        ],
        invoiceDate: now,
        dueDate: now,
        notes: reason,
        // The back-reference; see InvoiceModel.creditedInvoiceId.
        linkedSalesOrderId: source.id,
        registerSessionId: registerSessionId,
        // It moved goods. Whoever wants to cancel it has to know.
        stockDeducted: movesStock,
        createdBy: userId,
        createdByName: userName,
        createdAt: now,
        updatedAt: now,
      );
      txn.set(_collection('invoices').doc(refundId), note.toMap());
      if (quote.moneyBack > 0) {
        theirs?.put(
          txn,
          amount: quote.moneyBack,
          noteId: refundId,
          partyName: source.customerName,
          userId: userId,
        );
      }

      final credited = roundMoney(
        live.creditedAmount + quote.total - quote.letGoBack,
      );
      final due = roundMoney(live.grandTotal - live.amountPaid - credited);
      txn.update(sourceRef, {
        'creditedAmount': credited,
        if (quote.letGoBack > 0)
          'letGoAmount': roundMoney(live.letGoAmount - quote.letGoBack),
        'amountDue': due > 0.01 ? due : 0,
        'status': due > 0.01 ? stored['status'] : InvoiceStatus.paid.name,
        'linkedCreditNoteId': refundId,
        'updatedAt': Timestamp.fromDate(now),
      });

      void write(
        InvoiceItem item,
        int pieces,
        String where,
        TransactionType type,
        String why, {
        ({String id, String name})? to,
      }) => txn.set(
        _collection('transactions').doc(),
        StockTransactionModel(
          id: '',
          productId: item.productId,
          productName: item.productName,
          type: type,
          quantity: pieces,
          location: where,
          reason: why,
          userId: userId,
          userName: userName,
          date: now,
          vendorId: to?.id ?? '',
          vendorName: to?.name ?? '',
          unitCostAtSale: item.unitCostAtSale,
        ).toMap(),
      );
      for (final MapEntry(key: id, value: goods) in returned.entries) {
        final data = products[id];
        if (data == null) continue;
        final counts = countsOf(data['locationQuantities']);
        if (counts.isEmpty && safeInt(data['quantity']) > 0) {
          counts[defaultLocation] = safeInt(data['quantity']);
        }
        var good = 0;
        for (final (:item, :broken) in goods) {
          final where = shelfOr(
            place.isEmpty ? item.location : place,
            defaultLocation,
          );
          write(
            item,
            item.quantity,
            where,
            TransactionType.stockIn,
            'Returned, $number for INV #${source.invoiceNumber}',
          );
          final supplier = goesBack[id];
          if (broken > 0 && supplier != null) {
            write(
              item,
              broken,
              where,
              TransactionType.stockOut,
              'Back to the supplier, came back broken, $number',
              to: supplier,
            );
            piles[supplier.id]!.add([
              ReturnItem(
                productId: id,
                productName: item.productName,
                quantity: broken,
                condition: BackWhy.broken.stored,
                lineId: 'c:$refundId:$id',
                price: item.unitCostAtSale,
                unit: safeString(data['baseUnit']),
                since: now,
                byName: userName,
              ),
            ]);
          } else if (broken > 0) {
            write(
              item,
              broken,
              where,
              TransactionType.damage,
              'Came back broken, $number',
            );
          }
          final whole = item.quantity - broken;
          if (whole > 0) counts[where] = (counts[where] ?? 0) + whole;
          good += whole;
        }
        if (good == 0) continue;
        txn.update(_collection('products').doc(id), {
          'quantity': counts.values.fold<int>(0, (a, b) => a + b),
          'locationQuantities': counts,
          'updatedAt': Timestamp.fromDate(now),
        });
      }

      for (final pile in piles.values) {
        pile.write(txn, userId: userId, userName: userName, at: now);
      }

      if (orderRef != null && order != null) {
        final synced = applyCustomerReturnToSalesOrder(
          SalesOrderModel.fromMap(order, orderRef.id),
          [
            for (final item in quote.items)
              if (item.productId.isNotEmpty)
                ReturnItem(
                  productId: item.productId,
                  productName: item.productName,
                  quantity: item.quantity,
                ),
          ],
          now,
        );
        txn.update(orderRef, synced.toMap());
      }
      if (askedRef != null) {
        txn.update(askedRef, {
          'status': 'processed',
          'refundAmount': quote.total,
          'stockAppliedLines': [
            for (var i = 0; i < asked!.items.length; i++) i,
          ],
          'updatedAt': Timestamp.fromDate(now),
        });
      }

      txn.update(_company, {
        'counts.${PlanLimitKeys.invoices}': FieldValue.increment(1),
      });
      txn.set(
        markerRef,
        AuditLogModel(
          id: markerRef.id,
          action: 'counter_refund',
          entityType: 'Invoice',
          entityId: source.id,
          entityName: source.invoiceNumber,
          userId: userId,
          userName: userName,
          changes: {
            'number': number,
            'total': quote.total,
            'moneyBack': quote.moneyBack,
            'method': keep ? 'kept' : method,
            'restocked': back.any((one) => one.broken < one.item.quantity),
            'reason': reason,
          },
          timestamp: now,
        ).toMap(),
      );
      return _Outcome.posted(CounterSaleResult(invoice: note));
    });

    final failure = outcome.failure;
    if (failure != null) throw failure;
    final posted = outcome.posted;
    if (posted != null) return posted.invoice;
    final note = await _collection('invoices').doc(refundId).get();
    return InvoiceModel.fromMap(note.data() ?? const {}, refundId);
  }

  /// What of return [asked] is not among [onBill]: it was given along, or bought
  /// another time. Lines whose goods an earlier try has moved are left out.
  static List<({InvoiceItem item, int broken})> _notOnBill(
    ReturnModel asked,
    List<InvoiceItem> onBill,
  ) {
    final covered = <String, int>{};
    for (final item in onBill) {
      covered[item.productId] = (covered[item.productId] ?? 0) + item.quantity;
    }
    final rest = <({InvoiceItem item, int broken})>[];
    for (final item in asked.items) {
      final some = covered[item.productId] ?? 0;
      final left = item.quantity - some;
      covered[item.productId] = left < 0 ? -left : 0;
      if (left <= 0) continue;
      rest.add((
        item: InvoiceItem(
          productId: item.productId,
          productName: item.productName,
          quantity: left,
        ),
        broken: item.isUnsellable ? left : 0,
      ));
    }
    return rest;
  }

  /// The stored bill behind an earlier attempt, or this one under its number
  /// for someone who may not read invoices.
  Future<InvoiceModel> _savedCopy(
    InvoiceModel fallback,
    String saleId,
    String number,
  ) async {
    try {
      final stored = await _collection('invoices').doc(saleId).get();
      final data = stored.data();
      if (data != null) return InvoiceModel.fromMap(data, saleId);
    } catch (_) {
      // Falls through: the sale is safe either way.
    }
    return fallback.copyWith(id: saleId, invoiceNumber: number);
  }

  /// Reads products side by side. One at a time, a twenty-line bill waited
  /// for twenty round trips.
  Future<Map<String, Map<String, dynamic>>> _readAll(
    Transaction txn,
    Iterable<String> ids, {
    Iterable<String> from = const [],
  }) async {
    final found = <String, Map<String, dynamic>>{};
    final pending = ids.toList();
    const together = 20;
    for (var i = 0; i < pending.length; i += together) {
      final chunk = pending.skip(i).take(together);
      final snapshots = await Future.wait([
        for (final id in chunk) txn.get(_collection('products').doc(id)),
      ]);
      for (final snapshot in snapshots) {
        final data = snapshot.data();
        if (data != null) found[snapshot.id] = data;
      }
    }
    await PlaceNames.learn(txn, _company, found.values, from: from);
    return found;
  }

  bool _atLimit(String key, Map<String, dynamic> counts) {
    final stored = counts[key];
    if (stored is! num) return false;
    return PlanLimits.check(plan, key, stored.toInt()).isBlocked;
  }

  static SalesOrderModel _orderFor(
    InvoiceModel invoice,
    String orderId,
    DateTime now,
  ) => SalesOrderModel(
    id: orderId,
    customerId: invoice.customerId,
    customerName: invoice.customerName,
    status: SOStatus.dispatched,
    items: [
      for (final item in invoice.items)
        if (item.productId.isNotEmpty)
          SOItem(
            productId: item.productId,
            productName: item.productName,
            quantity: item.quantity,
            dispatchedQuantity: item.quantity,
            billedQuantity: item.quantity,
            unitPrice: item.unitPrice,
            unitCostAtSale: item.unitCostAtSale,
          ),
    ],
    totalAmount: invoice.grandTotal,
    notes: 'Made from invoice ${invoice.invoiceNumber}',
    invoiceId: invoice.id,
    originInvoiceId: invoice.id,
    createdBy: invoice.createdBy,
    createdByName: invoice.createdByName,
    createdAt: now,
    updatedAt: now,
  );
}

class _Outcome {
  const _Outcome.posted(CounterSaleResult this.posted)
    : savedNumber = null,
      failure = null;
  const _Outcome.saved(String this.savedNumber) : posted = null, failure = null;
  const _Outcome.failed(Exception this.failure)
    : posted = null,
      savedNumber = null;

  final CounterSaleResult? posted;
  final String? savedNumber;
  final Exception? failure;
}
