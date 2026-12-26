import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/plan_limits.dart';
import '../models/company_plan_model.dart';
import '../models/purchase_order_model.dart';
import '../utils/parse_helpers.dart';
import '../utils/supplier_message.dart';
import 'next_paper_number.dart';
import 'supplier_order_service.dart' show SupplierOrderException;

/// What a person writes on a supplier's list for one product.
class BuyNote {
  const BuyNote({
    required this.productId,
    required this.name,
    required this.quantity,
    this.price = 0,
  });

  final String productId;
  final String name;

  /// How many to ask for. 0 crosses it out, null takes the note away again, so
  /// that the plan decides.
  final int? quantity;

  /// What one piece cost last time, for the sum of the list.
  final double price;
}

/// What a supplier wrote back about one line of a list.
class ToldLine {
  const ToldLine({
    required this.index,
    required this.productId,
    this.quantity,
    this.price,
  });

  /// Its place on the order. A product can stand on an old one twice.
  final int index;
  final String productId;

  /// How many will come, 0 when they have none. Null leaves it as it is.
  final int? quantity;

  /// What one piece costs now, when they wrote it and this person may see it.
  final double? price;
}

/// Writes on the lists for suppliers, and writes down that one was sent.
///
/// The open list of a supplier is an order that is still a draft. It holds what
/// people changed and nothing else; the rest comes from the plan each time (see
/// `BuyLists`). Every change is one line in a transaction, never the whole list:
/// two people who add something at once both find their line on it.
class BuyListService {
  BuyListService({
    required this.companyId,
    FirebaseFirestore? firestore,
    this.plan = const CompanyPlan(),
  }) : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final CompanyPlan plan;
  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> get _company =>
      _db.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> get _orders =>
      _company.collection('purchaseOrders');

  /// A fresh id for a list, without a round trip.
  String newId() => _orders.doc().id;

  /// Writes [notes] on the open list of a supplier.
  ///
  /// [papers] are the open orders that have lines for this supplier, the newest
  /// first. A note is kept once, on the first of them that is theirs.
  Future<void> write({
    required String supplierId,
    required String supplierName,
    required List<BuyNote> notes,
    required List<String> papers,
    required DateTime expected,
    required String userId,
    required String userName,
  }) => _run((txn) async {
    final open = await _stillOpen(txn, papers);
    final own = open.where((o) => o.vendorId == supplierId).firstOrNull;
    final isNew = own == null && notes.any((note) => note.quantity != null);
    if (isNew) {
      if (await _full(txn) case final full?) return full;
    }
    final now = DateTime.now();
    for (final paper in open) {
      final next = _noted(paper, notes, adding: paper.id == own?.id, at: now);
      if (next != null) txn.update(_orders.doc(paper.id), next.toMap());
    }
    if (!isNew) return null;
    final fresh = _noted(
      PurchaseOrderModel(
        id: newId(),
        vendorId: supplierId,
        vendorName: supplierName,
        expectedDate: expected,
        createdBy: userId,
        createdByName: userName,
        createdAt: now,
        updatedAt: now,
      ),
      notes,
      adding: true,
      at: now,
    )!;
    await _create(txn, fresh);
    return null;
  });

  /// Writes down that a supplier was asked for [lines], in this order. From now
  /// on they are on the way, and nobody is asked for them again.
  ///
  /// Without a [language] nothing was written to them: they were told.
  ///
  /// [orderId] is made on the device, so that a second try after a lost answer
  /// writes nothing new. When people wrote on a list of this supplier, that one
  /// becomes the order.
  Future<void> send({
    required String orderId,
    required String supplierId,
    required String supplierName,
    required List<POItem> lines,
    required List<String> papers,
    required DateTime at,
    required DateTime expected,
    required ListLanguage? language,
    required String userId,
    required String userName,
    String note = '',
  }) => _run((txn) async {
    if (lines.isEmpty) {
      return const SupplierOrderException('There is nothing on this list yet.');
    }
    final ref = _orders.doc(orderId);
    final before = (await txn.get(ref)).data();
    if (before != null &&
        PurchaseOrderModel.fromMap(before, orderId).status != POStatus.draft) {
      return null;
    }
    if (before == null) {
      if (await _full(txn) case final full?) return full;
    }
    final others = await _stillOpen(txn, [
      for (final id in papers)
        if (id != orderId) id,
    ]);
    final order = before == null
        ? PurchaseOrderModel(
            id: orderId,
            vendorId: supplierId,
            expectedDate: expected,
            createdBy: userId,
            createdByName: userName,
            createdAt: at,
            updatedAt: at,
          )
        : PurchaseOrderModel.fromMap(before, orderId);
    final sent = order.copyWith(
      vendorId: supplierId,
      vendorName: supplierName,
      status: POStatus.sent,
      items: lines,
      totalAmount: _sum(lines),
      sentAt: at,
      expectedDate: expected,
      language: language?.name,
      notes: note,
      updatedAt: at,
    );
    // The same thing may stand on a second paper. It was asked for now.
    final asked = [
      for (final line in lines)
        BuyNote(
          productId: line.productId,
          name: line.productName,
          quantity: null,
        ),
    ];
    for (final paper in others) {
      final next = _noted(paper, asked, adding: false, at: at);
      if (next != null) txn.update(_orders.doc(paper.id), next.toMap());
    }
    if (before == null) {
      await _create(txn, sent);
    } else {
      txn.update(ref, sent.toMap());
    }
    return null;
  });

  /// It was not sent after all: order [orderId] is an open list again. [lines]
  /// are what people had written on it before, so that the plan goes on
  /// deciding about the rest.
  Future<void> notSent(String orderId, {required List<POItem> lines}) =>
      _run((txn) async {
        final ref = _orders.doc(orderId);
        final data = (await txn.get(ref)).data();
        if (data == null) return null;
        final order = PurchaseOrderModel.fromMap(data, orderId);
        if (order.status == POStatus.draft) return null;
        if (order.status != POStatus.sent ||
            order.items.any((line) => line.receivedQuantity > 0)) {
          return const SupplierOrderException(
            'Some of it is here already, so it was sent.',
          );
        }
        txn.update(ref, {
          ...order
              .copyWith(
                status: POStatus.draft,
                items: lines,
                totalAmount: _sum(lines),
                updatedAt: DateTime.now(),
              )
              .toMap(),
          'sentAt': FieldValue.delete(),
        });
        return null;
      });

  /// Writes down what the supplier wrote back to list [orderId]. What they do not
  /// have is not on the way any more, so somebody else can be asked for it; how
  /// many were asked for stays on the line. When nothing at all is coming the list
  /// is called off.
  ///
  /// [expected] is the day they named. Gives back the order as it was, for
  /// [takeAnswerBack].
  Future<PurchaseOrderModel> answer(
    String orderId, {
    required List<ToldLine> lines,
    DateTime? expected,
  }) async {
    late PurchaseOrderModel before;
    await _run((txn) async {
      final ref = _orders.doc(orderId);
      final data = (await txn.get(ref)).data();
      if (data == null) {
        return const SupplierOrderException('This list is not here any more.');
      }
      final order = before = PurchaseOrderModel.fromMap(data, orderId);
      if (order.status != POStatus.sent && order.status != POStatus.partial) {
        return SupplierOrderException(
          order.status == POStatus.draft
              ? 'This list was not sent.'
              : 'Nothing is on the way from them any more, so there is nothing '
                    'to write down.',
        );
      }
      final items = [...order.items];
      for (final told in lines) {
        final at =
            told.index < items.length &&
                items[told.index].productId == told.productId
            ? told.index
            : items.indexWhere((line) => line.productId == told.productId);
        if (at >= 0) items[at] = _told(items[at], told);
      }
      final now = DateTime.now();
      final comes = items.any((line) => line.stillToCome > 0);
      final came = items.any((line) => line.receivedQuantity > 0);
      txn.update(
        ref,
        order
            .copyWith(
              items: items,
              totalAmount: _sum(items),
              status: comes
                  ? null
                  : came
                  ? POStatus.received
                  : POStatus.cancelled,
              receivedDate: !comes && came ? order.receivedDate ?? now : null,
              expectedDate: expected,
              answeredAt: now,
              updatedAt: now,
            )
            .toMap(),
      );
      return null;
    });
    return before;
  }

  static POItem _told(POItem line, ToldLine told) {
    final quantity = switch (told.quantity) {
      final many? when many > line.receivedQuantity => many,
      _? => line.receivedQuantity,
      null => line.quantity,
    };
    // Without a price nothing is written over the one that is there.
    final price = switch (told.price) {
      final said? when said > 0 && said != line.unitPrice => said,
      _ => null,
    };
    return line.copyWith(
      quantity: quantity,
      askedQuantity: quantity == line.quantity ? null : line.asked,
      unitPrice: price,
      priceBefore: price == null ? null : line.priceBefore ?? line.unitPrice,
    );
  }

  /// That was wrong: the order is [before] again. Not when goods have come since.
  Future<void> takeAnswerBack(PurchaseOrderModel before) => _run((txn) async {
    final ref = _orders.doc(before.id);
    final data = (await txn.get(ref)).data();
    if (data == null) return null;
    final order = PurchaseOrderModel.fromMap(data, before.id);
    int came(PurchaseOrderModel order) =>
        order.items.fold(0, (all, line) => all + line.receivedQuantity);
    if (came(order) != came(before) ||
        order.items.length != before.items.length) {
      return const SupplierOrderException(
        'Goods of this list came in the meantime, so it stays as it is.',
      );
    }
    final was = before.toMap();
    txn.update(ref, {
      'items': was['items'],
      'totalAmount': was['totalAmount'],
      'status': was['status'],
      'expectedDate': was['expectedDate'],
      'receivedDate': was['receivedDate'] ?? FieldValue.delete(),
      'answeredAt': was['answeredAt'] ?? FieldValue.delete(),
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
    return null;
  });

  /// [paper] with [notes] on it, or null when nothing on it changes. Without
  /// [adding] the lines of the notes only leave it.
  static PurchaseOrderModel? _noted(
    PurchaseOrderModel paper,
    List<BuyNote> notes, {
    required bool adding,
    required DateTime at,
  }) {
    final open = {for (final note in notes) note.productId: note};
    var changed = false;
    final items = <POItem>[];
    for (final line in paper.items) {
      final note = open[line.productId];
      if (note == null) {
        items.add(line);
        continue;
      }
      final quantity = adding ? note.quantity : null;
      if (quantity != null) {
        items.add(line.copyWith(quantity: quantity));
        open.remove(line.productId);
      }
      changed = changed || quantity != line.quantity;
    }
    if (adding) {
      for (final note in open.values) {
        if (note.quantity case final quantity?) {
          items.add(
            POItem(
              productId: note.productId,
              productName: note.name,
              quantity: quantity,
              unitPrice: note.price,
            ),
          );
          changed = true;
        }
      }
    }
    return changed
        ? paper.copyWith(items: items, totalAmount: _sum(items), updatedAt: at)
        : null;
  }

  static double _sum(List<POItem> lines) =>
      lines.fold(0, (all, line) => all + line.quantity * line.unitPrice);

  /// Those of [papers] that nobody has sent or deleted in the meantime.
  Future<List<PurchaseOrderModel>> _stillOpen(
    Transaction txn,
    Iterable<String> papers,
  ) async {
    final snaps = await Future.wait([
      for (final id in {...papers}) txn.get(_orders.doc(id)),
    ]);
    return [
      for (final snap in snaps)
        if (snap.data() case final data?)
          if (PurchaseOrderModel.fromMap(data, snap.id) case final order
              when order.status == POStatus.draft)
            order,
    ];
  }

  /// Creates [order] with the next number, and counts it, as the rules want it.
  Future<void> _create(Transaction txn, PurchaseOrderModel order) async {
    final number = await nextPaperNumber(_orders);
    txn.set(_orders.doc(order.id), order.copyWith(number: number).toMap());
    txn.set(_company, {
      'counts': {PlanLimitKeys.purchaseOrders: FieldValue.increment(1)},
    }, SetOptions(merge: true));
  }

  /// Why the plan of the shop has no room for one more order, or null. To be asked
  /// before each [_create].
  ///
  /// It reads the shop's record in any case. Every new order changes that, so when
  /// two devices make one in the same moment the second starts again, and then takes
  /// the number after the first.
  Future<PlanLimitException?> _full(Transaction txn) async {
    const key = PlanLimitKeys.purchaseOrders;
    final used = safeMap((await txn.get(_company)).data()?['counts'])[key];
    final limit = plan.limitFor(key);
    if (limit == null) return null;
    return used is num && PlanLimits.check(plan, key, used.toInt()).isBlocked
        ? PlanLimitException(key: key, limit: limit, planLabel: plan.label)
        : null;
  }

  /// Runs [work], which gives back what went wrong, or null. An exception
  /// thrown inside a transaction loses its type on the web.
  Future<void> _run(Future<Exception?> Function(Transaction txn) work) async {
    final problem = await _db.runTransaction<_Problem>(
      (txn) async => _Problem(await work(txn)),
    );
    if (problem.error case final error?) throw error;
  }
}

class _Problem {
  const _Problem(this.error);

  final Exception? error;
}
