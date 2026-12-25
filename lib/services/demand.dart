import 'dart:math' as math;

/// How fast something sells, when to buy it again, and how much.
///
/// The same sums as `rag_backend/demand.py`, so that Nova and the app's own
/// pages never say different things about one product. Both have to get every
/// example in `rag_backend/demand_cases.json` right, so change the two together.
/// How it was chosen: `docs/superpowers/specs/2026-12-25-ai-rebuild-design.md`.
///
/// 1. **Recent days count more.** A sale a month ago has half the say of one
///    yesterday. When the last days run well ahead of that, half of it is
///    believed.
/// 2. **A day with an empty shelf says nothing** about how much people want.
/// 3. **Buy when what is left might not last** until the supplier comes: enough
///    for 97 of 100 such stretches, going by how much the sales jump about.
class Demand {
  const Demand({
    this.perDay = 0,
    this.spread = 0,
    this.daysLeft,
    this.buyAt = 0,
    this.buyNow = false,
    this.quantity = 0,
  });

  static const int lookBackDays = 120;
  static const double halfLifeDays = 30;
  static const double quickHalfLifeDays = 5;

  /// For a supplier whose delivery time nobody wrote down. Too low costs far
  /// more than too high: an empty shelf loses the sale, an early order only
  /// waits.
  static const int unknownLeadDays = 5;
  static const int coverDays = 10;

  /// Every product starts with this limit, so it says nothing about what the
  /// owner wants.
  static const int untouchedLimit = 10;

  /// Unsold for this long, it is not running out, whatever is left of it.
  static const int settledAfterDays = 21;

  /// An order this many days overdue is not coming any more; somebody forgot to
  /// close it. Counted as on its way, it would keep a finished product off the
  /// list for good.
  static const int forgottenOrderDays = 14;

  final double perDay;

  /// How much the sales jump about: the variance of a day's sales.
  final double spread;

  /// Null when it does not sell, so it cannot run out.
  final int? daysLeft;

  /// Time to buy once this many are left, or fewer.
  final int buyAt;
  final bool buyNow;

  /// How many to buy, in whole packs. 0 unless [buyNow].
  final int quantity;

  /// [sold] and [hadStock] are the whole days the shop has known the product
  /// for, newest first, without today: half a day looks like a slow one.
  /// [usualLimit] is what the shop's settings give a new product.
  factory Demand.judge(
    List<int> sold,
    List<bool> hadStock,
    int available, {
    int leadDays = 0,
    int limit = untouchedLimit,
    int usualLimit = untouchedLimit,
    int onTheWay = 0,
    int pack = 1,
  }) {
    final days = math.min(sold.length, lookBackDays);
    var (rate, spread) = _weighed(sold, hadStock, days, halfLifeDays);
    final (quick, quickSpread) = _weighed(
      sold,
      hadStock,
      days,
      quickHalfLifeDays,
    );
    if (rate > 0 && quick > rate) {
      rate = (rate + quick) / 2;
      spread = math.max(spread, quickSpread);
    }
    spread = math.max(spread, rate);

    final chosen = limit > 0 && limit != untouchedLimit && limit != usualLimit;
    final int coming = math.max(0, available) + math.max(0, onTheWay);
    if (rate <= 0) {
      // Nothing to go by. A limit the owner set is what they want; the one it
      // came with only speaks for a product that has not had time to sell. And
      // a limit of none asks for nothing.
      final speaks = chosen || limit > 0 && days < settledAfterDays;
      final buy = speaks && coming <= limit;
      return Demand(
        daysLeft: available <= 0 ? 0 : null,
        buyAt: speaks ? limit : 0,
        buyNow: buy,
        quantity: buy ? _wholePacks(math.max(1, limit * 2 - coming), pack) : 0,
      );
    }

    final wait = (leadDays > 0 ? leadDays : unknownLeadDays) + 1;
    var buyAt = enoughFor(rate * wait, spread * wait, 0.97);
    if (chosen) buyAt = math.max(buyAt, limit);
    final buy = coming <= buyAt;
    var quantity = 0;
    if (buy) {
      final until = wait + coverDays;
      final target = math.max(
        enoughFor(rate * until, spread * until, 0.90),
        buyAt + 1,
      );
      quantity = _wholePacks(math.max(1, target - coming), pack);
    }
    return Demand(
      perDay: rate,
      spread: spread,
      daysLeft: available <= 0 ? 0 : (available / rate + 1e-9).truncate(),
      buyAt: buyAt,
      buyNow: buy,
      quantity: quantity,
    );
  }

  /// The units that cover [share] (0.90 or 0.97) of all stretches that sell
  /// [mean] on average.
  ///
  /// Shop sales are lumpy: many days with none, then five at once. A negative
  /// binomial has that shape; far from zero it is as good as a normal curve.
  static int enoughFor(double mean, double variance, double share) {
    if (mean <= 0) return 0;
    final wide = math.max(variance, mean * 1.0001);
    if (mean > 60) {
      final z = switch (share) {
        0.97 => 1.8808,
        0.90 => 1.2816,
        _ => throw ArgumentError.value(share, 'share'),
      };
      return (mean + z * math.sqrt(wide) - 1e-9).ceil();
    }
    final k = math.min(mean * mean / (wide - mean), 1e6);
    final p = k >= 1e6 ? k / (k + mean) : mean / wide;
    var chance = math.pow(p, k).toDouble();
    var covered = chance;
    var units = 0;
    while (covered < share && units < 400) {
      units++;
      chance *= (k + units - 1) / units * (1 - p);
      covered += chance;
    }
    return units;
  }

  /// Sales per day, and whether there was anything to sell, newest day first.
  ///
  /// [moves] is `{days ago: (sold, change in stock)}`. The stock of each evening
  /// is worked out backwards from what is there now.
  static ({List<int> sold, List<bool> hadStock}) daysOf(
    Map<int, (int sold, int change)> moves, {
    required int onHand,
    required int daysKnown,
  }) {
    final days = math.max(0, math.min(daysKnown, lookBackDays));
    final sold = List<int>.filled(days, 0);
    final hadStock = List<bool>.filled(days, false);
    // Tonight's stock, taken back over today's moves, is last night's.
    var evening = onHand - (moves[0]?.$2 ?? 0);
    for (var ago = 1; ago <= days; ago++) {
      final (units, change) = moves[ago] ?? (0, 0);
      final morning = evening - change;
      sold[ago - 1] = units;
      hadStock[ago - 1] = units > 0 || morning > 0 || evening > 0;
      evening = morning;
    }
    return (sold: sold, hadStock: hadStock);
  }

  /// Average and variance of a day's sales, over the days with something on the
  /// shelf. Every [halfLife] days back, a day has half the say.
  static (double mean, double variance) _weighed(
    List<int> sold,
    List<bool> hadStock,
    int days,
    double halfLife,
  ) {
    final step = math.pow(0.5, 1 / halfLife);
    var weight = 1.0, total = 0.0, mean = 0.0, square = 0.0;
    for (var i = 0; i < days; i++) {
      if (hadStock[i]) {
        total += weight;
        mean += weight * sold[i];
        square += weight * sold[i] * sold[i];
      }
      weight *= step;
    }
    if (total <= 0) return (0, 0);
    mean /= total;
    return (mean, math.max(0, square / total - mean * mean));
  }

  static int _wholePacks(int units, int pack) =>
      pack <= 1 ? units : (units / pack).ceil() * pack;
}
