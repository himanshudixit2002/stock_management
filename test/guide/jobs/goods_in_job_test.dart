import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/screens/goods_in/goods_in_screen.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../../screens/goods_in/goods_app.dart';
import 'newcomer.dart';

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  final page = JobApp(
    pages: (route) =>
        route.name == AppRoutes.goodsIn ? const GoodsInScreen() : null,
  );

  for (final size in const [phone, computer]) {
    final where = size == phone ? 'on a phone' : 'on a computer';

    testWidgets('goods came in, $where', (tester) async {
      final shop = GoodsApp();
      await shop.pump(tester, app: page, size: size);
      Future<int> salt() async =>
          ((await shop.saved('lux'))['quantity'] as num).toInt();
      final first = await salt();
      final somebody = Newcomer(
        tester,
        'stockIn',
        does: {
          'Who brought it?': Newcomer.onWords(tester, 'Sharma Traders'),
          'What came? Tap it': Newcomer.onWords(tester, 'Lux'),
          'Type its name': Newcomer.types(tester, 'Lux', enter: true),
          'Type how many came': size == phone
              ? Newcomer.onPad(tester, '20')
              : (_) async => tester.testTextInput.enterText('20'),
        },
        watch: ({required isDone}) async {
          // Not before the last button.
          expect(await salt(), isDone ? greaterThan(first) : first);
        },
      );
      await somebody.follow();
      expect(somebody.said, hasLength(size == phone ? 5 : 4));
      await somebody.close();
    });

    testWidgets('the first delivery of a new shop, $where', (tester) async {
      final shop = GoodsApp(history: [], vendors: []);
      await shop.pump(tester, app: page, size: size);
      final somebody = Newcomer(
        tester,
        'stockIn',
        does: {
          'Who brought it?': Newcomer.onWords(tester, 'Write their name'),
          'Type the name.': Newcomer.types(tester, 'Ravi Soap'),
          'Type the name of what came': Newcomer.types(tester, 'Salt'),
          'Tap the right one': Newcomer.onWords(tester, 'Salt'),
          'Type its name': Newcomer.types(tester, 'Salt', enter: true),
          'Type how many came': size == phone
              ? Newcomer.onPad(tester, '12')
              : (_) async => tester.testTextInput.enterText('12'),
        },
      );
      await somebody.follow();
      expect((await shop.saved('salt'))['quantity'], 17);
      await somebody.close();
    });

    testWidgets('a helper may only write a new name down, $where', (
      tester,
    ) async {
      final shop = GoodsApp(user: person(may: {AppPermissions.stockIn: true}));
      await shop.pump(tester, app: page, size: size);
      final somebody = Newcomer(
        tester,
        'stockIn',
        does: {
          'Who brought it?': Newcomer.onWords(tester, 'Sharma Traders'),
          'What came? Tap it': (_) => Newcomer.types(tester, 'Dettol')(
            tester.getRect(find.byKey(const Key('goods-in-words'))),
          ),
          'Tap the right one': Newcomer.onWords(tester, 'Write "Dettol" down'),
          'Type the name of what came': Newcomer.types(tester, 'Dettol'),
          'Type its name': Newcomer.types(tester, 'Dettol', enter: true),
          'Type how many came': size == phone
              ? Newcomer.onPad(tester, '6')
              : (_) async => tester.testTextInput.enterText('6'),
        },
      );
      await somebody.follow();
      expect(find.text('It is written down.'), findsOneWidget);
      await somebody.close();
    });

    testWidgets('nobody and nothing is known yet, $where', (tester) async {
      final shop = GoodsApp(products: [], history: [], vendors: []);
      await shop.pump(tester, app: page, size: size);
      final somebody = Newcomer(
        tester,
        'stockIn',
        does: {
          'Type the name.': Newcomer.types(tester, 'Ravi Soap'),
          'Type the name of what came': Newcomer.types(tester, 'Rin'),
          'Type its name': Newcomer.types(tester, 'Rin', enter: true),
          'What do you sell it for?': Newcomer.types(tester, '10'),
          'Type how many came': size == phone
              ? Newcomer.onPad(tester, '12')
              : (_) async => tester.testTextInput.enterText('12'),
        },
      );
      await somebody.follow();
      expect(somebody.said.first, 'Who brought it? Tap here.');
      final made = (await shop.company.collection('products').get()).docs;
      expect(
        [for (final p in made) (p['name'], p['sellingPrice'], p['quantity'])],
        [('Rin', 10, 12)],
      );
      await somebody.close();
    });
  }
}
