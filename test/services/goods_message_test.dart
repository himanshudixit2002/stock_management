import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/goods_message.dart';

/// What stands around the goods in the message of a supplier.
void main() {
  List<String> names(String text) => [
    for (final line in GoodsMessage.of(text).list.lines) line.name,
  ];

  test('a whole message: only the goods are goods', () {
    final message = GoodsMessage.of('''
Namaste ji 🙏
Aaj ka maal:
Bill no. 4471   
Date 24/12/26
1. Glucose biscuits 10 box 1920
2) Salted peanuts 200g - 48 pcs @ 31
* Mango drink 5 peti
Toothpaste 2 box + 1 free 1320

Total items 4
Old balance 1,200
GST 5% 210
Total 7,500
Grand total: Rs 7,710/-
Thank you
9876543210''');
    expect(message.list.lines, hasLength(4));
    expect((message.total, message.billNumber), (7710, '4471'));
    expect(message.free, {8: (count: 1, inBoxes: null)});
    expect(
      message.saidIn(message.list.lines.last),
      'Toothpaste 2 box + 1 free 1320',
    );
  });

  test('the foot of it, however it is written', () {
    for (final (foot, total) in [
      ('Total 7,500', 7500.0),
      ('TOTAL = 7500/-', 7500.0),
      ('Total amount : ₹ 1,07,500.50', 107500.5),
      ('Net amt Rs.880', 880.0),
      ('*Grand Total* - 7500 only', 7500.0),
      ('Bill amount 990', 990.0),
      ('कुल ₹७५०', 750.0),
      ('kul 750 rs', 750.0),
    ]) {
      expect(GoodsMessage.of('salt 10 pcs\n$foot').total, total, reason: foot);
      expect(names('salt 10 pcs\n$foot'), ['salt'], reason: foot);
    }
  });

  test('their number', () {
    for (final (line, number) in [
      ('Bill no. 4471', '4471'),
      ('Invoice #GST/26-27/118', 'GST/26-27/118'),
      ('Challan: 88', '88'),
      ('Tax invoice no INV-0042', 'INV-0042'),
    ]) {
      final message = GoodsMessage.of('$line\nsalt 10 pcs');
      expect(message.billNumber, number, reason: line);
      expect(message.list.lines, hasLength(1), reason: line);
    }
  });

  test('goods that look like something else stay goods', () {
    for (final line in [
      'Pan masala 10 box',
      'Date syrup 5 pcs',
      'Tel 15 kg 2 pcs',
      'Bill book 2 pcs 40',
      'Colgate Total 10 pcs 120',
      'Ram bandhu papad 10 pcs',
      'Good Day 5 box',
      'Order book 10 pcs',
      'Discount coupon 5 pcs',
      'Sugar free gold 10 pcs',
    ]) {
      expect(
        GoodsMessage.of('$line\nsalt 10 pcs').list.lines,
        hasLength(2),
        reason: line,
      );
    }
  });

  test('a thing without a number is asked about, and not thrown away', () {
    expect(
      names('Haldiram bhujia\nsalt 10 pcs\nlux soap'),
      contains('lux soap'),
    );
  });

  test('one line is never a message', () {
    expect(GoodsMessage.of('total 500').total, isNull);
    expect(GoodsMessage.of('good day').saysGoods, isFalse);
    expect(GoodsMessage.of('good day 5 box').saysGoods, isTrue);
  });

  test('what is free', () {
    for (final (line, rest, count, inBoxes) in [
      ('maggi 10+1 box', 'maggi 10 box', 1, null),
      ('maggi 10 + 1', 'maggi 10', 1, null),
      ('maggi 10 box + 1 box free', 'maggi 10 box', 1, true),
      ('maggi 10 box 2 pcs free 480', 'maggi 10 box 480', 2, false),
      ('maggi 24 pcs (2 free)', 'maggi 24 pcs ()', 2, null),
      ('मैगी 10 पेटी 1 फ्री', 'मैगी 10 पेटी', 1, null),
    ]) {
      final message = GoodsMessage.of(line);
      expect(message.free[1], (count: count, inBoxes: inBoxes), reason: line);
      expect(
        message.list.lines.single.count,
        GoodsMessage.of(rest).list.lines.single.count,
        reason: line,
      );
    }
    for (final line in ['2 sugar free biscuits 10 pcs', 'oil 5% +12% gst']) {
      expect(GoodsMessage.of(line).free, isEmpty, reason: line);
    }
  });

  test('nothing at all', () {
    expect(GoodsMessage.of('').saysGoods, isFalse);
    expect(GoodsMessage.of('🙏🙏\n\n').saysGoods, isFalse);
    expect(GoodsMessage.of('Thank you\nji').list.lines, isEmpty);
  });
}
