import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/pos_cart.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/screens/pos/pos_controller.dart';

void main() {
  final day = DateTime(2026);
  late Map<String, ProductModel> products;
  late BillingSettings settings;
  late double Function(ProductModel, String, int) price;
  var ids = 0;

  ProductModel product(
    String id, {
    Map<String, int> at = const {'Main': 10},
    double sell = 40,
    int? quantity,
    int held = 0,
    Map<String, int> heldAt = const {},
  }) => ProductModel(
    id: id,
    name: id.toUpperCase(),
    categoryId: 'c',
    quantity: quantity ?? at.values.fold(0, (a, b) => a + b),
    heldQuantity: held,
    heldLocationQuantities: heldAt,
    locationQuantities: at,
    sellingPrice: sell,
    createdAt: day,
    updatedAt: day,
  );

  PosController make({bool admin = false}) => PosController(
    companyId: 'c1',
    userId: 'u1',
    isAdmin: admin,
    newId: () => 'bill-${ids++}',
    settings: () => settings,
    productById: (id) => products[id],
    priceFor: (p, customer, quantity) => price(p, customer, quantity),
    locations: () => const ['Main', 'Warehouse'],
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    settings = const BillingSettings();
    price = (p, _, _) => p.sellingPrice;
    products = {
      'tea': product('tea'),
      'soap': product('soap', at: {'Warehouse': 3}),
      'oil': product('oil', at: {'Warehouse': 3, 'Shed': 4}),
      'rice': product('rice', at: {}, quantity: 6),
      'gone': product('gone', at: {}),
    };
  });

  test('ringing up the same item again raises its quantity', () {
    final pos = make();
    pos.add(products['tea']!);
    pos.add(products['tea']!, quantity: 2);
    expect(pos.cart.lines.single.quantity, 3);
    expect(pos.lastTouched, pos.cart.lines.single.id);
  });

  test('sells from this counter, else the one other place that has it', () {
    final pos = make();
    expect((pos.add(products['tea']!) as PosAdded).line.location, 'Main');
    final soap = pos.add(products['soap']!) as PosAdded;
    expect(soap.line.location, 'Warehouse');
    expect(soap.notice, contains('Warehouse'));
    expect((pos.add(products['oil']!) as PosNeedsLocation).options, [
      'Shed',
      'Warehouse',
    ]);
  });

  test('stock with no location can be sold', () {
    final pos = make();
    final added = pos.add(products['rice']!) as PosAdded;
    expect(added.line.location, 'Main');
    expect(pos.setQuantity(added.line.id, 6), isNull);
    expect(pos.setQuantity(added.line.id, 7), contains('Only 6 pcs'));
  });

  test('stops at the stock there is, counting what is on the bill', () {
    products['tea'] = product('tea', at: {'Main': 2});
    final pos = make();
    pos.add(products['tea']!);
    pos.add(products['tea']!);
    expect(
      (pos.add(products['tea']!) as PosNotAdded).reason,
      'TEA is out of stock at Main.',
    );
    expect(pos.cart.lines.single.quantity, 2);
    expect(pos.add(products['gone']!), isA<PosNotAdded>());
  });

  test('sells past the records with a warning when the owner allows it', () {
    settings = const BillingSettings(allowSaleBeyondStock: true);
    final pos = make();
    final added = pos.add(products['gone']!) as PosAdded;
    expect(added.notice, contains('no GONE at Main'));
    expect(pos.setQuantity(added.line.id, 50), isNull);
  });

  test('units on hold are not offered', () {
    final reserved = product('tea', held: 9, heldAt: {'Main': 9});
    products['tea'] = reserved;
    final pos = make();
    pos.add(reserved);
    // They are there, so it is asked for whom and not said that none is left.
    expect(pos.add(reserved), isA<PosKept>());
    expect(pos.cart.unitCount, 1);
  });

  test('a price slab applies from its quantity, unless typed in', () {
    price = (p, _, quantity) => quantity >= 5 ? 30 : 40;
    final pos = make();
    final id = (pos.add(products['tea']!) as PosAdded).line.id;
    pos.setQuantity(id, 5);
    expect(pos.cart.lines.single.unitPrice, 30);
    pos.setPrice(id, 35);
    pos.setQuantity(id, 6);
    expect(pos.cart.lines.single.unitPrice, 35);
  });

  test('choosing the customer re-prices all but typed-in prices', () {
    price = (p, customer, _) => customer == 'cust' ? 36 : 40;
    final pos = make();
    pos.add(products['tea']!);
    final custom = pos.addCustom(name: 'Bag', price: 5);
    pos.setCustomer(
      CustomerModel(id: 'cust', name: 'Asha', createdAt: day, updatedAt: day),
    );
    expect(pos.cart.lines.first.unitPrice, 36);
    expect(pos.cart.lineById(custom.id)!.unitPrice, 5);
    pos.setCustomer(null);
    expect(pos.cart.lines.first.unitPrice, 40);
    expect(pos.cart.hasCustomer, isFalse);
  });

  test('moving a line joins one already at that place', () {
    products['tea'] = product('tea', at: {'Main': 5, 'Warehouse': 5});
    final pos = make();
    final here = (pos.add(products['tea']!) as PosAdded).line.id;
    pos.add(products['tea']!, quantity: 2, from: 'Warehouse');
    expect(pos.setLineLocation(here, 'Warehouse'), isNull);
    expect(pos.cart.lines.single.quantity, 3);
    expect(pos.cart.lines.single.location, 'Warehouse');
  });

  test('removing a line and clearing the bill can be undone', () {
    final pos = make();
    pos.add(products['tea']!);
    final id = pos.cart.id;
    pos.removeLine(pos.cart.lines.single.id);
    expect(pos.cart.isEmpty, isTrue);
    pos.undo();
    expect(pos.cart.lines, hasLength(1));
    pos.clear();
    pos.undo();
    expect(pos.cart.id, id);
    expect(pos.canUndo, isFalse);
  });

  test('a new change ends the chance to undo an older one', () {
    final pos = make();
    pos.add(products['tea']!);
    pos.removeLine(pos.cart.lines.single.id);
    pos.add(products['tea']!);
    expect(pos.canUndo, isFalse);
  });

  test('holding and coming back swaps bills and reports changes', () {
    final pos = make();
    pos.add(products['tea']!);
    pos.add(products['soap']!);
    final first = pos.cart.id;
    pos.hold(label: ' Blue shirt ');
    expect(pos.cart.isEmpty, isTrue);
    expect(pos.held.single.label, 'Blue shirt');

    pos.add(products['tea']!);
    products['tea'] = product('tea', sell: 45);
    products.remove('soap');
    final notes = pos.resume(first);
    expect(pos.cart.id, first);
    expect(pos.held, hasLength(1));
    expect(notes, [
      'TEA has a new price.',
      'SOAP is no longer in your products.',
    ]);
    expect(pos.cart.lines.first.unitPrice, 45);
  });

  test('bills survive the screen closing', () async {
    final pos = make();
    await pos.restore();
    pos.add(products['tea']!, quantity: 2);
    pos.hold(label: 'A');
    pos.add(products['soap']!);
    pos.setLineDiscount(pos.cart.lines.single.id, const PosDiscount.amount(3));
    pos.setDiscount(const PosDiscount.percent(5));
    pos.setLocation('Warehouse');
    await pos.flush();
    final id = pos.cart.id;

    final reopened = make();
    await reopened.restore();
    expect(reopened.cart.id, id);
    expect(reopened.cart.lines.single.discount, const PosDiscount.amount(3));
    expect(reopened.cart.discount, const PosDiscount.percent(5));
    expect(reopened.held.single.label, 'A');
    expect(reopened.location, 'Warehouse');
  });

  test(
    'something rung up while loading does not lose the saved bill',
    () async {
      final pos = make();
      pos.add(products['tea']!);
      await pos.flush();
      final reopened = make();
      reopened.add(products['soap']!);
      await reopened.restore();
      expect(reopened.cart.lines.single.name, 'SOAP');
      expect(reopened.held.single.lines.single.name, 'TEA');
    },
  );

  test('after a sale the next bill has its own id', () async {
    final pos = make();
    pos.add(products['tea']!);
    final sold = pos.cart.id;
    pos.startNext();
    await pos.flush();
    expect(pos.cart.id, isNot(sold));
    final reopened = make();
    await reopened.restore();
    expect(reopened.cart.isEmpty, isTrue);
  });

  test('the discount limit counts price cuts and discounts together', () {
    settings = const BillingSettings(posMaxDiscountPercent: 10);
    final pos = make();
    final id = (pos.add(products['tea']!) as PosAdded).line.id;
    pos.setPrice(id, 38);
    expect(pos.discountProblem, isNull);
    pos.setDiscount(const PosDiscount.percent(8));
    expect(pos.discountProblem, contains('up to 10%'));
    final owner = make(admin: true)..add(products['tea']!);
    owner.setDiscount(const PosDiscount.percent(50));
    expect(owner.discountProblem, isNull);
  });

  test('a helper who may give none gives none, and the owner any', () {
    settings = const BillingSettings(
      posMaxDiscountPercent: BillingSettings.noHelperDiscount,
    );
    final helper = make()..add(products['tea']!);
    expect(helper.discountProblem, isNull);
    helper.setDiscount(const PosDiscount.percent(1));
    expect(
      helper.discountProblem,
      'You cannot give a discount. Ask the owner.',
    );
    final owner = make(admin: true)..add(products['tea']!);
    owner.setDiscount(const PosDiscount.percent(50));
    expect(owner.discountProblem, isNull);
  });
}
