import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/screens/credit/who_owes_screen.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/khata/khata_slip.dart';

import '../../helpers/firebase_test_setup.dart';
import 'khata_shop.dart';

/// Who has to pay, and the round of the evening.
void main() {
  setUpAll(setupFirebaseForTests);

  /// The addresses that were opened, instead of WhatsApp.
  late List<String> chats;

  setUp(() {
    chats = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            if (call.method == 'launch') {
              chats.add((call.arguments as Map)['url'] as String);
            }
            return true;
          },
        );
  });

  Future<KhataShop> shop({KhataShop? of}) async {
    final s =
        of ??
        KhataShop(
          people: [
            person('asha', 'Asha', phone: '9811100001'),
            person('gopal', 'Gopal', phone: '9811100002'),
            person('sharma', 'Sharma ji', phone: '9811100003'),
            person('meena', 'Meena', phone: '9811100004', creditLimit: 5000),
            person('zoya', 'Zoya', phone: '', creditHold: true),
          ],
        );
    await s.has([
      sale('1', 800, daysAgo: 40),
      sale('2', 200, customer: 'asha', name: 'Asha', daysAgo: 30, dueIn: 10),
      sale('3', 500, customer: 'gopal', name: 'Gopal', daysAgo: 90),
      sale('4', 5200, customer: 'meena', name: 'Meena', daysAgo: 2),
      sale(
        'P',
        7000,
        customer: 'v',
        name: 'Metro',
        type: InvoiceType.purchase,
        daysAgo: 12,
      ),
    ]);
    await s.of('khata').doc('sharma').set({
      'partyName': 'Sharma ji',
      'old': 900,
      'oldLeft': 900,
      // A named day is its midnight, as the app saves it.
      'promisedOn': Timestamp.fromDate(ago(0, 0)),
    });
    await s.of('khata').doc('gopal').set({
      'partyName': 'Gopal',
      'askedAt': Timestamp.fromDate(ago(1)),
      'askedByName': 'Raju',
    });
    return s;
  }

  double y(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('in the order one asks, each with the reason', (tester) async {
    final s = await shop();
    await s.show(tester, const WhoOwesScreen(), height: 1400);
    // 1,700 + 200 + 500 + 5,200.
    expect(find.text('₹7,600'), findsOneWidget);
    expect(find.text('from 4 people'), findsOneWidget);
    expect(find.text('Their day has come'), findsOneWidget);
    expect(find.text('They said today'), findsOneWidget);
    expect(find.text('20 days late'), findsOneWidget);
    expect(find.text('90 days old. Asked yesterday'), findsOneWidget);
    expect(find.text('Limit is full'), findsOneWidget);
    expect(find.text('of ₹5,000'), findsOneWidget);
    final order = ['Sharma ji', 'Asha', 'Meena', 'Gopal'];
    for (var i = 1; i < order.length; i++) {
      expect(y(tester, order[i]), greaterThan(y(tester, order[i - 1])));
    }
    // Only those whose turn it is.
    expect(find.text('Ask 3, one by one'), findsOneWidget);

    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();
    expect(s.opened.last, (AppRoutes.customerDetail, 'asha'));
  });

  testWidgets('one tap opens the chat of that person, and it is remembered', (
    tester,
  ) async {
    final s = await shop();
    await s.show(tester, const WhoOwesScreen(), height: 1400);
    await tester.tap(find.byTooltip('Ask Asha on WhatsApp'));
    await tester.pumpAndSettle();
    if (find.text('Write now').evaluate().isNotEmpty) {
      // The test runs late in the evening.
      await tester.tap(find.text('Write now'));
      await tester.pumpAndSettle();
    }
    expect(chats.single, contains('919811100001'));
    expect(Uri.decodeFull(chats.single), contains('₹200'));
    expect((await s.read('khata', 'asha'))['askedAt'], isNotNull);
    expect(find.text('20 days late. Asked today'), findsOneWidget);
    expect(y(tester, 'Asha'), greaterThan(y(tester, 'Meena')));

    // Asked again so soon: it says so first.
    await tester.tap(find.byTooltip('Ask Asha on WhatsApp'));
    await tester.pumpAndSettle();
    expect(find.text('You asked today'), findsOneWidget);
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(chats, hasLength(1));
  });

  testWidgets('the round: one after the other, with one thumb', (tester) async {
    final s = await shop();
    await s.show(tester, const WhoOwesScreen(), height: 900);
    await tester.tap(find.byKey(const Key('round')));
    await tester.pumpAndSettle();
    if (find.text('Start now').evaluate().isNotEmpty) {
      await tester.tap(find.text('Start now'));
      await tester.pumpAndSettle();
    }
    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.text('₹1,700'), findsWidgets);
    expect(find.textContaining('Last: Rice ×2, Oil'), findsOneWidget);
    await tester.tap(find.byKey(const Key('round-ask')));
    await tester.pumpAndSettle();
    expect(chats.single, contains('919811100003'));

    // Asha names a day.
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.tap(find.text('They said a day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomorrow'));
    await tester.pumpAndSettle();

    // Meena stands there and pays.
    expect(find.text('3 of 3'), findsOneWidget);
    await tester.tap(find.text('They paid'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('take-amount')), '5200');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('take-money')));
    await tester.tap(find.byKey(const Key('take-money')));
    await tester.pumpAndSettle();
    expect(find.byType(KhataSlip), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('slip-done')));
    await tester.tap(find.byKey(const Key('slip-done')));
    await tester.pumpAndSettle();

    expect(find.text('That was everybody'), findsOneWidget);
    expect(find.text('₹5,200 from 1, 1 asked, 1 said a day'), findsOneWidget);
    await tester.tap(find.byKey(const Key('round-done')));
    await tester.pumpAndSettle();
    expect(find.text('They said another day'), findsOneWidget);
    expect(find.text('They said tomorrow'), findsOneWidget);
    expect(find.text('Meena'), findsNothing);
    expect(find.byKey(const Key('round')), findsNothing);
  });

  testWidgets('limits: who gets no more, also when they owe nothing', (
    tester,
  ) async {
    final s = await shop();
    await s.show(tester, const WhoOwesScreen(), height: 1400);
    await tester.ensureVisible(find.text('No more udhaar (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No more udhaar (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Meena'), findsOneWidget);
    expect(find.text('Zoya'), findsOneWidget);
    expect(find.text('Owes nothing'), findsOneWidget);
    expect(find.text('Asha'), findsNothing);
  });

  testWidgets('what the shop owes is a list of its own', (tester) async {
    final s = await shop();
    await s.show(tester, const WhoOwesScreen(), height: 1400);
    await tester.tap(find.byKey(const Key('you-owe')));
    await tester.pumpAndSettle();
    expect(find.text('You have to pay'), findsOneWidget);
    expect(find.text('₹7,000'), findsNWidgets(2));
    expect(find.text('Asha'), findsNothing);
    expect(find.byKey(const Key('round')), findsNothing);
    expect(find.byTooltip('Pay Metro'), findsOneWidget);
  });

  testWidgets('a helper with the right sees who owes, not what the whole shop '
      'is owed', (tester) async {
    final s = await shop(
      of: KhataShop(
        user: helper({
          ...withRole('staff').permissions,
          AppPermissions.viewCreditControl: true,
        }),
        people: [person('sharma', 'Sharma ji')],
      ),
    );
    await s.show(tester, const WhoOwesScreen(), height: 1400);
    expect(find.text('₹1,700'), findsOneWidget);
    expect(find.text('₹7,600'), findsNothing);
    expect(find.text('4 people owe'), findsOneWidget);
  });

  testWidgets('a helper without it is told whom to ask', (tester) async {
    final s = await shop(
      of: KhataShop(
        user: withRole('staff'),
        people: [person('sharma', 'Sharma ji')],
      ),
    );
    await s.show(tester, const WhoOwesScreen(), height: 1400);
    expect(find.text('You may not see who owes'), findsOneWidget);
    expect(find.textContaining('Ask '), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    // The menu does not offer it either, and offers it to whoever sees the
    // reports: they say the same.
    final entry = FeatureMap.getById('aging')!;
    expect(entry.isAllowedBy(withRole('staff').permissions), isFalse);
    expect(entry.isAllowedBy(withRole('manager').permissions), isTrue);
  });

  testWidgets('nobody owes: it says so in a friendly way', (tester) async {
    await KhataShop().show(tester, const WhoOwesScreen());
    expect(find.text('Nobody owes you'), findsOneWidget);
  });

  testWidgets('fits, small and big, by day and by night', (tester) async {
    for (final (width, height, text, dark, desk) in [
      (360.0, 640.0, 1.0, false, false),
      (360.0, 640.0, 1.3, true, false),
      (360.0, 640.0, 2.0, false, false),
      (820.0, 1100.0, 1.0, false, false),
      (1028.0, 760.0, 1.0, false, true),
      (1216.0, 860.0, 1.0, true, true),
      (1696.0, 1000.0, 1.0, false, true),
    ]) {
      final s = await shop(
        of: KhataShop(
          people: [
            person('sharma', longName, creditLimit: 1000),
            person('asha', 'Asha'),
          ],
        ),
      );
      await s.has([sale('9', 123456789.5, name: longName, daysAgo: 100)]);
      const page = WhoOwesScreen();
      await s.show(
        tester,
        desk ? const DeskScope(menu: true, child: page) : page,
        width: width,
        height: height,
        text: text,
        dark: dark,
      );
      final where = '$width letters $text';
      expect(tester.takeException(), isNull, reason: where);
      await tester.tap(find.byKey(const Key('round')));
      await tester.pumpAndSettle();
      if (find.text('Start now').evaluate().isNotEmpty) {
        await tester.tap(find.text('Start now'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull, reason: '$where, the round');
      expect(find.byKey(const Key('round-ask')), findsOneWidget);
      for (var i = 0; i < 6; i++) {
        final skip = find.text('Not today');
        if (skip.evaluate().isEmpty) break;
        await tester.ensureVisible(skip);
        await tester.pumpAndSettle();
        await tester.tap(skip);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$where, person $i');
      }
      expect(find.text('That was everybody'), findsOneWidget);
      expect(find.text('Nobody was asked today.'), findsOneWidget);
    }
  });
}
