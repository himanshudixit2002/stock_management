import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/plan_limits.dart';
import '../models/audit_log_model.dart';
import '../models/billing_settings_model.dart';
import '../models/company_plan_model.dart';
import '../models/invoice_model.dart';
import '../models/return_model.dart';
import '../models/sales_order_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/error_helpers.dart';
import '../utils/gst_helpers.dart';
import '../utils/order_return_sync.dart';
import '../utils/parse_helpers.dart';
import '../utils/sale_refund.dart';
import '../utils/unit_conversion.dart' show sameLabel;
import 'cost_at_sale.dart';
import 'counter_stock_planner.dart';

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
        s.available <= 0
            ? '${s.productName} is out of stock at ${s.location}.'
            : '${s.productName}: only ${s.available} left at ${s.location}, '
                  'bill has ${s.needed}.',
      if (shortages.length > 3) 'And ${shortages.length - 3} more.',
    ];
    return lines.join('\n');
  }
}

/// A saved sale.
class CounterSaleResult {
  const CounterSaleResult({
    required this.invoice,
    this.alreadySaved = false,
    this.stock = const {},
  });

  /// As stored: its id, its number, and the costs frozen onto its lines.
  final InvoiceModel invoice;

  /// This bill had already gone through, so nothing was written this time. The
  /// reply to the first attempt was lost, or the button was pressed twice.
  final bool alreadySaved;

  /// Stock by location of every product sold, as it stands after the sale.
  final Map<String, Map<String, int>> stock;
}

/// Posts a counter sale as one Firestore transaction.
///
/// The invoice number, the invoice, every stock line, the ledger, the usage
/// count and the linked sales order are written together or not at all. They
/// used to be separate writes, some thirty requests for a three-item bill, and
/// a failure between two of them left a draft invoice, a used-up number, and
/// stock that had to be put back by hand if the undo failed as well.
///
/// Every sale carries an id made on the device before payment. Posting it a
/// second time finds the first and returns that, which is what makes a retry
/// or an offline replay safe.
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

  /// Saves [invoice] as [saleId], giving it the next number.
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
  }) async {
    if (companyId.isEmpty) {
      throw const CounterSaleException(
        'Your workspace is still loading. Try again in a moment.',
      );
    }
    if (invoice.items.isEmpty) {
      throw const CounterSaleException('Add at least one item to the bill.');
    }
    final location = defaultLocation.trim().isEmpty
        ? 'Main'
        : defaultLocation.trim();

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

      final sequenceRef = _collection('billingSequences').doc('default');
      final sequence = await txn.get(sequenceRef);
      final needsCompany =
          !sequence.exists ||
          plan.limitFor(PlanLimitKeys.invoices) != null ||
          plan.limitFor(PlanLimitKeys.salesOrders) != null;
      final company = needsCompany
          ? (await txn.get(_company)).data() ?? const <String, dynamic>{}
          : const <String, dynamic>{};

      final counts = safeMap(company['counts']);
      if (_atLimit(PlanLimitKeys.invoices, counts)) {
        return _Outcome.failed(
          PlanLimitException(
            key: PlanLimitKeys.invoices,
            limit: plan.limitFor(PlanLimitKeys.invoices)!,
            planLabel: plan.label,
          ),
        );
      }

      // --- Read every product on the bill ---------------------------------
      final byProduct = <String, List<InvoiceItem>>{};
      for (final item in invoice.items) {
        if (item.productId.isEmpty || item.quantity <= 0) continue;
        byProduct.putIfAbsent(item.productId, () => []).add(item);
      }
      final products = await _readAll(txn, byProduct.keys);

      final plans = <String, ProductStockPlan>{};
      final shortages = <StockShortage>[];
      for (final MapEntry(key: id, value: lines) in byProduct.entries) {
        final data = products[id];
        final name = lines.first.productName;
        if (data == null) {
          if (goodsAlreadyGone) continue;
          return _Outcome.failed(
            CounterSaleException(
              '$name is no longer in your products. Remove it from the bill '
              'to continue.',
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
              StockDemand(location: line.location, quantity: line.quantity),
          ],
          defaultLocation: location,
          allowShort: allowShortStock || goodsAlreadyGone,
        );
        shortages.addAll(planned.shortages);
        plans[id] = planned;
      }
      if (shortages.isNotEmpty) {
        return _Outcome.failed(StockShortException(shortages));
      }

      // --- Write ------------------------------------------------------------
      final now = DateTime.now();
      final number = _takeNumber(
        txn,
        sequenceRef: sequenceRef,
        sequence: sequence.data(),
        company: company,
        prefix: invoicePrefix,
      );

      final items = [
        for (final item in invoice.items)
          item.unitCostAtSale != null || products[item.productId] == null
              ? item
              : item.copyWith(
                  unitCostAtSale: CostAtSale.snapshotFromCostPrice(
                    safeDouble(products[item.productId]!['costPrice']),
                  ),
                ),
      ];

      final withOrder =
          createSalesOrder &&
          byProduct.isNotEmpty &&
          !_atLimit(PlanLimitKeys.salesOrders, counts);
      final orderRef = withOrder ? _collection('salesOrders').doc() : null;

      final saved = invoice.copyWith(
        id: saleId,
        invoiceNumber: number,
        items: items,
        linkedSalesOrderId: orderRef?.id ?? '',
        stockDeducted: plans.isNotEmpty,
        updatedAt: now,
      );
      txn.set(_collection('invoices').doc(saleId), saved.toMap());
      if (orderRef != null) {
        txn.set(orderRef, _orderFor(saved, orderRef.id, now).toMap());
      }

      for (final MapEntry(key: id, value: planned) in plans.entries) {
        final lines = byProduct[id]!;
        txn.update(_collection('products').doc(id), {
          'quantity': planned.quantity,
          'locationQuantities': planned.locationQuantities,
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

      txn.update(_company, {
        'counts.${PlanLimitKeys.invoices}': FieldValue.increment(1),
        if (withOrder)
          'counts.${PlanLimitKeys.salesOrders}': FieldValue.increment(1),
      });

      // Doubles as the record that this bill went through. Every member can
      // read the audit log and nobody can change it, so it works for a cashier
      // who may not open invoices, and a second attempt cannot overwrite it.
      txn.set(
        markerRef,
        AuditLogModel(
          id: markerRef.id,
          action: 'counter_sale',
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

  /// Takes goods back against [source] and returns the credit note.
  ///
  /// The credit note, the stock, the money handed back and the source bill's
  /// balance are one transaction. The rest of the app cannot refund a paid
  /// bill: a credit note there may only cover what is still unpaid, and a
  /// return put the stock back without recording any money.
  ///
  /// [source] is the copy the refund was worked out from. If the stored bill
  /// has been credited since, nothing is written and the caller has to look
  /// again.
  Future<InvoiceModel> refund({
    required InvoiceModel source,
    required RefundQuote quote,
    required String refundId,
    required String method,
    required bool restock,
    required String defaultLocation,
    required String userId,
    required String userName,
    String reason = '',
    String registerSessionId = '',
    bool updateOrder = false,
  }) async {
    if (quote.isEmpty) {
      throw const CounterSaleException('Choose what is coming back.');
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
            'This bill has changed since you opened it. Close it and open it '
            'again to see what is left to refund.',
          ),
        );
      }

      final sequenceRef = _collection('billingSequences').doc('default');
      final sequence = (await txn.get(sequenceRef)).data();

      final orderRef = updateOrder && live.linkedSalesOrderId.isNotEmpty
          ? _collection('salesOrders').doc(live.linkedSalesOrderId)
          : null;
      final order = orderRef == null ? null : (await txn.get(orderRef)).data();

      final returned = <String, List<InvoiceItem>>{};
      if (restock) {
        for (final item in quote.items) {
          if (item.productId.isEmpty) continue;
          returned.putIfAbsent(item.productId, () => []).add(item);
        }
      }
      final products = await _readAll(txn, returned.keys);
      for (final MapEntry(key: id, value: items) in returned.entries) {
        final data = products[id];
        final name = items.first.productName;
        if (data == null) {
          return _Outcome.failed(
            CounterSaleException(
              '$name is no longer in your products. Turn off "Put back in '
              'stock" to refund it.',
            ),
          );
        }
        final converted = data['unitsConvertedAt'];
        if (converted != null &&
            safeTimestamp(converted).isAfter(source.createdAt)) {
          return _Outcome.failed(
            CounterSaleException(
              '$name is counted in a different unit now. Turn off "Put back in '
              'stock" and adjust its stock by hand.',
            ),
          );
        }
      }

      final now = DateTime.now();
      final next = safeInt(sequence?['nextCreditNoteNumber'], 1);
      final number = BillingSettings.documentNumber('CN', next);
      _saveCounters(txn, sequenceRef, exists: sequence != null, {
        'nextCreditNoteNumber': next + 1,
      });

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
        // note's payments that way round.
        payments: [
          if (quote.moneyBack > 0)
            PaymentRecord(
              id: 'refund-$refundId',
              amount: quote.moneyBack,
              date: now,
              method: method,
            ),
        ],
        invoiceDate: now,
        dueDate: now,
        notes: reason,
        // The back-reference; see InvoiceModel.creditedInvoiceId.
        linkedSalesOrderId: source.id,
        registerSessionId: registerSessionId,
        stockDeducted: false,
        createdBy: userId,
        createdByName: userName,
        createdAt: now,
        updatedAt: now,
      );
      txn.set(_collection('invoices').doc(refundId), note.toMap());

      final credited = live.creditedAmount + quote.total;
      final due = live.grandTotal - live.amountPaid - credited;
      txn.update(sourceRef, {
        'creditedAmount': credited,
        'amountDue': due > 0.01 ? due : 0,
        'status': due > 0.01 ? stored['status'] : InvoiceStatus.paid.name,
        'linkedCreditNoteId': refundId,
        'updatedAt': Timestamp.fromDate(now),
      });

      for (final MapEntry(key: id, value: items) in returned.entries) {
        final data = products[id]!;
        final counts = <String, int>{
          for (final entry in safeMap(data['locationQuantities']).entries)
            if (safeInt(entry.value) > 0) entry.key: safeInt(entry.value),
        };
        if (counts.isEmpty && safeInt(data['quantity']) > 0) {
          counts[defaultLocation] = safeInt(data['quantity']);
        }
        for (final item in items) {
          final place = item.location.isEmpty ? defaultLocation : item.location;
          counts[place] = (counts[place] ?? 0) + item.quantity;
          txn.set(
            _collection('transactions').doc(),
            StockTransactionModel(
              id: '',
              productId: id,
              productName: item.productName,
              type: TransactionType.stockIn,
              quantity: item.quantity,
              location: place,
              reason: 'Returned, $number for INV #${source.invoiceNumber}',
              userId: userId,
              userName: userName,
              date: now,
              unitCostAtSale: item.unitCostAtSale,
            ).toMap(),
          );
        }
        txn.update(_collection('products').doc(id), {
          'quantity': counts.values.fold<int>(0, (a, b) => a + b),
          'locationQuantities': counts,
          'updatedAt': Timestamp.fromDate(now),
        });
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
            'method': method,
            'restocked': restock,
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
    Iterable<String> ids,
  ) async {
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
    return found;
  }

  bool _atLimit(String key, Map<String, dynamic> counts) {
    final stored = counts[key];
    if (stored is! num) return false;
    return PlanLimits.check(plan, key, stored.toInt()).isBlocked;
  }

  String _takeNumber(
    Transaction txn, {
    required DocumentReference<Map<String, dynamic>> sequenceRef,
    required Map<String, dynamic>? sequence,
    required Map<String, dynamic> company,
    required String prefix,
  }) {
    // Workspaces from before the sequence document start from the counter in
    // their billing settings.
    final source = sequence ?? safeMap(safeMap(company['settings'])['billing']);
    final next = safeInt(source['nextInvoiceNumber'], 1);
    _saveCounters(txn, sequenceRef, exists: sequence != null, {
      'nextInvoiceNumber': next + 1,
      'nextPurchaseNumber': safeInt(source['nextPurchaseNumber'], 1),
    });
    return BillingSettings.documentNumber(prefix, next);
  }

  /// Moves counters on without disturbing the other series in the document.
  static void _saveCounters(
    Transaction txn,
    DocumentReference<Map<String, dynamic>> ref,
    Map<String, int> counters, {
    required bool exists,
  }) {
    final data = {...counters, 'updatedAt': FieldValue.serverTimestamp()};
    if (exists) {
      txn.update(ref, data);
    } else {
      txn.set(ref, data);
    }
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
            unitPrice: item.unitPrice,
            unitCostAtSale: item.unitCostAtSale,
          ),
    ],
    totalAmount: invoice.grandTotal,
    notes: 'Auto-generated from invoice ${invoice.invoiceNumber}',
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
