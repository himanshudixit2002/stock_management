import '../models/product_model.dart';

/// Which price a [PriceChange] moves.
enum PriceField {
  selling('sellingPrice', 'Selling price'),
  cost('costPrice', 'Buying price');

  const PriceField(this.key, this.label);

  /// The name of the field in the database.
  final String key;
  final String label;

  double of(ProductModel p) =>
      this == PriceField.selling ? p.sellingPrice : p.costPrice;
}

/// The same change to the price of many products: "up 5%", "down ₹2".
class PriceChange {
  const PriceChange({
    required this.field,
    required this.amount,
    required this.up,
    required this.percent,
    this.roundTo = 0,
  });

  final PriceField field;
  final double amount;
  final bool up;

  /// [amount] is a percentage, not money.
  final bool percent;

  /// 1 for whole rupees, 5 for the nearest five, 0 to leave the paise.
  final double roundTo;

  /// The new price, or null when this product has none to change or would end at
  /// nothing.
  double? apply(ProductModel product) {
    final now = field.of(product);
    if (now <= 0 || amount <= 0) return null;
    final by = percent ? now * amount / 100 : amount;
    final raw = up ? now + by : now - by;
    if (raw <= 0) return null;
    var next = roundTo > 0
        ? (raw / roundTo).round() * roundTo
        : (raw * 100).round() / 100;
    // Rounding a small price to the nearest five must not make it free.
    if (next <= 0) next = (raw * 100).round() / 100;
    return next;
  }

  /// New prices by product id. Products left as they are do not appear.
  Map<String, double> plan(Iterable<ProductModel> products) {
    final result = <String, double>{};
    for (final p in products) {
      final next = apply(p);
      if (next != null && (next - field.of(p)).abs() >= 0.005) {
        result[p.id] = next;
      }
    }
    return result;
  }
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
