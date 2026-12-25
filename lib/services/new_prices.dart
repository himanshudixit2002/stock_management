import '../models/goods_in.dart';
import '../models/product_model.dart';
import '../utils/goods_count.dart';
import '../utils/parse_helpers.dart';
import 'goods_sums.dart';

/// A product that costs something else than the last time, and what could be done
/// about it.
class NewPrice {
  const NewPrice({
    required this.product,
    required this.was,
    required this.now,
    required this.ideas,
  });

  /// As it was before the goods came.
  final ProductModel product;
  final double was;
  final double now;

  /// Other selling prices, at most three, the lowest first.
  final List<double> ideas;

  double get sells => product.sellingPrice;
  double get earns => GoodsSums.paise(sells - now);
  double get earned => GoodsSums.paise(sells - was);
}

/// What came at another price than before, the ones that lose the most first.
///
/// "Oil went up, change your price?" is worth asking at one moment: when the new
/// price stands on the paper in their hand. Weeks later it was a report nobody
/// opened, and the oil was sold for less than it cost.
List<NewPrice> newPrices(GoodsIn goods, Map<String, ProductModel> before) {
  final lines = <String, List<GoodsLine>>{};
  for (final line in goods.lines) {
    lines.putIfAbsent(line.productId, () => []).add(line);
  }
  return [
    for (final MapEntry(key: id, value: of) in lines.entries)
      if (before[id] case final product?
          when product.costPrice > 0 && product.sellingPrice > 0)
        if (GoodsSums.priceOf(of, goods.tax) case final price?
            when (price.cost - product.costPrice).abs() >= 0.005)
          NewPrice(
            product: product,
            was: product.costPrice,
            now: price.cost,
            ideas: sellingIdeas(
              was: product.costPrice,
              now: price.cost,
              sells: product.sellingPrice,
              mrp: product.mrp,
              loose: isByTheGram(product.baseUnit),
            ),
          ),
  ]..sort((a, b) => a.earns.compareTo(b.earns));
}

/// Something that came and has no selling price: what it is called, what it cost
/// (0 where nobody typed it), and what the pack says.
typedef WithoutPrice = ({
  String id,
  String name,
  double cost,
  double mrp,
  ProductModel? product,
});

/// What came and nobody has said yet what it is sold for. At the counter it would
/// stop the first customer who wants one.
List<WithoutPrice> withoutSellingPrice(
  GoodsIn goods,
  Map<String, ProductModel> before,
) {
  final found = <String, WithoutPrice>{};
  for (final line in goods.lines) {
    final id = line.productId;
    final product = before[id];
    final made = goods.newThings[id];
    if (line.good <= 0 || found.containsKey(id)) continue;
    if (product == null && made == null || (product?.hasPrice ?? false))
      continue;
    if (made != null && safeDouble(made['sellingPrice']) > 0) continue;
    final mine = [
      for (final other in goods.lines)
        if (other.productId == id) other,
    ];
    found[id] = (
      id: id,
      name: line.name,
      cost: GoodsSums.priceOf(mine, goods.tax)?.cost ?? product?.costPrice ?? 0,
      mrp: product?.mrp ?? safeDouble(made?['mrp']),
      product: product,
    );
  }
  return found.values.toList();
}

/// The next round price from [value] on: a packet for ₹14.20 goes to 14.50, one for
/// ₹121.30 to 122, one for ₹421 to 425.
double roundPrice(double value, {bool loose = false}) {
  if (loose) return roundPrice(value * 1000) / 1000;
  final step = value < 2
      ? 0.05
      : value < 20
      ? 0.5
      : value < 200
      ? 1.0
      : 5.0;
  final round = (value / step - 1e-9).ceil() * step;
  return (round * 100).round() / 100;
}

/// Whether [unit] is so small that a price is said for a thousand of it: the
/// kilo, and not the gram.
bool isByTheGram(String unit) => fairCount(unit, 1000) == 1;

/// What it could be sold for now: the same rupees kept, the same share kept, or
/// what the pack says. Round numbers, never above [mrp], never below cost, and
/// never what it is sold for already.
///
/// [loose]: the price is for a gram or a millilitre, and nobody says that one. It
/// is made round for the kilo.
List<double> sellingIdeas({
  required double was,
  required double now,
  required double sells,
  double mrp = 0,
  bool loose = false,
}) {
  double round(double value) => roundPrice(value, loose: loose);
  bool sensible(double idea) =>
      idea > now + 0.005 &&
      (mrp <= 0 || idea <= mrp + 0.005) &&
      (idea - sells).abs() >= 0.005 &&
      // Cheaper goods may be sold for less, dearer ones not.
      (now <= was || idea > sells);
  final ideas = [
    round(now + (sells - was)),
    if (was > 0) round(now * sells / was),
  ].where(sensible).toList()..sort();
  return [
    for (final (i, idea) in ideas.indexed)
      // ₹162 and ₹163 are one idea, and the MRP is a better one than ₹1 below it.
      if ((i == 0 || idea > ideas[i - 1] * 1.015) &&
          (mrp <= 0 || idea < mrp / 1.015))
        idea,
    if (mrp > 0 && sensible(mrp)) mrp,
  ];
}
