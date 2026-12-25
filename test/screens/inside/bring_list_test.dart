import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/screens/excel/bring_list_screen.dart';
import 'package:stock_management/services/lists/list_files.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/people_plan.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/brand/tied_bundle.dart';

import '../../helpers/firebase_test_setup.dart';
import '../products/product_test_app.dart' show staffWithout;
import 'make_test_app.dart';

final _day = DateTime(2025, 12, 20);

ProductModel _has(
  String name, {
  Map<String, int> at = const {'Main': 40},
  double sell = 36,
  double cost = 30,
}) => ProductModel(
  id: name.toLowerCase(),
  name: name,
  categoryId: 'soap',
  categoryName: 'Soap',
  quantity: at.values.fold(0, (a, b) => a + b),
  locationQuantities: at,
  sellingPrice: sell,
  costPrice: cost,
  createdAt: _day,
  updatedAt: _day,
);

/// Everything that can be asked about, in one list.
final _trouble =
    '''
Item,Qty,Purchase Rate,Sale Rate,MRP,GST
Lux Soap,24,31,38,40,18
LUX SOAP,6,,,,
$longName,5 box,8,10,12,12
Dettol,10,90,1350,,18
Vim Bars,48,8,10,10,5
Toor Dal,10,170,165,,0
Dove,24,38,45,44,18
Umbrella,6,180,300,,12
Paint,4,700,900,,28
Rice,8,520,55-60,,5
Sugar,12.5 kg,41,45,,5
Tea,-7,90,110,,5
''';

void main() {
  setUpAll(setupFirebaseForTests);

  final shop = [
    _has('Lux Soap'),
    _has(longName, sell: 10, cost: 8),
    _has('Dettol', sell: 135, cost: 85),
    _has('Vim Bar', sell: 10, cost: 8),
    _has('Toor Dal', sell: 165, cost: 0),
  ];

  /// The page, with [csv] as the file that is chosen next.
  Future<MakeTestApp> open(
    WidgetTester tester, {
    String? csv,
    String? fixture,
    List<ProductModel>? products,
    UserModel? user,
    Size size = const Size(390, 844),
    double letters = 1,
    bool dark = false,
    bool desk = false,
    MakeTestApp? app,
    List<KnownPerson> people = const [],
    bool? gstInPrices,
  }) async {
    app ??= MakeTestApp(user: user);
    if (csv != null) willPick('Stock Dec.csv', utf8.encode(csv));
    if (fixture != null) {
      willPick(fixture, File('test/fixtures/lists/$fixture').readAsBytesSync());
    }
    final page = BringListScreen(
      loadShop: () async => ListShop(
        products: products ?? shop,
        places: const ['Main'],
        mainPlace: 'Main',
        categories: const {'soap': 'soap'},
        gstInPrices: gstInPrices,
        seesCosts: app!.user.seesCosts,
      ),
      loadPeople: () async => people,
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

  Future<Map<String, Map<String, dynamic>>> stored(
    MakeTestApp app,
    String collection,
  ) async => {
    for (final doc
        in (await app.db
                .collection('companies')
                .doc('c1')
                .collection(collection)
                .get())
            .docs)
      '${doc.data()['name'] ?? doc.id}': doc.data(),
  };

  testWidgets('a wholesaler\'s list, from the file to the bundle', (
    tester,
  ) async {
    final app = await open(tester, fixture: 'wholesaler.xlsx', products: []);
    expect(find.textContaining('before you say so'), findsOneWidget);
    await tap(tester, 'Choose a file');
    expect(find.text('Whose list is this?'), findsOneWidget);
    await tap(tester, 'My own');
    expect(find.text('Is this right?'), findsOneWidget);
    expect(find.text('One of the 6 in your list.'), findsOneWidget);
    await tap(tester, 'Yes, this is right');
    expect(find.text('6 new things'), findsOneWidget);
    // The kinds of goods are signs over the boards, and they do not shout.
    expect(find.textContaining('Biscuits'), findsOneWidget);
    expect(await stored(app, 'products'), isEmpty);

    // Twice, as people in a hurry do.
    final put = find.text('Put 6 in my shop');
    await tester.tap(put);
    await tester.tap(put, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('6 products are in your shop'), findsOneWidget);
    expect(find.byType(TiedBundle), findsOneWidget);
    final goods = await stored(app, 'products');
    expect(goods, hasLength(6));
    expect(goods['Lux Soap']!['sellingPrice'], 33.2);
    expect(goods['Lux Soap']!['categoryName'], 'Soap');
    expect((await stored(app, 'categories')).keys, ['Biscuits', 'Hair']);

    // And out again.
    await tap(tester, 'Take it back');
    expect(find.textContaining('6 products go out'), findsOneWidget);
    await tester.tap(find.text('Take it back').hitTestable().last);
    await tester.pumpAndSettle();
    expect(find.text('The list is out again'), findsOneWidget);
    expect(await stored(app, 'products'), isEmpty);
    expect(await stored(app, 'categories'), isEmpty, reason: 'empty shelves');
  });

  testWidgets('the counts are asked about with their own soap', (tester) async {
    final app = await open(
      tester,
      csv: 'Item,Qty,Rate\nLux Soap,24,38\nVim Bar,5,10\n',
    );
    await tap(tester, 'Choose a file');
    await tap(tester, 'Yes, this is right');
    expect(find.text('What does 24 mean?'), findsOneWidget);
    expect(find.text('64'), findsOneWidget);
    await tap(tester, 'This is all I have');
    // Nothing is new, so what is known stands there at once.
    expect(find.textContaining('40 → '), findsWidgets);
    // Changed their mind.
    await tap(tester, 'Change');
    await tap(tester, 'They came in now');
    await tap(tester, 'Put 2 in my shop');
    expect(app.brought.run!.outcome!.gone, 2, reason: 'not in this database');
  });

  testWidgets('one step back at a time, and nothing is lost', (tester) async {
    await open(tester, csv: 'Item,Qty,Rate\nLux Soap,24,38\n');
    await tap(tester, 'Choose a file');
    await tap(tester, 'Yes, this is right');
    await tap(tester, 'They came in now');
    for (final words in [
      'What does 24 mean?',
      'Is this right?',
      'Bring your goods in one go',
    ]) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(words), findsOneWidget, reason: words);
    }
  });

  testWidgets('a list without headings: which number is what', (tester) async {
    await open(tester, fixture: 'no_headings.csv', products: []);
    await tap(tester, 'Choose a file');
    expect(find.text('Which one is the price you sell at?'), findsOneWidget);
    // The numbers of one row, and not one word.
    expect(find.text('Soap'), findsNothing);
    await tap(tester, '38');
    expect(find.text('Which one is how many you have?'), findsOneWidget);
    await tap(tester, '12');
    expect(find.text('Which one is what you pay for it?'), findsOneWidget);
    await tap(tester, '33');
    expect(find.text('Is this right?'), findsOneWidget);
    expect(find.text('₹38'), findsOneWidget);
    expect(find.text('₹33'), findsOneWidget);
    // Wrong after all.
    await tap(tester, '₹33');
    await tap(tester, 'None of them');
    expect(find.text('₹33'), findsNothing);
  });

  testWidgets('the GST is in the list and comes on top in the shop', (
    tester,
  ) async {
    const csv =
        'Item,Qty,Sale Price,Tax Rate,Inclusive Of Tax\n'
        'Rin Bar,5,118,18%,Inclusive\nVim Bar,3,10.60,18%,Inclusive\n';
    final app = await open(tester, csv: csv, products: [], gstInPrices: false);
    await tap(tester, 'Choose a file');
    expect(find.text('What does the customer pay?'), findsOneWidget);
    expectFits(tester);
    // The price of the list, or with the GST once more on top of it.
    expect(find.text('₹139.24'), findsOneWidget);
    await tester.tap(find.text('₹118'));
    await tester.pumpAndSettle();
    await tap(tester, 'Yes, this is right');
    expect(find.textContaining('the customer pays what'), findsOneWidget);
    await tap(tester, 'Put 2 in my shop');
    final goods = await stored(app, 'products');
    expect(goods['Rin Bar']!['sellingPrice'], 100);
    expect(goods['Vim Bar']!['sellingPrice'], 8.9831);
    // Where prices have the GST in them nothing is asked.
    await open(tester, csv: csv, products: [], gstInPrices: true);
    await tap(tester, 'Choose a file');
    expect(find.text('Is this right?'), findsOneWidget);
  });

  testWidgets('what is to look at is heard by itself, also on a computer', (
    tester,
  ) async {
    final heard = tester.ensureSemantics();
    for (final desk in [false, true]) {
      await open(
        tester,
        csv: _trouble,
        size: desk ? const Size(1440, 900) : const Size(390, 844),
        desk: desk,
      );
      await tap(tester, 'Choose a file');
      await tap(tester, 'Yes, this is right');
      await tap(tester, 'They came in now');
      expect(
        find.semantics.byLabel(RegExp(r'^\d+ things to look at\n[^\n]*$')),
        findsOne,
        reason: 'desk $desk',
      );
      expect(
        find.semantics.byLabel('Your shop with this list'),
        findsOne,
        reason: 'desk $desk',
      );
      await tester.pumpWidget(const SizedBox());
    }
    heard.dispose();
  });

  testWidgets('every question is answered where it stands', (tester) async {
    await open(tester, csv: _trouble, size: const Size(360, 6000));
    await tap(tester, 'Choose a file');
    await tap(tester, 'Yes, this is right');
    await tap(tester, 'They came in now');
    await tap(tester, 'things to look at');
    expectFits(tester);
    for (final (words, gone) in [
      ('The same', 'Is it the same?'),
      ('12', 'How many are in one?'),
      ('30 pcs together', 'More than once in the list'),
      ('Keep ₹135', 'A very different price'),
      ('Swap the two', 'Sold for less than you pay'),
      ('Sell at ₹44', 'Sold for more than the MRP'),
      ('5% for all', '12% GST has ended'),
      ('18%', '28% GST has ended'),
    ]) {
      expect(find.text(gone), findsOneWidget, reason: gone);
      await tester.tap(
        find
            .ancestor(
              of: find.text(words),
              matching: find.bySubtype<ButtonStyleButton>(),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.text('One thing to look at'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '600');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    // What there is only to know stays to be read.
    expect(find.text('All looked at'), findsOneWidget);
    expect(find.textContaining('Less than nothing'), findsOneWidget);
    expect(find.textContaining('Only whole numbers fit'), findsOneWidget);
    await tap(tester, 'Back to my shop');
    expect(find.text('Put 11 in my shop'), findsOneWidget);
  });

  testWidgets('one thing can be put right by hand, or left out', (
    tester,
  ) async {
    await open(
      tester,
      csv: 'Item,Qty,Rate\nDove,24,45\nPears,3,60\n',
      products: [],
    );
    await tap(tester, 'Choose a file');
    await tap(tester, 'Yes, this is right');
    await tap(tester, 'Dove');
    await tester.enterText(
      find.widgetWithText(TextField, 'You sell it for'),
      '46.50',
    );
    await tap(tester, 'Done');
    expect(find.text('₹46.50'), findsOneWidget);
    await tap(tester, 'Pears');
    await tap(tester, 'Leave it out');
    expect(find.text('Put 1 in my shop'), findsOneWidget);
    await tap(tester, 'Left out 1');
    await tap(tester, 'Pears');
    await tap(tester, 'Bring it after all');
    expect(find.text('Put 2 in my shop'), findsOneWidget);
  });

  testWidgets('our own file, changed in Excel, is shown before it is saved', (
    tester,
  ) async {
    final goods = [
      _has('Cotton Cloth', sell: 100, cost: 60),
      _has('Blue Shirt', sell: 400, cost: 250),
    ];
    final file = listFile('Asha', 'products', [
      productsSheet([
        goods[0].copyWith(name: 'Cotton Cloth, wide', sellingPrice: 120),
        goods[1],
        _has('Red Shirt', sell: 420).copyWith(id: ''),
        _has('Lost Shirt', sell: 1).copyWith(id: 'gone'),
      ], withCosts: true),
    ]);
    await open(tester, products: goods);
    willPick(file.fileName, file.bytes);
    await tap(tester, 'Choose a file');
    await tap(tester, 'Yes, this is right');
    // Nobody counted anything, so there is nothing to ask about counts.
    expect(find.textContaining('What does'), findsNothing);
    await tap(tester, 'You have');
    expect(find.textContaining('Cotton Cloth, wide'), findsWidgets);
    expect(find.textContaining('₹120'), findsWidgets);
    expect(find.text('Blue Shirt'), findsNothing, reason: 'as before');
    expectFits(tester);
  });

  testWidgets('a pasted list, and two numbers without a word', (tester) async {
    await open(tester, products: []);
    await tap(tester, 'Paste or type a list');
    await tester.enterText(
      find.byType(TextField),
      'parle g 10 24\nlux 38 12\n',
    );
    await tap(tester, 'Go on');
    expect(find.text('What do the two numbers mean?'), findsOneWidget);
    await tap(tester, '₹10, and 24 of them');
    expect(find.text('₹10'), findsOneWidget);
    // What was typed is put right in the text.
    await tap(tester, 'you sell it for');
    expect(find.textContaining('parle g 10 24'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nothing here');
    await tap(tester, 'Go on');
    await tap(tester, 'Yes, this is right');
    expect(find.text('Put 1 in my shop'), findsOneWidget);
  });

  group('people and the old khata', () {
    const meena = KnownPerson(
      id: 'm1',
      name: 'Meena General Stores',
      phone: '+91 98111 22233',
      supplier: false,
      open: 200,
    );

    testWidgets('from the file to who owes', (tester) async {
      final app = await open(
        tester,
        csv:
            'Name,Phone,Balance\nRamesh Kumar,98765 43210,450\n'
            'Meena Stores,98111 22233,1250 Dr\nAnil,,80 Cr\n',
        people: const [meena],
      );
      await app.db.doc('companies/c1/customers/m1').set({'name': 'Meena'});
      await tap(tester, 'Choose a file');
      expect(find.text('Who are these people?'), findsOneWidget);
      await tap(tester, 'My customers');
      // Asked once, with one name.
      expect(find.text('Who owes whom?'), findsOneWidget);
      expect(find.text('I have to pay Ramesh Kumar ₹450'), findsOneWidget);
      await tap(tester, 'Ramesh Kumar has to pay me ₹450');
      expect(find.text('they have to pay you'), findsOneWidget);
      // The other way round after all, and back.
      await tap(tester, 'Something is wrong');
      await tap(tester, 'They owe it the other way round');
      await tap(tester, 'I have to pay Ramesh Kumar');
      expect(find.text('you have to pay them'), findsOneWidget);
      await tap(tester, 'Something is wrong');
      await tap(tester, 'They owe it the other way round');
      await tap(tester, 'Ramesh Kumar has to pay me');
      await tap(tester, 'Yes, this is right');
      expect(find.text('₹1,700'), findsOneWidget);
      expect(
        find.textContaining('there as Meena General Stores'),
        findsOneWidget,
      );
      expect(
        find.text('With the bills that are here, they owe you ₹1,450'),
        findsOneWidget,
      );
      await tap(tester, 'Put 3 in my shop');
      expect(find.text('3 people are in your shop'), findsOneWidget);
      expect((await stored(app, 'customers')).keys, [
        'Meena',
        'Ramesh Kumar',
        'Anil',
      ]);
      final khata = await app.db.collection('companies/c1/khata').get();
      expect(
        {for (final doc in khata.docs) doc['partyName']: doc['old']},
        {'Ramesh Kumar': 450, 'Meena General Stores': 1250, 'Anil': -80},
      );
      // And out again.
      await tap(tester, 'Take it back');
      expect(find.textContaining('The 2 new ones go out'), findsOneWidget);
      await tester.tap(find.text('Take it back').hitTestable().last);
      await tester.pumpAndSettle();
      expect(find.text('The list is out again'), findsOneWidget);
      expect((await stored(app, 'customers')).keys, ['Meena']);
    });

    testWidgets('typed out of the khata', (tester) async {
      final app = await open(tester);
      await tap(tester, 'Paste or type a list');
      await tester.enterText(
        find.byType(TextField),
        'ramesh 450 baki\ngupta ji 1200 dena\nmeena 98111 22233 80\n',
      );
      await tap(tester, 'Go on');
      await tap(tester, 'My customers');
      await tap(tester, 'has to pay me ₹80');
      await tap(tester, 'Yes, this is right');
      expect(find.text('₹530'), findsOneWidget);
      expect(find.text('₹1,200'), findsOneWidget);
      await tap(tester, 'Put 3 in my shop');
      expect((await stored(app, 'customers')).keys, [
        'Ramesh',
        'Gupta Ji',
        'Meena',
      ]);
    });

    testWidgets('a line over the khata answers who owes whom', (tester) async {
      await open(tester);
      await tap(tester, 'Paste or type a list');
      await tester.enterText(
        find.byType(TextField),
        'Udhaar khata 25 Dec\nramesh 450\nmeena 80\n'
        'Gupta Agency 5600 dene hain\nTotal 6130',
      );
      await tap(tester, 'Go on');
      // It is about people, and only who they are is asked.
      await tap(tester, 'My customers');
      expect(find.text('Who owes whom?'), findsNothing);
      expect(find.text('One of the 3 people in your list.'), findsOneWidget);
      await tap(tester, 'Yes, this is right');
      expect(find.text('₹530'), findsOneWidget);
      expect(find.text('₹5,600'), findsOneWidget);
      expect(find.text('Gupta Agency'), findsOneWidget);
      expect(find.text('Put 3 in my shop'), findsOneWidget);
    });

    testWidgets('"ramesh 450" can be goods or a person: asked', (tester) async {
      await open(tester);
      await tap(tester, 'Paste or type a list');
      await tester.enterText(find.byType(TextField), 'ramesh 450\nsuresh 90');
      await tap(tester, 'Go on');
      expect(find.text('What is in this list?'), findsOneWidget);
      await tap(tester, 'People');
      expect(find.text('Who are these people?'), findsOneWidget);
    });

    testWidgets('the same person, twice, and by hand', (tester) async {
      await open(
        tester,
        csv:
            'Name,Phone,Udhar\nMeena,,100\nRamesh,9876543210,100\n'
            'Ramesh,9876543210,250\nTara,,60\n',
        people: const [meena],
        size: const Size(390, 2400),
      );
      await tap(tester, 'Choose a file');
      // "Udhar" says who owes whom.
      await tap(tester, 'My customers');
      await tap(tester, 'Yes, this is right');
      expect(find.text('Is it the same person?'), findsOneWidget);
      expect(find.text('One more waits for your answer.'), findsOneWidget);
      await tap(tester, 'The same');
      expect(find.text('Is it the same person?'), findsNothing);
      expect(find.text('₹100 and ₹250'), findsOneWidget);
      await tap(tester, 'Only the last, ₹250');
      // Put right by hand.
      await tap(tester, 'Tara');
      await tester.enterText(
        find.widgetWithText(TextField, 'Open in the old book'),
        '65',
      );
      await tap(tester, 'I have to pay them');
      await tap(tester, 'Done');
      expect(find.text('you owe ₹65'), findsOneWidget);
      expect(find.text('₹350'), findsOneWidget);
    });

    testWidgets('a helper without the khata brings the names only', (
      tester,
    ) async {
      final app = await open(
        tester,
        csv: 'Name,Phone,Udhar\nRamesh,9876543210,450\n',
        user: staffWithout({AppPermissions.viewInvoices}),
      );
      await tap(tester, 'Choose a file');
      await tap(tester, 'My customers');
      await tap(tester, 'Yes, this is right');
      expect(find.textContaining('What is open stays out'), findsOneWidget);
      await tap(tester, 'Put 1 in my shop');
      expect((await stored(app, 'customers')).keys, ['Ramesh']);
      expect(await stored(app, 'khata'), isEmpty);
    });

    testWidgets('it fits', (tester) async {
      for (final (size, letters, dark, desk) in [
        (const Size(360, 640), 1.0, false, false),
        (const Size(320, 640), 1.3, true, false),
        (const Size(360, 640), 2.0, false, false),
        (const Size(1028, 760), 1.0, true, true),
        (const Size(1696, 1000), 1.3, false, true),
      ]) {
        await open(
          tester,
          csv:
              'Name,Phone,Balance\nMeena,,100\n$longName,9876543210,1250000\n'
              'Ramesh,9876543211,250\nRamesh,9876543211,-20\nTara,123,60\n',
          people: const [meena],
          size: size,
          letters: letters,
          dark: dark,
          desk: desk,
        );
        void fits() {
          expect(tester.takeException(), isNull, reason: '$size $letters');
          expectFits(tester, '$size $letters');
        }

        await tap(tester, 'Choose a file');
        fits();
        await tap(tester, 'My customers');
        fits();
        await tap(tester, 'has to pay me');
        fits();
        await tap(tester, 'Something is wrong');
        fits();
        await tap(tester, 'Yes, this is right');
        fits();
        for (var i = 0; i < 12; i++) {
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -420),
          );
          await tester.pumpAndSettle();
          fits();
        }
        await tap(tester, 'Tara');
        fits();
        await tap(tester, 'Done');
        await tap(tester, 'in my shop');
        fits();
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('a helper who does not see buying prices', (tester) async {
    await open(
      tester,
      csv:
          'Item,Qty,Purchase Rate,Sale Rate\nLux Soap,24,31,38\nDove,5,40,45\n',
      user: staffWithout({AppPermissions.viewCosts}),
    );
    await tap(tester, 'Choose a file');
    expect(find.textContaining('you pay'), findsNothing);
    // It is said that something stays out, and who can bring it.
    expect(
      find.textContaining('Buying prices are in this list'),
      findsOneWidget,
    );
    expect(find.textContaining('Ask the owner'), findsOneWidget);
    await tap(tester, 'Yes, this is right');
    await tap(tester, 'They came in now');
    await tap(tester, 'You have 1');
    expect(find.textContaining('You pay'), findsNothing);
    expect(find.textContaining('31'), findsNothing);
  });

  testWidgets('a file that is no list says so in words', (tester) async {
    await open(tester);
    willPick('photo.jpg', [0xFF, 0xD8, 0xFF, 0xE0, 0, 0]);
    await tap(tester, 'Choose a file');
    expect(find.textContaining('This is a photo'), findsOneWidget);
    expect(find.text('Choose a file'), findsOneWidget);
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
      await open(
        tester,
        csv: _trouble,
        size: size,
        letters: letters,
        dark: dark,
        desk: desk,
      );
      void fits() {
        expect(tester.takeException(), isNull, reason: reason);
        expectFits(tester);
      }

      fits();
      await tap(tester, 'Choose a file');
      fits();
      await tap(tester, 'Yes, this is right');
      fits();
      await tap(tester, 'They came in now');
      fits();
      if (desk) {
        await tap(tester, 'Table');
        fits();
        await tap(tester, 'You have');
        fits();
      }
      await tap(tester, 'things to look at');
      fits();
      await tap(tester, 'Back to my shop');
      await tap(tester, 'in my shop');
      fits();
      await tester.pumpWidget(const SizedBox());
    }
  });
}
