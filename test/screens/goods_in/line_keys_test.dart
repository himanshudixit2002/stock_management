import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/goods_draft.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/screens/goods_in/line_keys.dart';
import 'package:stock_management/services/goods_sums.dart';

DraftLine line({int inBox = 24, Count paid = const Count()}) =>
    DraftLine(id: 'l', productId: 'lux', name: 'Lux', inBox: inBox, paid: paid);

/// Presses keys as they are printed: figures, `<` back, `.` point, `b` box,
/// `p` pieces, `+` some loose ones, `f` free, `x` broken, `m` missing, `₹` price.
LineKeys press(LineKeys keys, String all) {
  for (final key in all.split('')) {
    keys = switch (key) {
      '<' => keys.back(),
      '.' => keys.point(),
      'b' => keys.unit(boxes: true),
      'p' => keys.unit(boxes: false),
      '+' => keys.addLoose(),
      'f' => keys.goTo(Slot.free),
      'x' => keys.goTo(Slot.broken),
      'm' => keys.goTo(Slot.missing),
      '₹' => keys.goTo(Slot.price),
      _ => keys.figure(int.parse(key)),
    };
  }
  return keys;
}

String said(LineKeys k) => LineKeys.wordsOf(k.line, k.count);

void main() {
  group('how many', () {
    for (final (what, keys, words, pieces) in [
      ('pieces', '24', '24 pcs', 24),
      ('boxes', 'b2', '2 box', 48),
      // The number goes along: nobody types it twice.
      ('24, and it says box: they meant pieces', 'b24p', '24 pcs', 24),
      ('2, and it says pcs: they meant boxes', '2b', '2 box', 48),
      ('two boxes and six loose ones', 'b2+6', '2 box 6 pcs', 54),
      ('and the six were wrong', 'b2+6<', '2 box', 48),
      ('back over the loose ones into the boxes', 'b2+6<<<', '0 pcs', 0),
      ('a wrong figure taken back', '25<4', '24 pcs', 24),
      ('nothing', '', '0 pcs', 0),
      ('zero', '000', '0 pcs', 0),
      ('zero first', '012', '12 pcs', 12),
      ('more than anybody counts', '999999999', '99999 pcs', 99999),
    ]) {
      test(what, () {
        final k = press(LineKeys(line()), keys);
        expect(said(k), words);
        expect(k.line.paid.pieces(24), pieces);
      });
    }

    test('it opens in boxes when it came in boxes the last time', () {
      expect(said(press(LineKeys(line(), inBoxes: true), '3')), '3 box');
      expect(
        said(press(LineKeys(line(inBox: 1), inBoxes: true), '3')),
        '3 pcs',
        reason: 'there is no box',
      );
    });

    test('the first figure takes the place of what stood there', () {
      final k = LineKeys(line(paid: const Count(boxes: 2)));
      expect(said(k), '2 box');
      expect(said(press(k, '5')), '5 box');
      expect(said(press(k, '<')), '0 pcs');
    });

    test('something without a tick gets one when it is counted', () {
      final k = press(LineKeys(line().copyWith(came: false)), '7');
      expect((k.line.came, k.line.pieces), (true, 7));
    });
  });

  group('free, broken and missing ones', () {
    test('10 + 1 are boxes when the ten are', () {
      final k = press(LineKeys(line()), 'b10f1');
      expect(k.line.toLine().paid, 240);
      expect(k.line.toLine().free, 24);
    });

    test('and pieces when they are', () {
      final k = press(LineKeys(line()), '10f1');
      expect((k.line.toLine().paid, k.line.toLine().free), (10, 1));
    });

    test('things break one by one', () {
      final k = press(LineKeys(line()), 'b2x3m1');
      final l = k.line.toLine();
      expect((l.broken, l.missing, l.good), (3, 1, 44));
      expect(k.problem, isNull);
    });

    test('no more can be missing than there were', () {
      expect(press(LineKeys(line()), '2x3').problem, contains('Only 2 pcs'));
      expect(press(LineKeys(line()), 'x3').problem, contains('Write first'));
      expect(press(LineKeys(line()), '2f1x3').problem, isNull);
    });
  });

  group('the price', () {
    for (final (what, keys, text, amount) in [
      ('for a piece', '24₹12.5', '12.5', 300.0),
      ('for a box', 'b2₹b96', '96', 192.0),
      ('two places, no more', '10₹1.999', '1.99', 19.9),
      ('point first', '10₹.5', '0.5', 5.0),
      ('two points', '10₹1..5', '1.5', 15.0),
      ('zero is no price', '10₹0', '0', null),
      ('taken back again', '10₹12<<', '', null),
      ('very long', '1₹123456789', '1234567', 1234567.0),
    ]) {
      test(what, () {
        final k = press(LineKeys(line()), keys);
        expect((k.priceText, k.line.amount), (text, amount));
      });
    }

    test('for all of it, whatever the number is', () {
      final k = press(LineKeys(line()), '11₹450').pricePer(PriceFor.all);
      expect(k.line.amount, 450);
      expect(k.line.each, 40.909091);
    });

    test('changing the unit keeps the figures', () {
      final k = press(LineKeys(line()), 'b2₹b96p');
      expect((k.line.price, k.line.amount), (96, 96 * 48));
    });
  });

  group('the same line for another product', () {
    ProductModel product(int inBox) => ProductModel(
      id: 'dove',
      name: 'Dove',
      categoryId: '',
      quantity: 0,
      unitsPerPack: inBox,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    // It used to keep the 48 pieces, which are four boxes of the other one.
    test('two boxes stay two boxes', () {
      final two = press(LineKeys(line()), 'b2').line;
      final other = two.onto(product(12));
      expect(LineKeys.wordsOf(other, other.paid), '2 box');
      expect(other.toLine().paid, 24);
    });

    test('and are two pieces of something without boxes', () {
      final two = press(LineKeys(line()), 'b2₹b96').line;
      final other = two.onto(product(1));
      expect((other.toLine().paid, other.per), (2, PriceFor.piece));
      expect(other.amount, 192);
    });
  });

  group('a number that looks like a slip', () {
    for (final (typed, last, odd) in [
      ('99999', 24, true),
      ('99999', 0, true),
      ('240', 24, true),
      ('48', 24, false),
      ('230', 24, false),
      ('90', 2, false),
      ('999', 0, false),
    ]) {
      test('$typed after $last', () {
        final words = press(LineKeys(line()), typed).oddBeside(last);
        expect(words != null, odd, reason: words);
      });
    }
  });

  group('the total of a bill', () {
    AmountKeys type(String all) {
      var k = const AmountKeys('');
      for (final key in all.split('')) {
        k = switch (key) {
          '<' => k.back(),
          '.' => k.point(),
          _ => k.figure(int.parse(key)),
        };
      }
      return k;
    }

    for (final (keys, value, shown) in [
      ('4180', 4180.0, '₹4,180'),
      ('124500', 124500.0, '₹1,24,500'),
      ('4180.5', 4180.5, '₹4,180.5'),
      ('4180.', 4180.0, '₹4,180.'),
      ('41800<', 4180.0, '₹4,180'),
      ('', null, '₹'),
      ('0', null, '₹0'),
      ('.5', 0.5, '₹0.5'),
    ]) {
      test(keys.isEmpty ? 'nothing' : keys, () {
        final k = type(keys);
        expect((k.value, k.shown('₹')), (value, shown));
      });
    }
  });
}
