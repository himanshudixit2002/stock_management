import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/purchase_order_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/bill_places.dart' show GoodsAtPlace;
import '../utils/error_helpers.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/purchase_order_bill_sync.dart';
import '../utils/take_out.dart';
import 'unit_conversion_service.dart' show UnitConversionException;

/// Why an order could not be changed, in words for the person who tried.
/// Nothing was written.
class SupplierOrderException implements UserFacingException {
  const SupplierOrderException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// What a shop has asked a supplier for, and what became of it.
///
/// Every change reads the order again inside its transaction. The page may show
/// what was true before somebody took goods in on another phone.
class SupplierOrderService {
  SupplierOrderService({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _db.collection('companies').doc(companyId).collection(name);

  /// The rest of order [id] is not coming. Nothing in the stock moves: what
  /// came stays, and what did not is no longer waited for.
  Future<void> closeRest(String id) => _run((txn) async {
    final ref = _col('purchaseOrders').doc(id);
    final order = _orderOf(await txn.get(ref));
    if (order == null) return _gone;
    if (order.status == POStatus.received ||
        order.status == POStatus.cancelled) {
      return null;
    }
    txn.update(ref, withoutTheRest(order, DateTime.now()).toMap());
    return null;
  });

  /// Calls order [id] off. What had come of it leaves the stock again, from
  /// where it was put. Products that moved come back, to load them anew.
  Future<Set<String>> callOff(
    String id, {
    required String userId,
    required String userName,
    required String startPlace,
  }) async {
    final ref = _col('purchaseOrders').doc(id);
    final before = await ref.get();
    if (_cameWithDelivery(before) case final reason?) throw reason;
    final seen = _orderOf(before);
    if (seen != null) await _refuseWithBill(seen);
    final moved = <String>{};
    await _run((txn) async {
      moved.clear();
      final now = await txn.get(ref);
      if (_cameWithDelivery(now) case final reason?) return reason;
      final order = _orderOf(now);
      if (order == null) return _gone;
      if (order.status == POStatus.cancelled) return null;

      final came = <String, List<GoodsAtPlace>>{};
      for (final line in order.items) {
        // What went back to the supplier has left already.
        if (line.productId.isEmpty || line.kept <= 0) continue;
        (came[line.productId] ??= []).add((
          productId: line.productId,
          place: line.receivedLocation.trim(),
          quantity: line.kept,
        ));
      }
      final products = await Future.wait([
        for (final product in came.keys) txn.get(_col('products').doc(product)),
      ]);
      await PlaceNames.learn(txn, _db.collection('companies').doc(companyId), [
        for (final snap in products) snap.data(),
      ]);
      final at = DateTime.now();
      final names = {for (final l in order.items) l.productId: l.productName};
      final converted = <String>[];
      final writes = <void Function()>[];
      for (final snap in products) {
        final data = snap.data();
        if (data == null) continue;
        final name = names[snap.id] ?? safeString(data['name']);
        if (data['unitsConvertedAt'] case final at?
            when safeTimestamp(at).isAfter(order.createdAt)) {
          converted.add(name);
          continue;
        }
        final out = takeOut(data, came[snap.id]!, startPlace: startPlace);
        if (out == null) {
          return SupplierOrderException(
            'Some of the $name that came is sold already. Choose "The rest is '
            'not coming" to close this order.',
          );
        }
        moved.add(snap.id);
        writes.add(() {
          txn.update(snap.reference, {
            'quantity': piecesIn(out.counts),
            'locationQuantities': out.counts,
            'updatedAt': Timestamp.fromDate(at),
          });
          for (final move in out.moves) {
            txn.set(
              _col('transactions').doc(),
              StockTransactionModel(
                id: '',
                productId: snap.id,
                productName: name,
                type: TransactionType.stockOut,
                quantity: move.quantity,
                location: move.place,
                reason: 'Cancelled PO #${shortOrderId(id)}',
                userId: userId,
                userName: userName,
                date: at,
                vendorId: order.vendorId,
                vendorName: order.vendorName,
              ).toMap(),
            );
          }
        });
      }
      if (converted.isNotEmpty) {
        return UnitConversionException.convertedSince(converted);
      }
      for (final write in writes) {
        write();
      }
      txn.update(ref, {
        ...order
            .copyWith(
              status: POStatus.cancelled,
              invoiceId: '',
              items: [
                for (final line in order.items)
                  line.copyWith(receivedQuantity: 0, returnedQuantity: 0),
              ],
              updatedAt: at,
            )
            .toMap(),
        'receivedDate': FieldValue.delete(),
      });
      return null;
    });
    return moved;
  }

  /// Goods of a delivery are taken back where they were put in, with their
  /// prices and their bill. Taken out here as well, the delivery would still say
  /// that they are in, and taking it back would remove them a second time.
  static Exception? _cameWithDelivery(
    DocumentSnapshot<Map<String, dynamic>> snap,
  ) {
    if (safeMap(snap.data()?['lastGoodsIn']).isEmpty) return null;
    return _orderOf(snap)!.items.every((line) => line.kept <= 0)
        ? null
        : const SupplierOrderException(
            'Goods came in on this order. Take them back under "Goods came '
            'in" first, or choose "The rest is not coming".',
          );
  }

  /// A bill of the order would stay to be paid, and cancelling that one later
  /// would take the goods out a second time.
  Future<void> _refuseWithBill(PurchaseOrderModel order) async {
    if (order.invoiceId.isEmpty) return;
    Map<String, dynamic>? bill;
    try {
      bill = (await _col('invoices').doc(order.invoiceId).get()).data();
      if (bill == null || bill['status'] == 'cancelled') return;
    } on FirebaseException {
      // Not everybody may read bills. It is there, that is enough.
    }
    final number = safeString(bill?['invoiceNumber']);
    throw SupplierOrderException(
      'This order has ${number.isEmpty ? 'a bill' : 'the bill $number'}. '
      'Cancel the bill first.',
    );
  }

  static PurchaseOrderModel? _orderOf(
    DocumentSnapshot<Map<String, dynamic>> snap,
  ) => switch (snap.data()) {
    final data? => PurchaseOrderModel.fromMap(data, snap.id),
    null => null,
  };

  static const _gone = SupplierOrderException(
    'This order is not here any more. Someone may have deleted it.',
  );

  /// Runs [work], which gives back what went wrong, or null. An exception
  /// thrown inside a transaction loses its type on the web.
  Future<void> _run(Future<Exception?> Function(Transaction txn) work) async {
    final problem = await _db.runTransaction<_Problem>(
      (txn) async => _Problem(await work(txn)),
    );
    if (problem.error case final error?) throw error;
  }
}

/// The first letters of an order's id, as the stock history names it.
String shortOrderId(String id) => id.length > 6 ? id.substring(0, 6) : id;

class _Problem {
  const _Problem(this.error);

  final Exception? error;
}
