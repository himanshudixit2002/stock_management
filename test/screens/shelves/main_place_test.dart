import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/screens/shelves/lost_goods_card.dart';
import 'package:stock_management/screens/shelves/main_place_sheet.dart';
import 'package:stock_management/services/place_service.dart';
import 'package:stock_management/widgets/brand/toy_elephant.dart';
import 'package:stock_management/widgets/brand/toy_house.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/pretend_shop.dart';

/// The goods of the pretend database, as the app would have loaded them.
class _Goods extends PretendProducts {
  _Goods(this.shop);
  final PretendShop shop;

  @override
  Map<String, int> get piecesByPlace {
    final pieces = <String, int>{};
    for (final p in list) {
      p.locationQuantities.forEach(
        (place, n) => pieces[place] = (pieces[place] ?? 0) + n,
      );
    }
    return pieces;
  }

  @override
  Future<void> loadAnalytics({bool force = false}) async {
    final docs = await shop.db
        .collection('companies')
        .doc(PretendShop.companyId)
        .collection('products')
        .get();
    list
      ..clear()
      ..addAll([
        for (final d in docs.docs) ProductModel.fromMap(d.data(), d.id),
      ]);
    notifyListeners();
  }
}

void main() {
  setUpAll(setupFirebaseForTests);

  late PretendShop shop;
  late _Goods goods;

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    List<String> places = const ['Godown', 'Shop'],
    String? main,
    Map<String, Map<String, int>> lies = const {},
    Size size = const Size(390, 844),
    double text = 1,
    bool night = false,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    shop = await PretendShop.open(
      settings: {'locations': places, 'mainPlace': ?main},
    );
    goods = _Goods(shop);
    for (final MapEntry(key: id, value: at) in lies.entries) {
      await shop.db
          .collection('companies')
          .doc(PretendShop.companyId)
          .collection('products')
          .doc(id)
          .set({
            'name': id,
            'locationQuantities': at,
            'quantity': at.values.fold<int>(0, (all, n) => all + n),
          });
    }
    await goods.loadAnalytics();
    await tester.pumpWidget(
      stillApp(
        // The last one of a kind is the one that is found.
        providers: [
          ...shop.providers,
          ChangeNotifierProvider<ProductProvider>.value(value: goods),
        ],
        theme: night ? AppTheme.darkTheme : AppTheme.lightTheme,
        textScale: text,
        child: Scaffold(
          body: SafeArea(child: SingleChildScrollView(child: page)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('where bills take goods from', () {
    testWidgets('the elephant stands at the likely one and is asked for', (
      tester,
    ) async {
      await show(
        tester,
        const MainPlaceSheet(),
        lies: {
          'Soap': {'Shop': 1, 'Godown': 40},
        },
      );
      expect(find.byType(ToyHouse), findsNWidgets(2));
      expect(find.text('40 pieces'), findsOneWidget);
      expect(find.text('1 piece'), findsOneWidget);
      final elephant = tester.getCenter(find.byType(ToyElephant)).dx;
      final shopHouse = tester.getCenter(find.byKey(const Key('place-Shop')));
      expect((elephant - shopHouse.dx).abs(), lessThan(70));
      await tester.tap(find.text('Yes, from Shop'));
      await tester.pumpAndSettle();
      expect((await shop.saved())['mainPlace'], 'Shop');
      expect(find.text('Yes, from Shop'), findsNothing);
    });

    testWidgets('another house is tapped and the elephant walks there', (
      tester,
    ) async {
      await show(tester, const MainPlaceSheet(), main: 'Shop');
      final before = tester.getCenter(find.byType(ToyElephant)).dx;
      await tester.tap(find.byKey(const Key('place-Godown')));
      await tester.pumpAndSettle();
      expect((await shop.saved())['mainPlace'], 'Godown');
      expect(
        tester.getCenter(find.byType(ToyElephant)).dx,
        isNot(closeTo(before, 40)),
      );
    });

    testWidgets('this phone says where it stands, and only this phone', (
      tester,
    ) async {
      await show(tester, const MainPlaceSheet(), main: 'Shop');
      await tester.tap(find.byKey(const Key('phone-Godown')));
      await tester.pumpAndSettle();
      expect(shop.settings.phonePlace, 'Godown');
      expect((await shop.saved())['mainPlace'], 'Shop');
      await tester.tap(find.byKey(const Key('phone-Shop')));
      await tester.pumpAndSettle();
      expect(shop.settings.phonePlace, '');
    });

    testWidgets('fits', (tester) async {
      for (final (size, text, night) in const [
        (Size(360, 640), 1.0, false),
        (Size(360, 640), 1.3, true),
        (Size(360, 640), 2.0, false),
        (Size(1216, 800), 1.0, false),
      ]) {
        await show(
          tester,
          const MainPlaceSheet(),
          places: const [
            'Godown near the old railway station',
            'Shop',
            'Home',
            'Second shop in Andheri West',
            'Back room',
          ],
          size: size,
          text: text,
          night: night,
        );
        expect(tester.takeException(), isNull, reason: '$size $text');
      }
    });
  });

  group('goods under a name the shop does not have', () {
    LostGoodsCard card() => LostGoodsCard(
      serviceFor: (id) => PlaceService(companyId: id, firestore: shop.db),
    );

    testWidgets('one tap brings them home', (tester) async {
      await show(
        tester,
        Builder(builder: (_) => card()),
        places: const ['Shop Floor'],
        lies: {
          'Soap': {'Main': 4, 'Shop Floor': 1},
          'Oil': {'Main': 1},
        },
      );
      expect(find.text('5 pieces lie in "Main"'), findsOneWidget);
      await tester.tap(find.text('In Shop Floor'));
      await tester.pumpAndSettle();
      expect(goods.piecesByPlace, {'Shop Floor': 6});
      expect(find.text('5 pieces are in Shop Floor now.'), findsOneWidget);
      expect(find.text('5 pieces lie in "Main"'), findsNothing);
    });

    testWidgets('the same name in other letters is offered first', (
      tester,
    ) async {
      await show(
        tester,
        Builder(builder: (_) => card()),
        main: 'Shop',
        lies: {
          'Soap': {'godown': 4},
        },
      );
      expect(
        tester.getTopLeft(find.text('In Godown')).dx,
        lessThan(tester.getTopLeft(find.text('In Shop')).dx),
      );
    });

    testWidgets('it can be a place after all', (tester) async {
      await show(
        tester,
        Builder(builder: (_) => card()),
        lies: {
          'Soap': {'Attic': 1},
        },
      );
      expect(find.text('1 piece lies in "Attic"'), findsOneWidget);
      await tester.tap(find.text('"Attic" is a place of mine'));
      await tester.pumpAndSettle();
      expect((await shop.saved())['locations'], contains('Attic'));
      expect(find.byType(TextButton), findsNothing);
    });

    testWidgets('nothing is said when all is well', (tester) async {
      await show(
        tester,
        Builder(builder: (_) => card()),
        lies: {
          'Soap': {'Shop': 4, 'In transit': 3},
        },
      );
      expect(find.textContaining('lie in'), findsNothing);
    });

    testWidgets('fits', (tester) async {
      for (final text in [1.0, 1.3, 2.0]) {
        await show(
          tester,
          Builder(builder: (_) => card()),
          places: const ['Shop', 'Godown near the old railway station'],
          size: const Size(360, 640),
          text: text,
          lies: {
            'Soap': {'Old godown behind the temple road': 12345},
          },
        );
        expect(tester.takeException(), isNull, reason: '$text');
      }
    });
  });
}
