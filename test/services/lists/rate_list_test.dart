import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/next_price.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/rate_list.dart';
import 'package:stock_management/services/lists/sheet_file.dart';
import 'package:stock_management/services/lists/typed_list.dart';

final _made = DateTime(2026, 11, 2);
final _day = DateTime(2026, 12, 25);

ProductModel _has(
  String name, {
  double cost = 138,
  double sell = 150,
  double mrp = 0,
  int stock = 12,
  String unit = 'pcs',
  int inBox = 1,
  String boxName = 'box',
  double? gst,
  String usual = '',
  String last = 'gupta',
  Map<String, double> asks = const {},
  NextPrice? waits,
}) => ProductModel(
  id: name.toLowerCase(),
  name: name,
  categoryId: '',
  quantity: stock,
  locationQuantities: {if (stock > 0) 'Shop': stock},
  costPrice: cost,
  sellingPrice: sell,
  mrp: mrp,
  unit: unit,
  baseUnit: unit,
  packUnit: boxName,
  unitsPerPack: inBox,
  taxRate: gst,
  preferredVendorId: usual,
  lastVendorId: last,
  vendorPrices: asks,
  nextPrice: waits,
  createdAt: _made,
  updatedAt: _made,
);

RatePlan _plan(
  String csv,
  List<ProductModel> products, {
  RateMemory memory = const RateMemory(),
  bool onBills = false,
  double usualRate = 0,
  bool? inCosts,
}) => planRates(
  readSheets([openText(csv)], fromSupplier: true),
  ListShop(products: products, places: const ['Shop'], mainPlace: 'Shop'),
  supplierId: 'gupta',
  supplierName: 'Gupta Traders',
  day: _day,
  memory: memory,
  onBills: onBills,
  usualRate: usualRate,
  inCosts: inCosts,
);

/// The one thing of a list with one row.
RateLine _one(
  ProductModel product, {
  required String cost,
  String mrp = '',
  String unit = '',
  String gst = '',
  bool onBills = false,
  bool? inList,
  bool? inCosts,
}) {
  final plan = _plan(
    'Item,Rate,MRP,Unit,GST\n${product.name},$cost,$mrp,$unit,$gst\n'
    'Something else,55,60,,\n',
    [product],
    onBills: onBills,
    inCosts: inCosts,
  );
  if (inList != null) plan.listHasGst(inList);
  return plan.lines.single;
}

void main() {
  test('which of my things, and what became of their prices', () {
    final plan = _plan(
      'Gupta Traders rate list\n'
      'Item,MRP,Rate\n'
      'FORTUNE OIL 1 L,165,142\n'
      'Tata Salt 1kg,28,22\n'
      'Maggi 70g,14,12\n'
      'Lux Soap 100g,42,33\n'
      'Surf Excel 1kg,240,210\n'
      'Bru Coffee 50g,190,\n'
      'Never Heard 1,10,9\n'
      'Never Heard 2,20,18\n',
      [
        _has('Fortune Oil 1L', mrp: 165),
        _has('Tata Salt 1 kg', cost: 22, sell: 25, mrp: 28),
        _has('Maggi 70 g', cost: 12.5, sell: 14, mrp: 14),
        _has('Lux Soap 100g', cost: 33, sell: 38, mrp: 38),
        _has('Surf Excel 1kg', cost: 205, sell: 230, last: 'sharma'),
        _has('Bru Coffee 50g', cost: 160, sell: 180),
        _has('Not In It', cost: 5, sell: 6),
      ],
    );
    expect(plan.boughtHere, 4);
    List<String> names(RateMove move) => [
      for (final l in plan.of(move)) l.product.name,
    ];
    expect(names(RateMove.dearer), ['Fortune Oil 1L']);
    expect(names(RateMove.cheaper), ['Maggi 70 g']);
    expect(names(RateMove.newMrp), ['Lux Soap 100g']);
    expect(names(RateMove.same), ['Tata Salt 1 kg']);
    expect(
      [for (final l in plan.elsewhere) l.product.name],
      ['Surf Excel 1kg'],
    );
    expect([for (final p in plan.priceless) p.name], ['Bru Coffee 50g']);
    expect(
      [for (final o in plan.others) o.name],
      ['Never Heard 1', 'Never Heard 2'],
    );
    expect(plan.newPrices, 3);

    final oil = plan.of(RateMove.dearer).single;
    expect((oil.was, oil.now, oil.kept, oil.keepsWithout), (138, 142, 12, 8));
    expect((oil.idea, oil.takes, oil.keeps), (154, true, 12));
  });

  group('what to sell it for now', () {
    for (final (words, cost, sell, mrp, rate, newMrp, idea, takes) in [
      (
        'as much is kept as before',
        138.0,
        150.0,
        165.0,
        '142',
        '165',
        154.0,
        true,
      ),
      ('never above the MRP', 138.0, 150.0, 152.0, '142', '152', 152.0, true),
      ('at the MRP already', 138.0, 150.0, 150.0, '142', '150', null, false),
      (
        'what sells at the MRP goes with it',
        8.6,
        10.0,
        10.0,
        '10.3',
        '12',
        12.0,
        true,
      ),
      ('only the MRP is another one', 8.6, 10.0, 10.0, '8.6', '12', 12.0, true),
      (
        'sold below the MRP, it stays',
        8.6,
        9.0,
        10.0,
        '8.6',
        '12',
        null,
        false,
      ),
      ('a lower MRP takes it down', 8.6, 10.0, 10.0, '8.6', '9', 9.0, true),
      ('cheaper: it may stay', 20.0, 25.0, 30.0, '18', '30', 23.0, false),
      ('half rupees below twenty', 12.0, 14.0, 0.0, '12.4', '', 14.5, true),
      ('fives above two hundred', 400.0, 450.0, 0.0, '412', '', 465.0, true),
      (
        'one paisa is no other price',
        138.0,
        150.0,
        165.0,
        '138.01',
        '165',
        null,
        false,
      ),
      (
        'nobody had a price: what the pack says',
        138.0,
        0.0,
        0.0,
        '138',
        '165',
        165.0,
        true,
      ),
      (
        'sold at a loss, it stays as far below',
        100.0,
        90.0,
        0.0,
        '110',
        '',
        100.0,
        true,
      ),
      (
        'an MRP below the cost is no MRP',
        138.0,
        150.0,
        165.0,
        '138',
        '100',
        null,
        false,
      ),
    ]) {
      test(words, () {
        final line = _one(
          _has('Thing', cost: cost, sell: sell, mrp: mrp),
          cost: rate,
          mrp: newMrp,
        );
        expect(line.idea, idea);
        expect(line.takes, takes);
        expect(line.sellNext, takes ? idea : null);
      });
    }

    test('typed over, unticked, and above the MRP', () {
      final line = _one(_has('Thing', mrp: 165), cost: '142', mrp: '165')
        ..sellFor(155);
      expect((line.sellNext, line.keeps), (155, 13));
      line.sellFor(170);
      expect((line.isAboveMrp, line.sellNext), (true, null));
      line.sellFor(null);
      expect(line.sellNext, 154);
      line.take(false);
      expect((line.sellNext, line.keeps, line.changes), (null, 8, true));
      // Cheaper goods for less, when somebody wants it.
      final less = _one(_has('Thing', cost: 20, sell: 25), cost: '18')
        ..take(true);
      expect(less.sellNext, 23);
    });

    test('loose goods are counted by the gram and priced by the kilo', () {
      final line = _one(
        _has('Sugar', cost: .041, sell: .045, unit: 'g', stock: 50000),
        cost: '43',
        unit: 'kg',
      );
      expect((line.per, line.now), (1000, .043));
      expect(line.move, RateMove.dearer);
      expect(line.idea, .047);
      expect(line.ask, isNull);
    });
  });

  group('is this for a box?', () {
    for (final (words, product, rate, unit, asks, likely, now) in [
      (
        'the shop knows how many are in one',
        _has('Thing', cost: 4.2, sell: 5, inBox: 24),
        '103.2',
        'BOX',
        false,
        24,
        4.3,
      ),
      (
        'no word of a box, and it is one',
        _has('Thing', cost: 4.2, sell: 5, inBox: 24),
        '103.2',
        '',
        true,
        24,
        103.2,
      ),
      (
        'the shop does not know, but the price does',
        _has('Thing', cost: 4.2, sell: 5),
        '100.8',
        '',
        true,
        24,
        100.8,
      ),
      (
        '"box" stands there, and the price is for one',
        _has('Thing', cost: 4.2, sell: 5, inBox: 24),
        '4.4',
        'box',
        false,
        null,
        4.4,
      ),
      (
        'a dozen is twelve',
        _has('Thing', cost: 10, sell: 12),
        '126',
        'doz',
        false,
        12,
        10.5,
      ),
      (
        'dearer, and no box',
        _has('Thing', cost: 100, sell: 120),
        '139',
        '',
        false,
        null,
        139,
      ),
      (
        'much dearer, or something else',
        _has('Thing', cost: 100, sell: 120),
        '171',
        '',
        true,
        null,
        171,
      ),
      (
        'the shop counts boxes, the list pieces',
        _has('Thing', cost: 240, sell: 260, unit: 'box'),
        '10',
        'pcs',
        true,
        24,
        10,
      ),
      (
        'nobody wrote what it cost, but it cannot be more than it sells for',
        _has('Thing', cost: 0, sell: 5),
        '100.8',
        '',
        true,
        null,
        100.8,
      ),
      (
        'nothing to hold it against',
        _has('Thing', cost: 0, sell: 0),
        '100.8',
        '',
        false,
        null,
        100.8,
      ),
    ]) {
      test(words, () {
        final line = _one(product, cost: rate, unit: unit);
        expect(line.ask, asks ? RateAsk.box : null);
        expect(line.likelyBox, likely);
        expect(line.now, closeTo(now, .0001));
        // Nothing is saved before somebody answered.
        expect(line.goesIn, !asks);
      });
    }

    test('the answers', () {
      final box = _one(_has('Thing', cost: 4.2, sell: 5), cost: '103.2')
        ..isForBox(24);
      expect((box.ask, box.now, box.move), (null, 4.3, RateMove.dearer));
      box
        ..askBoxAgain()
        ..isForOne();
      expect((box.ask, box.now), (null, 103.2));
      // The other way round.
      final piece = _one(
        _has('Thing', cost: 240, sell: 260, unit: 'box'),
        cost: '10.5',
        unit: 'pcs',
      )..isForBox(24);
      expect((piece.ask, piece.now), (null, 252));
    });

    test('the MRP stands on one pack, or on the box', () {
      final one = _one(
        _has('Thing', cost: 4.2, sell: 5, mrp: 5, inBox: 24),
        cost: '103.2',
        mrp: '6',
        unit: 'box',
      );
      expect(one.mrpNext, 6);
      final all = _one(
        _has('Thing', cost: 4.2, sell: 5, mrp: 5, inBox: 24),
        cost: '103.2',
        mrp: '144',
        unit: 'box',
      );
      expect(all.mrpNext, 6);
    });
  });

  group('GST inside, or on top', () {
    // 100 in the list, 18%, and the shop had 118 or 100 written down.
    for (final (words, onBills, inList, inCosts, cost, now, move) in [
      ('both without', true, false, false, 100.0, 100.0, RateMove.same),
      ('both with', true, true, true, 100.0, 100.0, RateMove.same),
      (
        'the list adds it, the shop writes it in',
        true,
        false,
        true,
        118.0,
        118.0,
        RateMove.same,
      ),
      (
        'the list has it in, the shop leaves it out',
        true,
        true,
        false,
        84.745763,
        84.745763,
        RateMove.same,
      ),
      (
        'dearer by the GST only when it is',
        true,
        false,
        true,
        110.0,
        118.0,
        RateMove.dearer,
      ),
      (
        'a shop without GST pays all of it',
        false,
        false,
        null,
        118.0,
        118.0,
        RateMove.same,
      ),
      (
        'and nothing on top when it is in',
        false,
        true,
        null,
        100.0,
        100.0,
        RateMove.same,
      ),
    ]) {
      test(words, () {
        final line = _one(
          _has('Thing', cost: cost, sell: 150),
          cost: '100',
          gst: '18',
          onBills: onBills,
          inList: inList,
          inCosts: inCosts,
        );
        expect(line.now, closeTo(now, .00001));
        expect(line.move, move);
      });
    }

    test('what is asked, and that it is asked once', () {
      const csv = 'Item,Rate,GST\nThing,100,18\n';
      final goods = [_has('Thing', cost: 118)];
      final fresh = _plan(csv, goods, onBills: true);
      expect((fresh.asksList, fresh.asksCosts), (true, false));
      fresh.listHasGst(false);
      expect((fresh.asksList, fresh.asksCosts), (false, true));
      fresh.costsHaveGst(true);
      expect((fresh.asksList, fresh.asksCosts), (false, false));
      expect(fresh.of(RateMove.same), hasLength(1));

      // This supplier was asked about before, and the shop has said its part.
      final again = _plan(
        csv,
        goods,
        memory: const RateMemory(gstInside: false),
        onBills: true,
        inCosts: true,
      );
      expect((again.asksList, again.asksCosts), (false, false));
      // Without any rate there is nothing to ask.
      expect(_plan('Item,Rate\nThing,100\n', goods).asksList, isFalse);
      // The heading says it.
      final said = _plan(
        'Item,Rate (excl. GST),GST\nThing,100,18\n',
        goods,
        onBills: true,
        inCosts: true,
      );
      expect((said.inList, said.asksList), (false, false));
      expect(
        _plan(
          'All rates + GST extra\nItem,Rate,GST\nThing,100,18\n',
          goods,
        ).inList,
        isFalse,
      );
    });

    test('a rate of the shop counts where the list has none', () {
      final plan = _plan(
        'Item,Rate\nAtta,100\nBesan,100\n',
        [_has('Atta', cost: 105, gst: 5), _has('Besan', cost: 118)],
        onBills: true,
        usualRate: 18,
        inCosts: true,
      )..listHasGst(false);
      expect([for (final l in plan.lines) l.now], [105, 118]);
    });

    test('all prices moved by just the GST: the answer was wrong', () {
      final plan = _plan(
        'Item,Rate,GST\nAtta,100,18\nBesan,50,18\nChai,20,5\nDal,11,5\n',
        [
          _has('Atta', cost: 100),
          _has('Besan', cost: 50),
          _has('Chai', cost: 20),
          _has('Dal', cost: 10),
        ],
        onBills: true,
        inCosts: true,
      )..listHasGst(false);
      expect(plan.gstLooksWrong, isTrue);
      plan.listHasGst(true);
      expect(plan.gstLooksWrong, isFalse);
      expect(plan.of(RateMove.dearer).single.product.name, 'Dal');
    });
  });

  group('whose price it is', () {
    test('theirs last time, theirs always, or of nobody known', () {
      for (final (last, usual, theirs) in [
        ('gupta', '', true),
        ('sharma', 'gupta', true),
        ('', '', true),
        ('sharma', '', false),
        ('sharma', 'verma', false),
      ]) {
        final line = _one(
          _has('Thing', last: last, usual: usual),
          cost: '142',
        );
        expect(line.isTheirs, theirs, reason: '$last $usual');
        expect(line.isBoughtHere, theirs);
        final patch = line.costPatch(line.product.toMap())!;
        expect(patch['vendorPrices'], {'gupta': 142});
        expect(patch['vendorPriceDays'], {'gupta': Timestamp.fromDate(_day)});
        expect(patch['costPrice'], theirs ? 142 : null);
        // What was paid to Sharma is no price of Gupta.
        expect(
          patch['vendorPricesBefore'],
          theirs && last != 'sharma' ? {'gupta': 138} : null,
        );
        // Nobody is told to raise the price of what others bring.
        expect(line.sellNext, theirs ? 154 : null);
      }
    });

    test('the last price of this one, not of the last one', () {
      final line = _one(
        _has(
          'T',
          cost: 130,
          last: 'sharma',
          usual: 'gupta',
          asks: {'gupta': 138, 'sharma': 130},
        ),
        cost: '142',
      );
      expect((line.was, line.kept), (138, 12));
      final patch = line.costPatch(line.product.toMap())!;
      expect(patch['vendorPrices'], {'gupta': 142, 'sharma': 130});
      expect(patch['costPrice'], 142);
    });

    test('at the same price the last one paid stays: some were free', () {
      final line = _one(
        _has('Thing', cost: 125.45, asks: {'gupta': 138}),
        cost: '138',
      );
      expect(line.move, RateMove.same);
      final patch = line.costPatch(line.product.toMap())!;
      expect(patch.keys, unorderedEquals(['vendorPrices', 'vendorPriceDays']));
    });

    test('without the tick only this supplier has a new price', () {
      final plan = _plan('Item,Rate\nThing,142\n', [_has('Thing')])
        ..useAsCosts(false);
      final patch = plan.lines.single.costPatch(_has('Thing').toMap())!;
      expect(patch.containsKey('costPrice'), isFalse);
      expect(patch['vendorPrices'], {'gupta': 142});
    });
  });

  group('what is saved', () {
    final since = DateTime(2026, 12, 25, 18);

    test('a price somebody has set since stays, a typed one is meant', () {
      final line = _one(_has('Thing', mrp: 150), cost: '142', mrp: '165');
      final now = _has('Thing', sell: 160, mrp: 150).toMap();
      expect(
        line.pricePatch(line.product.toMap(), oldFirst: false, since: since),
        {'mrp': 165, 'sellingPrice': 165},
      );
      expect(line.pricePatch(now, oldFirst: false, since: since), {'mrp': 165});
      line.sellFor(158);
      expect(line.pricePatch(now, oldFirst: false, since: since), {
        'mrp': 165,
        'sellingPrice': 158,
      });
    });

    test('old packs first, at the old price', () {
      final line = _one(
        _has('Thing', cost: 8.6, sell: 10, mrp: 10, stock: 20),
        cost: '10.3',
        mrp: '12',
      );
      expect(line.hasOldPacks, isTrue);
      final patch = line.pricePatch(
        line.product.toMap(),
        oldFirst: true,
        since: since,
      )!;
      final waits = NextPrice.from(patch['nextPrice'])!;
      expect((waits.selling, waits.mrp, waits.old), (12, 12, 20));
      expect(patch.length, 1);
      // None left: nothing to wait for.
      expect(
        line.pricePatch(
          _has('Thing', cost: 8.6, sell: 10, mrp: 10, stock: 0).toMap(),
          oldFirst: true,
          since: since,
        ),
        {'mrp': 12, 'sellingPrice': 12},
      );
    });

    test('a new MRP that waits already is no news', () {
      final line = _one(
        _has(
          'T',
          cost: 10.3,
          sell: 10,
          mrp: 10,
          waits: NextPrice(selling: 12, mrp: 12, old: 20, since: _made),
        ),
        cost: '10.3',
        mrp: '12',
      );
      expect((line.move, line.sellNext), (RateMove.same, null));
    });

    test('counted in another unit since: left alone', () {
      final line = _one(_has('Thing', mrp: 150), cost: '142', mrp: '165');
      final other = _has('Thing', unit: 'box').toMap();
      expect(line.costPatch(other), isNull);
      expect(line.pricePatch(other, oldFirst: false, since: since), isNull);
    });

    test('stock is in none of it', () {
      final line = _one(_has('Thing', mrp: 150), cost: '142', mrp: '165');
      final all = {
        ...line.costPatch(line.product.toMap())!,
        ...line.pricePatch(
          line.product.toMap(),
          oldFirst: false,
          since: since,
        )!,
      };
      expect(all.keys, isNot(contains('quantity')));
      expect(all.keys, isNot(contains('locationQuantities')));
    });
  });

  group('names', () {
    final goods = [
      _has('Fortune Sunflower Oil 1L'),
      _has('Tata Salt 1kg', cost: 22, sell: 25),
    ];
    const csv =
        'Item,Rate\nFortune Sunflowr Oil 1L Pouch,142\nTata Salt 1kg,23\n';

    test('nearly the same is asked once, and never again', () {
      final plan = _plan(csv, goods);
      expect(plan.lines, hasLength(1));
      final guess = plan.alike.single;
      plan.isSame(guess, guess.alike.first);
      expect((plan.lines.length, plan.alike.length), (2, 0));
      expect(plan.of(RateMove.dearer), hasLength(2));

      final memory = RateMemory(
        names: RateMemory.read(RateMemory.write(plan.names)),
      );
      final next = _plan(csv, goods, memory: memory);
      expect((next.lines.length, next.alike.length), (2, 0));
    });

    test('another one: it is offered as something new, also next month', () {
      final plan = _plan(csv, goods);
      plan.isOther(plan.alike.single);
      expect(plan.others.single.name, 'Fortune Sunflowr Oil 1L Pouch');
      final next = _plan(
        csv,
        goods,
        memory: RateMemory(
          names: RateMemory.read(RateMemory.write(plan.names)),
        ),
      );
      expect((next.alike.length, next.others.length), (0, 1));
    });

    test('for how many a price is, is remembered as well', () {
      const boxes = 'Item,Rate\nParle G,100.80\n';
      final shop = [_has('Parle G', cost: 4.2, sell: 5)];
      final plan = _plan(boxes, shop);
      plan.lines.single.isForBox(24);
      final memory = RateMemory(
        names: RateMemory.read(RateMemory.write(plan.names)),
      );
      final next = _plan('Item,Rate\nPARLE-G,105.60\n', shop, memory: memory);
      expect((next.lines.single.ask, next.lines.single.now), (null, 4.4));
    });

    test('what cannot be read is as if nothing was there', () {
      for (final json in ['', 'nonsense', '[]', '{"a":[]}', '{"a":5}']) {
        expect(RateMemory.read(json), isEmpty, reason: json);
      }
    });
  });

  test('twice in the list, at two prices', () {
    final plan = _plan('Item,Rate\nThing,140\nThing,142\nThing,142\n', [
      _has('Thing'),
    ]);
    final line = plan.lines.single;
    expect((line.ask, line.goesIn), (RateAsk.twice, false));
    expect([for (final r in line.choices) r.cost], [140, 142]);
    line.takeRow(line.choices.first);
    expect((line.ask, line.now), (null, 140));
  });

  test('one name, two packs: mine is the one with my MRP', () {
    final plan = _plan('Item,MRP,Rate\nParle G,5,4.30\nParle G,10,8.60\n', [
      _has('Parle G', cost: 8.4, sell: 10, mrp: 10),
    ]);
    expect((plan.lines.single.ask, plan.lines.single.now), (null, 8.6));
    expect(plan.others.single.mrp, 5);
  });

  test('new things come in with their price, and with nothing in stock', () {
    final plan = _plan(
      'Item,MRP,Rate,Unit,Pcs per box\n'
      'Hide Seek,30,24,pcs,\nMunch,5,96,box,24\nThing,150,138,,\n',
      [_has('Thing', mrp: 150)],
    );
    plan.others[1].choose(true);
    plan.others[0]
      ..choose(true)
      ..sellFor(28);
    expect(plan.chosen, hasLength(2));
    final writes = plan.newGoods!.writes;
    expect(
      [
        for (final w in writes)
          (
            w.name,
            w.make['costPrice'],
            w.make['sellingPrice'],
            w.make['mrp'],
            w.make['baseUnit'],
            w.make['unitsPerPack'],
            w.make['preferredVendorId'],
          ),
      ],
      [
        ('Hide Seek', 24.0, 28.0, 30.0, 'pcs', 1, 'gupta'),
        ('Munch', 4.0, 5.0, 5.0, 'pcs', 24, 'gupta'),
      ],
    );
    expect(writes.every((w) => w.add.isEmpty && w.count == null), isTrue);
  });

  group('who sent it', () {
    const all = [
      (id: '1', name: 'Gupta Traders'),
      (id: '2', name: 'Sharma Agency'),
      (id: '3', name: 'Sharma'),
      (id: '4', name: 'Om'),
      (id: '5', name: 'New Delhi Stores'),
      (id: '6', name: 'New Mumbai Stores'),
    ];
    for (final (text, id) in [
      ('Gupta Traders rate list Dec.xlsx', '1'),
      ('gupta_dec_2026.xlsx', '1'),
      ('GUPTA TRADERS, Chandni Chowk', '1'),
      ('Sharma agency new rates', '2'),
      ('sharma rates', '3'),
      ('new rates', null),
      ('home things', null),
      ('rate list', null),
    ]) {
      test(text, () => expect(supplierIn([text], all)?.id, id));
    }
  });

  group('pasted from WhatsApp', () {
    test('a price each, or a price and the MRP', () {
      final prices = readTyped(
        '*Gupta Traders*\n*Oil*\nFortune oil 1L 142/-\nTata salt 1kg @ 22\n',
      );
      final read = typedGoods(prices.settled(BareNumbers.priceOnly));
      expect(read.askOwner, isTrue);
      final both = readTyped('Fortune oil 1L 142 165\nTata salt 1kg 22 28\n');
      expect(both.isTwoPrices, isTrue);
      final theirs = typedGoods(
        both.settled(BareNumbers.priceThenMrp),
        fromSupplier: true,
      );
      expect(
        [for (final g in theirs.goods) (g.cost, g.mrp, g.sell, g.stock)],
        [(142, 165, null, null), (22, 28, null, null)],
      );
      final turned = both.settled(BareNumbers.mrpThenPrice);
      expect((turned.first.price, turned.first.mrp), (165, 142));
    });

    test('a word about GST is for all prices, and no thing to buy', () {
      for (final (said, inside) in [
        ('Rates + GST extra', false),
        ('*GST extra*', false),
        ('All rates incl. GST', true),
        ('Thank you', null),
      ]) {
        final typed = readTyped('Fortune oil 1L 142\nTata salt 1kg 22\n$said');
        expect(typed.gstInside, inside, reason: said);
        expect(typed.lines.length, inside == null ? 3 : 2, reason: said);
      }
      // "Thank you" is not offered as something to sell.
      final plan = planRates(
        typedGoods(
          readTyped(
            'Fortune oil 1L 142\nSoap 30\nThank you',
          ).settled(BareNumbers.priceOnly),
          fromSupplier: true,
        ),
        ListShop(products: [_has('Fortune Oil 1L')]),
        supplierId: 'gupta',
        supplierName: 'Gupta Traders',
        day: _day,
      );
      expect([for (final o in plan.others) o.name], ['Soap']);
    });

    test('a list of one\'s own, with counts, is not asked about', () {
      final own = readTyped('parle g 10rs 24 pcs\nlux 38 rs 12 pcs\n');
      expect(typedGoods(own.lines).askOwner, isFalse);
      expect(readTyped('parle g 10 24\nlux 38 12\n').isTwoPrices, isFalse);
    });
  });
}
