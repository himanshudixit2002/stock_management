import '../models/delivery.dart';
import '../models/invoice_model.dart';
import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import '../models/vendor_model.dart';
import '../utils/supplier_prices.dart';

/// What one piece cost at a supplier on a day.
typedef PaidPrice = ({String productId, double price, DateTime day});

/// Somebody else who gave it for less, and when.
typedef CheaperSeller = ({VendorModel supplier, double price, DateTime day});

/// One thing the shop buys from a supplier: what it costs there now, and what it
/// was before that.
class BoughtHere {
  const BoughtHere({
    required this.product,
    this.price,
    this.day,
    this.before,
    this.cheaper,
  });

  final ProductModel product;

  /// What one piece cost the last time. Null when nobody wrote it down.
  final double? price;
  final DateTime? day;

  /// The last price that was another one.
  final double? before;
  final CheaperSeller? cheaper;

  /// How much dearer it is than before, less than nothing when it is cheaper.
  double get moved => price == null || before == null ? 0 : price! - before!;
}

/// Every price that is known to have been paid to [supplierId], from their [bills]
/// and from the lists that came.
List<PaidPrice> pricesPaid(
  String supplierId, {
  required Iterable<InvoiceModel> bills,
  required Iterable<PurchaseOrderModel> orders,
  required bool costsHaveGst,
}) => [
  for (final bill in bills)
    if (bill.vendorId == supplierId &&
        bill.isPurchase &&
        !bill.isDraft &&
        !bill.isCancelled)
      for (final MapEntry(key: id, value: paid) in pieceCosts(
        bill,
        withGst: costsHaveGst,
      ).entries)
        (
          productId: id,
          price: paid.charged,
          day: bill.supplierBillDate ?? bill.invoiceDate,
        ),
  for (final order in orders)
    if (order.vendorId == supplierId &&
        order.receivedDate != null &&
        order.status != POStatus.cancelled)
      for (final line in order.items)
        if (line.receivedQuantity > 0 && line.unitPrice > 0)
          (
            productId: line.productId,
            price: line.unitPrice,
            day: order.receivedDate!,
          ),
];

/// An old price is not a price: so long somebody else counts as cheaper.
const int freshPriceDays = 60;

/// What the shop buys from [supplierId], what came last in front. [paid] is what
/// [pricesPaid] knows.
List<BoughtHere> boughtFrom(
  String supplierId, {
  required Iterable<ProductModel> products,
  required List<PaidPrice> paid,
  required Map<String, VendorModel> suppliers,
  required DateTime now,
}) {
  final byProduct = <String, List<PaidPrice>>{};
  for (final one in paid) {
    (byProduct[one.productId] ??= []).add(one);
  }
  final all = [
    for (final product in products)
      if (product.preferredVendorId == supplierId ||
          product.lastVendorId == supplierId ||
          product.vendorPrices.containsKey(supplierId) ||
          byProduct.containsKey(product.id))
        _bought(
          product,
          supplierId,
          (byProduct[product.id] ?? [])..sort((a, b) => b.day.compareTo(a.day)),
          suppliers,
          now,
        ),
  ];
  return all..sort((a, b) {
    final (x, y) = (a.day, b.day);
    if (x != null && y != null && x != y) return y.compareTo(x);
    if ((x == null) != (y == null)) return x == null ? 1 : -1;
    return a.product.name.toLowerCase().compareTo(b.product.name.toLowerCase());
  });
}

BoughtHere _bought(
  ProductModel product,
  String supplierId,
  List<PaidPrice> newestFirst,
  Map<String, VendorModel> suppliers,
  DateTime now,
) {
  final written = product.vendorPrices[supplierId] ?? 0;
  final price = written > 0 ? written : newestFirst.firstOrNull?.price;
  final day =
      product.vendorPriceDays[supplierId] ?? newestFirst.firstOrNull?.day;
  bool isOther(double old) =>
      old > 0 && price != null && (old - price).abs() >= 0.005;
  // Written down with the last price. From before that was done, their bills know.
  final kept = product.vendorPricesBefore[supplierId] ?? 0;
  final onPaper = newestFirst
      .where(
        (one) => isOther(one.price) && (day == null || !one.day.isAfter(day)),
      )
      .firstOrNull;
  CheaperSeller? cheaper;
  for (final MapEntry(key: id, value: other) in product.vendorPrices.entries) {
    final seller = suppliers[id];
    final at = product.vendorPriceDays[id];
    if (id == supplierId || seller == null || !seller.isActive) continue;
    if (price == null || other <= 0 || other > price - 0.005) continue;
    if (at == null || now.difference(at).inDays > freshPriceDays) continue;
    if (cheaper == null || other < cheaper.price) {
      cheaper = (supplier: seller, price: other, day: at);
    }
  }
  return BoughtHere(
    product: product,
    price: price,
    day: day,
    before: isOther(kept) ? kept : onPaper?.price,
    cheaper: cheaper,
  );
}

/// Something that is over: a list that came or was called off, or goods that came
/// without a list.
class EarlierVan {
  const EarlierVan.list(PurchaseOrderModel this.order) : delivery = null;
  const EarlierVan.goods(Delivery this.delivery) : order = null;

  final PurchaseOrderModel? order;
  final Delivery? delivery;

  DateTime get day => switch (order) {
    final order? => order.receivedDate ?? order.updatedAt,
    null => delivery!.at,
  };
}

/// The lists that are over and the [deliveries] that belong to none, newest first.
List<EarlierVan> earlierVans(
  Iterable<PurchaseOrderModel> lists,
  Iterable<Delivery> deliveries,
) {
  final listed = {for (final order in lists) order.id};
  return [
    for (final order in lists) EarlierVan.list(order),
    for (final delivery in deliveries)
      if (!delivery.takenBack && !listed.contains(delivery.orderId))
        EarlierVan.goods(delivery),
  ]..sort((a, b) => b.day.compareTo(a.day));
}

/// What the goods that came on [order] cost, as far as the prices on it are known.
/// Free ones cost nothing, and a broken one stands on their bill all the same.
double worthOf(PurchaseOrderModel order) => order.items.fold(
  0,
  (sum, line) =>
      sum +
      (line.receivedQuantity - line.freeQuantity + line.brokenQuantity) *
          line.unitPrice,
);

/// How many pieces were asked for on [orders], and how many of them came.
({int asked, int came}) piecesOn(Iterable<PurchaseOrderModel> orders) {
  var (asked, came) = (0, 0);
  for (final order in orders) {
    if (order.status == POStatus.cancelled || order.status == POStatus.draft) {
      continue;
    }
    for (final line in order.items) {
      asked += line.asked;
      came += line.receivedQuantity;
    }
  }
  return (asked: asked, came: came);
}
