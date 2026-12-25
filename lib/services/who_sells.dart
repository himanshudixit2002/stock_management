import '../models/product_model.dart';
import '../models/vendor_model.dart';
import 'buy_lists.dart';

/// Who most likely sells [product], the best guess first.
///
/// Whoever brings the other things of the same company, then of the same
/// category, then most of what is in the shop. A supplier of soap from one
/// company nearly always has its toothpaste too.
List<VendorModel> likelySuppliers(
  ProductModel product,
  Iterable<ProductModel> others,
  Map<String, VendorModel> suppliers, {
  int most = 3,
}) {
  final company = product.company.trim().toLowerCase();
  final votes = <String, (int, int, int)>{};
  for (final other in others) {
    if (other.id == product.id) continue;
    final supplier = BuyLists.supplierOf(other, suppliers);
    if (supplier.isEmpty) continue;
    final (byCompany, byCategory, inAll) = votes[supplier] ?? (0, 0, 0);
    final sameCompany =
        company.isNotEmpty && other.company.trim().toLowerCase() == company;
    final sameCategory =
        product.categoryId.isNotEmpty && other.categoryId == product.categoryId;
    votes[supplier] = (
      byCompany + (sameCompany ? 1 : 0),
      byCategory + (sameCategory ? 1 : 0),
      inAll + 1,
    );
  }
  final ranked = [
    for (final supplier in suppliers.values)
      if (supplier.isActive) (supplier, votes[supplier.id] ?? (0, 0, 0)),
  ];
  ranked.sort((a, b) {
    final (company: ac, category: aa, all: al) = _named(a.$2);
    final (company: bc, category: ba, all: bl) = _named(b.$2);
    if (ac != bc) return bc - ac;
    if (aa != ba) return ba - aa;
    if (al != bl) return bl - al;
    return a.$1.name.toLowerCase().compareTo(b.$1.name.toLowerCase());
  });
  return [for (final (supplier, _) in ranked.take(most)) supplier];
}

({int company, int category, int all}) _named((int, int, int) votes) =>
    (company: votes.$1, category: votes.$2, all: votes.$3);

/// Who has brought [product] before, besides [notFrom], the last one first: they
/// can be asked when that one has none.
List<VendorModel> otherSellers(
  ProductModel product,
  Map<String, VendorModel> suppliers, {
  required String notFrom,
}) {
  final never = DateTime(2000);
  final days = {
    // Without a day it is from before the days were kept.
    for (final id in [
      ...product.vendorPrices.keys,
      product.lastVendorId,
      product.preferredVendorId,
    ])
      id: product.vendorPriceDays[id] ?? never,
  };
  final sellers = [
    for (final id in days.keys)
      if (id != notFrom)
        if (suppliers[id] case final supplier? when supplier.isActive) supplier,
  ];
  return sellers..sort((a, b) {
    final byDay = days[b.id]!.compareTo(days[a.id]!);
    return byDay != 0
        ? byDay
        : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
}
