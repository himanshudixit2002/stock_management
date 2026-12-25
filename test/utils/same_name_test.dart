import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_type_presets.dart';
import 'package:stock_management/services/shop_scan/spoken_name.dart';
import 'package:stock_management/utils/same_name.dart';

void main() {
  test('one name written in two ways', () {
    for (final (a, b) in const [
      ('Biscuit', 'biscuits '),
      ('Tata', 'TATA'),
      ('H.P.', 'HP'),
      ('Britannia', 'Brittania'),
      ('Cadbury', 'Cadburry'),
      ('Cadbury', 'Cadbery'),
      ('Haldiram', "Haldiram's"),
      ('Johnson & Johnson', 'Johnson and Johnson'),
      ('Cold Drinks', 'Colddrink'),
      ('Glass', 'Glasses'),
      ('Brush', 'Brushes'),
      ('Stationery', 'Stationary'),
      ('Nestle', 'Nestlé'),
      ('Himalaya', 'Himalya'),
      ('Personal Care', 'Persnoal Care'),
      ('बिस्कुट', 'बिस्कुट '),
      ('बिस्कुट', 'Biskut'),
      ('Godown', 'godown'),
    ]) {
      expect(looksSame(a, b), isTrue, reason: '$a / $b');
      expect(looksSame(b, a), isTrue, reason: '$b / $a');
    }
  });

  test('two names', () {
    for (final (a, b) in const [
      ('Godown 1', 'Godown 2'),
      ('500 ml', '50 ml'),
      ('XL', 'XXL'),
      ('S', 'M'),
      ('Men', 'Women'),
      ('Boys', 'Toys'),
      ('Parle', 'Pearl'),
      ('Soap', 'Soup'),
      ('Rice', 'Ice'),
      ('Pens', 'Pans'),
      ('Shop', 'Shop Floor'),
      ('Hair Care', 'Skin Care'),
      ('Hair Care', 'Hair Oil'),
      ('Biscuits', ''),
      ('साबुन', 'शैंपू'),
    ]) {
      expect(looksSame(a, b), isFalse, reason: '$a / $b');
    }
  });

  test('kinds of goods in Hindi and in English are one, makers are not', () {
    expect(looksSame('Chai', 'Tea', goods: true), isTrue);
    expect(looksSame('Biskut', 'Biscuits', goods: true), isTrue);
    expect(looksSame('Chai', 'Tea'), isFalse);
    expect(looksSame('Atta', 'Maida', goods: true), isFalse);
  });

  test('nobody is asked about names that are all different', () {
    final starters = {
      for (final kind in kShopTypePresets) ...kind.categories,
    }.toList();
    expect(lookalikes(starters, goods: true), isEmpty);

    final makers = knownBrands.where((b) => b.length > 2).toList();
    expect(lookalikes(makers), isEmpty);
  });

  test('the name that is meant', () {
    const makers = ['Tata', 'Britannia', 'Parle'];
    expect(sameNameIn(makers, ' TATA'), 'Tata');
    expect(sameNameIn(makers, 'Brittania'), 'Britannia');
    expect(sameNameIn(makers, 'Sunfeast'), isNull);
    // Its own letters go before what only looks like it.
    expect(
      sameNameIn(const ['Brittania', 'Britannia'], 'britannia'),
      'Britannia',
    );
  });
}
