import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/guide_parts.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart' show Removal;
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/screens/billing/billing_settings_screen.dart';
import 'package:stock_management/screens/buying/to_buy_screen.dart';
import 'package:stock_management/screens/credit/who_owes_screen.dart';
import 'package:stock_management/screens/customers/customer_detail_screen.dart';
import 'package:stock_management/screens/returns/create_return_screen.dart';
import 'package:stock_management/screens/returns/give_back_screen.dart';
import 'package:stock_management/screens/returns/returns_list_screen.dart';
import 'package:stock_management/screens/transfers/send_parcel_screen.dart';
import 'package:stock_management/screens/users/give_key_screen.dart';
import 'package:stock_management/screens/users/people_screen.dart';
import 'package:stock_management/screens/users/person_screen.dart';
import 'package:stock_management/screens/vendors/supplier_khata_screen.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/services/parcel_service.dart';
import 'package:stock_management/widgets/desk/desk_nav.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';
import 'package:stock_management/widgets/guide/guide_say.dart';
import 'package:stock_management/widgets/guide/how_it_works.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../../screens/buying/buying_shop.dart'
    show BuyingShop, OpenedLinks, setUpBuying, thing;
import '../../screens/inside/orders_test_app.dart' show OrdersShop;
import '../../screens/inside/people_test_app.dart' show PeopleShop;
import '../../screens/khata/khata_shop.dart' show KhataShop, ago, person, sale;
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
      AppRoutes.giveBack => GiveBackScreen(
        supplierId: route.arguments! as String,
      ),
      AppRoutes.vendorKhata => SupplierKhataScreen(
        vendorId: route.arguments! as String,
      ),
      AppRoutes.staffPermissions => PersonScreen(
        uid: route.arguments! as String,
      ),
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
        'takeMoney',
        does: {
          'Tap the name': Newcomer.onWords(tester, 'Asha'),
          'How much?': Newcomer.types(tester, '150'),
        },
      );
      await somebody.follow();
      expect(find.textContaining('150'), findsWidgets);
      expect((await shop.read('invoices', '2'))['amountDue'], 50);
      await somebody.close();
    });

    testWidgets('money for a supplier, $where', (tester) async {
      final shop = KhataShop(people: [person('asha', 'Asha')])
        ..suppliers = [
          VendorModel(
            id: 'metro',
            name: 'Metro',
            phone: '9811100009',
            createdAt: ago(300),
            updatedAt: ago(300),
          ),
        ];
      await shop.has([
        // Somebody owes the shop as well. That is the other side of the page.
        sale('2', 200, customer: 'asha', name: 'Asha', daysAgo: 30, dueIn: 10),
        sale(
          'P',
          7000,
          customer: 'metro',
          name: 'Metro',
          daysAgo: 12,
          type: InvoiceType.purchase,
        ),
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
        'paySupplier',
        does: {
          'Tap the name': Newcomer.onWords(tester, 'Metro'),
          'How much?': Newcomer.types(tester, '3000'),
        },
      );
      await somebody.follow();
      expect((await shop.read('invoices', 'P'))['amountDue'], 4000);
      expect((await shop.read('invoices', '2'))['amountDue'], 200);
      await somebody.close();
    });

    for (final many in const [1, 2]) {
      testWidgets('a message to $many who have to pay, $where', (tester) async {
        final links = OpenedLinks();
        UrlLauncherPlatform.instance = links;
        final chats = links.opened;
        final shop = KhataShop(
          people: [
            person('asha', 'Asha', phone: '9811100001'),
            if (many == 2) person('gopal', 'Gopal', phone: '9811100002'),
          ],
        );
        await shop.has([
          sale('2', 200, customer: 'asha', name: 'Asha', daysAgo: 30, dueIn: 1),
          if (many == 2)
            sale('3', 500, customer: 'gopal', name: 'Gopal', daysAgo: 90),
        ]);
        await shop.show(
          tester,
          none,
          width: size.width,
          height: size.height,
          app: app,
        );
        late final Newcomer somebody;
        somebody = Newcomer(
          tester,
          'askMoney',
          does: {
            // One after the other, and he stays at the button.
            'WhatsApp opens': (at) async {
              for (var i = 0; i < many; i++) {
                expect(chats, hasLength(i));
                await tester.tapAt(at.center);
                await somebody.pass(1.2);
              }
            },
          },
        );
        await somebody.follow();
        expect(chats, hasLength(many));
        expect('$chats', contains('919811100001'));
        await somebody.close();
      });
    }

    testWidgets('broken goods go back to a supplier, $where', (tester) async {
      await setUpBuying();
      final shop = BuyingShop(
        products: [
          thing('soap', name: 'Lux Soap 100g', left: 30, cost: 30),
          thing('tea', name: 'Tea 250 g', left: 5, cost: 118, from: 'verma'),
        ],
        history: [],
      );
      for (final p in shop.products.items) {
        await shop.books.product(
          p.id,
          name: p.name,
          at: p.locationQuantities,
          cost: p.costPrice,
        );
      }
      await shop.show(
        tester,
        none,
        size: size,
        app: JobApp(
          pages: app.pages,
          products: () => {
            for (final p in shop.products.items)
              p.id: (name: p.name, quantity: p.quantity),
          },
        ),
      );
      final somebody = Newcomer(
        tester,
        'giveBack',
        does: {
          'Who takes it back?': Newcomer.onWords(tester, 'Gupta Traders'),
          'What goes back? Tap it.': Newcomer.onWords(tester, 'Lux Soap 100g'),
          'How many?': (at) async {
            await tester.tap(
              find.descendant(
                of: find.byKey(GuidePart.howMany),
                matching: find.byIcon(Icons.add_rounded),
              ),
            );
            await tester.pump(const Duration(milliseconds: 200));
            await tester.tap(find.text('Okay').hitTestable());
          },
          'What is wrong with it?': Newcomer.onWords(tester, 'Broken'),
        },
        watch: ({required isDone}) async =>
            expect(await shop.books.shelf('soap'), {'Shop': isDone ? 28 : 30}),
      );
      await somebody.follow();
      expect(somebody.said, hasLength(8), reason: '${somebody.said}');
      final pile = shop.books.returns.pileOf('gupta').single;
      expect((pile.productId, pile.quantity), ('soap', 2));
      expect(
        find.textContaining('Lux Soap 100g: 30', findRichText: true),
        findsOneWidget,
        reason: 'he tells what changed',
      );
      await somebody.close();
    });

    // The shop has a code, too. When that could not be changed, the app says so.
    for (final removal in const [Removal.done, Removal.codeStillOld]) {
      testWidgets('a helper left: the key comes back, $removal, $where', (
        tester,
      ) async {
        final shop = PeopleShop()..auth.removal = removal;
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
          'takeKeyBack',
          does: {'Who left?': Newcomer.onWords(tester, 'Ravi Menon')},
          watch: ({required isDone}) async =>
              expect(shop.auth.calls, isDone ? ['remove u2'] : isEmpty),
        );
        await somebody.follow();
        expect(somebody.said, hasLength(3), reason: '${somebody.said}');
        await somebody.close();
      });
    }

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
        ('billAddress', true, 'Main Bazaar, Indore', 3),
        ('billPhone', true, '9811100001', 3),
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
          'billAddress' => now.businessAddress,
          'billPhone' => now.businessPhone,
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

  testWidgets('nobody owes anything: he says so', (tester) async {
    final shop = KhataShop(people: [person('asha', 'Asha')]);
    await shop.has([]);
    await shop.show(tester, none, width: 360, height: 760, app: app);
    final somebody = Newcomer(tester, 'takeMoney');
    await somebody.reads();
    expect(
      find.textContaining('There is nothing to do here', findRichText: true),
      findsOneWidget,
    );
    // And whom the shop has to pay, one sees on the other side of the page.
    await somebody.close();
    await shop.show(tester, none, width: 360, height: 760, app: app);
    final another = Newcomer(tester, 'paySupplier');
    unawaited(another.runner.start(another.topic));
    await another.pass(2);
    await tester.tap(find.text('Do it with me'));
    await another.pass(3);
    expect(another.runner.way!.say.en, contains('on this side'));
    await tester.tap(find.byKey(const Key('you-owe')));
    await another.pass(4);
    expect(find.text('You owe nobody'), findsOneWidget);
    expect(
      find.textContaining('There is nothing to do here', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('Shall we go on'), findsNothing);
    await another.close();
  });

  testWidgets('nobody but the owner works here: there is no key to take', (
    tester,
  ) async {
    final shop = PeopleShop();
    shop.auth.staff = [shop.auth.user];
    shop.auth.elsewhere = const [];
    await shop.show(
      tester,
      none,
      width: 360,
      height: 760,
      app: app,
      settles: false,
    );
    final somebody = Newcomer(tester, 'takeKeyBack');
    await somebody.reads();
    expect(
      find.textContaining('Their app closes at once', findRichText: true),
      findsOneWidget,
    );
    await somebody.close();
  });
}
