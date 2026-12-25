import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/lists/typed_list.dart';

/// Lines as people type them, with the name, the price and the count they mean.
/// The rules were made with the first two sets. The third was written afterwards
/// and is what a new list can expect.
const _one = <(String, String, double?, double?)>[
  ('parle g 10rs 24 pcs', 'parle g', 10.0, 24.0),
  ('maggi 14 rs 30 pkt', 'maggi', 14.0, 30.0),
  ('tata salt 1kg 28/- 20', 'tata salt 1kg', 28.0, 20.0),
  ('surf excel 1kg 145 x 12', 'surf excel 1kg', 145.0, 12.0),
  ('amul butter 100g @ 62 - 15 pc', 'amul butter 100g', 62.0, 15.0),
  ('chini 45 rs kg 50 kg', 'chini', 45.0, 50.0),
  ('chini 45rs 50kg', 'chini', 45.0, 50.0),
  ('lux soap 3x100g 120 10pc', 'lux soap 3x100g', 120.0, 10.0),
  ('Colgate 200gm - 120rs - 6', 'Colgate 200gm', 120.0, 6.0),
  ('* vim bar ₹10 (36)', 'vim bar', 10.0, 36.0),
  ('coca cola 750ml 40/- 24 bottle', 'coca cola 750ml', 40.0, 24.0),
  ('atta 10kg 420 5 bag', 'atta 10kg', 420.0, 5.0),
  ('good day 5rs 10 box x 12', 'good day', 5.0, 120.0),
  ('kurkure 20rs 3 peti (24)', 'kurkure', 20.0, 72.0),
  ('Fortune oil 1L - 142', 'Fortune oil 1L', 142.0, null),
  ('Fortune oil 5L – 705', 'Fortune oil 5L', 705.0, null),
  ('Tata salt 1kg  -  24.50 (MRP 28)', 'Tata salt 1kg', 24.5, null),
  ('Aashirvaad atta 5kg MRP 265 rate 238', 'Aashirvaad atta 5kg', 238.0, null),
  ('7up 750ml 40rs 12', '7up 750ml', 40.0, 12.0),
  ('7 up 750ml 40rs 12', '7 up 750ml', 40.0, 12.0),
  ('555 sewai 35/- 10 pkt', '555 sewai', 35.0, 10.0),
  ('5 star 10rs 40pcs', '5 star', 10.0, 40.0),
  ('Classmate copy A4 60rs 2 dozen', 'Classmate copy A4', 60.0, 24.0),
  ('anda 7rs 5 dz', 'anda', 7.0, 60.0),
  ('LED bulb 9W Rs. 85 qty 14', 'LED bulb 9W', 85.0, 14.0),
  ('PVC pipe 1/2 inch 45 rs 20 nos', 'PVC pipe 1/2 inch', 45.0, 20.0),
  ('cement 50kg 380 rs 40 bag', 'cement 50kg', 380.0, 40.0),
  ('wire 1.5 sqmm 1,150.00 6 roll', 'wire 1.5 sqmm', 1150.0, 6.0),
  ('पारले जी १० रुपये २४ पीस', 'पारले जी', 10.0, 24.0),
  ('चीनी 45 रुपये किलो 50 किलो', 'चीनी', 45.0, 50.0),
  ('चावल 25 किलो 1200 रुपये 4 बोरी', 'चावल 25 किलो', 1200.0, 4.0),
  ('parle g 10 24', 'parle g', 10.0, 24.0),
  ('lux 38 12', 'lux', 38.0, 12.0),
  ('24 pcs parle g 10rs', 'parle g', 10.0, 24.0),
  ('2 box maggi', 'maggi', null, 2.0),
  ('maggi 2 box', 'maggi', null, 2.0),
  (
    '[25/12, 10:31 am] Ramesh Traders: Fortune oil 1L 142',
    'Fortune oil 1L',
    142.0,
    null,
  ),
  ('25/12/26, 10:31 am - Ramesh: Rin bar 10/- 48 pcs', 'Rin bar', 10.0, 48.0),
  ('Dettol soap 75g cost 28 mrp 35 stock 20', 'Dettol soap 75g', null, 20.0),
  ('shirt blue XL 450 rs 6 pcs', 'shirt blue XL', 450.0, 6.0),
  ('Crocin 650 strip 30rs 10 strip', 'Crocin 650', 30.0, 10.0),
  ('Dolo 650mg 32/- 15 strip', 'Dolo 650mg', 32.0, 15.0),
  ('Amul milk 500ml 27 40 pkt', 'Amul milk 500ml', 27.0, 40.0),
  ('tel 15kg tin 2150', 'tel 15kg tin', 2150.0, null),
  ('Ghadi detergent 1 kg 68 rs - 25', 'Ghadi detergent 1 kg', 68.0, 25.0),
  ('Bourbon ₹30 x 24', 'Bourbon', 30.0, 24.0),
  ('Notebook 200 pages 55rs 30 pcs', 'Notebook 200 pages', 55.0, 30.0),
  ('Maggi 2 minute noodles 14rs 48pcs', 'Maggi 2 minute noodles', 14.0, 48.0),
  ('Hide & Seek 30 rs 12', 'Hide & Seek', 30.0, 12.0),
  (
    'Oil Fortune 1L pouch 142 GST 5% 12 pcs',
    'Oil Fortune 1L pouch',
    142.0,
    12.0,
  ),
];

const _two = <(String, String, double?, double?)>[
  ('Red label chai 250gm 140 rs 18 pkt', 'Red label chai 250gm', 140.0, 18.0),
  ('Haldiram bhujia 200g - 55/- - 24', 'Haldiram bhujia 200g', 55.0, 24.0),
  ('Vim liquid 500 ml @105 stock 9', 'Vim liquid 500 ml', 105.0, 9.0),
  ('Toor dal 1kg 165rs/kg 40kg', 'Toor dal 1kg', 165.0, 40.0),
  ('Sugar loose 44/kg 100 kg', 'Sugar loose', 44.0, 100.0),
  ('Anchor switch 6A 32 rs 50 pcs', 'Anchor switch 6A', 32.0, 50.0),
  ('Fevicol 1 kg 285 6 pcs', 'Fevicol 1 kg', 285.0, 6.0),
  (
    'Asian paint tractor 20 ltr 2,850 rs 3 bucket',
    'Asian paint tractor 20 ltr',
    2850.0,
    3.0,
  ),
  (
    'Hammer 500 gm wooden handle 180rs 7',
    'Hammer 500 gm wooden handle',
    180.0,
    7.0,
  ),
  ('Screw 1.5 inch 1 box 120 rs', 'Screw 1.5 inch', 120.0, 1.0),
  (
    'Philips tubelight 20w 210 rs - 11 nos',
    'Philips tubelight 20w',
    210.0,
    11.0,
  ),
  ('Jeans 32 size 650rs 5', 'Jeans 32 size', 650.0, 5.0),
  ('Kurti L 399/- 8 pcs', 'Kurti L', 399.0, 8.0),
  ('Socks pair 60rs 24 pair', 'Socks pair', 60.0, 24.0),
  ('Natraj pencil 5rs 100 pcs', 'Natraj pencil', 5.0, 100.0),
  ('Reynolds 045 pen 10 rs 50', 'Reynolds 045 pen', 10.0, 50.0),
  ('A4 paper rim 280rs 12', 'A4 paper rim', 280.0, 12.0),
  (
    'Paracetamol 500 mg 10x10 15rs 30 strip',
    'Paracetamol 500 mg 10x10',
    15.0,
    30.0,
  ),
  ('ORS sachet 21rs 45', 'ORS sachet', 21.0, 45.0),
  ('दूध 500 मिली 27 रुपये 40 पैकेट', 'दूध 500 मिली', 27.0, 40.0),
  ('आटा 10 किलो ₹420 × 5', 'आटा 10 किलो', 420.0, 5.0),
  ('साबुन लक्स 38 रु 12 नग', 'साबुन लक्स', 38.0, 12.0),
  ('nimbu 5 rs 60', 'nimbu', 5.0, 60.0),
  ('bread 45rs 6pkt aaj ka', 'bread', 45.0, 6.0),
  ('Pepsi 2L 95rs (12 btl)', 'Pepsi 2L', 95.0, 12.0),
  ('Thums up 250ml 20 rs 2 crate x 24', 'Thums up 250ml', 20.0, 48.0),
  ('Rice 25kg bag 1450 x 8', 'Rice 25kg bag', 1450.0, 8.0),
  (
    'Dove shampoo 180ml mrp 170 sell 160 6 pcs',
    'Dove shampoo 180ml',
    160.0,
    6.0,
  ),
  ('Colgate max fresh 80g = 55 = 14', 'Colgate max fresh 80g', 55.0, 14.0),
  ('Eveready AA cell Rs18 40pc', 'Eveready AA cell', 18.0, 40.0),
  ('Steel glass set of 6 240 rs 4 set', 'Steel glass set of 6', 240.0, 4.0),
  ('Bucket 18 L blue 220/- 9', 'Bucket 18 L blue', 220.0, 9.0),
  ('Nivea cream 100ml: 199: 5', 'Nivea cream 100ml', 199.0, 5.0),
  ('good night refill 85 rs. 16 nos.', 'good night refill', 85.0, 16.0),
  ('Agarbatti cycle 10 wali 60 pkt', 'Agarbatti cycle', 10.0, 60.0),
  ('moti sabun 1 dozen 45 rs', 'moti sabun', 45.0, 12.0),
  ('12 pcs lux 38rs', 'lux', 38.0, 12.0),
  ('Tata tea gold 1kg MRP-560 rate-515', 'Tata tea gold 1kg', 515.0, null),
  ('Aloo 25/kg', 'Aloo', 25.0, null),
  ('copy 172 page 40rs 25 pcs', 'copy 172 page', 40.0, 25.0),
];

const _three = <(String, String, double?, double?)>[
  ('Patanjali ghee 1L 640 rs 5 pc', 'Patanjali ghee 1L', 640.0, 5.0),
  ('Nescafe classic 50g 165/- 8', 'Nescafe classic 50g', 165.0, 8.0),
  ('harpic 500ml ₹99 - 14pcs', 'harpic 500ml', 99.0, 14.0),
  ('besan 500 gm 48 22 pkt', 'besan 500 gm', 48.0, 22.0),
  ('Sona masoori 26kg 1380 7 bag', 'Sona masoori 26kg', 1380.0, 7.0),
  ('mirchi powder 100g x 10 pkt 32rs', 'mirchi powder 100g', 32.0, 10.0),
  ('Havells fan 48 inch 1850 rs 3 pcs', 'Havells fan 48 inch', 1850.0, 3.0),
  ('CPVC elbow 3/4" 12rs 60 nos', 'CPVC elbow 3/4"', 12.0, 60.0),
  ('nut bolt M8 5rs 200', 'nut bolt M8', 5.0, 200.0),
  ('Door lock Godrej 450/- 6 pc', 'Door lock Godrej', 450.0, 6.0),
  ('Saree cotton red 850 rs 11 pcs', 'Saree cotton red', 850.0, 11.0),
  ('T shirt M 299 15', 'T shirt M', 299.0, 15.0),
  ('Bata chappal no 8 349 rs 4 pair', 'Bata chappal no 8', 349.0, 4.0),
  ('Camlin geometry box 110 rs 13 pcs', 'Camlin geometry box', 110.0, 13.0),
  ('Register 400 page 95 rs 20', 'Register 400 page', 95.0, 20.0),
  ('Vicks 10g 42rs stock 25', 'Vicks 10g', 42.0, 25.0),
  ('Digene 200ml 145rs 9 btl', 'Digene 200ml', 145.0, 9.0),
  (
    'चाय पत्ती 250 ग्राम 130 रुपये 16 पैकेट',
    'चाय पत्ती 250 ग्राम',
    130.0,
    16.0,
  ),
  ('तेल सरसों 1 लीटर 165 रु 12 बोतल', 'तेल सरसों 1 लीटर', 165.0, 12.0),
  ('Pyaz 30rs kilo 80 kilo', 'Pyaz', 30.0, 80.0),
  ('Bisleri 1L 20 rs 5 box x 12', 'Bisleri 1L', 20.0, 60.0),
  ('Kinley water 1L 18rs 4 peti', 'Kinley water 1L', 18.0, 4.0),
  ('Gillette blade 5s 120rs 18', 'Gillette blade 5s', 120.0, 18.0),
  ('Odonil 48g mrp 55 rate 49 qty 21', 'Odonil 48g', 49.0, 21.0),
  ('Britannia bread 400g @40', 'Britannia bread 400g', 40.0, null),
  ('Dal chana 1kg - Rs. 92 - 34 pkt', 'Dal chana 1kg', 92.0, 34.0),
  (
    'Scotch brite 3 pcs pack 60 rs 10 pkt',
    'Scotch brite 3 pcs pack',
    60.0,
    10.0,
  ),
  ('10 pcs vim bar 10 rs', 'vim bar', 10.0, 10.0),
  ('Cello pen 10rs 2 box (50)', 'Cello pen', 10.0, 100.0),
  ('Mustard oil 5 ltr tin 820 rs 6', 'Mustard oil 5 ltr tin', 820.0, 6.0),
];

void main() {
  String whole(TypedLine l) => l.size.isEmpty || l.name.contains(l.size)
      ? l.name
      : '${l.name} ${l.size}';
  TypedLine only(String line) =>
      readTyped(line).settled(BareNumbers.priceThenCount).single;

  /// Lines that come out otherwise, with what was made of them. A price that is
  /// wrong and not missing is the worst that can happen.
  ({List<String> wrong, List<String> lies}) check(
    List<(String, String, double?, double?)> lines,
  ) {
    final wrong = <String>[];
    final lies = <String>[];
    for (final (line, name, price, count) in lines) {
      final got = only(line);
      if (got.price != price || got.count != count) {
        if (got.price != null && got.price != price) lies.add(line);
        wrong.add('$line: ${got.name}, ${got.price}, ${got.count}');
      } else if (whole(got).toLowerCase() != name.toLowerCase()) {
        wrong.add('$line: ${whole(got)}');
      }
    }
    return (wrong: wrong, lies: lies);
  }

  test('lines the rules were made with', () {
    final got = check([..._one, ..._two]);
    expect(got.lies, isEmpty);
    expect(got.wrong, ['Crocin 650 strip 30rs 10 strip: Crocin 650 strip']);
  });

  test('lines written afterwards', () {
    final got = check(_three);
    expect(got.lies, isEmpty);
    expect(got.wrong, [
      'mirchi powder 100g x 10 pkt 32rs: mirchi powder 100g x',
    ]);
  });

  test('units, MRP, cost, GST', () {
    for (final (line, unit) in [
      ('parle g 10rs 24 pcs', 'pcs'),
      ('maggi 14 rs 30 pkt', 'pack'),
      ('chini 45 rs kg 50 kg', 'kg'),
      ('Aloo 25/kg', 'kg'),
      ('Dolo 650mg 32/- 15 strip', 'strip'),
      ('चावल 25 किलो 1200 रुपये 4 बोरी', 'bag'),
      ('Classmate copy A4 60rs 2 dozen', 'pcs'),
      ('Fortune oil 1L - 142', ''),
    ]) {
      expect(only(line).unit, unit, reason: line);
    }
    final dettol = only('Dettol soap 75g cost 28 mrp 35 stock 20');
    expect((dettol.cost, dettol.mrp, dettol.price), (28.0, 35.0, null));
    expect(only('Oil Fortune 1L pouch 142 GST 5% 12 pcs').gst, 5);
    final peti = only('kurkure 20rs 3 peti (24)');
    expect((peti.packUnit, peti.inPack, peti.count), ('peti', 24, 72.0));
  });

  test('a delivery: what nothing explains stays open', () {
    final line = readTyped('Parle G 10 box 480').lines.single;
    expect(
      (line.name, line.count, line.unit, line.price),
      ('Parle G', 10.0, 'box', null),
    );
    expect(line.loose, [480.0]);
    final total = readTyped('Lux soap 24 pcs @33.20 total 796.80').lines.single;
    expect((total.count, total.price, total.total), (24.0, 33.2, 796.8));
    expect(total.loose, isEmpty);
  });

  test('a whole message', () {
    final list = readTyped('''
[25/12, 10:31 am] Ganesh Traders: *SHREE GANESH TRADERS*
_Rate list 25 December_

*Biscuits*
1. Parle G 100g 9.20
2. Good Day 75g 9.40
3. Monaco 9.10

*Oil*
4. Fortune 1L 142
5. Fortune 5L 705
''');
    expect(
      [
        for (final l in list.settled(BareNumbers.priceThenCount))
          (l.category, l.name, l.price),
      ],
      [
        ('Biscuits', 'Parle G 100g', 9.2),
        ('Biscuits', 'Good Day 75g', 9.4),
        ('Biscuits', 'Monaco', 9.1),
        ('Oil', 'Fortune 1L', 142.0),
        ('Oil', 'Fortune 5L', 705.0),
      ],
    );
    expect(list.lines.first.number, 5);
    expect(list.lines.first.text, '1. Parle G 100g 9.20');
    expect(list.example, isNull, reason: 'one number each: the price');
  });

  test('two bare numbers: one question for the whole list', () {
    final list = readTyped('parle g 10 24\nlux 38 12\nvim bar 10rs 36\nrin 20');
    expect(list.example?.name, 'parle g');
    List<(double?, double?)> settled(BareNumbers bare) => [
      for (final l in list.settled(bare)) (l.price, l.count),
    ];
    expect(settled(BareNumbers.priceThenCount), [
      (10.0, 24.0),
      (38.0, 12.0),
      (10.0, 36.0),
      (20.0, null),
    ]);
    expect(settled(BareNumbers.countThenPrice), [
      (24.0, 10.0),
      (12.0, 38.0),
      (10.0, 36.0),
      (20.0, null),
    ]);
    expect(settled(BareNumbers.priceOnly), [
      (10.0, null),
      (38.0, null),
      (10.0, null),
      (20.0, null),
    ]);
    expect(settled(BareNumbers.countOnly), [
      (null, 10.0),
      (null, 38.0),
      (10.0, 36.0),
      (null, 20.0),
    ]);
  });

  test('names alone, and nothing at all', () {
    expect(readTyped('').lines, isEmpty);
    expect(readTyped(' \n\n * \n').lines, isEmpty);
    final names = readTyped('lux soap\nvim bar\n').lines;
    expect([for (final l in names) l.name], ['lux soap', 'vim bar']);
    expect(names.first.price, isNull);
  });

  test('cells copied out of a sheet are a table', () {
    expect(looksLikeTable('Item\tRate\nLux\t38\n'), isTrue);
    expect(looksLikeTable('lux 38\nvim 10\n'), isFalse);
    expect(looksLikeTable(''), isFalse);
  });
}
