import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/pos_cart.dart';
import 'package:stock_management/models/pos_slip.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/screens/pos/pos_controller.dart';
import 'package:stock_management/services/pos_draft_store.dart';

/// The counter and goods that are tied up for somebody.
void main() {
  final day = DateTime(2026, 12, 22);
  late Map<String, ProductModel> products;
  late BillingSettings settings;
  late PosController pos;
  var ids = 0;

  ProductModel product(
    String id, {
    Map<String, int> at = const {'Main': 3},
    Map<String, int> kept = const {},
    double sell = 1000,
  }) => ProductModel(
    id: id,
    name: id.toUpperCase(),
    categoryId: 'c',
    quantity: at.values.fold(0, (a, b) => a + b),
    locationQuantities: at,
    heldQuantity: kept.values.fold(0, (a, b) => a + b),
    heldLocationQuantities: kept,
    sellingPrice: sell,
    createdAt: day,
    updatedAt: day,
  );

  StockHoldModel line(
    String slip,
    String goods,
    int many, {
    int no = 0,
    String place = 'Main',
    String who = 'Sharma ji',
    String customer = 'sharma',
    double? price = 920,
  }) => StockHoldModel(
    id: '$slip-$no',
    productId: goods,
    productName: goods.toUpperCase(),
    location: place,
    quantity: many,
    sourceType: StockHoldSourceType.slip,
    sourceId: slip,
    customerId: customer,
    customerName: who,
    price: price,
    createdAt: day,
    updatedAt: day,
  );
  NameSlip slip(List<StockHoldModel> lines) => NameSlip.of(lines).single;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    settings = const BillingSettings();
    products = {
      // Three stand there, two of them for Sharma ji.
      'saree': product('saree', kept: {'Main': 2}),
      'shirt': product('shirt', at: {'Main': 1}, kept: {'Main': 1}, sell: 450),
      'tea': product('tea', at: {'Main': 9}, sell: 40),
    };
    pos = PosController(
      companyId: 'c1',
      userId: 'u1',
      newId: () => 'bill-${ids++}',
      settings: () => settings,
      productById: (id) => products[id],
      priceFor: (p, customer, quantity) => p.sellingPrice,
      locations: () => const ['Main', 'Warehouse'],
    );
  });

  final sharma = slip([line('s1', 'saree', 2), line('s1', 'shirt', 1, no: 1)]);
  List<(String, int, double, bool)> bill() => [
    for (final l in pos.cart.lines)
      (l.productId, l.quantity, l.unitPrice, l.fromSlip),
  ];

  group('somebody wants what is kept', () {
    test('the free one goes, and then it is said', () {
      expect(pos.add(products['saree']!), isA<PosAdded>());
      final answer = pos.add(products['saree']!);
      expect(answer, isA<PosKept>());
      expect(
        (answer as PosKept).reason,
        'SAREE: 2 pcs are there, but kept aside for somebody.',
      );
      expect(pos.cart.unitCount, 1);
    });

    // It sold them without a word, and wrote a piece into the stock that was not
    // there.
    test('also in a shop that sells beyond its records', () {
      settings = settings.copyWith(allowSaleBeyondStock: true);
      expect(pos.add(products['shirt']!), isA<PosKept>());
      expect(
        pos.add(products['shirt']!, moreThere: true),
        isA<PosAdded>(),
        reason: 'somebody looked, and there is another one',
      );
      final onBill = pos.cart.lines.single;
      expect(pos.setQuantity(onBill.id, 2), isNull);
    });

    test('and on the plus of a line', () {
      pos.add(products['saree']!);
      final refused = pos.changeQuantity(pos.cart.lines.single.id, 1);
      expect(refused, contains('left at Main'));
      expect(pos.keptForOthers(products['saree']!), 2);
    });

    test('nothing is there at all: that is no question of whose', () {
      products['tea'] = product('tea', at: {}, sell: 40);
      expect(pos.add(products['tea']!), isA<PosNotAdded>());
    });
  });

  group('it is the person themselves', () {
    test('name and goods go on the bill, at the price on the slip', () {
      expect(pos.takeSlip(sharma), isNull);
      expect(bill(), [('saree', 2, 920, true), ('shirt', 1, 920, true)]);
      expect(
        (pos.cart.customerId, pos.cart.customerName),
        ('sharma', 'Sharma ji'),
      );
      // No reduction the helper gives: it was agreed on.
      expect(pos.cart.reductionPercent, 0);
      expect(pos.keptForOthers(products['saree']!), 0);
      expect(pos.freeAt(products['saree']!, 'Main'), 1);
    });

    test('what was rung up before is theirs, not on top of theirs', () {
      pos.add(products['tea']!);
      pos.add(products['saree']!);
      // The second tap finds only kept ones.
      pos.takeSlip(sharma, product: products['saree'], asked: 1);
      expect(bill(), [
        ('saree', 2, 920, true),
        ('shirt', 1, 920, true),
        ('tea', 1, 40, false),
      ]);
    });

    test('more than is tied up costs what it costs today', () {
      products['saree'] = product('saree', at: {'Main': 5}, kept: {'Main': 2});
      for (var i = 0; i < 3; i++) {
        pos.add(products['saree']!);
      }
      pos.takeSlip(sharma, product: products['saree'], asked: 1);
      expect(bill(), [
        ('saree', 2, 920, true),
        ('shirt', 1, 920, true),
        ('saree', 2, 1000, false),
      ]);
      expect(pos.freeAt(products['saree']!, 'Main'), 1);
    });

    test('plus on a tied line does not go past the slip', () {
      pos.takeSlip(sharma);
      final saree = pos.cart.lines.first;
      expect(
        pos.changeQuantity(saree.id, 1),
        'Only 2 pcs of SAREE are tied up at this price. Tap it on the shelf for '
        'another.',
      );
      expect(pos.add(products['saree']!), isA<PosAdded>());
      expect(bill().last, ('saree', 1, 1000, false));
    });

    test(
      'they take one now: the other stays tied, and comes back on a tap',
      () {
        pos.takeSlip(sharma);
        final saree = pos.cart.lines.first;
        pos.changeQuantity(saree.id, -1);
        expect(bill().first, ('saree', 1, 920, true));
        pos.removeLine(saree.id);
        expect(pos.add(products['saree']!, quantity: 2), isA<PosAdded>());
        expect(bill().last, ('saree', 2, 920, true));
      },
    );

    test('goods that lie elsewhere leave from there', () {
      products['saree'] = product(
        'saree',
        at: {'Main': 1, 'Warehouse': 4},
        kept: {'Main': 1, 'Warehouse': 1},
      );
      pos.takeSlip(
        slip([
          line('s1', 'saree', 1),
          line('s1', 'saree', 1, no: 1, place: 'Warehouse'),
        ]),
      );
      expect(
        [for (final l in pos.cart.lines) (l.location, l.quantity)],
        [('Main', 1), ('Warehouse', 1)],
      );
      expect(
        pos.setLineLocation(pos.cart.lines.last.id, 'Main'),
        contains('leaves from there'),
      );
    });

    test('kept without a place, as before there were slips', () {
      products['saree'] = product(
        'saree',
        at: {'Main': 2},
        kept: {kUnassignedHoldLocation: 2},
      );
      expect(pos.add(products['saree']!), isA<PosKept>());
      pos.takeSlip(slip([line('s1', 'saree', 2, place: '', price: null)]));
      expect(bill(), [('saree', 2, 1000, true)]);
      expect(pos.cart.lines.single.location, 'Main');
      expect(pos.freeAt(products['saree']!, 'Main'), 0);
    });

    test('one bill takes one slip', () {
      pos.takeSlip(sharma);
      final gupta = slip([
        line('s2', 'tea', 1, who: 'Gupta ji', customer: 'gupta'),
      ]);
      expect(pos.takeSlip(gupta), contains('slip of Sharma ji'));
      expect(pos.cart.customerName, 'Sharma ji');
    });

    test('another customer sends the slip off the bill, and Undo back', () {
      pos.takeSlip(sharma);
      pos.add(products['tea']!);
      pos.setCustomer(
        CustomerModel(
          id: 'gupta',
          name: 'Gupta',
          createdAt: day,
          updatedAt: day,
        ),
      );
      expect(bill(), [('tea', 1, 40, false)]);
      expect(pos.cart.slip, isNull);
      pos.undo();
      expect(pos.cart.slip!.id, 's1');
      expect(bill(), hasLength(3));
    });

    test('a slip with only a name on it takes the customer one chooses', () {
      pos.takeSlip(
        slip([line('s1', 'saree', 2, who: 'Meena, blue gate', customer: '')]),
      );
      expect(
        (pos.cart.customerId, pos.cart.customerName),
        ('', 'Meena, blue gate'),
      );
      pos.setCustomer(
        CustomerModel(
          id: 'meena',
          name: 'Meena',
          createdAt: day,
          updatedAt: day,
        ),
      );
      expect(pos.cart.slip!.id, 's1');
      expect(bill(), [('saree', 2, 920, true)]);
    });

    test('some of it was handed out on another phone', () {
      pos.takeSlip(sharma);
      pos.slipIs(slip([line('s1', 'saree', 1)]));
      expect(pos.cart.slip!.keptOf('saree'), 1);
      expect(pos.cart.slip!.keptOf('shirt'), 0);
    });
  });

  group('it goes to somebody else', () {
    PosLent lent(int many, {String place = 'Main'}) => PosLent(
      lineId: 's1-0',
      name: 'Sharma ji',
      productId: 'saree',
      place: place,
      many: many,
    );

    test('one more for each time it was said', () {
      pos.add(products['saree']!);
      expect(pos.soldFromOthers, isEmpty);
      pos.lend(lent(1));
      expect(pos.add(products['saree']!), isA<PosAdded>());
      expect(pos.soldFromOthers.values.single, 1);
      expect(pos.add(products['saree']!), isA<PosKept>());
      pos.lend(lent(1));
      pos.add(products['saree']!);
      expect(pos.soldFromOthers.entries.single.value, 2);
      expect(pos.soldFromOthers.keys.single.lineId, 's1-0');
    });

    test('taken off the bill, nobody loses anything', () {
      pos.add(products['saree']!);
      pos.lend(lent(1));
      pos.add(products['saree']!);
      pos.changeQuantity(pos.cart.lines.single.id, -1);
      expect(pos.soldFromOthers, isEmpty);
    });

    test('by the place where it stands', () {
      products['saree'] = product(
        'saree',
        at: {'Main': 1, 'Warehouse': 1},
        kept: {'Main': 1},
      );
      pos.lend(lent(1));
      expect(pos.add(products['saree']!, from: 'Main'), isA<PosAdded>());
      // One is free in the other place, but this one leaves from here.
      expect(pos.soldFromOthers.values.single, 1);
    });
  });

  test('a bill with a slip on it survives the screen closing', () async {
    await pos.restore();
    pos
      ..takeSlip(sharma)
      ..lend(
        const PosLent(
          lineId: 'x',
          name: 'Asha',
          productId: 'tea',
          place: 'Main',
          many: 1,
        ),
      );
    await pos.flush();
    final again = (await const PosDraftStore().load('c1', 'u1')).open!;
    expect(again.slip!.toMap(), pos.cart.slip!.toMap());
    expect(again.lines.first.fromSlip, isTrue);
    expect(again.lent.single.toMap(), pos.cart.lent.single.toMap());
    // A bill of before has neither.
    final old = PosCart.fromMap({'id': 'b', 'lines': const []});
    expect((old.slip, old.lent.length), (null, 0));
  });
}
