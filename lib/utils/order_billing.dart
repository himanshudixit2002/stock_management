import 'dart:math' as math;

import '../models/invoice_model.dart';
import '../models/sales_order_model.dart';
import 'bill_places.dart' show GoodsAtPlace;
import 'sales_order_invoice_sync.dart';

// How a sales order and its bills go together. Goods can leave with the order,
// and be billed later, or leave with the bill. Each piece leaves once and stands
// on one bill, in whatever order the shop does the two.

/// Billed as a whole, by an app from before lines knew what was billed.
bool _isAllBilled(SalesOrderModel order) =>
    order.invoiceId.isNotEmpty &&
    order.items.every((line) => line.billedQuantity == null);

/// What of [line] is on no bill yet: pieces that have left already, and pieces
/// that leave when the bill is made.
///
/// What came back before there was a bill is not billed. It went, and is here
/// again.
({int sent, int toGo}) openToBill(SalesOrderModel order, SOItem line) {
  if (order.status == SOStatus.cancelled || _isAllBilled(order)) {
    return (sent: 0, toGo: 0);
  }
  final sent =
      line.dispatchedQuantity -
      line.returnedQuantity -
      (line.billedQuantity ?? 0);
  return (sent: math.max(0, sent), toGo: line.remainingToDispatch);
}

/// Whether a bill can still be made from [order].
bool hasGoodsToBill(SalesOrderModel order) => order.items.any((line) {
  final open = openToBill(order, line);
  return open.sent + open.toGo > 0;
});

/// How many pieces of each product left with [order] and are on no bill yet.
Map<String, int> sentWithoutBill(SalesOrderModel order) {
  final sent = <String, int>{};
  for (final line in order.items) {
    final many = openToBill(order, line).sent;
    if (line.productId.isEmpty || many <= 0) continue;
    sent[line.productId] = (sent[line.productId] ?? 0) + many;
  }
  return sent;
}

/// [lines] of a bill, each with how many of its pieces are among [sent]. Null is
/// a bill without an order.
///
/// The first ones on the paper are those that have left: which piece it was,
/// nobody can say.
List<InvoiceItem> withSentBefore(
  List<InvoiceItem> lines,
  Map<String, int>? sent,
) {
  final left = {...?sent};
  return [
    for (final line in lines)
      if (sent == null && line.sentBefore == null)
        line
      else
        () {
          final gone = math.max(
            0,
            math.min(left[line.productId] ?? 0, line.quantity),
          );
          if (gone > 0) left[line.productId] = left[line.productId]! - gone;
          return line.copyWith(sentBefore: gone);
        }(),
  ];
}

/// [order] once [bill] is made from it. [moved] is what the bill took out of the
/// stock, by product and place.
SalesOrderModel orderWithBill(
  SalesOrderModel order, {
  required InvoiceModel bill,
  required Map<String, Map<String, int>> moved,
  required DateTime at,
}) {
  final before = order.items;
  final sent = applyInvoiceFulfillment(order, [
    for (final MapEntry(key: id, value: places) in moved.entries)
      InvoiceItem(productId: id, quantity: _sum(places)),
  ], at);
  final places = {
    for (final MapEntry(:key, :value) in moved.entries) key: {...value},
  };
  final billed = _piecesOf(bill.items);

  final lines = <SOItem>[];
  for (final (i, line) in sent.items.indexed) {
    final open = openToBill(order, before[i]);
    final onBill = math.min(open.sent + open.toGo, billed[line.productId] ?? 0);
    if (onBill > 0) billed[line.productId] = billed[line.productId]! - onBill;

    // Where those that leave now came from, so that they can go back there.
    final from = {...line.sentFrom};
    var left = line.dispatchedQuantity - before[i].dispatchedQuantity;
    final here = places[line.productId] ?? const <String, int>{};
    for (final place in here.keys.toList()) {
      final many = math.min(left, here[place]!);
      if (many <= 0) continue;
      from[place] = (from[place] ?? 0) + many;
      here[place] = here[place]! - many;
      left -= many;
    }
    lines.add(
      line.copyWith(
        sentFrom: from,
        billedQuantity: (line.billedQuantity ?? 0) + onBill,
      ),
    );
  }
  final some = lines.any((line) => line.dispatchedQuantity > 0);
  return sent.copyWith(
    items: lines,
    invoiceId: bill.id,
    // Goods have left, so it is agreed on.
    status: sent.status == SOStatus.draft && some ? SOStatus.confirmed : null,
    updatedAt: at,
  );
}

/// [order] after [bill], made from it, was taken back. [back] is what came into
/// the stock again. [otherBill] is another bill of the same order that still
/// stands, or empty.
SalesOrderModel orderWithoutBill(
  SalesOrderModel order, {
  required InvoiceModel bill,
  required Iterable<GoodsAtPlace> back,
  required DateTime at,
  String otherBill = '',
}) {
  final came = <String, Map<String, int>>{};
  for (final goods in back) {
    final places = came[goods.productId] ??= {};
    places[goods.place] = (places[goods.place] ?? 0) + goods.quantity;
  }
  final before = order.items;
  final open = revertInvoiceFulfillment(order, [
    for (final MapEntry(key: id, value: places) in came.entries)
      InvoiceItem(productId: id, quantity: _sum(places)),
  ], at);

  final billed = _piecesOf(bill.items);
  final lines = <SOItem>[];
  for (final (i, line) in open.items.indexed) {
    final from = {...line.sentFrom};
    var left = before[i].dispatchedQuantity - line.dispatchedQuantity;
    final here = came[line.productId] ?? const <String, int>{};
    for (final place in here.keys.toList()) {
      final many = math.min(math.min(left, here[place]!), from[place] ?? 0);
      if (many <= 0) continue;
      final rest = from[place]! - many;
      rest > 0 ? from[place] = rest : from.remove(place);
      here[place] = here[place]! - many;
      left -= many;
    }
    final was = line.billedQuantity;
    final off = math.min(was ?? 0, billed[line.productId] ?? 0);
    if (off > 0) billed[line.productId] = billed[line.productId]! - off;
    lines.add(
      line.copyWith(
        sentFrom: from,
        billedQuantity: was == null ? null : was - off,
      ),
    );
  }
  return open.copyWith(items: lines, invoiceId: otherBill, updatedAt: at);
}

Map<String, int> _piecesOf(Iterable<InvoiceItem> lines) {
  final pieces = <String, int>{};
  for (final line in lines) {
    if (line.productId.isEmpty || line.quantity <= 0) continue;
    pieces[line.productId] = (pieces[line.productId] ?? 0) + line.quantity;
  }
  return pieces;
}

int _sum(Map<String, int> places) =>
    places.values.fold(0, (all, many) => all + many);
