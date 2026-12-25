import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/khata_provider.dart';
import 'package:stock_management/providers/shop_day_provider.dart';
import 'package:stock_management/providers/slip_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/screens/pos/widgets/pos_ui.dart';
import 'package:stock_management/screens/scanner/barcode_scanner_screen.dart';
import 'package:stock_management/screens/stock/kept_aside_screen.dart';
import 'package:stock_management/screens/stock/slip_screen.dart';
import 'package:stock_management/screens/stock/stock_adjustment_screen.dart';
import 'package:stock_management/screens/stock/tie_slip_screen.dart';
import 'package:stock_management/screens/stock/widgets/slip_tag.dart';
import 'package:stock_management/services/khata_service.dart';
import 'package:stock_management/services/slip_service.dart';

import '../../helpers/open_shift.dart';
import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'orders_test_app.dart';

/// The pages of the name slips with everything behind them.
void main() {
  late ExactFirestore db;
  late DocumentReference<Map<String, dynamic>> company;
  late OrdersShop shop;
  late _Holds holds;
  late KhataProvider khata;
  late _People people;

  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  ProductModel goods(
    String id,
    String name,
    double price,
    Map<String, int> places, {
    Map<String, int> kept = const {},
  }) => ProductModel(
    id: id,
    name: name,
    categoryId: '',
    categoryName: '',
    unit: 'pcs',
    baseUnit: 'pcs',
    sellingPrice: price,
    quantity: places.values.fold(0, (a, b) => a + b),
    locationQuantities: places,
    heldQuantity: kept.values.fold(0, (a, b) => a + b),
    heldLocationQuantities: kept,
    createdAt: day(9),
    updatedAt: day(9),
  );

  SlipService service() => SlipService(companyId: 'c1', firestore: db);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = ExactFirestore();
    company = db.collection('companies').doc('c1');
    shop = OrdersShop()
      ..products = [
        goods('saree', 'Banarasi saree', 920, {
          'Main Store': 3,
          'Warehouse': 2,
        }),
        goods('shirt', 'White shirt', 450, {'Main Store': 1}),
      ];
    for (final p in shop.products) {
      await company.collection('products').doc(p.id).set(p.toMap());
    }
    holds = _Holds(company.collection('stockHolds'));
    khata = _Khata((_) => KhataService(companyId: 'c1', firestore: db));
    people = _People();
    shop.extra = [
      ChangeNotifierProvider<StockProvider>.value(value: holds),
      ChangeNotifierProvider<CustomerProvider>.value(value: people),
      ChangeNotifierProvider<KhataProvider>.value(value: khata),
      ChangeNotifierProvider<ShopDayProvider>(
        create: (_) => OneShift(
          () => RegisterSessionModel(
            id: 'shift1',
            registerName: 'Main',
            openedBy: 'u1',
            openedAt: day(0),
          ),
        ),
      ),
      ChangeNotifierProvider(
        create: (_) => SlipProvider(serviceFor: (_) => service())..bind('c1'),
      ),
    ];
  });
  tearDown(() => khata.reset());

  Future<Object?> kept(String id) async =>
      (await company.collection('products').doc(id).get())
          .data()!['heldLocationQuantities'];
  Future<Map<String, dynamic>?> money() async =>
      (await company.collection('khata').doc('sharma').get()).data();

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what.first);
    await tester.pumpAndSettle();
    await tester.tap(what.first);
    await tester.pumpAndSettle();
  }

  /// Like [tap], for what brings the bar with "Undo". That goes by itself, so
  /// nothing may wait for it.
  Future<void> tapAndLook(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what.first);
    await tester.pumpAndSettle();
    await tester.tap(what.first);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tieFor(
    String who, {
    String id = 's1',
    String customer = 'sharma',
    String product = 'saree',
    int many = 2,
    DateTime? until,
    String by = 'u1',
  }) => service().tie(
    SlipDraft(
      id: id,
      customerId: customer,
      customerName: who,
      customerPhone: '9811000001',
      place: 'Main Store',
      until: until,
      goods: [
        SlipGoods(
          productId: product,
          name: product,
          quantity: many,
          price: 920,
        ),
      ],
    ),
    userId: by,
    userName: by == 'u1' ? 'Owner' : 'Ravi',
  );

  const owner = KhataActor(userId: 'u1', userName: 'Owner');
  Future<void> give(double amount, {String slip = 's1'}) =>
      KhataService(companyId: 'c1', firestore: db).takeMoney(
        TakeMoney(
          receiptId: 'r-$slip',
          party: const KhataParty(id: 'sharma', name: 'Sharma ji'),
          ways: [MoneyWay('cash', amount)],
          openBillIds: const [],
          keepFor: slip,
          takenBy: owner,
          at: day(0),
        ),
        actor: owner,
      );

  UserModel helper(List<String> rights) => testOwner().copyWith(
    uid: 'u7',
    role: 'staff',
    roleId: 'staff',
    permissions: {
      for (final key in AppPermissions.allTrue().keys)
        key: rights.contains(key),
    },
  );

  group('tying', () {
    testWidgets('two sarees till Sunday, 500 given: nothing is typed', (
      tester,
    ) async {
      await shop.show(tester, TieSlipScreen(product: shop.products.first));
      await tap(tester, find.text('Whose is it?'));
      await tap(tester, find.text('Sharma ji'));
      await tap(tester, find.byTooltip('One more Banarasi saree'));
      await tap(tester, find.text('A week'));
      await tap(tester, find.text('₹500'));
      await tap(tester, find.text('Keep it for Sharma ji'));

      expect(find.text('Kept for Sharma ji'), findsOneWidget);
      expect(find.text('₹500 given, ₹1,340 to pay'), findsOneWidget);
      expect(await kept('saree'), {'Main Store': 2});
      final slip = NameSlip.of(holds.stockHolds).single;
      expect(
        (slip.name, slip.customerId, slip.worth),
        ('Sharma ji', 'sharma', 1840.0),
      );
      expect(slip.daysLeft(), 7);
      // The money is theirs, for this slip, and stands on a receipt.
      expect(await money(), containsPair('kept', 500.0));
      expect((await money())!['keptFor'], {slip.id: 500.0});
      final receipt = (await company.collection('receipts').get()).docs.single
          .data();
      expect((receipt['keepFor'], receipt['amount']), (slip.id, 500.0));
      // It lies in the drawer of whoever has the shift now, also when nobody had
      // asked for the shifts before.
      expect(receipt['registerSessionId'], 'shift1');
    });

    testWidgets('somebody new needs only a name', (tester) async {
      await shop.show(tester, TieSlipScreen(product: shop.products.last));
      await tap(tester, find.text('Whose is it?'));
      await tester.enterText(find.byType(TextField).last, 'Meena, blue gate');
      await tester.pumpAndSettle();
      await tap(tester, find.text('New: Meena, blue gate'));
      await tap(tester, find.text('Write it on the tag'));
      // Without a phone number the shop has no record to keep money in.
      expect(find.text('₹500'), findsNothing);
      expect(find.textContaining('needs a customer'), findsOneWidget);
      await tap(tester, find.text('Keep it for Meena, blue gate'));
      expect(await kept('shirt'), {'Main Store': 1});
      expect(people.added, isEmpty);
    });

    testWidgets('with a phone number they become a customer', (tester) async {
      await shop.show(tester, TieSlipScreen(product: shop.products.last));
      await tap(tester, find.text('Whose is it?'));
      await tap(tester, find.text('Somebody new'));
      // The page below has a field of its own, so they are asked for by name.
      final phone = find.widgetWithText(TextField, 'Phone, if they give it');
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Meena');
      await tester.enterText(phone, '98110');
      await tap(tester, find.text('Write it on the tag'));
      expect(find.text('This phone number is too short.'), findsOneWidget);
      await tester.enterText(phone, '98110 00009');
      await tap(tester, find.text('Write it on the tag'));
      expect(people.added.single.name, 'Meena');
      expect(find.text('₹500'), findsOneWidget);
    });

    testWidgets('says what is missing, and what is not there', (tester) async {
      await shop.show(tester, const TieSlipScreen());
      await tap(tester, find.byKey(const Key('tie-slip')));
      expect(find.textContaining('Whose is it? Tap'), findsOneWidget);
      await tap(tester, find.text('Whose is it?'));
      await tap(tester, find.text('Sharma ji'));
      await tap(tester, find.byKey(const Key('tie-slip')));
      expect(find.textContaining('What is kept?'), findsWidgets);
      await tester.enterText(find.byKey(const Key('goods-search')), 'shirt');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('One more White shirt'));
      expect(find.text('Only 1 pcs free'), findsOneWidget);
      await tap(tester, find.byKey(const Key('tie-slip')));
      expect(find.text('White shirt: only 1 pcs are free.'), findsOneWidget);
      expect(holds.stockHolds, isEmpty);
    });

    testWidgets('somebody who has a slip already gets it on the same one', (
      tester,
    ) async {
      await tieFor('Sharma ji', many: 1, until: day(-2));
      await shop.show(tester, TieSlipScreen(product: shop.products.last));
      await tap(tester, find.text('Whose is it?'));
      await tap(tester, find.text('Sharma ji'));
      expect(
        find.text(
          'Sharma ji has something here already: Banarasi saree. This goes on '
          'the same slip.',
        ),
        findsOneWidget,
      );
      // More than the new thing costs, and less than all that is on the slip.
      await tap(tester, find.text('₹500'));
      expect(find.text('₹500 given, ₹870 to pay'), findsOneWidget);
      await tap(tester, find.byKey(const Key('tie-slip')));
      final slip = NameSlip.of(holds.stockHolds).single;
      expect((slip.id, slip.pieces, slip.daysLeft()), ('s1', 2, 2));
      expect((await money())!['keptFor'], {'s1': 500.0});
      expect(find.text('₹500 given, ₹870 to pay'), findsOneWidget);
    });

    testWidgets('or on a second one, when that is wanted', (tester) async {
      await tieFor('Sharma ji', many: 1);
      await shop.show(tester, TieSlipScreen(product: shop.products.last));
      await tap(tester, find.text('Whose is it?'));
      await tap(tester, find.text('Sharma ji'));
      await tap(tester, find.text('Make a second slip'));
      await tap(tester, find.byKey(const Key('tie-slip')));
      expect(NameSlip.of(holds.stockHolds), hasLength(2));
    });

    testWidgets('no more money than it costs', (tester) async {
      await shop.show(tester, TieSlipScreen(product: shop.products.last));
      await tap(tester, find.text('Whose is it?'));
      await tap(tester, find.text('Sharma ji'));
      await tap(tester, find.text('₹500'));
      await tap(tester, find.byKey(const Key('tie-slip')));
      expect(find.textContaining('All of it costs ₹450'), findsOneWidget);
      expect(holds.stockHolds, isEmpty);
    });

    testWidgets('a price that was agreed on stays on the slip', (tester) async {
      await shop.show(tester, TieSlipScreen(product: shop.products.first));
      await tap(tester, find.text('Whose is it?'));
      await tap(tester, find.text('Sharma ji'));
      await tap(tester, find.text('₹920 each'));
      await tester.enterText(find.byType(TextField).last, '900');
      await tap(tester, find.text('Done'));
      await tap(tester, find.byKey(const Key('tie-slip')));
      expect(NameSlip.of(holds.stockHolds).single.worth, 900);
    });
  });

  group('the list', () {
    testWidgets('soonest first, with buttons that say what they do', (
      tester,
    ) async {
      await tieFor('Gupta ji', id: 's2', product: 'shirt', many: 1);
      await tieFor('Sharma ji', until: day(-2));
      await give(500);
      await shop.show(tester, const KeptAsideScreen());
      expect(
        [
          for (final tag in tester.widgetList<SlipTag>(find.byType(SlipTag)))
            tag.slip.name,
        ],
        ['Sharma ji', 'Gupta ji'],
      );
      expect(find.text('₹500 given, ₹1,340 to pay'), findsOneWidget);
      expect(find.text('Make the bill'), findsNWidgets(2));

      await tapAndLook(tester, find.text('Put back').last);
      expect(await kept('shirt'), isEmpty);
      expect(find.text('Back on the shelf.'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await kept('shirt'), {'Main Store': 1});
    });

    testWidgets('money that lies there is asked about, each time', (
      tester,
    ) async {
      await tieFor('Sharma ji');
      await give(500);
      await shop.show(tester, const KeptAsideScreen());
      await tap(tester, find.text('Put back'));
      expect(find.text('What about the ₹500?'), findsOneWidget);
      await tap(tester, find.text('Put the goods back'));
      expect(find.text('Choose what happens with the money.'), findsOneWidget);
      expect(await kept('saree'), {'Main Store': 2});

      await tap(tester, find.text('Keep it for the next bill'));
      await tapAndLook(tester, find.text('Put the goods back'));
      expect(await kept('saree'), isEmpty);
      // It is theirs still, for any bill now.
      expect(await money(), containsPair('kept', 500.0));
      expect((await money())!['keptFor'], isEmpty);
    });

    testWidgets('or it is given back, once', (tester) async {
      await tieFor('Sharma ji');
      await give(500);
      await shop.show(tester, const KeptAsideScreen());
      await tap(tester, find.text('Put back'));
      await tap(tester, find.text('Give it back in cash'));
      await tapAndLook(tester, find.text('Put the goods back'));
      expect(await money(), containsPair('kept', 0.0));
      final back = [
        for (final doc in (await company.collection('receipts').get()).docs)
          if (doc.id != 'r-s1') doc.data(),
      ].single;
      expect((back['kind'], back['amount']), ('givenBack', 500.0));
      expect(back['registerSessionId'], 'shift1');
    });

    testWidgets('who did not come is reminded, or gets another day', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'whatsapp_share_language': 'english',
      });
      final sent = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          if (call.method == 'launch') {
            sent.add(Uri.decodeComponent((call.arguments as Map)['url']));
          }
          return true;
        },
      );
      await tieFor('Sharma ji', until: day(1));
      await tieFor('Gupta ji', id: 's2', product: 'shirt', many: 1);
      await shop.show(tester, const KeptAsideScreen());
      // Only on the one whose day is over.
      expect(find.text('Another day'), findsOneWidget);
      await tap(tester, find.text('Remind'));
      expect(sent.single, contains('919811000001'));
      expect(sent.single, contains('Do you still want it?'));
      final slip = NameSlip.of(holds.stockHolds).first;
      expect((slip.name, slip.remindedBy), ('Sharma ji', 'Owner'));
      expect(find.text('Remind again'), findsOneWidget);

      await tap(tester, find.text('Another day'));
      await tapAndLook(tester, find.text('Tomorrow'));
      expect(find.text('It stays till tomorrow.'), findsOneWidget);
      expect(find.text('Remind again'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('money whose goods are gone is not forgotten', (tester) async {
      await tieFor('Sharma ji');
      await give(500);
      // Somebody else was sold both, on another phone, an hour ago.
      for (final line in holds.stockHolds) {
        await company.collection('stockHolds').doc(line.id).update({
          'status': 'released',
          'releasedQuantity': 2,
        });
      }
      await company.collection('stockHolds').doc('s1-0').update({
        'status': 'released',
        'releasedQuantity': 2,
      });
      await company.collection('khata').doc('sharma').update({
        'updatedAt': Timestamp.fromDate(
          DateTime.now().subtract(const Duration(hours: 1)),
        ),
      });
      await shop.show(tester, const KeptAsideScreen());
      expect(
        find.text(
          '₹500 of Sharma ji lies here, and nothing is tied up for it any more.',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('What happens with it?'));
      await tap(tester, find.text('Keep it for the next bill'));
      await tap(tester, find.text('Done'));
      expect((await money())!['kept'], 500);
      expect((await money())!['keptFor'], isEmpty);
      expect(find.textContaining('lies here'), findsNothing);
    });

    testWidgets('those who did not come go back together', (tester) async {
      await tieFor(
        'Gupta ji',
        id: 's2',
        product: 'shirt',
        many: 1,
        until: day(3),
      );
      await tieFor('Asha', id: 's3', many: 1, until: day(1));
      // With money in it, so it is left alone.
      await tieFor('Sharma ji', many: 1, until: day(5));
      await give(100);
      await shop.show(tester, const KeptAsideScreen());
      await tapAndLook(tester, find.text('Put all 2 back'));
      expect(await kept('shirt'), isEmpty);
      expect(await kept('saree'), {'Main Store': 1});
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await kept('saree'), {'Main Store': 2});
    });

    testWidgets('a helper unties only what they tied', (tester) async {
      await tieFor('Sharma ji', by: 'u7');
      await tieFor('Gupta ji', id: 's2', product: 'shirt', many: 1);
      shop.user = helper([
        AppPermissions.viewStockHolds,
        AppPermissions.holdStock,
      ]);
      await shop.show(tester, const KeptAsideScreen());
      expect(find.text('Put back'), findsOneWidget);
      expect(find.text('Make the bill'), findsNothing);
      await shop.show(tester, const SlipScreen(slipId: 's2'));
      expect(find.text('Ask the owner to put it back.'), findsOneWidget);
    });
  });

  group('one slip', () {
    testWidgets('shows what is left to pay, and opens its bill', (
      tester,
    ) async {
      await tieFor('Sharma ji', until: day(0));
      await give(500);
      await shop.show(tester, const SlipScreen(slipId: 's1'));
      expect(find.text('Till today'), findsOneWidget);
      expect(find.text('Left to pay'), findsOneWidget);
      expect(find.text('₹1,340'), findsWidgets);
      await tap(tester, find.text('Make the bill'));
      final (route, start) = shop.opened.single;
      expect(route, AppRoutes.createInvoice);
      expect(start, {'slipId': 's1'});
    });

    // Many give nothing on the day it is tied up, or pay for it in parts.
    testWidgets('takes money later, as often as they bring some', (
      tester,
    ) async {
      await tieFor('Sharma ji');
      await shop.show(tester, const SlipScreen(slipId: 's1'));
      await tap(tester, find.text('They give money'));
      expect(find.text('What does Sharma ji give?'), findsOneWidget);
      // No sum is chosen by itself.
      await tap(tester, find.byKey(const Key('slip-take-money')));
      expect(find.text('How much do they give?'), findsOneWidget);
      expect(await money(), isNull);
      await tap(tester, find.text('₹500'));
      await tapAndLook(tester, find.text('Take ₹500'));
      expect(find.text('₹500 is written down for Sharma ji.'), findsOneWidget);
      expect((await money())!['keptFor'], {'s1': 500.0});
      expect(find.text('₹1,340'), findsWidgets);
      await tester.pumpAndSettle(const Duration(seconds: 5));

      await tap(tester, find.text('They give money'));
      await tap(tester, find.text('Another sum'));
      await tester.enterText(find.byType(TextField).last, '2000');
      await tap(tester, find.text('Done'));
      await tap(tester, find.text('Take ₹2,000'));
      expect(find.text('Only ₹1,340 is left to pay.'), findsOneWidget);
      await tap(tester, find.text('All of it, ₹1,340'));
      await tapAndLook(tester, find.text('Take ₹1,340'));
      expect((await money())!['keptFor'], {'s1': 1840.0});
      final receipts = await company.collection('receipts').get();
      expect(receipts.docs, hasLength(2));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      // There is nothing more to give.
      expect(find.text('They give money'), findsNothing);
    });

    testWidgets('closes when its bill is made, and stays when it is not', (
      tester,
    ) async {
      await tieFor('Sharma ji');
      await shop.show(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SlipScreen(slipId: 's1'),
                ),
              ),
              child: const Text('The list'),
            ),
          ),
        ),
      );
      Future<void> comeBack() async {
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
      }

      await tap(tester, find.text('The list'));
      await tap(tester, find.text('Make the bill'));
      await comeBack();
      expect(find.text('Make the bill'), findsOneWidget);

      await tap(tester, find.text('Make the bill'));
      await company.collection('stockHolds').doc('s1-0').update({
        'status': 'consumed',
        'consumedQuantity': 2,
      });
      await tester.pumpAndSettle();
      await comeBack();
      // Before, an empty page said that nothing is kept on this slip.
      expect(find.text('The list'), findsOneWidget);
    });

    testWidgets('some of it goes back, and the rest stays tied up', (
      tester,
    ) async {
      await tieFor('Sharma ji', many: 3);
      await give(500);
      await shop.show(tester, const SlipScreen(slipId: 's1'));
      await tap(tester, find.text('Put some back'));
      expect(find.text('How many stay on the slip?'), findsOneWidget);
      await tap(tester, find.byTooltip('One less Banarasi saree'));
      expect(find.text('1 goes back on the shelf'), findsOneWidget);
      await tapAndLook(tester, find.text('Put 1 back'));
      // The money is for the slip, and that is still there.
      expect(await kept('saree'), {'Main Store': 2});
      expect((await money())!['keptFor'], {'s1': 500.0});
      expect(find.text('1 back on the shelf.'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await kept('saree'), {'Main Store': 3});
    });

    testWidgets(
      'all of it back is the end of it, so its money is asked about',
      (tester) async {
        await tieFor('Sharma ji');
        await give(500);
        await shop.show(tester, const SlipScreen(slipId: 's1'));
        await tap(tester, find.text('Put some back'));
        await tap(tester, find.byTooltip('One less Banarasi saree'));
        await tap(tester, find.byTooltip('Remove Banarasi saree'));
        await tap(tester, find.text('Put all of it back'));
        expect(find.text('What about the ₹500?'), findsOneWidget);
        expect(await kept('saree'), {'Main Store': 2});
      },
    );

    testWidgets('gets another day', (tester) async {
      await tieFor('Sharma ji', until: day(1));
      await shop.show(tester, const SlipScreen(slipId: 's1'));
      expect(find.text('Over since yesterday'), findsOneWidget);
      await tap(tester, find.text('Another day'));
      await tap(tester, find.text('Tomorrow'));
      expect(find.text('Till tomorrow'), findsOneWidget);
    });

    testWidgets('its tag opens it from "Scan a code", and so does its number', (
      tester,
    ) async {
      await tieFor('Sharma ji');
      for (final code in ['KEPT-s1', 'kept-S1', NameSlip.codeOf('s1')]) {
        shop.opened.clear();
        await shop.show(tester, const BarcodeScannerScreen());
        // Without a camera one types.
        if (find.byType(TextField).evaluate().isEmpty) {
          await tap(tester, find.byIcon(Icons.keyboard_rounded));
        }
        await tester.enterText(find.byType(TextField).first, code);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(shop.opened, [(AppRoutes.nameSlip, 's1')], reason: code);
      }
    });

    testWidgets('one that is gone says so', (tester) async {
      await shop.show(tester, const SlipScreen(slipId: 'nothing'));
      expect(find.text('Nothing is kept on this slip'), findsOneWidget);
    });
  });

  group('a count that is lower than what is kept', () {
    /// The product as the count finds it: 3 in the shop, 2 of them kept.
    void keptSaree() => shop.products = [
      goods(
        'saree',
        'Banarasi saree',
        920,
        {'Main Store': 3},
        kept: {'Main Store': 2},
      ),
    ];

    testWidgets('says for whom while it is typed', (tester) async {
      await tieFor('Sharma ji');
      keptSaree();
      await shop.show(
        tester,
        StockAdjustmentScreen(product: shop.products.single),
      );
      await tap(tester, find.text('Choose the place'));
      await tap(tester, find.text('Main Store'));
      await tester.enterText(find.byType(TextFormField).first, '2');
      await tester.pumpAndSettle();
      expect(find.textContaining('kept aside for'), findsNothing);
      await tester.enterText(find.byType(TextFormField).first, '1');
      await tester.pumpAndSettle();
      expect(
        find.text(
          '2 pcs are kept aside for Sharma ji in Main Store. If only 1 is there, '
          'take 1 off the slip first.',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('Look'));
      expect(shop.opened.single.$1, AppRoutes.stockHolds);
    });

    testWidgets('and names nobody to a helper who may not know', (
      tester,
    ) async {
      await tieFor('Sharma ji');
      keptSaree();
      shop.user = helper([AppPermissions.adjustStock]);
      await shop.show(
        tester,
        StockAdjustmentScreen(product: shop.products.single),
      );
      await tap(tester, find.text('Choose the place'));
      await tap(tester, find.text('Main Store'));
      await tester.enterText(find.byType(TextFormField).first, '0');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('2 pcs are kept aside for somebody'),
        findsOne,
      );
      expect(find.text('Look'), findsNothing);
    });
  });

  group('while the khata has not come', () {
    /// The shop answers, but the list of all khatas is still on its way.
    Future<void> slowLine(WidgetTester tester) async {
      await tieFor('Sharma ji');
      await give(500);
      khata = _Khata((_) => _SlowKhata(companyId: 'c1', firestore: db));
      shop.extra[2] = ChangeNotifierProvider<KhataProvider>.value(value: khata);
    }

    testWidgets('nobody says what is left to pay', (tester) async {
      await slowLine(tester);
      await shop.show(tester, const SlipScreen(slipId: 's1'));
      expect(
        find.text('₹1,840'),
        findsWidgets,
        reason: 'that is what it costs',
      );
      expect(find.text('Left to pay'), findsNothing);
      expect(find.textContaining('to pay'), findsNothing);
      await tap(tester, find.text('They give money'));
      expect(find.textContaining('All of it'), findsNothing);
    });

    testWidgets('it is asked what becomes of the money all the same', (
      tester,
    ) async {
      await slowLine(tester);
      await shop.show(tester, const SlipScreen(slipId: 's1'));
      await tap(tester, find.text('Put back'));
      expect(find.text('What about the ₹500?'), findsOneWidget);
      expect(await kept('saree'), {'Main Store': 2});
    });

    testWidgets('and nobody is put back with all the others', (tester) async {
      await slowLine(tester);
      await tieFor('Sharma ji', id: 's3', many: 1, until: day(2));
      await tieFor(
        'Gupta ji',
        id: 's2',
        product: 'shirt',
        many: 1,
        until: day(2),
      );
      await shop.show(tester, const KeptAsideScreen());
      expect(find.textContaining('people did not come'), findsNothing);
    });
  });

  testWidgets('money that waits on this phone is on the tag', (tester) async {
    await tieFor('Sharma ji');
    khata = _Waits(
      TakeMoney(
        receiptId: 'r1',
        party: const KhataParty(id: 'sharma', name: 'Sharma ji'),
        ways: const [MoneyWay('cash', 300), MoneyWay('upi', 200)],
        openBillIds: const [],
        keepFor: 's1',
        takenBy: owner,
        at: day(0),
      ),
    );
    shop.extra[2] = ChangeNotifierProvider<KhataProvider>.value(value: khata);
    await shop.show(tester, const SlipScreen(slipId: 's1'));
    expect(find.text('₹500 given, ₹1,340 to pay'), findsOneWidget);
  });

  testWidgets('the questions about money fit too', (tester) async {
    await tieFor(longName);
    await give(500);
    for (final (size, text, dark) in const [
      (Size(360, 640), 1.0, false),
      (Size(360, 780), 1.3, true),
      (Size(390, 844), 2.0, false),
      (Size(1216, 800), 1.0, true),
    ]) {
      for (final (open, choose) in const [
        ('They give money', '₹100'),
        ('Put back', 'Keep it for the next bill'),
      ]) {
        final look = '$open at $size, letters x$text';
        await shop.show(
          tester,
          const SlipScreen(slipId: 's1'),
          size: size,
          text: text,
          dark: dark,
        );
        await tester.scrollUntilVisible(
          find.text(open),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(tester, find.text(open));
        await tap(tester, find.text(choose));
        expect(tester.takeException(), isNull, reason: look);
        expect(find.byType(PosPanel), findsOneWidget, reason: look);
      }
    }
  });

  testWidgets('everything fits: small, large letters, night, and wide', (
    tester,
  ) async {
    await tieFor(longName, until: day(2));
    await tieFor('Gupta ji', id: 's2', product: 'shirt', many: 1);
    await give(500);
    for (final (page, words) in [
      (() => const KeptAsideScreen(), 'Gupta ji'),
      (() => const SlipScreen(slipId: 's1'), 'Left to pay'),
      (() => TieSlipScreen(product: shop.products.first), 'Till when?'),
      (() => const TieSlipScreen(), 'What is kept?'),
    ]) {
      for (final (size, text, dark) in const [
        (Size(360, 640), 1.0, false),
        (Size(360, 2400), 1.3, true),
        (Size(360, 3600), 2.0, false),
        (Size(1028, 800), 1.0, false),
        (Size(1216, 800), 1.3, true),
        (Size(1696, 1000), 1.0, false),
      ]) {
        await shop.show(tester, page(), size: size, text: text, dark: dark);
        final look = '$words at $size, letters x$text';
        expect(tester.takeException(), isNull, reason: look);
        if (size.height > 640) {
          expect(find.textContaining(words), findsWidgets, reason: look);
        }
      }
    }
  });
}

/// Begins to listen with the first page, for the same reason as [_Holds].
class _Khata extends KhataProvider {
  _Khata(KhataService Function(String companyId) serviceFor)
    : super(serviceFor: serviceFor);
  bool _begun = false;
  @override
  void addListener(VoidCallback listener) {
    if (!_begun) {
      _begun = true;
      initialize(companyId: 'c1', userId: 'u1', userName: 'Owner');
    }
    super.addListener(listener);
  }
}

/// A line on which the list of all khatas never ends coming.
class _SlowKhata extends KhataService {
  _SlowKhata({required super.companyId, super.firestore});
  @override
  Stream<List<KhataModel>> watchKhatas() => const Stream.empty();
}

/// Money was taken without internet and is not sent yet.
class _Waits extends KhataProvider {
  _Waits(this.ask);
  final TakeMoney ask;
  @override
  bool get knowsKhatas => true;
  @override
  List<WaitingMoney> get waiting => [WaitingMoney(ask, '')];
}

/// Follows what is kept in the pretend database, as the real one does.
class _Holds extends StockProvider {
  _Holds(this._stored);

  final CollectionReference<Map<String, dynamic>> _stored;
  StreamSubscription<Object?>? _sub;
  List<StockHoldModel> _now = const [];

  /// From the first page on, and not from setUp: what is begun there is heard in
  /// real time, and a page could be drawn before it was.
  @override
  void addListener(VoidCallback listener) {
    _sub ??= _stored.snapshots().listen((all) {
      _now = [
        for (final doc in all.docs) StockHoldModel.fromMap(doc.data(), doc.id),
      ];
      notifyListeners();
    });
    super.addListener(listener);
  }

  @override
  bool get isLoading => false;
  @override
  bool get knowsHolds => _sub != null;
  @override
  List<StockHoldModel> get stockHolds => _now;

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

class _People extends CustomerProvider {
  final added = <CustomerModel>[];
  @override
  List<CustomerModel> get activeCustomers => [
    CustomerModel(
      id: 'sharma',
      name: 'Sharma ji',
      phone: '9811000001',
      createdAt: day(90),
      updatedAt: day(90),
    ),
    ...added,
  ];
  @override
  Future<CustomerModel?> addCustomer(CustomerModel customer) async {
    final saved = customer.copyWith(id: 'new');
    added.add(saved);
    notifyListeners();
    return saved;
  }
}
