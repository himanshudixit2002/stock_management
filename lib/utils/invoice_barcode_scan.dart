import '../models/product_model.dart';
import 'product_search.dart';

/// Every catalog product whose stored barcode matches [scannedRaw].
///
/// More than one means that a code was saved on two products. Which of them is
/// in the hand, only the person holding it can say.
///
/// Matching uses the same barcode rules as Fast POS and the scanner
/// (`890-123` equals `890123`). Name-only hits are ignored so a typed
/// product name cannot add the wrong SKU at the counter.
List<ProductModel> productsWithBarcode(
  List<ProductModel> products,
  String scannedRaw,
) {
  final scan = scannedRaw.trim();
  if (scan.isEmpty) return const [];
  return [
    for (final product in products)
      if (productMatchesBarcodeScan(product, scan)) product,
  ];
}

/// Index of an invoice line already holding [productId], or `-1`.
int indexOfInvoiceLineForProduct(List<String?> productIds, String productId) {
  if (productId.isEmpty) return -1;
  return productIds.indexWhere((id) => id == productId);
}
