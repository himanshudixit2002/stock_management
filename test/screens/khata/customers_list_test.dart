import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/screens/customers/customer_list_screen.dart';
import 'package:stock_management/utils/desk.dart';

import '../../helpers/firebase_test_setup.dart';
import 'khata_shop.dart';

/// Who owes how much is what the list of customers is opened for.
void main() {
  setUpAll(setupFirebaseForTests);

  Future<KhataShop> shop({KhataShop? of}) async {
    final s =
        of ??
        KhataShop(
          people: [
            person('asha', 'Asha', phone: '98111 00001'),
            person('gopal', 'Gopal', phone: '+91 98222 00002'),
            person('sharma', 'Sharma ji', phone: '9833300003'),
            person('zoya', 'Zoya', phone: ''),
          ],
        );
    await s.has([
      sale('1', 800, daysAgo: 40),
      sale('2', 200, customer: 'asha', name: 'Asha', daysAgo: 3),
      sale('3', 500, customer: 'gopal', name: 'Gopal', daysAgo: 3, paid: 500),
    ]);
    await s.of('khata').doc('sharma').set({'old': 900, 'oldLeft': 900});
    await s.of('khata').doc('gopal').set({'kept': 150});
    return s;
  }

  List<String> names(WidgetTester tester) => [
    for (final name in ['Asha', 'Gopal', 'Sharma ji', 'Zoya'])
      if (find.text(name).evaluate().isNotEmpty) name,
  ];

  testWidgets('each says what they owe, with the old balance', (tester) async {
    final s = await shop();
    await s.show(tester, const CustomerListScreen());
    expect(find.text('₹1,700'), findsOneWidget);
    expect(find.text('₹200'), findsOneWidget);
    expect(find.text('to pay'), findsNWidgets(2));
    expect(find.text('₹150'), findsOneWidget);
    expect(find.text('with you'), findsOneWidget);

    await tester.tap(find.byKey(const Key('only-owing')));
    await tester.pumpAndSettle();
    expect(names(tester), ['Asha', 'Sharma ji']);
    // Whoever owes most stands on top.
    expect(
      tester.getTopLeft(find.text('Sharma ji')).dy,
      lessThan(tester.getTopLeft(find.text('Asha')).dy),
    );
  });

  testWidgets('whoever is hidden comes when they are asked for', (
    tester,
  ) async {
    final s = await shop();
    s.people = [
      for (final p in s.people)
        p.id == 'asha' || p.id == 'zoya' ? p.copyWith(isActive: false) : p,
    ];
    await s.show(tester, const CustomerListScreen());
    expect(names(tester), ['Gopal', 'Sharma ji']);
    expect(find.text('Customers (2)'), findsOneWidget);
    // Asha owes 200, and nobody forgets that.
    await tester.tap(find.byKey(const Key('only-owing')));
    await tester.pumpAndSettle();
    expect(names(tester), ['Asha', 'Sharma ji']);
    expect(find.text('Hidden'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zoy');
    await tester.pumpAndSettle();
    expect(names(tester), ['Zoya']);
  });

  testWidgets('a number is found however it was written', (tester) async {
    final s = await shop();
    await s.show(tester, const CustomerListScreen());
    for (final typed in ['+919811100001', '098111 00001', '11100001']) {
      await tester.enterText(find.byType(TextField), typed);
      await tester.pumpAndSettle();
      expect(names(tester), ['Asha'], reason: typed);
    }
  });

  testWidgets('whoever may not see bills is told nothing about money', (
    tester,
  ) async {
    final s = await shop(
      of: KhataShop(
        user: helper({AppPermissions.viewCustomers: true}),
        people: [person('sharma', 'Sharma ji'), person('asha', 'Asha')],
      ),
    );
    await s.show(tester, const CustomerListScreen());
    expect(find.text('Sharma ji'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    expect(find.byKey(const Key('only-owing')), findsNothing);
  });

  testWidgets('fits, small and big, by day and by night', (tester) async {
    for (final (width, text, dark, desk) in [
      (360.0, 1.0, false, false),
      (360.0, 1.3, true, false),
      (360.0, 2.0, false, false),
      (1028.0, 1.0, false, true),
      (1216.0, 1.0, true, true),
      (1696.0, 1.0, false, true),
    ]) {
      final s = await shop(
        of: KhataShop(
          people: [
            person('sharma', longName),
            person('asha', 'Asha'),
            person('gopal', 'Gopal'),
          ],
        ),
      );
      await s.has([sale('9', 123456789.5, name: longName, daysAgo: 1)]);
      const page = CustomerListScreen();
      await s.show(
        tester,
        desk ? const DeskScope(menu: true, child: page) : page,
        width: width,
        height: 740,
        text: text,
        dark: dark,
      );
      expect(tester.takeException(), isNull, reason: '$width $text');
    }
  });
}
