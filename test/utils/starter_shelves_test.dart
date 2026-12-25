import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_type_presets.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/utils/product_hints.dart';

void main() {
  List<CategoryModel> shelves(Iterable<String> names) => [
    for (final name in names)
      CategoryModel(id: name, name: name, createdAt: DateTime(2026)),
  ];

  String? guess(String product, List<CategoryModel> among) =>
      likelyCategories(product, const [], among).firstOrNull?.name;

  test('the first products of a new shop find their shelf', () {
    for (final (kind, goods) in const [
      (
        'kirana',
        {
          'Aashirvaad Atta 5kg': 'Atta & dal',
          'Basmati Rice loose': 'Atta & dal',
          'Tata Salt 1kg': 'Atta & dal',
          'Fortune Sunflower Oil 1L': 'Oil & masala',
          'MDH Garam Masala': 'Oil & masala',
          'Parle-G 70g': 'Biscuits & namkeen',
          'Maggi Noodles': 'Biscuits & namkeen',
          'Red Label Tea 250g': 'Tea & cold drinks',
          'Thums Up 750ml': 'Tea & cold drinks',
          'Amul Milk 500ml': 'Milk & bread',
          'Lux Soap': 'Soap & shampoo',
          'Colgate 200g': 'Soap & shampoo',
          'Surf Excel 1kg': 'Washing & cleaning',
          'Agarbatti Sandal': 'Pooja',
          'बिस्कुट': 'Biscuits & namkeen',
        },
      ),
      (
        'pharmacy',
        {
          'Dolo 650 Tablet': 'Tablets',
          'Cough Syrup 100ml': 'Syrups',
          'Eye Drops': 'Creams & drops',
          'Cotton Bandage': 'Bandage & surgical',
          'Pampers Diapers M': 'Baby',
        },
      ),
      (
        'hardware',
        {
          'Claw Hammer': 'Tools',
          'LED Bulb 9W': 'Wires & switches',
          'PVC Pipe 1 inch': 'Pipes & taps',
          'Wood Screw 2 inch': 'Nails & screws',
          'Wall Primer 4L': 'Paint',
        },
      ),
      ('electronics', {'USB Cable': 'Chargers & cables'}),
      ('stationery', {'Gel Pen Blue': 'Pens & pencils'}),
    ]) {
      final among = shelves(shopTypePresetById(kind)!.categories);
      goods.forEach((product, shelf) {
        expect(guess(product, among), shelf, reason: '$kind: $product');
      });
    }
  });

  test('a shop with the names from before is guessed for as before', () {
    final among = shelves(const [
      'Staples',
      'Snacks',
      'Beverages',
      'Dairy',
      'Personal Care',
      'Household',
    ]);
    expect(guess('Aashirvaad Atta 5kg', among), 'Staples');
    expect(guess('Parle-G 70g', among), 'Snacks');
    expect(guess('Red Label Tea', among), 'Beverages');
    expect(guess('Amul Milk', among), 'Dairy');
    expect(guess('Lux Soap', among), 'Personal Care');
    expect(guess('Harpic 500ml', among), 'Household');
  });

  test('a shelf the shop does not have yet has a name too', () {
    for (final (name, shelf) in const [
      ('Parle-G 70g', 'Biscuits & namkeen'),
      ('Tea Biscuit 200g', 'Biscuits & namkeen'),
      ('Coconut Hair Oil', 'Soap & shampoo'),
      ('Mustard Oil 1L', 'Oil & masala'),
      ('Brand New Thing', null),
      ('', null),
    ]) {
      expect(usualShelfOf(name), shelf, reason: name);
    }
  });

  test('no starter shelf names a state, or is there twice', () {
    for (final kind in kShopTypePresets) {
      expect(
        {for (final c in kind.categories) c.toLowerCase()},
        hasLength(kind.categories.length),
        reason: kind.id,
      );
      for (final state in ['Fast', 'Slow', 'New Arrival', 'Best Sell']) {
        expect(
          kind.categories.where((c) => c.startsWith(state)),
          isEmpty,
          reason: kind.id,
        );
      }
      expect(kind.defaultLocation, isNot('Main'), reason: kind.id);
    }
  });
}
