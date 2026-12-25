import 'dart:math' as math;

import '../models/next_price.dart';
import '../models/product_model.dart';
import '../services/stock_plan.dart';
import 'old_packs.dart';

/// Which price is changed.
enum PriceField {
  selling('sellingPrice', 'Selling price'),
  cost('costPrice', 'Buying price'),
  mrp('mrp', 'MRP');

  const PriceField(this.key, this.label);

  /// The name of the field in the database.
  final String key;
  final String label;

  double of(ProductModel p) => switch (this) {
    PriceField.selling => p.sellingPrice,
    PriceField.cost => p.costPrice,
    PriceField.mrp => p.mrp,
  };
}

/// How a new price is made round.
enum PriceRounding {
  none(0),
  half(0.5),
  one(1),
  five(5),
  ten(10),

  /// 29, 99, 149. Below 20 it is whole rupees: from 5 to 9 is no rounding.
  nine(10);

  const PriceRounding(this.step);

  final double step;

  double of(double raw) {
    if (this == nine && raw >= 20) return ((raw - 9) / 10).round() * 10 + 9;
    final step = this == nine ? 1.0 : this.step;
    return step == 0 ? _paise(raw) : _paise((raw / step).round() * step);
  }

  static double _paise(double raw) => (raw * 100).round() / 100;
}

/// What there is to know about a new price before it is saved.
enum PriceNote {
  /// More than the pack says. Not changed until somebody decides.
  aboveMrp,

  /// Written by hand, and so far from the old one that a figure is missing or
  /// one too many: 48 for 480.
  farOff,

  /// Sold for less than was paid.
  belowCost,

  /// It would be more, and stops at the price on the pack.
  stopsAtMrp,

  /// So much lower that nothing is left of it.
  nothingLeft,

  /// The change is smaller than what it is rounded to.
  tooSmall,

  /// There is no price to start from.
  noPrice,

  /// Rounding made it at least twice what was asked for: 5% on 10 is 1.
  jumps;

  /// Nothing happens to this one, although it was asked for.
  bool get staysPut => switch (this) {
    aboveMrp || nothingLeft || tooSmall || noPrice => true,
    _ => false,
  };
}

/// The price of one product before and after.
class NewPrice {
  const NewPrice(this.now, this.next, {this.note, this.typed = false});

  final double now;

  /// The same as [now] when it stays.
  final double next;
  final PriceNote? note;

  /// Written by hand, not worked out.
  final bool typed;

  bool get changes => (next - now).abs() >= 0.005;
}

/// New prices for many products: the same change for all, "up 5%", with single
/// ones typed over or left out.
class PricePlan {
  const PricePlan({
    required this.field,
    this.amount = 0,
    this.up = true,
    this.percent = true,
    this.rounding = PriceRounding.none,
    this.stopsAtMrp = true,
    this.followsMrp = true,
    this.typed = const {},
    this.newMrpToo = const {},
    this.leftOut = const {},
  });

  final PriceField field;
  final double amount;
  final bool up;

  /// [amount] is a percentage, not money.
  final bool percent;
  final PriceRounding rounding;

  /// Selling above the price on the pack is not allowed in India.
  final bool stopsAtMrp;

  /// What sells at the MRP goes on doing so when the MRP is a new one.
  final bool followsMrp;

  /// Prices written by hand, by product.
  final Map<String, double> typed;

  /// Whose MRP is the new selling price as well: the new packs say more.
  final Set<String> newMrpToo;
  final Set<String> leftOut;

  /// [cost] false: whoever asks may not know what was paid, so nothing is said
  /// about it.
  NewPrice of(ProductModel p, {bool cost = true}) {
    final now = field.of(p);
    if (leftOut.contains(p.id)) return NewPrice(now, now);
    PriceNote? loss(double next) {
      if (!cost || !p.hasCost || field == PriceField.cost) return null;
      // A lower MRP takes the selling price down with it.
      final sells = field == PriceField.mrp ? sellingWith(p, next) : next;
      return sells != p.sellingPrice && sells < p.costPrice - 0.005
          ? PriceNote.belowCost
          : null;
    }

    if (typed[p.id] case final next?) {
      final above =
          field == PriceField.selling &&
          stopsAtMrp &&
          p.mrp > 0 &&
          next > p.mrp + 0.005 &&
          !newMrpToo.contains(p.id);
      if (above) {
        return NewPrice(now, now, note: PriceNote.aboveMrp, typed: true);
      }
      final far =
          now > 0 && next > 0 && (next >= now * 2.5 || next <= now / 2.5);
      return NewPrice(
        now,
        next,
        note: far ? PriceNote.farOff : loss(next),
        typed: true,
      );
    }
    // An MRP stands on the pack. Nobody works one out.
    if (amount <= 0 || field == PriceField.mrp) return NewPrice(now, now);
    if (now <= 0) return NewPrice(now, now, note: PriceNote.noPrice);

    final by = percent ? now * amount / 100 : amount;
    final raw = up ? now + by : now - by;
    if (raw < 0.005) return NewPrice(now, now, note: PriceNote.nothingLeft);
    var next = rounding.of(raw);
    // Rounding a small price to the nearest five must not make it free.
    if (next <= 0) next = PriceRounding.none.of(raw);
    // Nor turn "higher" into lower: 11 and 5% is not 10.
    if (up ? next < now : next > now) next = now;
    final most = field == PriceField.selling && stopsAtMrp && p.mrp > 0
        ? p.mrp
        : double.infinity;
    if (next > most + 0.005) {
      // One that is above already comes down to it, or stays.
      return NewPrice(
        now,
        up && now > most ? now : most,
        note: PriceNote.stopsAtMrp,
      );
    }
    if ((next - now).abs() < 0.005) {
      return NewPrice(now, now, note: PriceNote.tooSmall);
    }
    final note =
        loss(next) ??
        ((next - now).abs() >= by * 2 - 0.005 ? PriceNote.jumps : null);
    return NewPrice(now, next, note: note);
  }

  /// What [p] sells for once its MRP is [mrp]: along with it, or down to it.
  double sellingWith(ProductModel p, double mrp) {
    if (!p.hasPrice || mrp <= 0) return p.sellingPrice;
    if (stopsAtMrp && p.sellingPrice > mrp + 0.005) return mrp;
    final atMrp = p.mrp > 0 && (p.sellingPrice - p.mrp).abs() < 0.005;
    return followsMrp && atMrp ? mrp : p.sellingPrice;
  }

  /// The fields to write for [p], as the database has it now. Null leaves it.
  Map<String, Object?>? patch(ProductModel p) {
    final price = of(p, cost: false);
    final fields = <String, Object?>{
      if (price.changes) field.key: price.next,
      if (field == PriceField.selling &&
          newMrpToo.contains(p.id) &&
          typed.containsKey(p.id) &&
          !leftOut.contains(p.id))
        PriceField.mrp.key: typed[p.id],
      if (field == PriceField.mrp && price.changes)
        if (sellingWith(p, price.next) case final selling
            when (selling - p.sellingPrice).abs() >= 0.005)
          PriceField.selling.key: selling,
    };
    return fields.isEmpty ? null : fields;
  }

  /// The new packs say more, and old ones are still on the shelf. Whoever pays
  /// ₹12 for a pack with ₹10 on it comes back with it.
  bool waits(ProductModel p) {
    final fields = patch(p);
    final selling = fields?[PriceField.selling.key];
    return fields != null &&
        fields.containsKey(PriceField.mrp.key) &&
        selling is double &&
        oldPacksWait(p, selling);
  }

  /// As [patch], but where old packs are on the shelf the new price waits until
  /// they are sold.
  Map<String, Object?>? patchOldFirst(ProductModel p, DateTime since) {
    final fields = patch(p);
    if (fields == null || !waits(p)) return fields;
    return {
      NextPrice.field: NextPrice(
        selling: fields[PriceField.selling.key]! as double,
        mrp: fields[PriceField.mrp.key]! as double,
        old: p.shelfQuantity,
        since: since,
      ).toMap(),
    };
  }

  /// "Parle up 5%", "Snacks, new MRP": how it stands in the list of what was
  /// changed. Named after what the products have in common.
  String title(Iterable<ProductModel> products, String symbol) {
    String? shared(String Function(ProductModel) of) {
      final names = {for (final p in products) of(p).trim()};
      return names.length == 1 && names.single.isNotEmpty ? names.single : null;
    }

    final whose = shared((p) => p.company) ?? shared((p) => p.categoryName);
    final much = PriceRounding.none.of(amount);
    final digits = much == much.roundToDouble()
        ? much.toStringAsFixed(0)
        : much.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
    final by = percent ? '$digits%' : '$symbol$digits';
    final way = '${up ? 'up' : 'down'} $by';
    final byHand = amount <= 0;
    return switch (field) {
      PriceField.selling =>
        byHand
            ? '${whose ?? ''}${whose == null ? 'New' : ', new'} prices'
            : '${whose ?? 'Prices'} $way',
      PriceField.cost =>
        byHand
            ? '${whose ?? ''}${whose == null ? 'New' : ', new'} buying prices'
            : whose == null
            ? 'Buying prices $way'
            : '$whose, buying prices $way',
      PriceField.mrp => whose == null ? 'New MRP' : '$whose, new MRP',
    };
  }
}

/// How much more, or less, a month brings with these prices, as things sell now.
///
/// Null when nobody can say: none of them has sold since the shop writes it
/// down. It is a check as well: whoever types 50 for 5 sees ten times as much.
double? monthlyEffect(
  Iterable<(ProductModel, double by)> changes,
  StockPlan plan,
) {
  var sum = 0.0;
  var sells = false;
  for (final (product, by) in changes) {
    final perDay = plan[product.id]?.perDay ?? 0;
    if (perDay <= 0) continue;
    sells = true;
    sum += perDay * 30 * by;
  }
  return sells ? sum : null;
}

/// A sum nobody should take to the rupee: 1,913 is 1,900.
double roughly(double sum) {
  final size = sum.abs();
  if (size < 10) return sum.roundToDouble();
  final step = math.pow(10, size.floor().toString().length - 2).toDouble();
  return (sum / step).round() * step;
}

/// Prices a shop would pick for something bought at [cost]: 10, 20 and 30
/// percent more, made round, and never above [mrp].
List<double> priceIdeas(double cost, {double mrp = 0}) {
  final ideas = <double>{};
  if (cost > 0) {
    for (final part in const [1.1, 1.2, 1.3]) {
      final raw = cost * part;
      final step = raw < 20 ? 1 : (raw < 500 ? 5 : 10);
      final idea = (raw / step).ceil() * step.toDouble();
      if (mrp <= 0 || idea <= mrp) ideas.add(idea);
    }
  }
  if (mrp > 0) ideas.add(mrp);
  return ideas.toList();
}
