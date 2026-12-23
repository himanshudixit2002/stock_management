import '../models/product_model.dart';

/// What the stock on hand is worth, as one figure that can be trusted.
///
/// Reports add it up from what was paid. The video walk and the quick ways of
/// adding a product do not ask for a buying price, so a shop full of goods read
/// "₹0". Where a price paid is missing, the whole is counted at selling prices
/// instead and says so: adding the two kinds together would mean nothing.
class StockWorth {
  const StockWorth(this.amount, {required this.atSellingPrice});

  factory StockWorth.of(Iterable<ProductModel> products) {
    var cost = 0.0;
    var selling = 0.0;
    var unknown = false;
    for (final p in products) {
      if (p.quantity <= 0) continue;
      cost += p.totalCostValue;
      selling += p.totalStockValue;
      if (p.costPrice <= 0) unknown = true;
    }
    // Without selling prices either, what was paid is all there is.
    return unknown && selling > 0
        ? StockWorth(selling, atSellingPrice: true)
        : StockWorth(cost, atSellingPrice: false);
  }

  final double amount;
  final bool atSellingPrice;

  String get label =>
      atSellingPrice ? 'Stock value at selling price' : 'Total stock value';
}
