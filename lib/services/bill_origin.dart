import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/invoice_model.dart';
import '../models/product_model.dart' show kUnassignedHoldLocation;
import '../models/quotation_model.dart';
import '../models/recurring_invoice_model.dart';
import '../models/sales_order_model.dart';
import '../models/stock_hold_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/order_billing.dart';
import '../utils/parse_helpers.dart';
import 'bill_goods_service.dart' show BillGoodsException;

/// Somebody else made this bill already, or it is not its day yet. Nothing is
/// wrong, there is only nothing to do.
class BillNotDueException extends BillGoodsException {
  const BillNotDueException() : super('This bill is made already.');
}

/// The name slip is empty by now: somebody handed the goods over, or put them
/// back. A bill of it would be the second one for the same goods.
class SlipIsEmptyException extends BillGoodsException {
  const SlipIsEmptyException()
    : super(
        'Nothing is tied up on this slip any more. Somebody made its bill or put '
        'the goods back.',
      );
}

/// What a bill is made from, and what has to change there in the same step: the
/// goods of an order are sent now, a quotation is used, a schedule waits for its
/// next day.
///
/// `CounterSaleService.post` calls [read] with its other reads and [write] with
/// its other writes, so that all of it happens or nothing. One is made for each
/// bill: it keeps what it has read.
abstract class BillOrigin {
  BillOrigin({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> col(String name) =>
      _db.collection('companies').doc(companyId).collection(name);

  /// Looks up what cannot be looked up inside a transaction. A query cannot.
  Future<void> prepare() async {}

  /// Reads everything again. Gives why there can be no bill, or null.
  Future<Exception?> read(Transaction txn);

  /// How many pieces of each product had left before there was a bill. Null when
  /// none can have.
  Map<String, int>? get sentBefore => null;

  /// What is kept aside for this bill: by product, and by the place it is kept
  /// at.
  Map<String, Map<String, int>> get kept => const {};

  /// What is kept for others and may go with this bill all the same, by product
  /// and place. Only for what is missing without it.
  Map<String, Map<String, int>> get lent => const {};

  /// What the goods cost when they were promised, for a line that does not say.
  double? costOf(String productId) => null;

  /// What of [kept] nobody waits for any more, once [moved] left and [bill] is
  /// made. Everybody can be sold it again.
  Map<String, Map<String, int>> freed(
    InvoiceModel bill,
    Map<String, Map<String, int>> moved,
    Map<String, Map<String, int>> keptUsed,
  ) => const {};

  void write(Transaction txn, MadeBill made);
}

/// A bill that is certain, for its [BillOrigin] to write what follows from it.
class MadeBill {
  const MadeBill({
    required this.bill,
    required this.moved,
    required this.keptUsed,
    this.lentUsed = const {},
    required this.freed,
    required this.at,
    required this.userId,
    required this.userName,
  });

  final InvoiceModel bill;

  /// What left the stock with it, by product and place.
  final Map<String, Map<String, int>> moved;

  /// How much of what was kept aside for it left, and how much is free again.
  final Map<String, Map<String, int>> keptUsed;
  final Map<String, Map<String, int>> freed;

  /// How much of what was kept for others went.
  final Map<String, Map<String, int>> lentUsed;
  final DateTime at;
  final String userId;
  final String userName;
}

/// Goods that were kept aside for this one bill: on a name slip, or for an order.
///
/// They leave from where they lie. What the bill does not take stays kept.
class KeptGoodsOrigin extends BillOrigin {
  KeptGoodsOrigin({
    required super.companyId,
    super.firestore,
    required this.sourceType,
    required this.sourceId,
  });

  /// As it is stored with the goods: `sales_order`, `slip`.
  final String sourceType;
  final String sourceId;

  List<String> _ids = const [];
  List<StockHoldModel> _lines = const [];

  @override
  Future<void> prepare() async {
    if (sourceId.isEmpty) return;
    final found = await col('stockHolds')
        .where('sourceType', isEqualTo: sourceType)
        .where('sourceId', isEqualTo: sourceId)
        .where('status', whereIn: ['active', 'partially_consumed'])
        .get();
    _ids = [for (final doc in found.docs) doc.id];
  }

  @override
  Future<Exception?> read(Transaction txn) async {
    final docs = await Future.wait([
      for (final id in _ids) txn.get(col('stockHolds').doc(id)),
    ]);
    _lines =
        [
          for (final doc in docs)
            if (doc.data() case final data?)
              if (StockHoldModel.fromMap(data, doc.id) case final line
                  when line.remainingQuantity > 0 &&
                      (line.status == StockHoldStatus.active ||
                          line.status == StockHoldStatus.partiallyConsumed))
                line,
        ]..sort((a, b) {
          final day = a.createdAt.compareTo(b.createdAt);
          return day != 0 ? day : a.id.compareTo(b.id);
        });
    return _lines.isEmpty && sourceType == 'slip'
        ? const SlipIsEmptyException()
        : null;
  }

  static String _bucket(StockHoldModel line) =>
      line.hasLocation ? line.location : kUnassignedHoldLocation;

  @override
  Map<String, Map<String, int>> get kept =>
      _byPlace(_lines, (line) => line.remainingQuantity);

  static Map<String, Map<String, int>> _byPlace(
    List<StockHoldModel> lines,
    int Function(StockHoldModel line) many,
  ) {
    final all = <String, Map<String, int>>{};
    for (final line in lines) {
      final places = all[line.productId] ??= {};
      final bucket = _bucket(line);
      places[bucket] = (places[bucket] ?? 0) + many(line);
    }
    return all;
  }

  @override
  void write(Transaction txn, MadeBill made) {
    final used = _copy(made.keptUsed);
    final free = _copy(made.freed);
    for (final line in _lines) {
      int take(Map<String, Map<String, int>> from, int most) {
        final places = from[line.productId];
        final many = math.min(most, places?[_bucket(line)] ?? 0);
        if (many > 0) places![_bucket(line)] = places[_bucket(line)]! - many;
        return many;
      }

      final gone = take(used, line.remainingQuantity);
      final back = take(free, line.remainingQuantity - gone);
      if (gone + back == 0) continue;
      final next = line.copyWith(
        consumedQuantity: line.consumedQuantity + gone,
        releasedQuantity: line.releasedQuantity + back,
      );
      txn.update(col('stockHolds').doc(line.id), {
        'consumedQuantity': next.consumedQuantity,
        'releasedQuantity': next.releasedQuantity,
        'status': next.remainingQuantity > 0
            ? (next.consumedQuantity > 0 ? 'partially_consumed' : 'active')
            : next.consumedQuantity > 0
            ? 'consumed'
            : 'released',
        'updatedAt': Timestamp.fromDate(made.at),
        if (gone > 0) ...{
          'lastConsumedBy': made.userId,
          'lastConsumedByName': made.userName,
          'lastConsumedSourceType': 'invoice',
          'lastConsumedSourceId': made.bill.id,
        },
      });
      if (back > 0) {
        txn.set(
          col('transactions').doc(),
          StockTransactionModel(
            id: '',
            productId: line.productId,
            productName: line.productName,
            type: TransactionType.holdRelease,
            quantity: back,
            location: line.location,
            reason:
                'Bill ${made.bill.invoiceNumber} is made, nobody waits for it',
            userId: made.userId,
            userName: made.userName,
            date: made.at,
          ).toMap(),
        );
      }
    }
  }

  static Map<String, Map<String, int>> _copy(
    Map<String, Map<String, int>> all,
  ) => {
    for (final MapEntry(:key, :value) in all.entries) key: {...value},
  };
}

/// A bill of the counter with goods that are kept aside: those of the slip whose
/// person stands there, and pieces of others that somebody with the right to
/// decide sold all the same.
///
/// Their slips have less on them then, and it is written down who did it. Nothing
/// of that happens before the bill is saved: whoever changes their mind at the
/// counter has taken nothing from anybody.
class CounterOrigin extends KeptGoodsOrigin {
  CounterOrigin({
    required super.companyId,
    super.firestore,
    String slipId = '',
    this.sold = const {},
  }) : super(sourceType: 'slip', sourceId: slipId);

  /// How many of others go, by the line of their slip.
  final Map<String, int> sold;
  List<StockHoldModel> _others = const [];

  @override
  Future<Exception?> read(Transaction txn) async {
    if (sourceId.isNotEmpty) {
      final problem = await super.read(txn);
      if (problem != null) return problem;
    }
    final docs = await Future.wait([
      for (final id in sold.keys) txn.get(col('stockHolds').doc(id)),
    ]);
    // What was put back in the meantime is free, and leaves like the rest.
    _others = [
      for (final doc in docs)
        if (doc.data() case final data?)
          if (StockHoldModel.fromMap(data, doc.id) case final line
              when line.isOpen)
            line,
    ];
    return null;
  }

  @override
  Map<String, Map<String, int>> get lent => KeptGoodsOrigin._byPlace(
    _others,
    (line) => math.min(line.remainingQuantity, sold[line.id] ?? 0),
  );

  @override
  void write(Transaction txn, MadeBill made) {
    super.write(txn, made);
    final used = KeptGoodsOrigin._copy(made.lentUsed);
    for (final line in _others) {
      final places = used[line.productId];
      final bucket = KeptGoodsOrigin._bucket(line);
      final many = math.min(sold[line.id] ?? 0, places?[bucket] ?? 0);
      if (many <= 0) continue;
      places![bucket] = places[bucket]! - many;
      final left = line.remainingQuantity - many;
      txn.update(col('stockHolds').doc(line.id), {
        'releasedQuantity': line.releasedQuantity + many,
        'status': left > 0
            ? (line.consumedQuantity > 0 ? 'partially_consumed' : 'active')
            : line.consumedQuantity > 0
            ? 'consumed'
            : 'released',
        'updatedAt': Timestamp.fromDate(made.at),
        'soldQuantity': line.soldQuantity + many,
        'soldByName': made.userName,
        'soldAt': Timestamp.fromDate(made.at),
      });
      final whose = line.customerName.trim().isEmpty
          ? 'somebody'
          : line.customerName.trim();
      txn.set(
        col('transactions').doc(),
        StockTransactionModel(
          id: '',
          productId: line.productId,
          productName: line.productName,
          type: TransactionType.holdRelease,
          quantity: many,
          location: line.location,
          reason: 'Was kept for $whose, sold to somebody else',
          userId: made.userId,
          userName: made.userName,
          date: made.at,
        ).toMap(),
      );
      final log = col('auditLogs').doc();
      txn.set(
        log,
        AuditLogModel(
          id: log.id,
          action: 'slip_sold_to_other',
          entityType: 'StockHold',
          entityId: line.sourceId.isEmpty ? line.id : line.sourceId,
          entityName: whose,
          userId: made.userId,
          userName: made.userName,
          changes: {
            'units': many,
            'product': line.productName,
            'bill': made.bill.invoiceNumber,
          },
          timestamp: made.at,
        ).toMap(),
      );
    }
  }
}

/// A bill for a sales order.
///
/// What had left with the order stands on the bill and does not leave again. The
/// rest leaves now, first what is kept aside for this order. Then the order knows
/// what was sent and what was billed.
class SalesOrderOrigin extends KeptGoodsOrigin {
  SalesOrderOrigin({
    required super.companyId,
    super.firestore,
    required String orderId,
    this.billId = '',
  }) : super(sourceType: 'sales_order', sourceId: orderId);

  /// The bill that is being made. An app from before wrote it on the order when
  /// it was only a draft.
  final String billId;
  SalesOrderModel? _order;

  @override
  Future<Exception?> read(Transaction txn) async {
    final data = (await txn.get(col('salesOrders').doc(sourceId))).data();
    if (data == null) {
      return const BillGoodsException(
        'This order is not here any more. Someone may have deleted it.',
      );
    }
    final stored = SalesOrderModel.fromMap(data, sourceId);
    final order = _order = stored.invoiceId == billId
        ? stored.copyWith(invoiceId: '')
        : stored;
    if (order.status == SOStatus.cancelled) {
      return const BillGoodsException(
        'This order was called off. Make the bill without it.',
      );
    }
    if (!hasGoodsToBill(order)) {
      return const BillGoodsException(
        'Everything on this order stands on a bill already.',
      );
    }
    return super.read(txn);
  }

  @override
  Map<String, int> get sentBefore => sentWithoutBill(_order!);

  @override
  double? costOf(String productId) => _order!.items
      .where((line) => line.productId == productId)
      .firstOrNull
      ?.unitCostAtSale;

  SalesOrderModel _after(
    InvoiceModel bill,
    Map<String, Map<String, int>> moved,
    DateTime at,
  ) => orderWithBill(_order!, bill: bill, moved: moved, at: at);

  /// When all of the order is sent, nothing has to be kept for it.
  @override
  Map<String, Map<String, int>> freed(
    InvoiceModel bill,
    Map<String, Map<String, int>> moved,
    Map<String, Map<String, int>> keptUsed,
  ) {
    if (!_after(bill, moved, bill.updatedAt).isFullyDispatched) return const {};
    final rest = <String, Map<String, int>>{};
    for (final MapEntry(key: id, value: places) in kept.entries) {
      for (final MapEntry(key: bucket, value: many) in places.entries) {
        final left = many - (keptUsed[id]?[bucket] ?? 0);
        if (left > 0) (rest[id] ??= {})[bucket] = left;
      }
    }
    return rest;
  }

  @override
  void write(Transaction txn, MadeBill made) {
    super.write(txn, made);
    final next = _after(made.bill, made.moved, made.at).toMap();
    // Only what follows from the bill. Somebody may be writing a note on it.
    txn.update(col('salesOrders').doc(sourceId), {
      for (final field in const ['items', 'status', 'invoiceId', 'updatedAt'])
        field: next[field],
    });
  }
}

/// A bill for a quotation. It stands on it which one, so that nobody makes a
/// second.
class QuotationOrigin extends BillOrigin {
  QuotationOrigin({
    required super.companyId,
    super.firestore,
    required this.quotationId,
  });

  final String quotationId;

  @override
  Future<Exception?> read(Transaction txn) async {
    final data = (await txn.get(col('quotations').doc(quotationId))).data();
    if (data == null) {
      return const BillGoodsException(
        'This quotation is not here any more. Someone may have deleted it.',
      );
    }
    final quotation = QuotationModel.fromMap(data, quotationId);
    if (quotation.convertedSalesOrderId.isNotEmpty) {
      return const BillGoodsException(
        'This quotation is an order already. Make the bill from the order.',
      );
    }
    final other = quotation.convertedInvoiceId;
    if (other.isEmpty) return null;
    final bill = (await txn.get(col('invoices').doc(other))).data();
    return bill == null || bill['status'] == InvoiceStatus.cancelled.name
        ? null
        : BillGoodsException(
            'There is a bill for this quotation already: '
            '${safeString(bill['invoiceNumber'])}.',
          );
  }

  @override
  void write(Transaction txn, MadeBill made) =>
      txn.update(col('quotations').doc(quotationId), {
        'status': QuotationModel.statusToString(QuotationStatus.converted),
        'convertedInvoiceId': made.bill.id,
        'updatedAt': Timestamp.fromDate(made.at),
      });
}

/// The next bill of a schedule. The schedule moves on in the same step, so two
/// people who press at once make one bill.
class ScheduleOrigin extends BillOrigin {
  ScheduleOrigin({
    required super.companyId,
    super.firestore,
    required this.schedule,
  });

  /// As it was when the bill was put together.
  final RecurringInvoiceModel schedule;
  RecurringInvoiceModel? _now;

  @override
  Future<Exception?> read(Transaction txn) async {
    final data = (await txn.get(
      col('recurringInvoices').doc(schedule.id),
    )).data();
    if (data == null) {
      return const BillGoodsException('This schedule is not here any more.');
    }
    final now = _now = RecurringInvoiceModel.fromMap(data, schedule.id);
    // Somebody else was quicker.
    return now.isDue() && now.nextRunAt == schedule.nextRunAt
        ? null
        : const BillNotDueException();
  }

  @override
  void write(Transaction txn, MadeBill made) => txn.update(
    col('recurringInvoices').doc(schedule.id),
    {...scheduleAfter(_now!, billId: made.bill.id, at: made.at)},
  );
}

/// What changes on [schedule] when a bill was made from it.
Map<String, Object?> scheduleAfter(
  RecurringInvoiceModel schedule, {
  required String billId,
  required DateTime at,
}) {
  final next = schedule.advanceFrom(schedule.nextRunAt);
  final made = [...schedule.generatedInvoiceIds, billId];
  final count = schedule.generatedCount + 1;
  final over =
      (schedule.maxOccurrences > 0 && count >= schedule.maxOccurrences) ||
      (schedule.endDate != null && next.isAfter(schedule.endDate!));
  return {
    'nextRunAt': Timestamp.fromDate(next),
    'lastRunAt': Timestamp.fromDate(at),
    'generatedCount': count,
    'generatedInvoiceIds': made
        .skip(math.max(0, made.length - RecurringInvoiceModel.historyLimit))
        .toList(),
    'updatedAt': Timestamp.fromDate(at),
    if (over)
      'status': RecurringInvoiceModel.statusToString(
        RecurringInvoiceStatus.ended,
      ),
  };
}
