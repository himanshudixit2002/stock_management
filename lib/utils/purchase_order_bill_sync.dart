import '../models/invoice_model.dart';
import '../models/purchase_order_model.dart';

/// Whether a bill for [po] brings its goods in as well.
///
/// Only while nothing has come yet. Once some of it was received the bill is
/// money and nothing else: eight of ten had come, the bill added them again,
/// and the shop counted sixteen.
bool billBringsGoods(PurchaseOrderModel po) =>
    po.status != POStatus.cancelled &&
    po.items.every((line) => line.receivedQuantity <= 0);

/// [po] once it is clear that the rest is not coming.
///
/// What came is what the order was for. The old number stays in
/// [POItem.askedQuantity], for the list of next time and for the report on the
/// supplier. When nothing came at all the order is called off.
PurchaseOrderModel withoutTheRest(PurchaseOrderModel po, DateTime now) {
  if (po.status == POStatus.cancelled || po.status == POStatus.received) {
    return po;
  }
  final came = po.items.any((line) => line.receivedQuantity > 0);
  return po.copyWith(
    status: came ? POStatus.received : POStatus.cancelled,
    receivedDate: came ? (po.receivedDate ?? now) : null,
    items: came
        ? [
            for (final line in po.items)
              line.stillToCome == 0
                  ? line
                  : line.copyWith(
                      quantity: line.receivedQuantity,
                      askedQuantity: line.asked,
                    ),
          ]
        : null,
    updatedAt: now,
  );
}

/// Nothing more is to come. A line of which none came stands on the order with
/// 0 pieces, and is no longer waited for.
bool _allCame(List<POItem> lines) =>
    lines.any((l) => l.receivedQuantity > 0) &&
    lines.every((l) => l.stillToCome == 0);

/// Increases [POItem.receivedQuantity] from bill lines (matched by [InvoiceItem.productId]),
/// capped per line by remaining quantity. Sets [POStatus.received] when every line is fully
/// received; downgrades [POStatus.received] to [POStatus.partial] when partially received after apply.
///
/// No-ops for [POStatus.cancelled] or [POStatus.received] (bill path does not add stock again for a fully received PO).
PurchaseOrderModel applyBillReceipt(
  PurchaseOrderModel po,
  List<InvoiceItem> billItems,
  DateTime updatedAt, {

  /// Where the goods went, so that they can be taken out there again.
  String place = '',
}) {
  if (po.status == POStatus.cancelled || po.status == POStatus.received) {
    return po.copyWith(updatedAt: updatedAt);
  }
  if (billItems.isEmpty) return po.copyWith(updatedAt: updatedAt);

  final supply = <String, int>{};
  for (final inv in billItems) {
    if (inv.productId.isEmpty || inv.quantity <= 0) continue;
    supply[inv.productId] = (supply[inv.productId] ?? 0) + inv.quantity;
  }
  if (supply.isEmpty) return po.copyWith(updatedAt: updatedAt);

  final newItems = po.items.map((e) => e).toList();
  for (var i = 0; i < newItems.length; i++) {
    final line = newItems[i];
    if (line.productId.isEmpty) continue;
    final need = supply[line.productId] ?? 0;
    if (need <= 0) continue;
    final cap = line.quantity - line.receivedQuantity;
    if (cap <= 0) continue;
    final add = need < cap ? need : cap;
    newItems[i] = line.copyWith(
      receivedQuantity: line.receivedQuantity + add,
      receivedLocation: place.isEmpty ? null : place,
    );
    supply[line.productId] = need - add;
  }

  final allFulfilled = _allCame(newItems);

  var newStatus = po.status;
  var addedReceipt = false;
  for (var i = 0; i < newItems.length && i < po.items.length; i++) {
    if (newItems[i].receivedQuantity > po.items[i].receivedQuantity) {
      addedReceipt = true;
      break;
    }
  }

  if (allFulfilled) {
    if (po.status != POStatus.cancelled) {
      newStatus = POStatus.received;
    }
  } else {
    if (po.status == POStatus.received) {
      newStatus = POStatus.partial;
    } else if ((po.status == POStatus.sent || po.status == POStatus.draft) &&
        addedReceipt) {
      newStatus = POStatus.partial;
    }
  }

  final newReceivedDate = allFulfilled ? (po.receivedDate ?? updatedAt) : null;
  final clearReceived = !allFulfilled && po.receivedDate != null;

  return po.copyWith(
    items: newItems,
    status: newStatus,
    updatedAt: updatedAt,
    receivedDate: newReceivedDate,
    clearReceivedDate: clearReceived,
  );
}

/// Subtracts billed quantities from [POItem.receivedQuantity] (by [InvoiceItem.productId]),
/// floored at zero. Downgrades [POStatus.received] / [POStatus.partial] toward [POStatus.sent]
/// when no longer fully received.
PurchaseOrderModel revertBillReceipt(
  PurchaseOrderModel po,
  List<InvoiceItem> billItems,
  DateTime updatedAt,
) {
  if (po.status == POStatus.cancelled) {
    return po.copyWith(updatedAt: updatedAt);
  }
  if (billItems.isEmpty) return po.copyWith(updatedAt: updatedAt);

  final toRemove = <String, int>{};
  for (final inv in billItems) {
    if (inv.productId.isEmpty || inv.quantity <= 0) continue;
    toRemove[inv.productId] = (toRemove[inv.productId] ?? 0) + inv.quantity;
  }
  if (toRemove.isEmpty) return po.copyWith(updatedAt: updatedAt);

  final newItems = po.items.map((e) => e).toList();
  for (var i = 0; i < newItems.length; i++) {
    final line = newItems[i];
    final rem = toRemove[line.productId] ?? 0;
    if (rem <= 0) continue;
    final sub = rem < line.receivedQuantity ? rem : line.receivedQuantity;
    if (sub <= 0) continue;
    newItems[i] = line.copyWith(receivedQuantity: line.receivedQuantity - sub);
    toRemove[line.productId] = rem - sub;
  }

  final allFulfilled = _allCame(newItems);

  var newStatus = po.status;
  if (!allFulfilled) {
    if (po.status == POStatus.received || po.status == POStatus.partial) {
      final anyReceived = newItems.any((l) => l.receivedQuantity > 0);
      newStatus = anyReceived ? POStatus.partial : POStatus.sent;
    }
  } else {
    newStatus = POStatus.received;
  }

  final clearReceived = !allFulfilled && po.receivedDate != null;

  return po.copyWith(
    items: newItems,
    status: newStatus,
    updatedAt: updatedAt,
    clearReceivedDate: clearReceived,
  );
}
