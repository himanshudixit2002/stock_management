import 'dart:math' as math;

import '../models/batch_model.dart';
import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/date_formats.dart';
import '../utils/stock_places.dart';
import 'demand.dart';
import 'stock_plan.dart';

/// Something about one product that is worth a look.
///
/// Worked out on the phone, from what it already holds: at once, for nothing,
/// and without internet. Home used to send the whole product list to a server
/// for this each time it was opened, and mostly got no answer.
sealed class ShopTip {
  const ShopTip(this.plan);

  final ProductPlan plan;
  ProductModel get product => plan.product;

  /// How bad it is. Only means something next to others of the same kind.
  double get weight;

  /// It loses money today, or will tomorrow.
  bool get urgent;

  /// What is the matter.
  String get text;

  /// What to do about it, or how long there is, in a word or two.
  String get badge;

  /// What Nova is asked when it is tapped, as somebody in a shop would say it.
  String get question;

  String get _sells => 'You sell ${plan.speed.toLowerCase()}.';
}

/// People ask for it, and there is none.
class FinishedTip extends ShopTip {
  const FinishedTip(super.plan);

  @override
  double get weight => plan.moneyADay;
  @override
  bool get urgent => true;

  @override
  String get text {
    final coming = plan.onTheWay;
    final gone = switch (product.quantity) {
      <= 0 => 'Finished.',
      1 => 'The last one is kept aside.',
      final n => 'All $n are kept aside.',
    };
    return coming <= 0
        ? '$gone $_sells'
        : '$gone $coming ${coming == 1 ? 'is' : 'are'} on the way.';
  }

  @override
  String get badge =>
      plan.demand.buyNow ? 'Buy ${plan.demand.quantity}' : 'On its way';
  @override
  String get question => plan.demand.buyNow
      ? 'Order ${plan.demand.quantity} ${product.name}'
      : 'How many ${product.name} do I have and when will it finish?';
}

/// It is sold for less than it was bought for. Without the prices: Home is open
/// on the counter, where customers can read it.
class BelowCostTip extends ShopTip {
  const BelowCostTip(super.plan);

  @override
  double get weight => plan.perDay * (product.costPrice - product.sellingPrice);
  @override
  bool get urgent => true;
  @override
  String get text => 'You sell it for less than you pay for it.';
  @override
  String get badge => 'Check price';
  @override
  String get question => 'How much do I earn on each ${product.name}?';
}

/// What is left may be gone before the supplier can come, or is under the limit
/// the owner set.
class BuyTip extends ShopTip {
  const BuyTip(super.plan);

  @override
  double get weight => -plan.exactDays;
  @override
  bool get urgent => (plan.daysLeft ?? 0) <= 1;

  @override
  String get text {
    final limit = product.lowStockThreshold;
    final left = [
      '${product.availableQuantity} left',
      if (plan.onTheWay > 0) '${plan.onTheWay} on the way',
      if (plan.demand.buyAt == limit) 'your limit is $limit',
    ].join(', ');
    return '$left. $_sells';
  }

  @override
  String get badge => 'Buy ${plan.demand.quantity}';
  @override
  String get question => 'Order ${plan.demand.quantity} ${product.name}';
}

/// Some of it goes off before it can be sold, or already has.
class ExpiryTip extends ShopTip {
  const ExpiryTip(
    super.plan, {
    required this.units,
    required this.on,
    required this.days,
  });

  /// The alerts look as far ahead (`AlertScanConfig.expiryWarningDays`).
  static const int soonDays = 30;

  final int units;
  final DateTime on;

  /// Days until then. Below 0 it is over.
  final int days;

  /// [batches] of this product only, the first to go off in front.
  static ExpiryTip? of(
    ProductPlan plan,
    List<BatchModel> batches,
    DateTime now,
  ) {
    var newer = batches.fold(0, (n, b) => n + b.quantity);
    var older = 0;
    for (final batch in batches) {
      final days = AppDates.daysUntil(batch.expiryDate, now: now);
      if (days > soonDays) break;
      older += batch.quantity;
      newer -= batch.quantity;
      // A sale does not say which batch it came from. The oldest goes first, so
      // of those there is what the newer ones do not account for.
      final units = math.min(older, plan.product.quantity - newer);
      // What will be sold in time is nothing to look at.
      if (units > math.max(0, plan.perDay * days)) {
        return ExpiryTip(plan, units: units, on: batch.expiryDate, days: days);
      }
    }
    return null;
  }

  @override
  double get weight => -days.toDouble();
  @override
  bool get urgent => days <= 7;

  @override
  String get text {
    final day = AppDates.of('d MMM').format(on);
    if (days < 0) return '$units expired on $day.';
    final expire = '$units ${units == 1 ? 'expires' : 'expire'}';
    return days == 0 ? '$expire today.' : '$expire by $day. $_sells';
  }

  @override
  String get badge => switch (days) {
    < 0 => 'Expired',
    0 => 'Last day',
    1 => '1 day left',
    _ => '$days days left',
  };
  @override
  String get question => 'When does ${product.name} expire?';
}

/// One place has plenty of it while another, that sells it, is nearly out.
class MoveTip extends ShopTip {
  const MoveTip(
    super.plan, {
    required this.from,
    required this.to,
    required this.there,
    required this.left,
    required this.quantity,
    required this.weight,
  });

  /// How many days, with today, say what a place sells.
  static const int lately = 7;

  final String from;
  final String to;

  /// How many there are at [from] and at [to].
  final int there;
  final int left;
  final int quantity;

  /// How many are missing at [to].
  @override
  final double weight;

  /// [sold] is what went out of each place [lately].
  static MoveTip? of(ProductPlan plan, Map<String, int> sold) {
    final p = plan.product;
    var from = '', to = '';
    var there = 0, left = 0, missing = 0.0;
    for (final place in p.locationQuantities.keys.where(isShelf)) {
      final here = p.availableAtLocation(place);
      if (here > there) (from, there) = (place, here);
      // Nearly out: less than three days of what it sells. A store room sells
      // nothing, so it may be empty.
      final short = (sold[place] ?? 0) * 3 / lately - here;
      if (short > missing) (to, left, missing) = (place, here, short);
    }
    if (to.isEmpty) return null;
    // As much as it needs, and never so much that the other place has less.
    final needs = (sold[to]! * Demand.coverDays / lately - left).ceil();
    final quantity = math.min(needs, (there - left) ~/ 2);
    // Full from twice the limit, as on the bar of the product's own page.
    if (quantity < 1 || there < 2 * p.lowStockThreshold) return null;
    return MoveTip(
      plan,
      from: from,
      to: to,
      there: there,
      left: left,
      quantity: quantity,
      weight: missing,
    );
  }

  @override
  bool get urgent => left == 0;
  @override
  String get text =>
      '${left == 0 ? 'Finished' : '$left left'} at $to, $there at $from.';
  @override
  String get badge => 'Move $quantity';
  @override
  String get question => 'Move $quantity ${product.name} from $from to $to';
}

/// What Nova noticed: the worst of every kind first, then the second of each,
/// and so on, so that the first few never hide a whole kind.
///
/// Whoever does not see what goods cost ([seesCosts]) is not told that one is
/// sold below it. One tip for a product, the most useful one. What never sells is left out: it
/// has a page of its own, and a shop can have hundreds of those.
List<ShopTip> shopTips(
  StockPlan plan, {
  List<StockTransactionModel> transactions = const [],
  List<BatchModel> batches = const [],
  bool seesCosts = true,
  DateTime? now,
}) {
  final time = now ?? DateTime.now();
  final sold = <String, Map<String, int>>{};
  for (final t in transactions) {
    if (t.wentOut <= 0) continue;
    if (AppDates.daysUntil(t.date, now: time) <= -MoveTip.lately) continue;
    final places = sold[t.productId] ??= {};
    places[t.location] = (places[t.location] ?? 0) + t.wentOut;
  }
  final dated = <String, List<BatchModel>>{};
  for (final b in batches) {
    if (b.status != BatchStatus.active || b.quantity <= 0) continue;
    (dated[b.productId] ??= []).add(b);
  }
  for (final own in dated.values) {
    own.sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
  }

  ShopTip? tipFor(ProductPlan line) {
    final p = line.product;
    if (p.availableQuantity <= 0) return FinishedTip(line);
    if (seesCosts && p.sellsBelowCost) return BelowCostTip(line);
    if (line.demand.buyNow) return BuyTip(line);
    return ExpiryTip.of(line, dated[p.id] ?? const [], time) ??
        MoveTip.of(line, sold[p.id] ?? const {});
  }

  final tips = [
    for (final line in plan.lines)
      if (line.sells) ?tipFor(line),
  ];
  final kinds = <List<ShopTip>>[
    [...tips.whereType<FinishedTip>()],
    [...tips.whereType<BelowCostTip>()],
    [...tips.whereType<BuyTip>()],
    [...tips.whereType<ExpiryTip>()],
    [...tips.whereType<MoveTip>()],
  ];
  for (final kind in kinds) {
    kind.sort((a, b) {
      final worse = b.weight.compareTo(a.weight);
      return worse != 0 ? worse : a.product.name.compareTo(b.product.name);
    });
  }
  final longest = kinds.fold(0, (n, kind) => math.max(n, kind.length));
  return [
    for (var i = 0; i < longest; i++)
      for (final kind in kinds)
        if (i < kind.length) kind[i],
  ];
}
