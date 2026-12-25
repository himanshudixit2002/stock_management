import '../../models/purchase_order_model.dart';
import '../../utils/date_formats.dart';

String nameOf(PurchaseOrderModel order) =>
    order.vendorName.trim().isEmpty ? 'No supplier' : order.vendorName.trim();

/// Things of which some should still come.
int leftToCome(PurchaseOrderModel order) =>
    order.items.where((line) => line.stillToCome > 0).length;

/// `today`, `yesterday`, `on 22 Dec`.
String dayWords(DateTime day, {DateTime? now}) =>
    switch (AppDates.daysUntil(day, now: now)) {
      0 => 'today',
      -1 => 'yesterday',
      1 => 'tomorrow',
      _ => 'on ${AppDates.of('d MMM').format(day)}',
    };

/// With a capital, to stand alone.
String sentenceOf(String words) =>
    words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);

/// The last thing that happened with [order]: `asked yesterday`, `came on 22 Dec`.
String whenOf(PurchaseOrderModel order, {DateTime? now}) =>
    switch (order.status) {
      POStatus.draft => 'not sent',
      POStatus.sent => 'asked ${dayWords(order.askedOn, now: now)}',
      POStatus.partial =>
        'some came, asked ${dayWords(order.askedOn, now: now)}',
      POStatus.received =>
        'came ${dayWords(order.receivedDate ?? order.updatedAt, now: now)}',
      POStatus.cancelled => 'called off ${dayWords(order.updatedAt, now: now)}',
    };

/// When it should come, or that it should have.
String whenItComes(PurchaseOrderModel order, {DateTime? now}) {
  final days = AppDates.daysUntil(order.expectedDate, now: now);
  final when = dayWords(order.expectedDate, now: now);
  return days < 0 ? 'Should have come $when' : 'Should come $when';
}

/// The same in two or three words, for a badge: `2 days late`, `Comes today`.
String dueWords(PurchaseOrderModel order, {DateTime? now}) =>
    switch (AppDates.daysUntil(order.expectedDate, now: now)) {
      -1 => '1 day late',
      < 0 && final days => '${-days} days late',
      _ => 'Comes ${dayWords(order.expectedDate, now: now)}',
    };

/// The same in the middle of a sentence: `comes on 28 Dec`.
String dueIn(PurchaseOrderModel order, {DateTime? now}) {
  final words = dueWords(order, now: now);
  return words[0].toLowerCase() + words.substring(1);
}

/// What they wrote back about [line] of a list that is still on the way: `They do
/// not have it`, `Only 1 box (12 pcs)`. Null when they bring what was asked.
/// [many] writes a number in the units of the product.
String? toldOf(
  PurchaseOrderModel order,
  POItem line,
  String Function(int quantity) many,
) {
  if (order.answeredAt == null || line.asked <= 0) return null;
  if (line.isNotThere) return 'They do not have it';
  if (order.status != POStatus.sent && order.status != POStatus.partial) {
    return null;
  }
  return line.quantity < line.asked && line.stillToCome > 0
      ? 'Only ${many(line.quantity)}'
      : line.quantity > line.asked && line.receivedQuantity == 0
      ? 'They bring ${many(line.quantity)}'
      : null;
}

/// What became of one line of a list: `Did not come`, `8 of 10 came, 1 broken`.
/// Null while there is nothing to say yet.
String? becameOf(PurchaseOrderModel order, POItem line) {
  final came = line.receivedQuantity;
  if (order.status != POStatus.partial && order.status != POStatus.received) {
    return null;
  }
  final more = [
    if (line.freeQuantity > 0) '${line.freeQuantity} free',
    if (line.brokenQuantity > 0) '${line.brokenQuantity} broken',
    if (line.returnedQuantity > 0) '${line.returnedQuantity} given back',
  ];
  final words = line.asked <= 0
      ? '$came came without being asked'
      : came <= 0 && line.brokenQuantity <= 0
      ? order.status == POStatus.received || line.stillToCome <= 0
            ? 'Did not come'
            : 'Still to come'
      : came - line.freeQuantity == line.asked
      ? 'Came'
      : came > line.asked
      ? '$came came'
      : '$came of ${line.asked} came';
  return [words, ...more].join(', ');
}
