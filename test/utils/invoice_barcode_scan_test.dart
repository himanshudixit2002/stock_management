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
    expect(productsWithBarcode(catalog, '890123456').single.id, 'p1');
    expect(productsWithBarcode(catalog, '890-123-456').single.id, 'p1');
  });

  test('does not treat a product name as a barcode match', () {
    expect(productsWithBarcode(catalog, 'Tea'), isEmpty);
  });

  test('finds nothing when no SKU matches', () {
    expect(productsWithBarcode(catalog, '000'), isEmpty);
    expect(productsWithBarcode(catalog, '  '), isEmpty);
  });

  test('two products with one code are both found, so one can be chosen', () {
    final twice = [
      ...catalog,
      _product(id: 'p4', name: 'Tea, big pack', barcode: '890123456'),
    ];
    expect(productsWithBarcode(twice, '890123456').map((p) => p.id), [
      'p1',
      'p4',
    ]);
  });

  test('finds an already-added invoice line for auto-increment', () {
    expect(indexOfInvoiceLineForProduct(['p1', 'p2'], 'p2'), 1);
    expect(indexOfInvoiceLineForProduct(['p1', null], 'p3'), -1);
  });
}
