import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/screens/day/widgets/asked_for.dart';
import 'package:stock_management/services/asked_for.dart';
import 'package:stock_management/services/day_list.dart';
import 'package:stock_management/utils/shop_clock.dart';

import '../helpers/firebase_test_setup.dart';
import 'day_test_app.dart';

void main() {
  setUpAll(setupFirebaseForTests);
  final list = AskedFor.instance;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ShopClock.pretend(() => DayShop.evening);
    list.reset();
  });
  tearDown(() => ShopClock.pretend(null));

  test('the same thing is counted, however it is typed, the most wanted '
      'first', () async {
    await list.load('c1');
    for (final words in ['Bisleri', 'maggi 4 pack', 'Maggi  4 Pack ', ' ']) {
      await list.add(words);
    }
    expect(list.items.map((i) => (i.words, i.times)), [
      ('Maggi  4 Pack', 2),
      ('Bisleri', 1),
    ]);
    expect(askedForAgain(list.items).single.text, contains('2 times'));
    await list.forget('MAGGI 4 PACK');
    expect(list.items.single.words, 'Bisleri');
  });

  test(
    'is there the next day, each shop by itself, and not for ever',
    () async {
      await list.load('c1');
      await list.add('a|b');
      list.reset();
      await list.load('c2');
      expect(list.items, isEmpty);
      await list.load('c1');
      expect(list.items.single.words, 'a|b');
      list.reset();
      ShopClock.pretend(() => DayShop.evening.add(const Duration(days: 40)));
      await list.load('c1');
      expect(list.items, isEmpty);
    },
  );

  test('a damaged list is read as far as it goes', () async {
    SharedPreferences.setMockInitialValues({
      'asked_for_c1': ['', '3', 'x|y|z', '2|2026-12-24|Tea'],
    });
    await list.load('c1');
    expect(list.items.map((i) => i.words), ['Tea']);
  });

  testWidgets('one tap writes it down, and the evening shows it', (
    tester,
  ) async {
    await DayShop().show(
      tester,
      const Scaffold(
        body: Column(children: [AskedForButton('Maggi'), AskedForCard()]),
      ),
    );
    list.reset();
    await list.load('c1');
    await tester.pump();
    expect(find.text('Asked for, and not here'), findsNothing);
    await tester.tap(find.text('A customer asked for this'));
    await tester.pumpAndSettle();
    expect(find.text('Written down'), findsOneWidget);
    expect(find.text('Asked for, and not here'), findsOneWidget);
    await tester.tap(find.byTooltip('Forget it'));
    await tester.pumpAndSettle();
    expect(find.text('Asked for, and not here'), findsNothing);
  });
}
