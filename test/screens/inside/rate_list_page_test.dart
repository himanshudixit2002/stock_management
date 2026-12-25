import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/screens/excel/bring_list_screen.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/utils/desk.dart';

import '../../helpers/firebase_test_setup.dart';
import '../products/product_test_app.dart' show staffWithout;
import 'make_test_app.dart';

final _day = DateTime(2025, 12, 20);

ProductModel _has(
  String id,
  String name, {
  double cost = 138,
  double sell = 150,
  double mrp = 165,
  int stock = 12,
  int inBox = 1,
  String last = 'v1',
  String lastName = 'Mangal Tailors',
}) => ProductModel(
  id: id,
  name: name,
  categoryId: '',
  quantity: stock,
  locationQuantities: {if (stock > 0) 'Main': stock},
  sellingPrice: sell,
  costPrice: cost,
  mrp: mrp,
  unitsPerPack: inBox,
  lastVendorId: last,
  lastVendorName: lastName,
  createdAt: _day,
  updatedAt: _day,
);

/// Everything a rate list can bring.
const _rates =
    '''
Item,MRP,Rate
Fortune Oil 1L,165,142
Tata Salt 1kg,28,22
Maggi 70g,14,11.50
Lux Soap 100g,42,33
Parle G,5,103.20
Surf Excel 1kg,240,200
$longName,60,52
Fortune Sunflowr Oil 5L,800,720
Never Sold This Before,30,24
Nor This,10,8
''';

List<ProductModel> _goods() => [
  _has('oil', 'Fortune Oil 1L'),
  _has('salt', 'Tata Salt 1kg', cost: 22, sell: 25, mrp: 28),
  _has('maggi', 'Maggi 70g', cost: 12, sell: 14, mrp: 14),
  _has('lux', 'Lux Soap 100g', cost: 33, sell: 38, mrp: 38, stock: 30),
  _has('parle', 'Parle G', cost: 4.2, sell: 5, mrp: 5, inBox: 24),
  _has(
    'surf',
    'Surf Excel 1kg',
    cost: 205,
    sell: 230,
    mrp: 240,
    last: 'v9',
    lastName: 'Sharma Agency',
  ),
  _has('long', longName, cost: 50, sell: 55, mrp: 60),
  _has('five', 'Fortune Sunflower Oil 5L', cost: 700, sell: 760, mrp: 800),
];

void main() {
  setUpAll(setupFirebaseForTests);
  setUp(() => DatabaseService().setCompanyId('c1'));
  tearDown(() => DatabaseService().setCompanyId(''));

  Future<MakeTestApp> open(
    WidgetTester tester, {
    String csv = _rates,
    String name = 'December.csv',
    UserModel? user,
    List<ProductModel>? goods,
    Size size = const Size(390, 844),
    double letters = 1,
    bool dark = false,
    bool desk = false,
    MakeTestApp? app,
  }) async {
    goods ??= _goods();
    app ??= MakeTestApp(goods: goods, user: user);
    willPick(name, utf8.encode(csv));
    for (final p in goods) {
      await app.db.doc('companies/c1/products/${p.id}').set(p.toMap());
    }
    await app.db.doc('companies/c1').set({
      'counts': {'products': goods.length},
    });
    final shop = goods;
    final page = BringListScreen(
      loadShop: () async => ListShop(
        products: shop,
        places: const ['Main'],
        mainPlace: 'Main',
        suppliers: const {'mangal tailors': (id: 'v1', name: 'Mangal Tailors')},
        seesCosts: app!.user.seesCosts,
      ),
      loadPeople: () async => const [],
    );
    await app.pump(
      tester,
      desk ? DeskScope(menu: true, child: page) : page,
      size: size,
      letters: letters,
      dark: dark,
    );
    return app;
  }

  Future<void> tap(WidgetTester tester, String words) async {
    final found = find.textContaining(words);
    await tester.ensureVisible(found.last);
    await tester.pumpAndSettle();
    await tester.tap(found.hitTestable().last);
    await tester.pumpAndSettle();
  }

  Future<Map<String, dynamic>> stored(MakeTestApp app, String id) async =>
      (await app.db.doc('companies/c1/products/$id').get()).data()!;

  Future<void> save(WidgetTester tester, {bool oldFirst = false}) async {
    await tester.tap(find.byKey(const Key('rates-save')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(Key(oldFirst ? 'rates-old-first' : 'rates-for-all')),
    );
    await tester.pumpAndSettle();
  }

  /// From the file to the prices.
  Future<void> toPrices(WidgetTester tester) async {
    await tap(tester, 'Choose a file');
    await tap(tester, "My supplier's");
    await tap(tester, 'Mangal Tailors');
    await tap(tester, 'Yes, this is right');
  }

  testWidgets('from the file to the new price tags', (tester) async {
    final app = await open(tester, size: const Size(390, 3200));
    await tap(tester, 'Choose a file');
    expect(find.text('Whose list is this?'), findsOneWidget);
    await tap(tester, "My supplier's");
    expect(find.text('Who sent it?'), findsOneWidget);
    await tap(tester, 'Mangal Tailors');
    // One of their own goods, and what they pay for it.
    expect(find.text('you pay for it'), findsOneWidget);
    expect(find.textContaining('in the list of Mangal Tailors'), findsOne);
    await tap(tester, 'Yes, this is right');

    expect(find.text('2 got dearer, 1 cheaper'), findsOneWidget);
    expect(find.textContaining('You buy 6 things from this list'), findsOne);
    expect(find.textContaining('Your stock stays as it is'), findsOneWidget);
    expect(
      find.text('You sell at ₹150 and keep ₹8, before ₹12.'),
      findsOneWidget,
    );
    // The price of a box waits for an answer.
    expect(find.text('Is this for a box?'), findsOneWidget);
    expect(find.text('One more waits for your answer.'), findsOneWidget);
    await tap(tester, 'Yes, a box of 24');
    expect(find.text('Is this for a box?'), findsNothing);
    expect(find.text('3 got dearer, 1 cheaper'), findsOneWidget);
    // Lux has another MRP, and thirty old ones are on the shelf.
    expect(find.text('Another MRP on the pack: 1'), findsOneWidget);
    // Somebody else brings the Surf, and here it is cheaper.
    await tap(tester, 'One from others');
    expect(
      find.text('Sharma Agency ₹205, here ₹200, ₹5 less here'),
      findsOneWidget,
    );

    // Typed over, and unticked.
    await tester.enterText(find.byKey(const Key('sell-oil')), '155');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('New selling price for $longName'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rates-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('You still have 30'), findsOneWidget);
    await tester.tap(find.byKey(const Key('rates-for-all')));
    await tester.pumpAndSettle();

    expect(
      find.text('The prices of Mangal Tailors are in your shop'),
      findsOneWidget,
    );
    final oil = await stored(app, 'oil');
    expect((oil['costPrice'], oil['sellingPrice']), (142, 155));
    expect(oil['vendorPrices'], {'v1': 142});
    expect(oil['quantity'], 12);
    expect((await stored(app, 'parle'))['costPrice'], closeTo(4.3, .0001));
    expect((await stored(app, 'lux'))['sellingPrice'], 42);
    expect((await stored(app, 'long'))['sellingPrice'], 55);
    final surf = await stored(app, 'surf');
    expect((surf['costPrice'], surf['sellingPrice']), (205, 230));
    expect(surf['vendorPrices'], {'v1': 200});
    // The goods in the app know it at once.
    expect(app.products.productById('oil')!.sellingPrice, 155);

    expect(
      find.text('2 price tags on the shelf are old. Print new ones?'),
      findsOneWidget,
    );
    await tap(tester, 'Print 2 new tags');
    final (route, tags) = app.opened.single;
    expect(route, AppRoutes.labelPrint);
    expect([
      for (final p in tags! as List<ProductModel>) p.id,
    ], unorderedEquals(['oil', 'lux']));
  });

  testWidgets('put back, right away or from the bundle', (tester) async {
    final app = await open(tester, size: const Size(390, 3200));
    await toPrices(tester);
    await save(tester);
    expect((await stored(app, 'oil'))['costPrice'], 142);
    await tap(tester, 'Put the old prices back');
    await tap(tester, 'Put them back');
    final oil = await stored(app, 'oil');
    expect((oil['costPrice'], oil['sellingPrice']), (138, 150));
    expect(oil['vendorPrices'], isEmpty);
    await tap(tester, 'Done');
    // The slip stays, and says so.
    expect(find.text('Mangal Tailors'), findsOneWidget);
    expect(find.textContaining('4 new prices'), findsOneWidget);
    expect(find.textContaining('Taken back on'), findsOneWidget);
    // The goods are loaded anew, with some patience.
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('old packs first, at the old price', (tester) async {
    final app = await open(tester, size: const Size(390, 3200));
    await toPrices(tester);
    await save(tester, oldFirst: true);
    final lux = await stored(app, 'lux');
    expect((lux['sellingPrice'], lux['mrp']), (38, 38));
    expect((lux['nextPrice'] as Map)['sellingPrice'], 42);
    expect(find.textContaining('One waits until the old packs'), findsOne);
  });

  testWidgets('without the tick the buying prices stay', (tester) async {
    final app = await open(tester, size: const Size(390, 3200));
    await toPrices(tester);
    await tap(tester, 'Use these as your buying prices');
    await save(tester);
    final oil = await stored(app, 'oil');
    expect(oil['costPrice'], 138);
    expect(oil['vendorPrices'], {'v1': 142});
  });

  testWidgets('something new out of the list, with nothing in stock', (
    tester,
  ) async {
    final app = await open(tester, size: const Size(390, 3200));
    await toPrices(tester);
    await tap(tester, '2 more things');
    await tester.enterText(find.byType(TextField).first, 'never');
    await tester.pumpAndSettle();
    expect(find.text('Nor This'), findsNothing);
    await tap(tester, 'Never Sold This Before');
    await tester.enterText(
      find.widgetWithText(TextField, 'You sell it for'),
      '28',
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Take this one, and go on');
    expect(find.text('Save 4 new prices and 1 new product'), findsOneWidget);
    await save(tester);
    expect(find.textContaining('One new product is there'), findsOneWidget);
    final all = await app.db.collection('companies/c1/products').get();
    final fresh = all.docs
        .firstWhere((d) => d['name'] == 'Never Sold This Before')
        .data();
    expect((fresh['costPrice'], fresh['sellingPrice']), (24, 28));
    expect((fresh['mrp'], fresh['quantity']), (30, 0));
    expect(fresh['preferredVendorId'], 'v1');
    expect(fresh['vendorPrices'], {'v1': 24});
    expect(fresh['vendorPriceDays'], isNotEmpty);
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('nearly the same: said once', (tester) async {
    await open(tester, size: const Size(390, 3200));
    await toPrices(tester);
    await tap(tester, 'One looks like yours');
    expect(find.text('Is it the same?'), findsOneWidget);
    await tap(tester, 'The same');
    // The last one answered: back to the prices.
    expect(find.text('3 got dearer, 1 cheaper'), findsOneWidget);
    expect(find.textContaining('look like yours'), findsNothing);
  });

  testWidgets('the name of the supplier in the file asks nothing', (
    tester,
  ) async {
    await open(tester, name: 'mangal rates dec.csv');
    await tap(tester, 'Choose a file');
    expect(find.text('Is this right?'), findsOneWidget);
    expect(find.textContaining('in the list of Mangal Tailors'), findsOne);
    // It was somebody else after all.
    await tap(tester, 'It is not from Mangal Tailors');
    expect(find.text('Whose list is this?'), findsOneWidget);
    await tap(tester, "My supplier's");
    await tap(tester, 'Somebody else');
    await tester.enterText(find.byType(TextField), 'gupta traders');
    await tester.pumpAndSettle();
    await tap(tester, 'Add "Gupta Traders"');
    expect(find.textContaining('in the list of Gupta Traders'), findsOne);
  });

  testWidgets('GST is asked with the money of one thing', (tester) async {
    await open(
      tester,
      csv: 'Item,MRP,Rate,GST\nFortune Oil 1L,165,100,5\n',
      size: const Size(390, 1600),
    );
    await toPrices(tester);
    expect(find.text('Is GST in these prices?'), findsOneWidget);
    expect(find.text('I pay ₹105 for it'), findsOneWidget);
    await tap(tester, 'No, it comes on top');
    expect(find.text('And in your own buying prices?'), findsOneWidget);
    await tap(tester, 'Yes, it is in it');
    expect(find.text('GST comes on top of these prices.'), findsOneWidget);
    expect(find.textContaining('₹105', findRichText: true), findsWidgets);
  });

  testWidgets('a helper who does not see buying prices', (tester) async {
    await open(tester, user: staffWithout({AppPermissions.viewCosts}));
    await tap(tester, 'Choose a file');
    expect(find.text('Whose list is this?'), findsOneWidget);
    expect(find.text("My supplier's"), findsNothing);
    expect(find.textContaining('Ask the owner to bring it'), findsOneWidget);
  });

  testWidgets('it fits: small phones, big letters, night, computers', (
    tester,
  ) async {
    for (final (size, letters, dark, desk) in [
      (const Size(360, 640), 1.0, false, false),
      (const Size(320, 640), 1.3, true, false),
      (const Size(360, 640), 2.0, false, false),
      (const Size(1028, 760), 1.0, false, true),
      (const Size(1216, 800), 1.0, true, true),
      (const Size(1696, 1000), 1.3, false, true),
    ]) {
      final reason = '$size $letters';
      await open(tester, size: size, letters: letters, dark: dark, desk: desk);
      void fits() {
        expect(tester.takeException(), isNull, reason: reason);
        expectFits(tester, reason);
      }

      await tap(tester, 'Choose a file');
      fits();
      await tap(tester, "My supplier's");
      fits();
      await tap(tester, 'Mangal Tailors');
      fits();
      await tap(tester, 'Yes, this is right');
      fits();
      if (!desk) {
        // All the way down, past every row.
        for (var i = 0; i < 24; i++) {
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -420),
          );
          await tester.pumpAndSettle();
          fits();
        }
      }
      if (desk) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -600));
        await tester.pumpAndSettle();
        fits();
      }
      await tap(tester, 'more things');
      fits();
      final fresh = find.textContaining('Never Sold This Before');
      for (var i = 0; i < 9 && fresh.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
        await tester.pumpAndSettle();
      }
      await tap(tester, 'Never Sold This Before');
      fits();
      await tap(tester, 'Take this one');
      if (desk) {
        await tester.tap(find.text('Fortune Oil 1L'));
        await tester.pumpAndSettle();
        fits();
        await tap(tester, 'The price is for a whole box');
        fits();
        await tester.tap(find.text('Done').last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('rates-save')));
      await tester.pumpAndSettle();
      fits();
      await tap(tester, 'Sell them first');
      fits();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 2));
    }
  });
}
