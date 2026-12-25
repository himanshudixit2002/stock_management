import 'dart:math' as math;

import '../models/goods_in.dart';
import '../models/purchase_order_model.dart';
import '../utils/parse_helpers.dart';
import 'goods_sums.dart';

/// What one delivery did to one line of an order, so that it can be taken off
/// again, also when another van has come since.
class OrderStep {
  const OrderStep({
    required this.productId,
    this.quantity = 0,
    this.received = 0,
    this.free = 0,
    this.broken = 0,
    this.added = false,
    this.priceBefore,
    this.priceAfter,
  });

  final String productId;
  final int quantity;
  final int received;
  final int free;
  final int broken;

  /// The line was not on the order: it came without having been asked for.
  final bool added;
  final double? priceBefore;
  final double? priceAfter;

  factory OrderStep.fromMap(Map<String, dynamic> map) => OrderStep(
    productId: safeString(map['productId']),
    quantity: safeInt(map['quantity']),
    received: safeInt(map['received']),
    free: safeInt(map['free']),
    broken: safeInt(map['broken']),
    added: safeBool(map['added']),
    priceBefore: safeNullableDouble(map['priceBefore']),
    priceAfter: safeNullableDouble(map['priceAfter']),
  );

  Map<String, dynamic> toMap() => {
    'productId': productId,
    if (quantity != 0) 'quantity': quantity,
    if (received != 0) 'received': received,
    if (free != 0) 'free': free,
    if (broken != 0) 'broken': broken,
    if (added) 'added': added,
    if (priceBefore != null) 'priceBefore': priceBefore,
    if (priceAfter != null) 'priceAfter': priceAfter,
  };
}

/// Ticks off on [order] what came with [goods].
///
/// 8 of 10 came: 8 are in, and the other 2 are either still to come or not
/// coming at all, as [GoodsIn.restIsComing] says. Then the line asks for 8 and
/// remembers that it was 10. 12 came: the line is 12, asked 10.
///
/// The steps say what changed, line by line, for [goodsOffOrder].
({PurchaseOrderModel order, List<OrderStep> steps}) goodsOntoOrder(
  PurchaseOrderModel order,
  GoodsIn goods, {
  required DateTime at,
}) {
  final came = <String, List<GoodsLine>>{};
  for (final line in goods.lines) {
    if (line.productId.isEmpty || line.isEmpty) continue;
    came.putIfAbsent(line.productId, () => []).add(line);
  }

  final items = [...order.items];
  final steps = <OrderStep>[];
  for (final MapEntry(key: productId, value: lines) in came.entries) {
    var filled = _sum(lines, (l) => l.filled);
    var good = _sum(lines, (l) => l.good);
    var broken = _sum(lines, (l) => l.broken);
    // Free pieces that never reached the shelf are not counted as free stock.
    var free = math.min(good, _sum(lines, (l) => l.free));
    final charged = GoodsSums.priceOf(lines, goods.tax)?.charged;
    final place = lines.first.place.isEmpty ? goods.place : lines.first.place;

    final mine = [
      for (var i = 0; i < items.length; i++)
        if (items[i].productId == productId) i,
    ];
    if (mine.isEmpty) {
      final item = POItem(
        productId: productId,
        productName: lines.first.name,
        quantity: good,
        receivedQuantity: good,
        unitPrice: charged ?? 0,
        receivedLocation: place,
        askedQuantity: 0,
        freeQuantity: free,
        brokenQuantity: broken,
      );
      items.add(item);
      steps.add(
        OrderStep(
          productId: productId,
          quantity: good,
          received: good,
          free: free,
          broken: broken,
          added: true,
        ),
      );
      continue;
    }
    for (final index in mine) {
      final last = index == mine.last;
      final was = items[index];
      final open = math.max(0, was.quantity - was.receivedQuantity);
      final fills = math.min(filled, open);
      // The last line with this product takes whatever is over.
      final goodHere = last ? good : math.min(good, open);
      final freeHere = last ? free : 0;
      final brokenHere = last ? broken : 0;
      filled -= fills;
      good -= goodHere;
      free -= freeHere;
      broken -= brokenHere;
      final received = was.receivedQuantity + goodHere;
      final now = was.copyWith(
        askedQuantity: was.asked,
        receivedQuantity: received,
        quantity: received + (goods.restIsComing ? open - fills : 0),
        freeQuantity: was.freeQuantity + freeHere,
        brokenQuantity: was.brokenQuantity + brokenHere,
        unitPrice: charged,
        receivedLocation: goodHere > 0 ? place : null,
      );
      items[index] = now;
      steps.add(_stepFrom(was, now));
    }
  }

  // What is on the order and was not in the van at all.
  for (var i = 0; i < items.length; i++) {
    final was = items[i];
    if (came.containsKey(was.productId)) continue;
    if (goods.restIsComing || was.quantity <= was.receivedQuantity) continue;
    final now = was.copyWith(
      askedQuantity: was.asked,
      quantity: was.receivedQuantity,
    );
    items[i] = now;
    steps.add(_stepFrom(was, now));
  }

  return (order: _settled(order, items, at), steps: steps);
}

/// Takes the [steps] of a delivery off [order] again. [before] is what the order
/// was when the goods came: a list nobody had sent is not a sent one now.
///
/// [stays] are pieces that cannot go back, by product, because they are sold.
/// They did come.
PurchaseOrderModel goodsOffOrder(
  PurchaseOrderModel order,
  List<OrderStep> steps, {
  required DateTime at,
  POStatus before = POStatus.sent,
  Map<String, int> stays = const {},
}) {
  final items = [...order.items];
  final done = <int>{};
  final kept = {...stays};
  for (final step in steps) {
    final index = [
      for (var i = 0; i < items.length; i++)
        if (items[i].productId == step.productId && !done.contains(i)) i,
    ].firstOrNull;
    if (index == null) continue;
    done.add(index);
    final was = items[index];
    int without(int now, int by) => math.max(0, now - by);
    final stay = math.min(kept[step.productId] ?? 0, step.received);
    kept[step.productId] = (kept[step.productId] ?? 0) - stay;
    final priceIsOurs =
        stay == 0 &&
        step.priceAfter != null &&
        (was.unitPrice - step.priceAfter!).abs() < 0.0005;
    final received = without(was.receivedQuantity, step.received - stay);
    items[index] = was.copyWith(
      quantity: math.max(received, without(was.quantity, step.quantity)),
      receivedQuantity: received,
      freeQuantity: without(was.freeQuantity, step.free),
      brokenQuantity: without(was.brokenQuantity, step.broken),
      unitPrice: priceIsOurs ? step.priceBefore : null,
    );
  }
  // What came unasked leaves the order with the van it came in.
  final left = [
    for (final item in items)
      if (item.quantity > 0 || item.receivedQuantity > 0 || item.asked > 0)
        item,
  ];
  final now = _settled(order, left, at);
  return now.status == POStatus.sent && before == POStatus.draft
      ? now.copyWith(status: POStatus.draft)
      : now;
}

/// Prices written later, by somebody who may see them.
({PurchaseOrderModel order, List<OrderStep> steps}) pricesOntoOrder(
  PurchaseOrderModel order,
  Map<String, double> charged, {
  required DateTime at,
}) {
  final items = [
    for (final was in order.items)
      was.copyWith(unitPrice: charged[was.productId]),
  ];
  return (
    order: _settled(order, items, at),
    steps: [
      for (final (i, was) in order.items.indexed)
        if ((was.unitPrice - items[i].unitPrice).abs() >= 0.0005)
          _stepFrom(was, items[i]),
    ],
  );
}

OrderStep _stepFrom(POItem was, POItem now) {
  final priced = (was.unitPrice - now.unitPrice).abs() >= 0.0005;
  return OrderStep(
    productId: was.productId,
    quantity: now.quantity - was.quantity,
    received: now.receivedQuantity - was.receivedQuantity,
    free: now.freeQuantity - was.freeQuantity,
    broken: now.brokenQuantity - was.brokenQuantity,
    priceBefore: priced ? was.unitPrice : null,
    priceAfter: priced ? now.unitPrice : null,
  );
}

/// The order with new lines: what it comes to, and whether all is in.
PurchaseOrderModel _settled(
  PurchaseOrderModel order,
  List<POItem> items,
  DateTime at,
) {
  final done = items.every((i) => i.receivedQuantity >= i.quantity);
  final some = items.any((i) => i.receivedQuantity > 0 || i.brokenQuantity > 0);
  final status = order.status == POStatus.cancelled
      ? POStatus.cancelled
      : done && some
      ? POStatus.received
      : some
      ? POStatus.partial
      : POStatus.sent;
  return order.copyWith(
    items: items,
    status: status,
    // A free piece is in the stock and on no bill.
    totalAmount: GoodsSums.paise(
      items.fold(
        0,
        (sum, i) =>
            sum + math.max(0, i.quantity - i.freeQuantity) * i.unitPrice,
      ),
    ),
    receivedDate: status == POStatus.received ? order.receivedDate ?? at : null,
    clearReceivedDate: status != POStatus.received,
    updatedAt: at,
  );
}

int _sum(List<GoodsLine> lines, int Function(GoodsLine line) of) =>
    lines.fold(0, (sum, line) => sum + of(line));
