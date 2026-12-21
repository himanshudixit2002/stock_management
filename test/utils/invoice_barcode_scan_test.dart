import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/utils/invoice_barcode_scan.dart';

ProductModel _product({
  required String id,
  required String name,
  String barcode = '',
}) {
  final now = DateTime(2026, 1, 1);
  return ProductModel(
    id: id,
    name: name,
    categoryId: 'cat-1',
    quantity: 10,
    barcode: barcode,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  final catalog = [
    _product(id: 'p1', name: 'Tea', barcode: '890-123-456'),
    _product(id: 'p2', name: 'Sugar', barcode: '111222'),
    _product(id: 'p3', name: 'No barcode'),
  ];

  test('matches a SKU by barcode, including compacted punctuation', () {
    expect(findProductByBarcodeScan(catalog, '890123456')?.id, 'p1');
    expect(findProductByBarcodeScan(catalog, '890-123-456')?.id, 'p1');
  });

  test('does not treat a product name as a barcode match', () {
    expect(findProductByBarcodeScan(catalog, 'Tea'), isNull);
  });

  test('returns null when no SKU matches', () {
    expect(findProductByBarcodeScan(catalog, '000'), isNull);
    expect(findProductByBarcodeScan(catalog, '  '), isNull);
  });

  test('finds an already-added invoice line for auto-increment', () {
    expect(indexOfInvoiceLineForProduct(['p1', 'p2'], 'p2'), 1);
    expect(indexOfInvoiceLineForProduct(['p1', null], 'p3'), -1);
  });
}
