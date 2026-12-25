import '../config/routes.dart';
import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import '../models/return_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/date_formats.dart';
import '../utils/finished.dart';
import 'buy_lists.dart';
import 'day_list.dart';

/// The weekdays (1 is Monday) on which a supplier usually comes, worked out from
/// the days on which their goods came in.
///
/// Salespeople of distributors come on a fixed day, and the shop thinks of its
/// list when they stand at the counter. Nobody has to tell the app the day: it
/// has seen it. It says so only when the days speak clearly: at least three
/// visits, and most of them on one or two weekdays.
List<int> usualVisitDays(Iterable<DateTime> came) {
  // Several bills on one day are one visit.
  final visits = {
    for (final day in came) DateTime(day.year, day.month, day.day),
  }.toList()..sort((a, b) => b.compareTo(a));
  // They change their day sometimes. The last ones count.
  final last = visits.take(8).toList();
  if (last.length < 3) return const [];
  final byDay = <int, int>{};
  for (final day in last) {
    byDay[day.weekday] = (byDay[day.weekday] ?? 0) + 1;
  }
  final often = [
    for (final MapEntry(key: day, value: times) in byDay.entries)
      if (times >= 2 && times >= last.length * .3) day,
  ]..sort();
  final covered = often.fold(0, (sum, day) => sum + byDay[day]!);
  return often.length <= 2 && covered >= last.length * .7 ? often : const [];
}

/// The days on which goods of each supplier came, from the stock history and the
/// orders.
Map<String, List<DateTime>> visitsBySupplier({
  Iterable<StockTransactionModel> history = const [],
  Iterable<PurchaseOrderModel> orders = const [],
}) {
  final visits = <String, List<DateTime>>{};
  for (final row in history) {
    if (row.type == TransactionType.stockIn && row.vendorId.isNotEmpty) {
      (visits[row.vendorId] ??= []).add(row.date);
    }
  }
  for (final order in orders) {
    if (order.vendorId.isEmpty) continue;
    if (order.receivedDate case final day?) {
      (visits[order.vendorId] ??= []).add(day);
    }
  }
  return visits;
}

/// For Home, the day before and on the day itself: "Gupta Traders comes tomorrow.
/// 9 things on their list, 3 to give back."
///
/// Only when something is on the list or waits to go back with them. The list
/// alone does not count for suppliers who were asked in the last days.
///
/// [piles] is what waits for whom, see `ReturnProvider.piles`.
List<DayTask> suppliersWhoCome(
  BuyLists lists, {
  required Map<String, List<DateTime>> visits,
  required DateTime now,
  List<ReturnModel> piles = const [],
}) {
  String words(int n) => n == 1 ? '1 thing' : '$n things';
  final asked = {
    for (final order in lists.onTheWay)
      if (AppDates.daysUntil(order.askedOn, now: now) > -4) order.vendorId,
  };
  final back = {
    for (final pile in piles)
      if (pile.items.isNotEmpty) pile.vendorId: pile,
  };
  final coming = <(int, DayTask)>[];
  for (final id in {
    for (final list in lists.toBuy) list.supplierId,
    ...back.keys,
  }) {
    if (id.isEmpty) continue;
    final list = asked.contains(id) ? null : lists.of(id);
    final things = list?.lines.length ?? 0;
    final goBack = back[id]?.items.length ?? 0;
    if (things + goBack == 0) continue;
    final name = lists.of(id)?.supplierName ?? back[id]?.vendorName ?? '';
    final days = usualVisitDays(visits[id] ?? const []);
    for (final ahead in const [0, 1]) {
      final day = DateTime(now.year, now.month, now.day + ahead).weekday;
      if (!days.contains(day)) continue;
      coming.add((
        ahead,
        DayTask(
          id: 'visit-$id',
          about: DayAbout.goods,
          text:
              '$name usually comes ${ahead == 0 ? 'today' : 'tomorrow'}. '
              '${[if (things > 0) '${words(things)} on their list', if (goBack > 0) things > 0 ? '$goBack to give back' : '${words(goBack)} to give back'].join(', ')}',
          button: 'Look',
          route: things > 0 ? AppRoutes.buySlip : AppRoutes.giveBack,
          arguments: id,
        ),
      ));
      break;
    }
  }
  coming.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, task) in coming) task];
}

/// For Home: goods that a supplier took two weeks ago and gave nothing for yet. The
/// longest first. [taken] is `ReturnProvider.notSettled`.
List<DayTask> goodsNotSettled(
  Iterable<ReturnModel> taken, {
  required DateTime now,
}) => [
  for (final visit in taken)
    if (visit.takenAt case final day?)
      if (AppDates.daysUntil(day, now: now) <= -14)
        DayTask(
          id: 'took-${visit.id}',
          about: DayAbout.money,
          text:
              '${visit.vendorName} took ${visit.items.length == 1 ? visit.items.single.productName : '${visit.items.length} things'} '
              'back on ${AppDates.of('d MMM').format(day)}. Did they give '
              'anything for it?',
          button: 'Look',
          route: AppRoutes.giveBack,
          arguments: visit.vendorId,
        ),
];

/// For Home: what a helper called finished while the app still counts some. One
/// of the two is wrong, and a look at the shelf tells which.
List<DayTask> finishedToCount(
  Iterable<ProductModel> products,
  Iterable<StockTransactionModel> history,
) => [
  for (final product in products)
    if (product.finishedAt != null &&
        product.availableQuantity > 0 &&
        isSaidFinished(product, history))
      DayTask(
        id: 'count-${product.id}',
        about: DayAbout.goods,
        text:
            '${product.finishedByName.isEmpty ? 'Somebody' : product.finishedByName} '
            'says ${product.name} is finished, the app counts '
            '${product.availableQuantity}',
        button: 'Count it',
        route: AppRoutes.stockAdjustment,
        arguments: product,
      ),
];
