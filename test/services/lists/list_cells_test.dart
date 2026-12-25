import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/lists/list_cells.dart';
import 'package:stock_management/services/lists/sheet_file.dart';

SheetCell _text(String text) => SheetCell(text);
SheetCell _number(double number) =>
    SheetCell(plainFigure(number), number: number);
SheetCell _percent(double number) =>
    SheetCell('${plainFigure(number * 100)}%', number: number, percent: true);

void main() {
  test('money, however it is written', () {
    for (final (written, value) in [
      ('120', 120.0),
      ('Rs.120', 120.0),
      ('Rs. 1,20,000.50', 120000.5),
      ('₹ 38', 38.0),
      ('38/-', 38.0),
      ('38 rupees', 38.0),
      ('१२०', 120.0),
      ('₹८.६०', 8.6),
      ('12,50', 12.5),
      ('1,200', 1200.0),
      ('.50', 0.5),
      ('45/kg', 45.0),
      ('38 (12 pcs)', 38.0),
      // Two prices, no price, less than nothing.
      ('10-12', null),
      ('10/12', null),
      ('10,12', null),
      ('-5', null),
      ('(5)', null),
      ('call', null),
      ('5%', null),
      ('', null),
    ]) {
      expect(moneyIn(_text(written)), value, reason: written);
    }
    expect(moneyIn(null), isNull);
    expect(moneyIn(_number(33.200000000000003)), 33.2);
    expect(moneyIn(_number(-1)), isNull);
    expect(moneyIn(_percent(0.18)), isNull);
    expect(moneyIn(SheetCell('1/2/2025', day: DateTime(2025, 2))), isNull);
  });

  test('how many, and of what', () {
    for (final (written, count, unit, loose) in [
      ('12', 12.0, '', 0),
      ('12 pcs', 12.0, 'pcs', 0),
      ('12 Nos.', 12.0, 'pcs', 0),
      ('10 box', 10.0, 'box', 0),
      ('1,200', 1200.0, '', 0),
      ('12.5 kg', 12.5, 'kg', 0),
      ('2 dozen', 24.0, 'pcs', 0),
      ('2 box 5 pcs', 2.0, 'box', 5),
      ('२४ पीस', 24.0, 'pcs', 0),
      ('~50', 50.0, '', 0),
      ('-7', -7.0, '', 0),
      ('nil', 0.0, '', 0),
      ('0', 0.0, '', 0),
    ]) {
      final got = countIn(_text(written));
      expect(got?.count, count, reason: written);
      expect(got?.unit, unit, reason: written);
      expect(got?.loose, loose, reason: written);
    }
    for (final written in ['5+1', '10x12', '10-12', 'some', '12 abc', '']) {
      expect(countIn(_text(written)), isNull, reason: written);
    }
  });

  test('GST, however it is written, and never 0 for an empty cell', () {
    for (final (cell, rate) in [
      (null, null),
      (_text('NA'), null),
      (_text('-'), null),
      (_number(0), 0.0),
      (_text('0'), 0.0),
      (_text('0%'), 0.0),
      (_text('Nil'), 0.0),
      (_text('Exempt'), 0.0),
      (_number(5), 5.0),
      (_text('18'), 18.0),
      (_text('18%'), 18.0),
      (_text('GST 18'), 18.0),
      (_text('GST@18%'), 18.0),
      (_text('IGST 18%'), 18.0),
      (_text('CGST 9% + SGST 9%'), 18.0),
      (_number(0.18), 18.0),
      (_percent(0.18), 18.0),
      (_number(0.05), 5.0),
      (_number(0.03), 3.0),
      (_number(0.4), 40.0),
      // There is no 25%.
      (_number(0.25), 0.25),
      (_percent(0.0025), 0.25),
      (_number(0.0025), 0.25),
      (_text('0.25%'), 0.25),
      (_number(3), 3.0),
      (_number(40), 40.0),
      (_number(1.5), 1.5),
      (_number(12), 12.0),
      (_percent(0.28), 28.0),
    ]) {
      final got = gstIn(cell);
      expect(got.rate, rate, reason: '$cell');
      expect(got.strange, isFalse, reason: '$cell');
    }
    expect(gstIn(_number(12)).isOld, isTrue);
    expect(gstIn(_number(28)).isOld, isTrue);
    expect(gstIn(_number(18)).isOld, isFalse);
    // Half a rate, a price in the wrong column, a word.
    for (final cell in [
      _number(9),
      _number(2.5),
      _number(39.2),
      _text('abc'),
      _text('5/12'),
    ]) {
      expect(gstIn(cell).rate, isNull, reason: '$cell');
      expect(gstIn(cell).strange, isTrue, reason: '$cell');
    }
    expect(gstIn(_number(9), half: true).rate, 18);
    expect(gstIn(_text('2.5%'), half: true).rate, 5);
    expect(gstIn(_percent(0.025), half: true).rate, 5);
  });

  test('codes get back what Excel took from them', () {
    for (final (cell, code) in [
      (_text('8901030704833'), '8901030704833'),
      (_number(8901030704833), '8901030704833'),
      (_text("'8901030704833"), '8901030704833'),
      (_text('8901030704833.0'), '8901030704833'),
      (_text('8901 0307 04833'), '8901030704833'),
      // The zero in front of an American code.
      (_text('12345678905'), '012345678905'),
      (_text('LUX-100'), 'LUX-100'),
      (_text('NA'), ''),
      (_text('N/A'), ''),
      (_text('-'), ''),
      (_text('0'), ''),
      (_number(0), ''),
      (_text('none'), ''),
      (null, ''),
    ]) {
      expect(codeIn(cell).code, code, reason: '$cell');
      expect(codeIn(cell).cut, isFalse, reason: '$cell');
    }
    expect(codeIn(_text('8.90123E+12')).code, '');
    expect(codeIn(_text('8.90123E+12')).cut, isTrue);
    for (final (cell, hsn) in [
      (_text('0402'), '0402'),
      (_number(402), '0402'),
      (_number(90230), '090230'),
      (_text('3401 11 10'), '34011110'),
      (_text('HSN 1905'), '1905'),
      (_text('x'), ''),
      (_text('123456789'), ''),
    ]) {
      expect(hsnIn(cell), hsn, reason: '$cell');
    }
  });

  test('who owes whom', () {
    for (final (cell, amount, theyOwe) in [
      (_text('450'), 450.0, null),
      (_text('450 Dr'), 450.0, true),
      (_text('1,250.50 Dr.'), 1250.5, true),
      (_text('300 Cr'), 300.0, false),
      (_text('-300'), 300.0, null),
      (_text('(300)'), 300.0, null),
      (_text('₹ -300'), 300.0, null),
      (_text('udhar 90'), 90.0, null),
      (_text('advance 90'), 90.0, false),
      (_text('लेना 90'), 90.0, true),
      (_number(450), 450.0, null),
      (_number(-300), 300.0, null),
      (_number(0), 0.0, null),
    ]) {
      final got = balanceIn(cell);
      expect(got?.amount, amount, reason: '$cell');
      expect(got?.theyOwe, theyOwe, reason: '$cell');
    }
    // Below nought is the other way round than the rest of the list, whichever
    // way that is.
    for (final cell in [_text('-300'), _text('(300)'), _number(-300)]) {
      expect(balanceIn(cell)!.minus, isTrue, reason: '$cell');
    }
    expect(balanceIn(_text('300 Cr'))!.minus, isFalse);
    // Open in the usual way: a customer owes it, and to a supplier the shop.
    for (final cell in ['udhar 90', '90 baki', 'बाक़ी 90']) {
      expect(balanceIn(_text(cell))!.open, isTrue, reason: cell);
    }
    expect(balanceIn(_text('90'))!.open, isFalse);
    expect(balanceIn(_text('ask Ramesh')), isNull);
    expect(balanceIn(null), isNull);
  });

  test('a formula sign loses the apostrophe our files put before it', () {
    expect(wordsIn(_text("'-1.25")), '-1.25');
    expect(wordsIn(_text("'=x")), '=x');
    expect(wordsIn(_text("'n Sync")), "'n Sync");
  });

  test('a unit in the words of the shop', () {
    const shop = ['pcs', 'kg', 'pack', 'Box'];
    for (final (written, unit) in [
      ('Nos.', 'pcs'),
      ('PCS', 'pcs'),
      ('pkt', 'pack'),
      ('box', 'Box'),
      ('Kgs', 'kg'),
      ('dozen', 'pcs'),
      ('Btl', 'bottle'),
      ('Quintal', 'Quintal'),
      ('', ''),
    ]) {
      expect(shopUnit(written, shop), unit, reason: written);
    }
  });
}
