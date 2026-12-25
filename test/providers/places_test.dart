import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/utils/default_location.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/pretend_shop.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  Future<PretendShop> open(List<String> places, {String? main}) =>
      PretendShop.open(settings: {'locations': places, 'mainPlace': ?main});

  List<StockTransactionModel> sold(String place, int times) => [
    for (var i = 0; i < times; i++)
      StockTransactionModel(
        id: '$place$i',
        productId: 'p',
        productName: 'Soap',
        type: TransactionType.stockOut,
        quantity: 1,
        location: place,
        reason: '',
        userId: '',
        userName: '',
        date: DateTime.now().subtract(const Duration(days: 1)),
      ),
  ];

  void learn(
    SettingsProvider settings, {
    List<StockTransactionModel> history = const [],
    Map<String, int> goods = const {},
  }) => settings.learnPlacesFrom(history: () => history, goods: () => goods);

  group('where a page starts', () {
    test('the only place needs nobody to say so', () async {
      final shop = await open(['Shop Floor']);
      expect(shop.settings.mainPlace, 'Shop Floor');
      expect(defaultStockLocation(shop.settings), 'Shop Floor');
      expect(shop.settings.asksForMainPlace, isFalse);
    });

    test('the main place, in whatever order the list was saved', () async {
      for (final places in [
        ['Godown', 'Shop'],
        ['Shop', 'Godown'],
      ]) {
        final shop = await open(places, main: 'Shop');
        expect(defaultStockLocation(shop.settings), 'Shop');
        expect(shop.settings.locations, ['Shop', 'Godown']);
      }
    });

    test('never asked: the counter, not the first letter', () async {
      final shop = await open(['Godown', 'Shop']);
      expect(shop.settings.mainPlace, '');
      expect(shop.settings.asksForMainPlace, isTrue);
      expect(defaultStockLocation(shop.settings), 'Shop');
      learn(shop.settings, history: sold('Godown', 3));
      expect(defaultStockLocation(shop.settings), 'Godown');
    });

    test(
      'a main place that is gone from the list counts for nothing',
      () async {
        final shop = await open(['Godown', 'Shop'], main: 'Old shed');
        expect(shop.settings.mainPlace, '');
        expect(defaultStockLocation(shop.settings), 'Shop');
      },
    );

    test('in a shop without any place, where its goods lie', () async {
      final shop = await open([]);
      expect(defaultStockLocation(shop.settings), 'Shop');
      learn(shop.settings, goods: {'Main': 40, 'Shed': 2, 'In transit': 900});
      expect(defaultStockLocation(shop.settings), 'Main');
    });
  });

  group('this phone', () {
    test('starts where it was said to stand, and keeps that', () async {
      final shop = await open(['Godown', 'Shop'], main: 'Shop');
      await shop.settings.setPhonePlace('Godown');
      expect(defaultStockLocation(shop.settings), 'Godown');
      expect(mainStockLocation(shop.settings), 'Shop');
      expect(onlyPlace(shop.settings), 'Godown');

      final again = SettingsProvider(firestore: shop.db);
      await again.initialize(PretendShop.companyId);
      expect(again.phonePlace, 'Godown');
      // The shop itself knows nothing of it.
      expect((await shop.saved())['mainPlace'], 'Shop');
    });

    test('at the main place it goes along when that changes', () async {
      final shop = await open(['Godown', 'Shop'], main: 'Shop');
      await shop.settings.setPhonePlace('Shop');
      expect(shop.settings.phonePlace, '');
      await shop.settings.setMainPlace('Godown');
      expect(defaultStockLocation(shop.settings), 'Godown');
    });

    test('a place it stood in that is gone counts for nothing', () async {
      SharedPreferences.setMockInitialValues({});
      final shop = await open(['Godown', 'Shop'], main: 'Shop');
      await shop.settings.setPhonePlace('Godown');
      await shop.settings.removeLocation('Godown');
      expect(defaultStockLocation(shop.settings), 'Shop');
    });
  });

  group('saving', () {
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('the main place stands first for apps that take the first', () async {
      final shop = await open(['Godown', 'Shop', 'Attic']);
      expect(await shop.settings.setMainPlace('Shop'), isTrue);
      await settle();
      final saved = await shop.saved();
      expect(saved['mainPlace'], 'Shop');
      expect(saved['locations'], ['Shop', 'Godown', 'Attic']);
    });

    test('the second place does not take over from the first', () async {
      final shop = await open(['Shop Floor']);
      await shop.settings.addLocation('Godown');
      expect(shop.settings.mainPlace, 'Shop Floor');
      expect((await shop.saved())['mainPlace'], 'Shop Floor');
    });

    test('a godown that was typed first makes room for the shop', () async {
      final shop = await open([]);
      await shop.settings.addLocation('Godown');
      await shop.settings.addLocation('Shop');
      await settle();
      expect(shop.settings.mainPlace, 'Shop');
      expect((await shop.saved())['locations'], ['Shop', 'Godown']);
    });

    test('unless it has sold from the godown', () async {
      final shop = await open(['Godown']);
      learn(shop.settings, history: sold('Godown', 2));
      await shop.settings.addLocation('Shop');
      expect(shop.settings.mainPlace, 'Godown');
    });

    test('a third place leaves an open question open', () async {
      final shop = await open(['Godown', 'Shop']);
      await shop.settings.addLocation('Attic');
      expect(shop.settings.asksForMainPlace, isTrue);
      expect((await shop.saved()).containsKey('mainPlace'), isFalse);
    });

    test('setup settles it with the list', () async {
      final shop = await open([]);
      await shop.settings.applyNeeds(
        {'locations'},
        billingOn: true,
        locations: ['Godown', 'Andheri shop'],
      );
      final saved = await shop.saved();
      expect(saved['mainPlace'], 'Andheri shop');
      expect(saved['locations'], ['Andheri shop', 'Godown']);
    });

    test('the main place goes, another takes over', () async {
      final shop = await open(['Shop', 'Godown', 'Kitchen'], main: 'Shop');
      await shop.settings.removeLocation('Shop');
      expect(shop.settings.mainPlace, 'Kitchen');
      expect((await shop.saved())['mainPlace'], 'Kitchen');
    });

    test(
      'renamed, it stays the main place and the one of this phone',
      () async {
        final shop = await open(['Shop', 'Godown'], main: 'Shop');
        await shop.settings.setPhonePlace('Godown');
        expect(await shop.settings.renameLocation('Shop', 'Counter'), isTrue);
        expect(await shop.settings.renameLocation('Godown', 'Shed'), isTrue);
        expect(shop.settings.mainPlace, 'Counter');
        expect(shop.settings.phonePlace, 'Shed');
        final saved = await shop.saved();
        expect(saved['mainPlace'], 'Counter');
        expect(saved['locations'], ['Counter', 'Shed']);
      },
    );

    test('renaming keeps what another phone added since', () async {
      final shop = await open(['Shop', 'Godown'], main: 'Shop');
      await shop.db.collection('companies').doc('c1').update({
        'settings.locations': FieldValue.arrayUnion(['Attic']),
      });
      await shop.settings.renameLocation('Godown', 'Shed');
      expect((await shop.saved())['locations'], ['Shop', 'Shed', 'Attic']);
      expect(shop.settings.locations, contains('Attic'));
    });

    test('kept from the sales only when they are clear', () async {
      final shop = await open(['Godown', 'Shop']);
      learn(shop.settings, history: sold('Shop', 6));
      await shop.settings.settleMainPlace();
      expect(shop.settings.asksForMainPlace, isTrue);
      learn(shop.settings, history: sold('Shop', 30));
      await shop.settings.settleMainPlace();
      expect((await shop.saved())['mainPlace'], 'Shop');
    });
  });

  group('names that are no place of the shop', () {
    ProductModel goods(Map<String, int> at) => ProductModel(
      id: 'p',
      name: 'Soap',
      categoryId: '',
      categoryName: '',
      quantity: 1,
      locationQuantities: at,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      createdBy: '',
      createdByName: '',
      updatedBy: '',
      updatedByName: '',
    );

    test('never get onto the list', () async {
      final shop = await open(['Shop']);
      await shop.settings.syncFromProductList([
        goods({'Shop': 1, 'In transit': 2, 'At vendor': 3, 'Main': 4}),
        goods({'shop': 1, 'Attic': 5}),
      ]);
      expect(shop.settings.locations, ['Shop', 'Attic']);
    });

    test('are no choice to make either', () async {
      final shop = await open(['Shop']);
      expect(
        onlyPlace(shop.settings, goods({'Shop': 1, 'In transit': 2})),
        'Shop',
      );
    });
  });
}
