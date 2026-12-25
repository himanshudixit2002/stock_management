import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/supplier_answer.dart';
import 'package:stock_management/utils/supplier_message.dart';

/// What suppliers write back, and what the app makes of it.

AskedThing _asked(
  int number,
  String name,
  int asked, {
  double? last,
  int each = 1,
  String box = 'box',
  String unit = 'pcs',
}) => AskedThing(
  number: number,
  asked: asked,
  lastPrice: last,
  product: ProductModel(
    id: 'p$number',
    name: name,
    categoryId: '',
    quantity: 3,
    baseUnit: unit,
    packUnit: each > 1 ? box : '',
    unitsPerPack: each,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  ),
);

/// What a shop had asked Gupta ji for.
final _list = [
  _asked(1, 'Fortune Sunflower Oil 1 L', 24, last: 142, each: 12),
  _asked(2, 'Tata Salt 1 kg', 20, last: 22, unit: 'packet'),
  _asked(3, 'Britannia Good Day Biscuit 60 g', 10, last: 45),
  _asked(4, 'Lux Soap 100 g', 24, last: 30),
  _asked(5, 'Red Label Tea 250 g', 6, last: 118),
  _asked(6, 'Sugar 1 kg', 10, last: 42),
  _asked(7, 'Aashirvaad Atta 5 kg', 25, last: 265),
  _asked(8, 'Maggi Noodles 70 g', 192, last: 11.5, each: 48),
  _asked(9, 'Surf Excel 1 kg', 12, last: 130),
  _asked(10, 'Parle-G 800 g', 72, last: 78, each: 24, box: 'carton'),
];

final _now = DateTime(2026, 12, 25, 11);

/// "3 no, 5 yes ₹110, 8 = 96": a `?` where somebody has to look.
String _short(SupplierAnswer answer) => [
  for (final line in answer.said)
    [
          '${line.thing.number}',
          switch (line.says) {
            TheySay.another => '= ${line.quantity}',
            _ => line.says.name,
          },
          if (line.price case final price?)
            '₹${price == price.roundToDouble() ? price.round() : price}',
        ].join(' ') +
        (line.isSure ? '' : '?'),
  if (answer.yesToRest) 'rest yes',
  if (answer.comesOn case final day?) 'on ${day.day}/${day.month}',
  for (final words in answer.rest) '"$words"',
].join(', ');

String _read(String text, {List<AskedThing>? list, bool seesPrices = true}) =>
    _short(
      SupplierAnswer.read(
        text,
        list ?? _list,
        now: _now,
        seesPrices: seesPrices,
      ),
    );

void main() {
  void answers(String title, Map<String, String> all) => group(title, () {
    for (final MapEntry(key: text, value: meant) in all.entries) {
      test(text.replaceAll('\n', ' / '), () => expect(_read(text), meant));
    }
  });

  answers('by number, in Hinglish', {
    '3 nahi, 5 ka rate 110, 8 sirf 2 box': '3 no, 5 yes ₹110, 8 = 96',
    '3 nahi 5 ka rate 110 8 sirf 2 box': '3 no, 5 yes ₹110, 8 = 96',
    '3 nhi h': '3 no',
    '3 nahi hai, 1 sirf 1 box, 4 ka rate 32': '1 = 12, 3 no, 4 yes ₹32',
    '1 sirf 1 box 4 sirf 12 pcs': '1 = 12, 4 = 12',
    '3, 7 nahi hai': '3 no, 7 no',
    '3 aur 7 nahi hai': '3 no, 7 no',
    '3 7 9 nahi milega baki sab ok': '3 no, 7 no, 9 no, rest yes',
    'baki sab hai 3 chhod ke': '3 no, rest yes',
    '3 ko chhodkar sab mil jayega': '3 no, rest yes',
    '3 number nahi hai bhaiya': '3 no',
    'no 3 nahi hai': '3 no',
    '3 khatam ho gaya, 4 bhi': '3 no, 4 no?',
    '1 ok 2 ok 3 no 4 10 pcs': '1 yes, 2 yes, 3 no, 4 = 10',
    '2 me 12 packet hai': '2 = 12',
    '1 sirf 1 box hai': '1 = 12',
    '1 ek box hi hai': '1 = 12',
    '10 - 2 carton': '10 = 48',
    '5 110 ka hai': '5 yes ₹110',
    '5 ka 125 lagega': '5 yes ₹125',
    '5 ka rate 118 se 125 ho gaya': '5 yes ₹125',
    '1 ka rate badh gaya': '1 unclear?',
    '4 kal milega': '4 later',
    '3 abhi nahi hai kal aayega': '3 later',
    '3 ki jagah Parle bhej du?': '3 unclear?',
    '2 20 nahi 10 packet hai': '2 = 10',
    'Bhai 3 aur 5 nahi hai baaki sab kal bhej dunga':
        '3 no, 5 no, rest yes, on 26/12',
    '6 nahi h 10 me 1 carton h 5 ka rate badhkar 125 ho gya h':
        '5 yes ₹125, 6 no, 10 = 24',
    '4,5,6 ok 7 nahi': '4 yes, 5 yes, 6 yes, 7 no',
    '1 2 4 5 hai 3 7 nahi': '1 yes, 2 yes, 3 no, 4 yes, 5 yes, 7 no',
    '8 me 2 hi box hai': '8 = 96',
    'teen number nahi hai': '3 no',
    '5 - 125 rs, 9 - 135 rs': '5 yes ₹125, 9 yes ₹135',
  });

  answers('by number, as they are asked to', {
    '3': '3 no',
    '3, 7, 9': '3 no, 7 no, 9 no',
    '3 7 9': '3 no, 7 no, 9 no',
    '3 7': '3 no?, 7 no?',
    'no 3': '3 no',
    'item 3 & 6 out of stock': '3 no, 6 no',
    '1 to 5 ok 6 no': '1 yes, 2 yes, 3 yes, 4 yes, 5 yes, 6 no',
    '3\n7\n9': '3 no, 7 no, 9 no',
    '3 & 7': '3 no, 7 no',
    '3, 7 baki ok': '3 no, 7 no, rest yes',
    '3, 5 ka rate 110': '3 no?, 5 yes ₹110',
    '1) ok\n2) 15\n3) nahi\n5) 125 rs': '1 yes, 2 = 15, 3 no, 5 yes ₹125',
    '1. ok\n2. ok\n3. nahi': '1 yes, 2 yes, 3 no',
    '1-ok\n2-15\n3-❌': '1 yes, 2 = 15, 3 no',
    '1 ✅ 2 ✅ 3 ❌ 4 ✅': '1 yes, 2 yes, 3 no, 4 yes',
    '1 2\n2 15\n4 12': '1 yes, 2 = 15, 4 = 12',
    '3 se 6 nahi hai': '3 no, 4 no, 5 no, 6 no',
  });

  answers('by name, in Hinglish', {
    'oil 1 box ok, sugar nahi hai, atta 25 rate 290':
        '1 = 12, 6 no, 7 yes ₹290',
    'tel hai, cheeni khatam, namak 10 packet': '1 yes, 2 = 10, 6 no',
    'chini nhi h baki sab h': '6 no, rest yes',
    'sirf 10 packet namak hai': '2 = 10',
    'biscuit aur chai nahi hai': '3 no, 5 no',
    'maggi ka rate 12 ho gaya': '8 yes ₹12',
    'maggi 576 box': '8 yes ₹12',
    'good day nahi hai, parle g hai': '3 no, 10 yes',
    'maggi 2 box milega aur oil 1 box': '1 = 12, 8 = 96',
    'sab hai par sugar nahi': '6 no, rest yes',
    'sugar nahi h bhaiya kal tak aa jayegi': '6 later',
    'atta 10 hi bacha hai': '7 = 10',
    'sabun 1 dozen': '4 = 12',
    '1 dozen sabun': '4 = 12',
    'oil 1 box 1788 ka': '1 = 12 ₹149',
    'sugar 0': '6 no',
    'Sugar 10 kg nahi hai 5 kg de sakta hu': '6 = 5',
    'sugar 1kg wala nahi hai 5kg wala hai': '6 no?',
    'sugar nahi milegi iske badle khand de du kya': '6 no?',
    'oil 2 box, salt 20, chai nahi, sugar nahi, atta 25, maggi 3 box':
        '1 yes, 2 yes, 5 no, 6 no, 7 yes, 8 = 144',
    'chai 6 + 1 free': '5 yes',
    'chai pe 10% off': '5 unclear?',
    'maggi 11.75': '8 yes ₹11.75',
    'maggi 4 box 552 per box': '8 yes ₹11.5',
    'salt 20 packet 23 rs': '2 yes ₹23',
    'lux ki jagah lifebuoy chalega?': '4 unclear?',
    'Bhaiya sugar aur chai khatam hai, 2 din baad aayega':
        '5 no, 6 no, on 27/12, "baad"',
    'sugar nahi hai. Madhur chalega kya?': '6 no, "Madhur chalega kya?"',
    'aata 10 hi hai': '7 = 10',
    'surf 6 pcs, parle g 1 carton': '9 = 6, 10 = 24',
    'surf excel nahi milega, parleg kal aayega': '9 no, 10 later',
    'sabun short hai': '4 no',
    'sugar ka bhav 44 aur namak 23': '2 yes ₹23, 6 yes ₹44',
    'oil 149, namak 22, chai 118': '1 yes ₹149, 2 yes ₹22, 5 yes ₹118',
    'oil 24 149': '1 yes ₹149',
    'nahi hai:\nsugar\nchai\nbaki ok': '5 no, 6 no, rest yes',
    'sugar\nchai\nnahi hai': '5 no, 6 no',
    'Namaste ji\nsugar nahi hai\nbaki kal subah 10 baje bhej dunga':
        '6 no, rest yes, on 26/12',
  });

  answers('in English', {
    'Sugar not available. Oil 2 box ok. Atta 25 rate 290':
        '1 yes, 6 no, 7 yes ₹290',
    'No 3 out of stock': '3 no',
    'all ok except 3 and 7': '3 no, 7 no, rest yes',
    'Everything available except sugar': '6 no, rest yes',
    'only 1 box of oil': '1 = 12',
    'We have only 12 packets of salt': '2 = 12',
    'Tea price 125/-': '5 yes ₹125',
    'Tea @125': '5 yes ₹125',
    'oil 1788/box': '1 yes ₹149',
    'oil Rs. 1,788 per box': '1 yes ₹149',
    'no sugar, tea ok': '5 yes, 6 no',
    'sugar - NA\ntea - N/A\nsoap - 12': '4 = 12, 5 no, 6 no',
    '3 will come tomorrow': '3 later',
    'ok': 'rest yes',
    'Ok sir 👍': 'rest yes',
    'done': 'rest yes',
    'available: 1, 2, 4': '1 yes, 2 yes, 4 yes',
    'All ok. Will send on Monday': 'rest yes, on 28/12',
    'Delivery on 28 Dec': 'on 28/12',
    'gaadi monday ko aayegi': 'on 28/12',
    'sab bhej diya': 'rest yes',
    'kal nahi aa paunga, parso aaunga': 'on 27/12, "kal nahi aa paunga"',
  });

  answers('in Hindi', {
    '3 नहीं है, 5 का रेट 110, 8 सिर्फ 2 बॉक्स': '3 no, 5 yes ₹110, 8 = 96',
    '३ नहीं': '3 no',
    '३, ७ नहीं है': '3 no, 7 no',
    'चीनी नहीं है': '6 no',
    'चीनी कल आएगी': '6 later',
    'साबुन 12 ही है': '4 = 12',
    'आटे का रेट 270 हो गया': '7 yes ₹270',
    'नंबर 3 नहीं है बाकी भेज दूंगा': '3 no, rest yes',
    'चीनी खत्म हो गई, बाकी सब है': '6 no, rest yes',
    'तेल 1 बॉक्स ठीक है': '1 = 12',
    'नमक 10 पैकेट मिलेगा': '2 = 10',
    'आटा 25 रेट 290': '7 yes ₹290',
    'आटा 290 रुपये': '7 yes ₹290',
    'चाय का भाव 125 है': '5 yes ₹125',
    '3 छोड़कर बाकी सब मिल जाएगा': '3 no, rest yes',
    'साबुन और चाय नहीं है': '4 no, 5 no',
    'कल सुबह भेज देंगे': 'rest yes, on 26/12',
    'तीन नंबर नहीं है': '3 no',
    'सब ठीक है': 'rest yes',
  });

  answers('and what surrounds it', {
    '[25/12, 10:31 am] Gupta Traders: 3 nahi hai\n'
            '[25/12, 10:32 am] Gupta Traders: 5 ka rate 125':
        '3 no, 5 yes ₹125',
    '25/12/26, 10:31 am - Gupta Ji: sugar nahi hai': '6 no',
    'Purana baki 5000 bhej do': '"Purana baki 5000"',
    'total 8450': '"total 8450"',
    'mrp 160 rate 125 tea': '5 yes ₹125',
    '9811100001 pe call karo': '"9811100001 pe call"',
    'list mil gayi': '',
    'thank you': '',
    '': '',
    'kaju nahi hai': '"kaju"',
  });

  test('the list itself, copied back with a word behind some lines', () {
    String sent(ListLanguage language) => supplierListText(
      supplier: 'Gupta ji',
      shop: 'Sharma Store',
      language: language,
      day: _now,
      lines: [
        for (final thing in _list)
          ListLine(
            name: thing.product.name,
            quantity: thing.asked,
            unit: thing.product.baseUnit,
            packUnit: thing.product.packUnit,
            unitsPerPack: thing.product.unitsPerPack,
          ),
      ],
    );
    for (final language in ListLanguage.values) {
      final lines = sent(language).split('\n');
      lines[3] = '${lines[3]} nahi hai';
      lines[5] = '${lines[5]} rate 125';
      expect(
        _read(lines.join('\n')),
        '1 yes, 2 yes, 3 no, 4 yes, 5 yes ₹125, 6 yes, 7 yes, 8 yes, 9 yes, '
        '10 yes',
        reason: language.name,
      );
    }
  });

  group('names that are alike', () {
    final list = [
      _asked(1, 'Fortune Sunflower Oil 1 L', 24, last: 142, each: 12),
      _asked(2, 'Fortune Mustard Oil 1 L', 12, last: 150),
      _asked(3, 'Fortune Sunflower Oil 5 L', 4, last: 690),
      _asked(4, 'Sugar 1 kg', 10, last: 42),
      _asked(5, 'Sugar Free Gold 100 pcs', 5, last: 95),
      _asked(6, 'Kurkure Masala ₹10', 60, last: 8.5),
      _asked(7, 'Kurkure Masala ₹20', 24, last: 17),
      _asked(8, 'Rubber Band 100 g', 6, last: 40),
      _asked(9, '7UP 750 ml', 12, last: 34),
      _asked(10, 'Box File A4', 10, last: 60),
    ];
    for (final (said, meant) in [
      ('mustard oil nahi hai', '2 no'),
      ('sarson tel nahi hai', '2 no'),
      ('sunflower 5 ltr nahi hai', '3 no'),
      ('sunflower oil 1l 1 box', '1 = 12'),
      ('sugar nahi hai', '4 no'),
      ('sugar free nahi hai', '5 no'),
      ('kurkure 20 wala nahi hai', '7 no'),
      ('rubber band nahi hai', '8 no'),
      ('7up nahi hai', '9 no'),
      ('box file nahi hai', '10 no'),
      // Three oils, and nobody can say which one.
      ('oil nahi hai', '1 no?, 2 no?, 3 no?'),
    ]) {
      test(said, () => expect(_read(said, list: list), meant));
    }
  });

  group('what is not certain is not hidden', () {
    test('a number that may be both is looked at', () {
      final list = [_asked(1, 'Marie Biscuit', 12, last: 9.5)];
      expect(_read('marie 10', list: list), endsWith('?'));
    });

    test('more than was asked for', () {
      expect(_read('salt 40 packet'), '2 = 40?');
    });

    test('a price far from the last one', () {
      expect(_read('5 ka rate 1250'), '5 yes ₹1250?');
    });

    test('a price for a thing in boxes that nobody has a price for', () {
      final list = [_asked(1, 'Marie Biscuit', 48, each: 24)];
      expect(_read('1 ka rate 210', list: list), '1 yes ₹210?');
      expect(_read('1 ka rate 210 box', list: list), '1 yes ₹8.75');
    });

    test('they say two things about it', () {
      expect(_read('3 nahi hai. 3 ok'), '3 yes?');
    });
  });

  test('nothing that anybody types stops it', () {
    final pieces = [
      ...'3 7 12 110 4.5 1,320 25 0 99999999'.split(' '),
      ...'nahi hai ok sirf box packet ka rate se no number baki sab chhod ke '
              'kal rs mrp jagah nahin aur 3 oil sugar atta parle g 5kg 1l free '
              'out of stock n / a ₹ @ # ( ) - . , : ? ✅ ❌ × %'
          .split(' '),
      '\n',
      '।',
      'चीनी',
      'नहीं',
    ];
    final dice = math.Random(7);
    for (var i = 0; i < 4000; i++) {
      final text = [
        for (var n = dice.nextInt(9); n >= 0; n--)
          pieces[dice.nextInt(pieces.length)],
      ].join(dice.nextBool() ? ' ' : '');
      final answer = SupplierAnswer.read(text, _list, now: _now);
      expect(answer.lines, hasLength(_list.length), reason: text);
      for (final line in answer.said) {
        expect(line.quantity, greaterThanOrEqualTo(0), reason: text);
        expect(line.words, isNotEmpty, reason: text);
      }
    }
  });

  test('who may not see prices is told that there is one', () {
    final answer = SupplierAnswer.read(
      '5 ka rate 110, 3 nahi, 2 10 packet',
      _list,
      now: _now,
      seesPrices: false,
    );
    expect(_short(answer), '2 = 10, 3 no, 5 yes');
    final [salt, biscuit, tea] = answer.said.toList();
    expect([salt, biscuit, tea].map((l) => l.namesPrice), [false, false, true]);
    expect(tea.price, isNull);
  });

  test('their own words stand beside it', () {
    final answer = SupplierAnswer.read(
      'Namaste ji, चीनी नहीं है। 5 ka rate 110 ho gaya, baki sab theek hai',
      _list,
      now: _now,
    );
    expect(
      [for (final line in answer.said) line.words],
      ['5 ka rate 110 ho gaya', 'चीनी नहीं है'],
    );
    expect(answer.yesToRest, isTrue);
    List<String> words(String text) => [
      for (final line in SupplierAnswer.read(text, _list, now: _now).said)
        line.words,
    ];
    expect(words('3, 5 ka rate 110'), ['3', '5 ka rate 110']);
    expect(words('no sugar, tea ok'), ['tea ok', 'no sugar']);
    expect(words('3 aur 7 nahi hai'), ['3 aur 7 nahi hai', '3 aur 7 nahi hai']);
  });
}
