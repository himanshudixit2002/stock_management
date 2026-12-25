import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/invoice_model.dart';
import '../services/goods_sums.dart';
import 'parse_helpers.dart';

/// What one piece cost the shop, and what the supplier charges for one. The
/// same two as `GoodsSums.priceOf` works out for a delivery: ten paid and one
/// free cost the money of ten over eleven, and the next ten cost as much as
/// these ten.
typedef PiecePrice = ({double cost, double charged});

/// The [PiecePrice] of each product on a supplier's [bill], by product id.
///
/// Discounts on the line and on the whole bill count, rounding the total to a
/// rupee does not.
///
/// [withGst] is how the shop writes its buying prices. [free] are pieces that
/// came free and are not on the bill. Products without a price are left out.
Map<String, PiecePrice> pieceCosts(
  InvoiceModel bill, {
  required bool withGst,
  Map<String, int> free = const {},
}) {
  final beforeDiscount = bill.items
      .where((line) => line.quantity > 0)
      .fold(0.0, (all, line) => all + line.lineTaxable);
  final kept = beforeDiscount <= 0
      ? 1.0
      : 1 - bill.invoiceDiscount / beforeDiscount;
  final taxed = bill.taxEnabled && bill.totalTax > 0;

  final money = <String, double>{};
  final pieces = <String, int>{};
  final paidFor = <String, int>{};
  for (final line in bill.items) {
    if (line.productId.isEmpty || line.quantity <= 0) continue;
    final rate = taxed && line.taxRate > 0 ? 1 + line.taxRate / 100 : 1.0;
    final charged = line.lineTaxable * kept;
    final paid = bill.taxInclusive == withGst
        ? charged
        : withGst
        ? charged * rate
        : charged / rate;
    money[line.productId] = (money[line.productId] ?? 0) + paid;
    pieces[line.productId] = (pieces[line.productId] ?? 0) + line.quantity;
    if (paid > 0) {
      paidFor[line.productId] = (paidFor[line.productId] ?? 0) + line.quantity;
    }
  }
  return {
    for (final MapEntry(key: id, value: paid) in money.entries)
      if (paid > 0.004)
        id: (
          cost: GoodsSums.each(paid, pieces[id]! + (free[id] ?? 0)),
          charged: GoodsSums.each(paid, paidFor[id]!),
        ),
  };
}

/// What a price of [supplierId] changes on [product]: what the supplier charged
/// and when, and the buying price of the product.
///
/// [cost] is what one piece cost, null or 0 when nobody knows it, and [charged]
/// what the supplier asks for one when that is another number. A paper that is
/// older than the last price tells nothing new: the buying price is the last
/// one paid, whenever it is typed in.
Map<String, Object?> supplierPricePatch(
  Map<String, dynamic> product, {
  required String supplierId,
  required double? cost,
  required DateTime day,
  double? charged,
}) {
  if (cost == null || cost <= 0) return const {};
  final days = {
    for (final MapEntry(:key, :value) in safeMap(
      product['vendorPriceDays'],
    ).entries)
      key: safeTimestamp(value),
  };
  bool isNews(DateTime? last) =>
      last == null ||
      !DateTime(
        day.year,
        day.month,
        day.day,
      ).isBefore(DateTime(last.year, last.month, last.day));

  final last = days.values.fold<DateTime?>(
    null,
    (latest, at) => latest == null || at.isAfter(latest) ? at : latest,
  );
  final own = supplierId.isNotEmpty && isNews(days[supplierId]);
  return {
    if (own) ...{
      'vendorPrices': {
        ...safeMap(product['vendorPrices']),
        supplierId: charged ?? cost,
      },
      'vendorPriceDays': {
        for (final MapEntry(:key, :value) in days.entries)
          key: Timestamp.fromDate(value),
        supplierId: Timestamp.fromDate(day),
      },
      ...priceBeforeThis(product, supplierId, charged ?? cost),
    },
    if (isNews(last) &&
        (safeDouble(product['costPrice']) - cost).abs() >= 0.005)
      'costPrice': cost,
  };
}

/// What [supplierId] charged for [product] until now, when [price] is another one:
/// "₹149, before ₹142" on the page of the supplier.
Map<String, Object?> priceBeforeThis(
  Map<String, dynamic> product,
  String supplierId,
  double price,
) {
  final old = safeDouble(safeMap(product['vendorPrices'])[supplierId]);
  return old <= 0 || (old - price).abs() < 0.005
      ? const {}
      : {
          'vendorPricesBefore': {
            ...safeMap(product['vendorPricesBefore']),
            supplierId: old,
          },
        };
}
