import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/label_pdf_service.dart';

void main() {
  final day = DateTime(2026);
  final fridge = ProductModel(
    id: 'p1',
    name: 'Fridge',
    categoryId: 'c1',
    quantity: 3,
    sellingPrice: 128381.2,
    createdAt: day,
    updatedAt: day,
  );

  test('a price label is grouped for the shop currency', () {
    String price(String symbol) =>
        LabelPdfService.priceFor(fridge, LabelOptions(currencySymbol: symbol));
    expect(price('₹'), '₹1,28,381.20');
    expect(price(r'$'), r'$128,381.20');
  });

  test('a label with no symbol still groups its price', () {
    expect(
      LabelPdfService.priceFor(fridge, const LabelOptions()),
      '1,28,381.20',
    );
  });
}
