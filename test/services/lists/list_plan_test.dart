import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/list_words.dart';
import 'package:stock_management/services/lists/sheet_file.dart';

final _day = DateTime(2025, 12, 25);

ProductModel thing(
  String name, {
  String? id,
  String size = '',
  String company = '',
  String category = 'Soap',
  Map<String, int> at = const {},
  int? quantity,
  double sell = 38,
  double cost = 0,
  double mrp = 0,
  String unit = 'pcs',
  String pack = 'box',
  int inPack = 1,
  String barcode = '',
  int low = 10,
  double? gst,
  String hsn = '',
}) => ProductModel(
  id: id ?? name.toLowerCase(),
  name: name,
  categoryId: category.toLowerCase(),
  categoryName: category,
  company: company,
  size: size,
  quantity: quantity ?? at.values.fold(0, (a, b) => a + b),
  locationQuantities: at,
  sellingPrice: sell,
  costPrice: cost,
  mrp: mrp,
  unit: unit,
  baseUnit: unit,
  packUnit: pack,
  unitsPerPack: inPack,
  barcode: barcode,
  lowStockThreshold: low,
  taxRate: gst,
  hsnCode: hsn,
  createdAt: _day,
  updatedAt: _day,
);

ListPlan plan(
  String csv,
  List<ProductModel> products, {
  StockWay? way,
  bool seesCosts = true,
  List<String> places = const ['Shop', 'Godown'],
}) => planList(
  readSheets([openText(csv)], places: places),
  ListShop(
    products: products,
    places: places,
    mainPlace: 'Shop',
    seesCosts: seesCosts,
    lowDefault: 7,
    categories: const {'soap': 'soap'},
    suppliers: const {'gupta traders': (id: 'v1', name: 'Gupta Traders')},
  ),
  way: way,
);

ListLine line(String csv, List<ProductModel> products, {StockWay? way}) =>
    plan(csv, products, way: way).lines.single;

void main() {
  test('the company in front of the name, on either side', () {
    final shop = [
      thing('Good Day 100g', company: 'Britannia'),
      thing('Britannia Marie Gold 250g'),
      thing('Good Day 100g', id: 'other', company: 'Parle'),
    ];
    ProductModel? found(String csv) => line(csv, shop).known;
    expect(
      found('Item,Rate\nBRITANNIA GOOD DAY 100 G,20\n')?.id,
      'good day 100g',
    );
    expect(
      found('Item,Brand,Rate\nMarie Gold 250g,Britannia,35\n')?.name,
      'Britannia Marie Gold 250g',
    );
    // Without a word about the company it could be either.
    expect(found('Item,Rate\nGood Day 100g,20\n'), isNull);
  });

  test('finds a thing that is written a little differently', () {
    final shop = [
      thing('Lux Soap', size: '100 g', at: {'Shop': 40}),
      thing('Parle-G', size: '70g', company: 'Parle', at: {'Shop': 5}),
      thing('Ghee', size: '0.5 kg', barcode: '8901030704833'),
    ];
    for (final (written, id) in [
      ('Lux  Soap,100g', 'lux soap'),
      ('LUX SOAP 100 GM,', 'lux soap'),
      ('lux-soap,0.1 kg', 'lux soap'),
      ('Parle G,70 g', 'parle-g'),
      ('ParleG 70gm,', 'parle-g'),
      ('Ghee,500 g', 'ghee'),
    ]) {
      final got = line('Item,Size,Qty\n$written,2\n', shop);
      expect(got.known?.id, id, reason: written);
      expect(got.checks, isEmpty, reason: written);
    }
    // The barcode is enough.
    expect(
      line('Item,Barcode,Qty\nGhee tin,8901030704833,2\n', shop).known?.id,
      'ghee',
    );
  });

  test('asks when it is only close, and never mixes two sizes', () {
    final shop = [
      thing('Lux Soap', size: '100g', at: {'Shop': 40}),
    ];
    final close = line('Item,Qty,Rate\nLux Soaps,24,38\n', shop);
    expect(close.known, isNull);
    expect(close.alike.single.id, 'lux soap');
    expect(close.checks.first, CheckKind.alike);
    expect(close.goesIn, isFalse, reason: 'it waits for an answer');

    close.isSameAs(shop.single);
    expect(close.goesIn, isTrue);
    expect(close.write.productId, 'lux soap');

    final other = line('Item,Size,Qty,Rate\nLux Soap,150g,24,60\n', shop);
    expect(other.known, isNull);
    expect(other.alike, isEmpty);
    expect(other.goesIn, isTrue);

    final again = line('Item,Qty,Rate\nLux Soaps,24,38\n', shop)
      ..isSameAs(null);
    expect(again.write.isNew, isTrue);
  });

  test('a kind in the field for the size does not hide a thing', () {
    // Many shops write "Tea & Coffee" there.
    final shop = [
      thing('Masala Chai 250g', size: 'Tea & Coffee', at: {'Shop': 40}),
      thing('Glucose Biscuits 100g', size: 'Biscuits', at: {'Shop': 40}),
      thing('Shirt', id: 'l', size: 'L'),
      thing('Shirt', id: 'xl', size: 'XL'),
    ];
    expect(
      line('Item,Qty\nMASALA CHAI 250 gm,2\n', shop).known?.id,
      'masala chai 250g',
    );
    final close = line('Item,Qty,Rate\nGlucose Biscuit 100g,2,38\n', shop);
    expect(close.alike.single.id, 'glucose biscuits 100g');
    expect(line('Item,Size,Qty\nShirt,XL,2\n', shop).known?.id, 'xl');
    expect(line('Item,Size,Qty,Rate\nShirt,M,2,300\n', shop).known, isNull);
    expect(line('Item,Size,Qty,Rate\nShirt,M,2,300\n', shop).alike, isEmpty);
    expect(line('Item,Qty\nShirt,2\n', shop).alike, hasLength(2));
    // In one list L and XL are two things.
    expect(
      plan('Item,Size,Qty\nKurti,L,2\nKurti,XL,3\n', []).lines,
      hasLength(2),
    );
  });

  test('the company tells two things of one name apart', () {
    final shop = [
      thing('Basmati Rice', id: 'gate', company: 'India Gate'),
      thing('Basmati Rice', id: 'daawat', company: 'Daawat'),
    ];
    expect(
      line('Item,Brand,Qty\nBasmati Rice,Daawat,2\n', shop).known?.id,
      'daawat',
    );
    final open = line('Item,Qty\nBasmati Rice,2\n', shop);
    expect(open.known, isNull);
    expect(open.alike, hasLength(2));
    expect(
      line('Item,Brand,Qty,Rate\nBasmati Rice,Kohinoor,2,90\n', shop).known,
      isNull,
    );
  });

  test('stock, by unit', () {
    for (final (what, product, row, pieces) in [
      ('pieces', thing('Lux', at: {'Shop': 40}), 'Lux,24 pcs', 24),
      ('no unit', thing('Lux', at: {'Shop': 40}), 'Lux,24', 24),
      ('"Nos"', thing('Lux', at: {'Shop': 40}), 'Lux,24 Nos', 24),
      ('its own box', thing('Lux', inPack: 12), 'Lux,5 box', 60),
      ('box and pieces', thing('Lux', inPack: 12), 'Lux,2 box 5 pcs', 29),
      ('a dozen', thing('Lux'), 'Lux,2 dozen', 24),
      ('by the dozen', thing('Egg', unit: 'dozen'), 'Egg,24 pcs', 2),
      ('counted in boxes', thing('Tile', unit: 'box'), 'Tile,5 box', 5),
      ('kilos in grams', thing('Dal', unit: 'g'), 'Dal,12.5 kg', 12500),
      ('grams in kilos', thing('Dal', unit: 'kg'), 'Dal,2500 g', 2),
      ('packets as pieces', thing('Lux'), 'Lux,3 pkt', 3),
      ('half a kilo less', thing('Dal', unit: 'kg'), 'Dal,12.5 kg', 12),
      ('nothing', thing('Lux', at: {'Shop': 4}), 'Lux,0', 0),
      ('less than nothing', thing('Lux'), 'Lux,-7', 0),
    ]) {
      final got = line('Item,Qty\n$row\n', [product], way: StockWay.cameIn);
      expect(got.known, isNotNull, reason: what);
      expect(got.stockSum, pieces, reason: what);
    }
  });

  group('the GST in a selling price', () {
    ListPlan read(String csv, {bool? inShop, bool keeps = true}) => planList(
      readSheets([openText(csv)]),
      ListShop(gstInPrices: inShop, usualGst: 5),
      keepsBillPrice: keeps,
    );
    const head = 'Item,Qty,Sale Price,Tax Rate,Inclusive Of Tax,MRP\n';

    test('it is in the list, and comes on top in the shop', () {
      const csv =
          '${head}Lux,1,118,18%,Inclusive,\nVim,1,10.60,18%,Inclusive,\n'
          'Rice,1,60,0%,Inclusive,\nTea,1,105,,Inclusive,\n'
          'Rin,1,100,18%,Exclusive,\n';
      final plan = read(csv, inShop: false);
      expect(
        [for (final l in plan.lines) (l.goods.name, l.sell, l.gstDiffers)],
        [
          ('Lux', 100, true),
          ('Vim', 8.9831, true),
          ('Rice', 60, false),
          // No rate of its own: what is usual in the shop.
          ('Tea', 100, true),
          ('Rin', 100, false),
        ],
      );
      expect(plan.lines.first.billPrices, (asWritten: 139.24, asMeant: 118));
      // The customer pays the same to the paisa, also for ten.
      expect((8.9831 * 10 * 1.18 * 100).round(), 10600);
      // Somebody says that the number is the price before GST.
      final other = read(csv, inShop: false, keeps: false);
      expect([for (final l in other.lines) l.sell], [118, 10.60, 60, 105, 100]);
      // Nothing to turn where the bills have no GST, or list and shop agree.
      for (final inShop in [null, true]) {
        expect(read(csv, inShop: inShop).lines.take(4).map((l) => l.sell), [
          118,
          10.60,
          60,
          105,
        ]);
      }
    });

    test('where the rate has ended it goes by what the bills take', () {
      final plan = read('${head}Coke,1,105,28%,Inclusive,\n', inShop: false);
      final coke = plan.lines.single;
      // Nobody has said what it is now, so the bills take the usual 5%.
      expect((coke.gst, coke.sell), (null, 100));
      plan.gstBecomes(28, coke.suggestedGst, 40);
      expect((coke.gst, coke.sell), (40, 75));
    });

    test('sold for less than it costs: both with the GST, or both without', () {
      ListLine tea({bool? inPrices, bool? inCosts, double sale = 11}) =>
          planList(
            readSheets([
              openText(
                'Item,Qty,Sale Price,Purchase Price,GST%\n'
                'Tea,1,$sale,10.5,18\n',
              ),
            ]),
            ListShop(gstInPrices: inPrices, gstInCosts: inCosts),
          ).lines.single;
      bool low(ListLine l) => l.checks.contains(CheckKind.belowCost);
      expect(low(tea(sale: 10)), isTrue);
      expect(low(tea()), isFalse);
      // 11 with the GST in it is 9.32, and the shop pays 10.50 before GST.
      expect(low(tea(inPrices: true, inCosts: false)), isTrue);
      expect(low(tea(inPrices: true, inCosts: true)), isFalse);
      // Without a word about the buying prices nobody is worried for nothing.
      expect(low(tea(inPrices: true)), isFalse);
      expect(low(tea(inPrices: false, sale: 10)), isFalse);
      expect(low(tea(inPrices: false, sale: 8)), isTrue);
    });

    test('it is not in the list, and it is in the prices of the shop', () {
      final plan = read(
        'Item,Qty,Sale Price (excl. GST),GST%\nLux,1,100,18\n',
        inShop: true,
      );
      expect(plan.lines.single.sell, 118);
      expect(plan.lines.single.billPrices, (asWritten: 100, asMeant: 118));
    });

    test('the MRP tells it too', () {
      bool? inside(String rows) => readSheets([
        openText('Item,Qty,Sale Price,GST%,MRP\n$rows'),
      ]).sellHasGst;
      expect(inside('Lux,1,38,18,40\nVim,1,10,18,10\nRin,1,20,0,22\n'), isTrue);
      expect(inside('Lux,1,30,18,40\nVim,1,8,18,10\n'), isNull);
    });

    test('brought again it is the same price', () {
      const csv = '${head}Lux,1,118,18%,Inclusive,\n';
      final shop = [thing('Lux', sell: 100, gst: 18)];
      final plan = planList(
        readSheets([openText(csv)]),
        ListShop(products: shop, gstInPrices: false),
        keepsBillPrice: true,
        way: StockWay.none,
      );
      expect(plan.lines.single.write.set, isEmpty);
    });
  });

  group('prices beside a box', () {
    const head = 'Item,Unit,Pcs per box,Qty,Sale Price,Purchase Price,MRP\n';

    test('dearer than the MRP is the price of the box', () {
      final got = line('${head}Coke 250ml,Box,24,5,480,400,25\n', []);
      expect(got.checks, isEmpty);
      final coke = got.asProduct;
      expect((coke.sellingPrice, coke.mrp, coke.quantity), (20, 25, 120));
      expect(coke.costPrice, closeTo(16.6667, .0001));
      expect(
        (coke.baseUnit, coke.unitsPerPack, coke.packUnit),
        ('pcs', 24, 'box'),
      );
    });

    test('else it is asked once, for all of them', () {
      ListPlan both() => plan(
        '${head}Coke 250ml,Box,24,5,480,400,\nLux,Box,12,2,120,,120\n'
        'Vim Bar,Pcs,,7,10,8,10\n',
        [],
      );
      final asked = both();
      expect(
        [for (final l in asked.lines) l.checks.contains(CheckKind.boxPrice)],
        [true, true, false],
      );
      expect(asked.writes.map((w) => w.name), ['Vim Bar']);
      asked.pricesAreForBox(true);
      expect(asked.toCheck, isEmpty);
      expect(
        [for (final l in asked.lines) (l.sell, l.mrp)],
        [(20.0, null), (10.0, 10.0), (10.0, 10.0)],
      );
      final other = both()..pricesAreForBox(false);
      expect(
        [for (final l in other.lines) (l.sell, l.mrp)],
        [(480.0, null), (120.0, 120.0), (10.0, 10.0)],
      );
    });

    test('of a thing the shop has, whatever is nearer to its price', () {
      final shop = [thing('Lux', inPack: 12, sell: 10)];
      final box = line('Item,Unit,Qty,Sale Price\nLux,Box,5,126\n', shop);
      expect((box.sell, box.stockSum), (10.5, 60));
      expect(box.checks, isEmpty);
      final one = line('Item,Unit,Qty,Sale Price\nLux,Box,5,11\n', shop);
      expect((one.sell, one.stockSum), (11, 60));
    });

    test('a thing sold by the box keeps its price', () {
      final tile = line('Item,Unit,Qty,Sale Price\nTile,Box,5,900\n', []);
      expect((tile.sell, tile.unit), (900, 'box'));
      expect(tile.checks, isEmpty);
    });
  });

  test('a box nobody knows is asked about, not taken for a piece', () {
    final got = line('Item,Qty\nLux,5 box\n', [
      thing('Lux', at: {'Shop': 40}),
    ], way: StockWay.cameIn);
    expect(got.stock, isNull);
    expect(got.checks, contains(CheckKind.boxes));
    expect(got.goesIn, isFalse);
    got.boxHolds(24);
    expect(got.stockSum, 120);
    expect(got.stockAfter, 160);
    expect(got.write.add, {'Shop': 120});
    // The list may say it itself.
    expect(
      line('Item,Qty,Pcs per box\nLux,5 box,12\n', [thing('Lux')]).stockSum,
      60,
    );
    // Something new may be counted in boxes.
    final tile = line('Item,Qty\nTile,5 box\n', []);
    expect((tile.unit, tile.stockSum), ('box', 5));
    // But "2 box 5 pcs" cannot be added up.
    final both = line('Item,Qty\nTile,2 box 5 pcs\n', []);
    expect(both.checks, contains(CheckKind.boxes));
    both.boxHolds(10);
    expect((both.unit, both.stockSum), ('pcs', 25));
    expect(both.asProduct.unitsPerPack, 10);
  });

  test('came in, or all there is', () {
    final shop = [
      thing('Lux', at: {'Shop': 40}),
    ];
    final came = line('Item,Qty\nLux,24\n', shop, way: StockWay.cameIn);
    expect((came.stockNow, came.stockAfter), (40, 64));
    expect(came.write.add, {'Shop': 24});
    expect(came.write.count, isNull);
    final all = line('Item,Qty\nLux,24\n', shop, way: StockWay.allIHave);
    expect((all.stockNow, all.stockAfter), (40, 24));
    expect(all.write.count, {'Shop': 24});
    expect(all.write.add, isEmpty);

    // What the heading says.
    expect(plan('Item,Qty\nLux,24\n', shop).way, StockWay.cameIn);
    expect(plan('Item,Closing Stock\nLux,24\n', shop).way, StockWay.allIHave);
    expect(plan('Item,Cl. Stock\nLux,24\n', shop).way, StockWay.allIHave);
    expect(plan('Item,Rate\nLux,24\n', shop).way, StockWay.none);
  });

  test('places are the ones of the shop, and the road is none', () {
    final shop = [
      thing('Lux', at: {'Shop': 40}),
    ];
    // "shop" was a second place nobody could sell from.
    expect(
      line(
        'Item,Location,Qty\nLux,shop,5\n',
        shop,
        way: StockWay.cameIn,
      ).write.add,
      {'Shop': 5},
    );
    expect(
      line(
        'Item,Godown,Qty\nLux,GODOWN,5\n',
        shop,
        way: StockWay.cameIn,
      ).write.add,
      {'Godown': 5},
    );
    // Without a place: where it stands, and for something new the main one.
    expect(
      line('Item,Qty\nLux,5\n', [
        thing('Lux', at: {'Godown': 4}),
      ], way: StockWay.cameIn).write.add,
      {'Godown': 5},
    );
    expect(line('Item,Qty,Rate\nVim,5,10\n', []).write.add, {'Shop': 5});

    // In two places, and the list has one number for both.
    final both = thing('Lux', at: {'Shop': 30, 'Godown': 10, 'In transit': 6});
    final all = line('Item,Qty\nLux,24\n', [both], way: StockWay.allIHave);
    expect((all.stockNow, all.stockAfter), (40, 24));
    expect(all.write.count, {'': 24});

    // Our own file names the road for people. It counts nothing there.
    const own =
        'Product Name,Locations,Low Stock Threshold\n'
        'Lux,"Shop:12, On the way:6",10\n';
    final back = line(own, [both], way: StockWay.allIHave);
    expect(back.write.count, {'Shop': 12});
    expect(back.stockAfter, 22, reason: 'the godown still has its 10');
    expect(line(own, []).write.add, {'Shop': 18});
  });

  test('the same thing twice in one list', () {
    final got = line('Item,Qty,Rate\nLux,12,38\nLUX,24,40\n', [
      thing('Lux', at: {'Shop': 1}),
    ], way: StockWay.cameIn);
    expect(got.rows, hasLength(2));
    expect(got.checks, [CheckKind.twice]);
    expect(got.stockSum, 36);
    expect(got.sell, 40);
    got.take(Twice.last);
    expect(got.stockSum, 24);
    expect(got.checks, isEmpty);
    got.countIs(30);
    expect(got.stockSum, 30);
    expect(got.checks, isEmpty);
    // In boxes: "2 together" were two pieces, and not two boxes.
    final boxes = line(
      'Item,Unit,Pcs per box,Qty,Rate,MRP\nCoke,Box,24,1,480,25\n'
      'Coke,Box,24,2,480,25\n',
      [],
    );
    expect(boxes.checks, [CheckKind.twice]);
    expect(boxes.twiceSums, (together: 72, last: 48));
    boxes.take(Twice.together);
    expect(boxes.asProduct.quantity, 72);
    // The very same line counts once, and it is still asked.
    final same = line('Item,Qty,Rate\nLux,12,38\nLux,12,38\n', []);
    expect((same.stockSum, same.isSameLine), (12, true));
    expect(same.checks, [CheckKind.twice]);
    same.take(Twice.together);
    expect(same.stockSum, 24);
    // Nothing and nothing is nothing, whichever counts.
    expect(line('Item,Qty,Rate\nLux,0,38\nLux,0,38\n', []).checks, isEmpty);
    // The old and the new price on the pack are two things.
    expect(
      plan('Item,MRP,Qty\nParle G,10,5\nParle G,12,8\n', []).lines,
      hasLength(2),
    );
  });

  test('two rows for one thing: two places, a gap, one barcode', () {
    // Each used to be added to the same 40, and the last one won.
    final shop = [
      thing('Lux', at: {'Shop': 40}, barcode: 'ABC'),
    ];
    final two = line(
      'Item,Location,Qty\nLux,Shop,10\nLux,Godown,5\n',
      shop,
      way: StockWay.cameIn,
    );
    expect(two.write.add, {'Shop': 10, 'Godown': 5});
    expect(two.stockAfter, 55);
    final gap = line(
      'Item,Qty,Purchase Rate,Min Stock\nLux,10,7.5,\nLux,5,,20\n',
      shop,
      way: StockWay.cameIn,
    );
    expect((gap.cost, gap.goods.low, gap.stockSum), (7.5, 20, 15));
    final code = line(
      'Item,Barcode,Qty\nLux A,ABC,10\nLux B,abc,5\n',
      shop,
      way: StockWay.cameIn,
    );
    expect(code.stockAfter, 55);
    final fresh = line('Item,Qty\nBrand New,4\nBrand New,6\n', []);
    expect(fresh.stockSum, 10);
  });

  test('"no barcode" does not make one thing of all', () {
    final got = plan(
      'Item,Barcode,Qty,Rate\nLux,NA,1,38\nVim,NA,2,10\nRin,0,3,20\n',
      [],
    );
    expect(got.lines, hasLength(3));
  });

  test('what a list changes, and what it leaves alone', () {
    final shop = [
      thing(
        'Lux',
        at: {'Shop': 40},
        sell: 36,
        cost: 30,
        mrp: 38,
        low: 25,
        hsn: '3401',
        gst: 18,
      ),
    ];
    final got = line(
      'Item,Category,Qty,Sale Rate,Purchase Rate,MRP,HSN,GST,Barcode\n'
      'Lux,Toiletries,0,38,,38,9999,,8901030704833\n',
      shop,
    );
    final write = got.write;
    // The limit people set by hand stays, and nothing said about GST is not 0.
    expect(write.set, {'sellingPrice': 38.0});
    // Only what was empty is filled in: the shop has its own HSN and category.
    expect(write.fill, {'barcode': '8901030704833'});
    expect(got.changes.map((c) => c.field), [
      ListField.sell,
      ListField.barcode,
    ]);
    // The same list again changes nothing.
    expect(line('Item,Sale Rate\nLux,36\n', shop).write.isEmpty, isTrue);
  });

  test('something new has everything the list says', () {
    final got = line(
      'Item,Brand,Group,Size,Qty,Rate,Purchase Rate,MRP,HSN,GST,Supplier,'
      'Barcode,Min Stock\n'
      'Lux Soap,HUL,soap,100g,24,36,33.2,38,3401,18%,gupta traders,'
      '8901030704833,5\n',
      [],
    );
    final product = got.asProduct;
    expect(
      (
        product.company,
        product.categoryId,
        product.size,
        product.quantity,
        product.sellingPrice,
        product.costPrice,
        product.mrp,
      ),
      ('HUL', 'soap', '100g', 24, 36.0, 33.2, 38.0),
    );
    expect(
      (
        product.hsnCode,
        product.taxRate,
        product.preferredVendorId,
        product.barcode,
        product.lowStockThreshold,
      ),
      ('3401', 18.0, 'v1', '8901030704833', 5),
    );
    expect(line('Item,Rate\nVim,10\n', []).asProduct.lowStockThreshold, 7);
    expect(line('Item,Rate\nVim,10\n', []).asProduct.taxRate, isNull);
    final json = got.write.toJson();
    final back = ListWrite.fromJson(json);
    expect(back.toJson(), json);
    expect(back.make['sellingPrice'], 36);
    expect(back.make.containsKey('quantity'), isFalse);
  });

  test('buying prices only for people who see them', () {
    const csv = 'Item,Purchase Rate,Sale Rate,Supplier\nLux,20,38,Metro\n';
    final got = plan(csv, [thing('Lux', cost: 30, sell: 36)], seesCosts: false);
    expect(got.lines.single.write.set, {'sellingPrice': 38.0});
    expect(got.lines.single.write.fill, isEmpty);
    expect(got.newSuppliers, isEmpty);
    expect(got.lines.single.checks, isEmpty);
    expect(plan(csv, []).newSuppliers, ['Metro']);
  });

  test('prices worth a second look', () {
    final shop = [thing('Lux', sell: 10, cost: 8)];
    // The price of a box.
    final box = line('Item,Sale Rate\nLux,120\n', shop);
    expect(box.checks, [CheckKind.jump]);
    expect(box.write.isEmpty, isTrue, reason: 'the old price stays');
    expect(box.asProduct.sellingPrice, 10);
    final high = line('Item,Sale Rate,MRP\nLux,120,12\n', shop);
    expect(high.checks, [CheckKind.jump], reason: 'one question, not two');
    high.keepPrice();
    expect(high.checks, isEmpty);
    expect(high.write.set, {'mrp': 12.0});
    box.priceIsRight();
    expect(box.write.set, {'sellingPrice': 120.0});

    final swapped = line('Item,Sale Rate,Purchase Rate\nVim,8,10\n', []);
    expect(swapped.checks, [CheckKind.belowCost]);
    swapped.swapPrices();
    expect((swapped.sell, swapped.cost), (10.0, 8.0));
    expect(swapped.checks, isEmpty);

    expect(line('Item,Sale Rate,MRP\nVim,12,10\n', []).checks, [
      CheckKind.aboveMrp,
    ]);
    final none = line('Item,Qty,Rate\nVim,4,10-12\n', []);
    expect(none.checks, [CheckKind.noPrice]);
    expect(none.goods.strange[ListField.sell], '10-12');
    expect(none.goesIn, isTrue);
    none.sellFor(11);
    expect(none.checks, isEmpty);
    expect(none.asProduct.sellingPrice, 11);
  });

  test('rates that have ended: one answer for all of them', () {
    final got = plan(
      'Item,HSN,Rate,GST\n'
      'Umbrella,6601,300,12\nButter,0405,60,12%\nFly ash brick,6815,8,12\n'
      'Cement,2523,390,28\nCola,2202,40,28\nBeedi,24031921,20,28\nPen,,10,18\n',
      [],
    );
    ListLine of(String name) =>
        got.lines.firstWhere((l) => l.goods.name == name);
    expect(
      {for (final l in got.lines) l.goods.name: l.suggestedGst}
        ..removeWhere((name, _) => name == 'Pen'),
      {
        'Umbrella': 5,
        'Butter': 5,
        'Fly ash brick': 5,
        'Cement': 18,
        'Cola': 40,
        'Beedi': 18,
      },
    );
    expect(of('Umbrella').checks, [CheckKind.oldGst]);
    // Without an answer the ended rate is not saved.
    expect(of('Umbrella').asProduct.taxRate, isNull);
    // Bricks kept it.
    expect(of('Fly ash brick').checks, isEmpty);
    expect(of('Fly ash brick').asProduct.taxRate, 12);

    // The shop has a rate of today for it, so there is nothing to ask.
    final has = line('Item,Rate,GST\nMango Drink,70,12\n', [
      thing('Mango Drink', sell: 70, gst: 5),
    ]);
    expect(has.checks, isEmpty);
    expect(has.write.isEmpty, isTrue);

    got.gstBecomes(12, 5, 5);
    got.gstBecomes(28, 18, 18);
    expect(of('Umbrella').asProduct.taxRate, 5);
    expect(of('Butter').asProduct.taxRate, 5);
    expect(of('Cement').asProduct.taxRate, 18);
    expect(of('Cola').asProduct.taxRate, isNull);
    of('Cola').gstNow = 40;
    expect(of('Cola').asProduct.taxRate, 40);
  });

  test('loose goods by the gram, when asked', () {
    final got = plan(
      'Item,Qty,Rate,Cost\nSugar,12.5 kg,45,41\nPen,3,10,8\n',
      [],
    );
    final sugar = got.lines.first;
    expect(sugar.checks, [CheckKind.half]);
    expect((sugar.stockSum, sugar.unit), (12, 'kg'));
    got.inGrams(true);
    expect(sugar.checks, isEmpty);
    final product = sugar.asProduct;
    expect((product.quantity, product.baseUnit), (12500, 'g'));
    expect((product.packUnit, product.unitsPerPack), ('kg', 1000));
    expect((product.sellingPrice, product.costPrice), (0.045, 0.041));
    expect(got.lines.last.asProduct.quantity, 3);
    expect(got.lines.last.asProduct.baseUnit, 'pcs');
  });

  test('new shelves are counted once, however they are written', () {
    final got = plan(
      'Item,Category,Rate\nLux,Soap,38\nMaggi,Snacks,14\nChips,snacks ,10\n',
      [],
    );
    expect(got.newCategories, ['Snacks']);
  });

  test('a file of our own puts right what a person changed', () {
    const head =
        'Product Name,Category,Company,Unit,Locations,'
        'Low Stock Threshold,Selling Price,ID\n';
    final shop = [
      thing('Lux', at: {'Shop': 4}, company: 'HUL', low: 10, sell: 38),
      thing('Dal', unit: 'kg', at: {'Shop': 9}, category: 'Grocery', sell: 90),
    ];
    final got = plan(
      '${head}Lux Soap,Soap,Unilever,pcs,Shop:4,12,38,lux\n'
      'Dal,Grocery,,kg,Shop:9,10,90,dal\n',
      shop,
    );
    expect(got.ownFile, isTrue);
    expect(got.lines.first.write.set, {
      'name': 'Lux Soap',
      'company': 'Unilever',
      'lowStockThreshold': 12,
    });
    expect(got.lines.last.write.set, isEmpty, reason: 'kg stays kg');
  });

  test('5,000 rows against 5,000 things', () {
    final shop = [
      for (var i = 0; i < 5000; i++)
        thing('Brand${i % 70} Thing $i', id: '$i', at: {'Shop': i % 50}),
    ];
    final csv = StringBuffer('Item,Qty,Rate\n');
    for (var i = 0; i < 5000; i++) {
      // Half of them are spelled a little differently, or are new.
      csv.writeln(
        i.isEven
            ? 'BRAND${i % 70} thing-$i,3,39'
            : 'Brand${i % 70} Stuff $i,3,39',
      );
    }
    final list = readSheets([openText(csv.toString())]);
    final watch = Stopwatch()..start();
    final got = planList(
      list,
      ListShop(products: shop, places: const ['Shop']),
    );
    final writes = got.writes.length;
    final checks = got.toCheck.length;
    watch.stop();
    // ignore: avoid_print
    print(
      'Error-free plan in ${watch.elapsedMilliseconds} ms, $writes, $checks',
    );
    expect(got.lines, hasLength(5000));
    expect(got.lines.where((l) => !l.isNew).length, 2500);
    expect(watch.elapsedMilliseconds, lessThan(6000));
  });
}
