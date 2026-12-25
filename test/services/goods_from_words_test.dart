import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/goods_draft.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/goods_from_words.dart';
import 'package:stock_management/services/goods_message.dart';
import 'package:stock_management/services/goods_sums.dart';

import '../helpers/goods_shop.dart';

final parle = shopProduct('parle', 'Parle-G 70g', inBox: 24, cost: 4);
final parleBig = shopProduct('parleBig', 'Parle-G 800g', cost: 62);
final maggi = shopProduct('maggi', 'Maggi Noodles 70g', inBox: 48, cost: 12);
final atta = shopProduct('atta', 'Aashirvaad Atta 5kg', cost: 240);
final tata = shopProduct('tata', 'Tata Salt 1kg', inBox: 25, cost: 22);
final soap = shopProduct('soap', 'Blue Soap');

void main() {
  final shop = [parle, parleBig, maggi, atta, tata, soap];
  var ids = 0;
  List<DraftLine> read(
    String text, {
    Set<String> usual = const {},
    List<ProductModel>? products,
  }) => goodsFromWords(
    GoodsMessage.of(text),
    products: products ?? shop,
    usual: usual,
    newId: () => 'l${ids++}',
    lastPrice: (p) => p.costPrice > 0 ? p.costPrice : null,
  );
  (String, int, PriceFor, double?) short(DraftLine l) =>
      (l.productId, l.pieces, l.per, l.price);

  group('one line, as people write it', () {
    for (final (text, id, pieces, price, per) in [
      // The number nobody explains is what ten boxes come to.
      ('Maggi Noodles 2 box 1152', 'maggi', 96, 1152.0, PriceFor.all),
      // Here it is the price of one, and there of a box.
      ('Maggi noodles 24 pcs 12.50', 'maggi', 24, 12.5, PriceFor.piece),
      ('maggi noodles 2 box 576', 'maggi', 96, 576.0, PriceFor.box),
      ('Tata salt 1 box @ 550', 'tata', 25, 550.0, PriceFor.box),
      ('Aashirvaad atta 5kg 10 pcs rs 245', 'atta', 10, 245.0, PriceFor.piece),
      ('tata salt 50 pcs total 1100', 'tata', 50, 1100.0, PriceFor.all),
      // Two numbers without a word: how many, then what it costs.
      ('tata salt 50 22', 'tata', 50, 22.0, PriceFor.piece),
      ('tata salt 50 1100', 'tata', 50, 1100.0, PriceFor.all),
      // A thing without any price yet: the end of the line is its sum.
      ('blue soap 20 pcs 300', 'soap', 20, 300.0, PriceFor.all),
      ('blue soap 20 pcs rs 15', 'soap', 20, 15.0, PriceFor.piece),
    ]) {
      test(text, () {
        final line = read(text).single;
        expect(short(line), (id, pieces, per, price));
      });
    }

    test('only a name and how many', () {
      expect(short(read('tata salt 30').single), (
        'tata',
        30,
        PriceFor.piece,
        null,
      ));
      expect(read('maggi noodles 3 box').single.paid, const Count(boxes: 3));
    });

    test('a box with the number in it', () {
      final line = read('tata salt 3 peti (25)').single;
      expect(line.paid, const Count(boxes: 3));
      expect(line.pieces, 75);
    });

    test('ten boxes of something without boxes are not ten pieces', () {
      final line = read('blue soap 10 box').single;
      expect((line.productId, line.pieces), ('soap', 0));
      expect(line.said, 'blue soap 10 box');
    });
  });

  group('which product', () {
    test('two could be meant: nobody guesses', () {
      final line = read('parle g 10 box 960').single;
      expect(line.productId, '');
      expect(line.name.toLowerCase(), contains('parle'));
      expect(
        productsFor(line.name, shop).map((p) => p.id),
        containsAll(['parle', 'parleBig']),
      );
    });

    test('the one they bring goes first', () {
      final line = read('parle g 10 box 960', usual: {'parle'}).single;
      expect(short(line), ('parle', 240, PriceFor.all, 960.0));
    });

    test('the size says which', () {
      expect(whichProduct('Parle G 800g', shop)?.id, 'parleBig');
      expect(whichProduct('PARLE-G 70G', shop)?.id, 'parle');
    });

    test('something that is in no list keeps its name', () {
      final line = read('Haldiram bhujia 12 pcs 480').single;
      expect((line.productId, line.pieces), ('', 12));
      expect(line.name.toLowerCase(), contains('bhujia'));
    });
  });

  test('a whole message', () {
    final lines = read(
      'Sharma ji ka maal\n'
      '1. Tata salt - 2 box @ 550\n'
      '2. Maggi noodles - 48 pcs @ 12.5\n'
      '3. Aashirvaad atta 5kg - 10 pcs @ 245\n'
      '4. Haldiram bhujia - 12 pcs @ 40\n',
    );
    expect(lines.map((l) => (l.productId, l.pieces, l.amount)), [
      ('tata', 50, 1100.0),
      ('maggi', 48, 600.0),
      ('atta', 10, 2450.0),
      ('', 12, 480.0),
    ]);
  });
}
