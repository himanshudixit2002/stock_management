import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/screens/billing/billing_settings_screen.dart';
import 'package:stock_management/screens/buying/to_buy_screen.dart';
import 'package:stock_management/screens/credit/who_owes_screen.dart';
import 'package:stock_management/screens/customers/customer_detail_screen.dart';
import 'package:stock_management/screens/returns/create_return_screen.dart';
import 'package:stock_management/screens/returns/returns_list_screen.dart';
import 'package:stock_management/screens/transfers/send_parcel_screen.dart';
import 'package:stock_management/screens/users/give_key_screen.dart';
import 'package:stock_management/screens/users/people_screen.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/services/parcel_service.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/guide/guide_say.dart';
import 'package:stock_management/widgets/guide/how_it_works.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../../screens/buying/buying_shop.dart' show BuyingShop, setUpBuying;
import '../../screens/inside/orders_test_app.dart' show OrdersShop;
import '../../screens/inside/people_test_app.dart' show PeopleShop;
import '../../screens/khata/khata_shop.dart' show KhataShop, person, sale;
import '../../screens/reports/report_test_app.dart' show ReportShop;
import 'newcomer.dart';

/// The phone has internet, so nothing waits on it.
class _NoQueue extends OfflineQueueService {
  @override
  Future<List<QueuedMutation>> loadAll() async => const [];
  @override
  Future<void> enqueue(QueuedMutation item) async {}
  @override
  Future<void> remove(String id) async {}
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  const none = SizedBox();
  final app = JobApp(
    pages: (route) => switch (route.name) {
      AppRoutes.returns => const ReturnsListScreen(),
      AppRoutes.createReturn => const CreateReturnScreen(),
      AppRoutes.aging => const WhoOwesScreen(),
      AppRoutes.customerDetail => CustomerDetailScreen(
        customerId: route.arguments! as String,
      ),
      AppRoutes.purchaseOrders => const ToBuyScreen(),
      AppRoutes.stockTransfer => const SendParcelScreen(),
      AppRoutes.userManagement => const PeopleScreen(),
      AppRoutes.giveKey => const GiveKeyScreen(),
      AppRoutes.billingSettings => const BillingSettingsScreen(),
      _ => null,
    },
  );

  for (final size in const [phone, computer]) {
    final onPhone = size == phone;
    final where = onPhone ? 'on a phone' : 'on a computer';

    for (final isFirst in const [true, false]) {
      testWidgets('a customer gives it back, $where, '
          '${isFirst ? 'the first one' : 'one more'}', (tester) async {
        final shop = isFirst ? OrdersShop() : OrdersShop.full();
        await shop.show(tester, none, size: size, app: app);
        final somebody = Newcomer(
          tester,
          'returns',
          does: {
            'Who brought it back? Type': Newcomer.types(
              tester,
              'Asha',
              enter: true,
            ),
            'Tap the name': Newcomer.onWords(tester, 'Asha Tea Stall'),
            'What came back? Type': Newcomer.types(tester, 'Salt', enter: true),
            'Tap the right one': Newcomer.onWords(tester, 'Tata Salt 1kg'),
            'How many?': Newcomer.types(tester, '2'),
            'Is it good or broken?': Newcomer.onWords(tester, 'Okay'),
          },
          watch: ({required isDone}) async =>
              expect(shop.done, isDone ? hasLength(1) : isEmpty),
        );
        await somebody.follow();
        final saved = shop.done.single! as ReturnModel;
        expect((saved.customerId, saved.items.single.quantity), ('asha', 2));
        await somebody.close();
      });
    }

    testWidgets('money from a customer, $where', (tester) async {
      final shop = KhataShop(people: [person('asha', 'Asha')]);
      await shop.has([
        sale('2', 200, customer: 'asha', name: 'Asha', daysAgo: 30, dueIn: 10),
      ]);
      await shop.show(
        tester,
        none,
        width: size.width,
        height: size.height,
        app: app,
      );
      final somebody = Newcomer(
        tester,
        'aging',
        does: {
          'Tap the name': Newcomer.onWords(tester, 'Asha'),
          'How much?': Newcomer.types(tester, '150'),
        },
      );
      await somebody.follow();
      expect(find.textContaining('150'), findsWidgets);
      await somebody.close();
    });

    testWidgets('to buy: the list goes out, $where', (tester) async {
      await setUpBuying();
      final shop = BuyingShop();
      await shop.show(tester, none, size: size, app: app);
      final somebody = Newcomer(tester, 'purchaseOrders');
      await somebody.follow();
      expect(somebody.said, hasLength(2));
      expect(await shop.orders(), hasLength(1));
      await somebody.close();
    });

    testWidgets('send to another place, $where', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = ExactFirestore();
      final company = db.collection('companies').doc('c1');
      final sync = PosSyncProvider(queue: _NoQueue());
      final shop = OrdersShop()
        ..parcels = () => TransferOrderProvider(
          databaseService: DatabaseService.on(db, companyId: 'c1'),
          serviceFor: (_) => ParcelService(companyId: 'c1', firestore: db),
          queue: _NoQueue(),
        )..attach(sync..setOnline(true));
      for (final p in shop.products) {
        await company.collection('products').doc(p.id).set(p.toMap());
      }
      Future<int> parcels() async =>
          (await company.collection('transferOrders').get()).docs.length;
      await shop.show(tester, none, size: size, app: app);
      final somebody = Newcomer(
        tester,
        'transfer',
        does: {
          'Then tap it': (at) async {
            await Newcomer.types(tester, 'Salt')(at);
            await tester.pump(const Duration(milliseconds: 400));
            await tester.tap(
              find
                  .textContaining('Tata Salt', findRichText: true)
                  .hitTestable()
                  .last,
            );
          },
          'Press Enter': Newcomer.types(tester, 'Salt', enter: true),
          'How many? Change': (_) => tester.tap(
            find.byTooltip('One more Tata Salt 1kg').hitTestable(),
          ),
          'How many? Type': Newcomer.types(tester, '3'),
        },
        watch: ({required isDone}) async =>
            expect(await parcels(), isDone ? 1 : 0),
      );
      await somebody.follow();
      await somebody.close();
    });

    testWidgets('a key for a helper, $where', (tester) async {
      final shop = PeopleShop();
      await shop.show(
        tester,
        none,
        width: size.width,
        height: size.height,
        app: app,
        settles: false,
      );
      final somebody = Newcomer(
        tester,
        'userManagement',
        does: {
          'Who is it?': Newcomer.types(tester, 'Sunita'),
          'What will they do?': Newcomer.onWords(tester, 'At the counter'),
        },
        watch: ({required isDone}) async =>
            expect(shop.auth.calls, isDone ? hasLength(1) : isEmpty),
      );
      await somebody.follow();
      expect(shop.auth.calls.single, startsWith('key Sunita job_counter'));
      await somebody.close();
    });

    testWidgets('the name of the shop, its GST number and UPI, $where', (
      tester,
    ) async {
      for (final (topic, taxed, typed, said) in const [
        ('billing.businessProfile', true, 'Gupta Kirana', 3),
        ('billing.taxId', true, '27ABCFA1234F1Z0', 3),
        ('billing.taxId', false, '27ABCFA1234F1Z0', 4),
        ('billing.upi', true, 'gupta@upi', 3),
      ]) {
        final shop = ReportShop();
        await shop.pump(
          tester,
          none,
          size: size,
          app: app,
          billing: BillingSettings(
            businessName: 'Verma Kirana',
            enableTax: taxed,
          ),
        );
        final somebody = Newcomer(
          tester,
          topic,
          does: {'Type it here': Newcomer.types(tester, typed)},
        );
        await somebody.follow();
        expect(somebody.said, hasLength(said), reason: '${somebody.said}');
        final now = shop.settings.settings;
        expect(switch (topic) {
          'billing.businessProfile' => now.businessName,
          'billing.upi' => now.upiId,
          _ => now.taxId,
        }, typed);
        expect(now.enableTax, isTrue);
        await somebody.close();
      }
    });
  }

  testWidgets('at the counter he is not: the picture, then only the page', (
    tester,
  ) async {
    final shop = PeopleShop();
    await shop.show(
      tester,
      none,
      width: 360,
      height: 760,
      app: app,
      settles: false,
    );
    final layer = tester.state<GuideLayerState>(find.byType(GuideLayer));
    unawaited(layer.runner.start(GuideBook.byId('fastPos')!));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(DeskNav.instance.page, isNull, reason: 'nothing is open yet');
    expect(find.byType(HowItWorks), findsOneWidget);
    await tester.tap(find.text('Open it'));
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(DeskNav.instance.page, AppRoutes.fastPos);
    expect(find.byType(GuideSay), findsNothing);
    expect(layer.isOut, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('nobody owes anything: he says what the page is for', (
    tester,
  ) async {
    final shop = KhataShop(people: [person('asha', 'Asha')]);
    await shop.has([]);
    await shop.show(tester, none, width: 360, height: 760, app: app);
    final somebody = Newcomer(tester, 'aging');
    await somebody.reads();
    expect(
      find.textContaining('Who has to pay you', findRichText: true),
      findsOneWidget,
    );
    await somebody.close();
  });
}
