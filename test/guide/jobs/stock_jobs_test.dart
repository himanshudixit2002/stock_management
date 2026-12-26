import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/screens/stock/damage_report_screen.dart';
import 'package:stock_management/screens/stock/stock_adjustment_screen.dart';
import 'package:stock_management/screens/stock/stock_out_screen.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../../screens/inside/moves_test_app.dart';
import 'newcomer.dart';

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  final page = JobApp(
    pages: (route) => switch (route.name) {
      AppRoutes.stockAdjustment => const StockAdjustmentScreen(),
      AppRoutes.damageReport => const DamageReportScreen(),
      AppRoutes.stockOut => const StockOutScreen(),
      _ => null,
    },
  );

  MovesApp shop({required bool onePlace}) => MovesApp(
    [
      movesProduct('tea', 'Masala Chai'),
      if (onePlace)
        movesProduct('soap', 'Soap 100g', at: const {'Main Store': 12})
      else
        movesProduct(
          'soap',
          'Soap 100g',
          at: const {'Main Store': 12, 'Godown': 8},
        ),
    ],
    places: ['Main Store', if (!onePlace) 'Godown'],
  );

  for (final size in const [phone, computer]) {
    for (final onePlace in const [true, false]) {
      final where =
          '${size == phone ? 'phone' : 'computer'}, '
          '${onePlace ? 'one place' : 'two places'}';

      Future<MovesApp> job(
        WidgetTester tester,
        String topic, {
        Map<String, Future<void> Function(Rect at)> does = const {},
        // The other two pages guess the place with the most of it.
        bool asksWhere = false,
      }) async {
        final app = shop(onePlace: onePlace);
        await app.pump(tester, const SizedBox(), app: page, size: size);
        final somebody = Newcomer(
          tester,
          topic,
          does: {
            'Tap the right one': Newcomer.onWords(tester, 'Soap 100g'),
            'Type its name': Newcomer.types(tester, 'Soap', enter: true),
            'Tap the place': (at) => tester.tap(
              find
                  .textContaining('Godown', findRichText: true)
                  .hitTestable()
                  .first,
            ),
            'How many? Type it': Newcomer.types(tester, '3'),
            ...does,
          },
          watch: ({required isDone}) async => expect(
            app.stock.calls,
            isDone ? hasLength(1) : isEmpty,
            reason: 'he saves nothing himself',
          ),
        );
        await somebody.follow();
        // Nobody is asked what cannot be otherwise.
        expect(
          somebody.said.where((s) => s.contains('Where is it?')),
          asksWhere && !onePlace ? hasLength(1) : isEmpty,
        );
        await somebody.close();
        return app;
      }

      testWidgets('correct stock ($where)', (tester) async {
        final app = await job(
          tester,
          'adjust',
          asksWhere: true,
          does: {'you counted': Newcomer.types(tester, '5')},
        );
        expect('${app.stock.calls.single}', contains('5'));
      });

      testWidgets('damage ($where)', (tester) async {
        await job(
          tester,
          'damage',
          does: {'What happened?': Newcomer.onWords(tester, 'Pest damage')},
        );
      });

      testWidgets('goods went out ($where)', (tester) async {
        await job(
          tester,
          'stockOut',
          does: {
            'Why do they go?': Newcomer.onWords(tester, 'Used in the shop'),
          },
        );
      });
    }
  }
}
