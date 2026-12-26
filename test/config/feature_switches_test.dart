import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/desk_menu.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/settings_catalog.dart';
import 'package:stock_management/guide/find_page.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/platform_config_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/platform_news_provider.dart';
import 'package:stock_management/providers/pos_sync_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/screens/ai/actions/nova_open.dart';
import 'package:stock_management/services/platform_news_service.dart';
import 'package:stock_management/services/workspace_needs.dart';
import 'package:stock_management/widgets/feature_door.dart';

// A feature that is switched off in super admin is gone from every menu of every open
// shop, and whoever gets to its page all the same reads why. One shop can have it another
// way than all.

class _Auth extends Fake with ChangeNotifier implements AuthProvider {
  @override
  UserModel? get currentUser => UserModel(
    uid: 'u1',
    name: 'Asha',
    email: 'a@b.test',
    role: 'admin',
    companyId: 'c1',
    createdAt: DateTime(2026),
  );
}

class _Sync extends Fake with ChangeNotifier implements PosSyncProvider {
  int _stuck = 0;

  void stuck(int many) {
    _stuck = many;
    notifyListeners();
  }

  @override
  int get attentionCount => _stuck;
}

class _Settings extends SettingsProvider {
  _Settings() : super(firestore: FakeFirebaseFirestore());

  CompanyPlan now = const CompanyPlan();
  bool here = true;

  @override
  CompanyPlan get plan => now;

  @override
  bool get isInitialized => here;

  void set(CompanyPlan plan) {
    now = plan;
    notifyListeners();
  }
}

void main() {
  tearDown(() {
    PlanCatalog.freeForAll = true;
    PlanCatalog.offFeatures = const {};
    PlanCatalog.aiOn = true;
  });

  // As `test_switched_off_for_all_or_for_one` holds it for the server.
  for (final (own, off, free, has) in [
    (null, false, true, true),
    (null, true, true, false),
    (true, true, true, true),
    (false, false, true, false),
    // Once the plans count, the plan is asked last.
    (null, false, false, false),
    (true, false, false, true),
    (true, true, false, true),
  ]) {
    test('own word $own, off for all $off, free $free: $has', () {
      PlanCatalog.freeForAll = free;
      PlanCatalog.offFeatures = {if (off) 'billPhotos'};
      final plan = CompanyPlan(
        planId: 'starter',
        featureOverrides: {'billPhotos': ?own},
      );
      expect(plan.allowsFeature('billPhotos'), has);
      // Whether a plan would help, or only we can.
      expect(plan.isSwitchedOff('billPhotos'), own == null ? off : !own);
    });
  }

  test('without the AI nobody has what needs it, whatever was said', () {
    PlanCatalog.aiOn = false;
    const plan = CompanyPlan(featureOverrides: {'aiAssistant': true});
    for (final id in PlanCatalog.needsAi) {
      expect(plan.allowsFeature(id), isFalse, reason: id);
      expect(plan.isSwitchedOff(id), isTrue, reason: id);
      expect(FeatureMap.getById(id), isNotNull, reason: id);
    }
    expect(plan.allowsFeature('quotations'), isTrue);
  });

  test('why it is not there: we, the plan, the shop, or the right', () {
    final entry = FeatureMap.getById('quotations')!;
    FeatureAccess why({
      CompanyPlan plan = const CompanyPlan(),
      Set<String> hidden = const {},
      bool may = true,
    }) => resolveFeatureAccess(
      entry,
      {for (final p in AppPermissions.all) p.key: may},
      FeatureGateState(billing: true, hiddenFeatures: hidden),
      plan: plan,
    );
    expect(why(), FeatureAccess.available);
    PlanCatalog.offFeatures = {'quotations'};
    // What we did goes before what the shop or its owner could do about it.
    expect(why(hidden: {'quotations'}, may: false), FeatureAccess.switchedOff);
    PlanCatalog.offFeatures = const {};
    PlanCatalog.freeForAll = false;
    PlanCatalog.hydrate(const [
      PlanDefinition(
        id: 'small',
        label: 'Small',
        description: '',
        lockedFeatures: {'quotations'},
      ),
    ]);
    addTearDown(PlanCatalog.resetToSeed);
    expect(
      why(plan: const CompanyPlan(planId: 'small')),
      FeatureAccess.needsPlan,
    );
  });

  test('it is stored so that each has a field of its own', () {
    final config = PlatformConfig.fromMap({
      'features': {'quotations': false, 'boms': true, 'odd': 'no', 'x': null},
      'ai': {'on': false},
    });
    expect(config.offFeatures, {'quotations'});
    expect(config.aiOn, isFalse);
    expect(const PlatformConfig().offFeatures, isEmpty);
    expect(PlatformConfig.fromMap(null).aiOn, isTrue);
    expect(config.toMap()['features'], {'quotations': false});
  });

  group('addresses', () {
    test('the page of every feature belongs to it', () {
      for (final entry in FeatureMap.all) {
        expect(
          FeatureMap.ofRoute(entry.route),
          entry.id == 'aiAssistant' ? isNull : entry.id,
          reason: entry.id,
        );
      }
    });

    test('and so does every page that makes something new', () {
      for (final (route, id) in [
        (AppRoutes.createInvoice, 'invoices'),
        (AppRoutes.quotationEditor, 'quotations'),
        (AppRoutes.createSalesOrder, 'salesOrders'),
        (AppRoutes.buySlip, 'purchaseOrders'),
        (AppRoutes.createTransferOrder, 'transfer'),
        (AppRoutes.giveBack, 'returns'),
        (AppRoutes.stockIn, 'stockIn'),
        (AppRoutes.goodsCame, 'goodsCame'),
        (AppRoutes.expiryAlerts, 'expiryAlerts'),
        (AppRoutes.addBatch, 'batchTracking'),
        (AppRoutes.giveKey, 'userManagement'),
        (AppRoutes.commissionPlans, 'commissions'),
      ]) {
        expect(FeatureMap.ofRoute(route), id, reason: route);
        expect(FeatureMap.getById(id), isNotNull, reason: id);
      }
    });

    test('what is saved can always be looked at, and the rest is free', () {
      for (final route in [
        AppRoutes.invoiceDetail,
        AppRoutes.quotationDetail,
        AppRoutes.purchaseOrderDetail,
        AppRoutes.vendorDetail,
        AppRoutes.vendorKhata,
        AppRoutes.vendorStatement,
        AppRoutes.customerDetail,
        AppRoutes.customerStatement,
        AppRoutes.nameSlip,
        AppRoutes.home,
        AppRoutes.settings,
        AppRoutes.productList,
        AppRoutes.support,
        AppRoutes.planFeatures,
        AppRoutes.superAdmin,
        '/',
        null,
      ]) {
        expect(FeatureMap.ofRoute(route), isNull, reason: route);
      }
    });
  });

  test('Nova and Chiku say so too', () {
    PlanCatalog.offFeatures = {'quotations'};
    final who = FeatureVisibility(
      permissions: {for (final p in AppPermissions.all) p.key: true},
      gates: const FeatureGateState(billing: true),
      plan: const CompanyPlan(),
    );
    final screen = NovaOpen.byId('quotations')!;
    expect(
      NovaOpen.blocked(screen, who),
      '**Quotations** is switched off for now. Ask support if you need it.',
    );
    expect(
      GuideBook.whyNot(GuideBook.byId('quotations')!, who)?.say.en,
      'This is switched off for now. Ask support if you need it.',
    );
  });

  test('and about pages that stand in no list', () {
    PlanCatalog.offFeatures = {'suppliers', 'alerts', 'reports'};
    final who = FeatureVisibility(
      permissions: {for (final p in AppPermissions.all) p.key: true},
      gates: const FeatureGateState(billing: true),
      plan: const CompanyPlan(),
    );
    for (final id in ['vendors', 'notifications']) {
      expect(
        NovaOpen.blocked(NovaOpen.byId(id)!, who),
        contains('is switched off for now'),
        reason: id,
      );
    }
    expect(NovaOpen.blocked(NovaOpen.byId('products')!, who), isNull);
    for (final id in ['notifications', 'reports']) {
      expect(
        GuideBook.whyNot(GuideBook.byId(id)!, who)?.say.en,
        'This is switched off for now. Ask support if you need it.',
        reason: id,
      );
    }
    expect(GuideBook.whyNot(GuideBook.byId('products')!, who), isNull);
  });

  group('everything has a switch', () {
    test('each line of the menus, but the products', () {
      final all = {for (final e in FeatureMap.lockable) e.id};
      final everybody = FeatureVisibility(
        permissions: {for (final p in AppPermissions.all) p.key: true},
        gates: const FeatureGateState(billing: true),
        plan: const CompanyPlan(),
      );
      final lines = [
        for (final group in DeskMenu.groupsFor(everybody))
          for (final item in group.items) item.id,
      ];
      expect(lines.length, greaterThan(50));
      expect(
        [
          for (final id in lines)
            if (!all.contains(id)) id,
        ],
        ['products'],
      );
      // And each of them goes.
      PlanCatalog.offFeatures = all;
      expect(
        [
          for (final group in DeskMenu.groupsFor(everybody))
            for (final item in group.items) item.id,
        ],
        ['products'],
      );
      expect(findPages('stock', vis: everybody).map((p) => p.feature), [
        for (final _ in findPages('stock', vis: everybody)) null,
      ]);
    });

    // A new page belongs to a feature by its address or by `_alsoPagesOf`. If it does not,
    // it has to be written down here why it is always there.
    test('each page, but those that are always there', () {
      final code = File('lib/config/routes.dart').readAsStringSync();
      final addresses = {
        for (final m in RegExp(
          r"static const String (\w+)\s*=\s*'([^']+)'",
        ).allMatches(code))
          m[1]!: m[2]!,
      };
      expect(addresses.length, greaterThan(150));
      expect(
        {
          for (final MapEntry(key: name, value: address) in addresses.entries)
            if (FeatureMap.ofRoute(address) == null &&
                !address.endsWith('/detail'))
              name,
        },
        {
          // The way in, and what somebody has to be able to read or to do.
          'landing', 'login', 'register', 'openWithKey', 'onboarding', //
          'privacyPolicy', 'terms', 'support', 'dataDeletion', 'about', 'help',
          'profile', 'companySwitcher', 'superAdmin', 'superAdminCompany',
          // What the app is: a shop with products and its settings.
          'home', 'productList', 'addProduct', 'editProduct', 'globalSearch',
          'allFeatures', 'planFeatures', 'setupEverything', 'favorites',
          'homeCustomization', 'settings', 'settingsAppearance',
          'settingsFeatures', 'settingsCatalog', 'settingsTeam', 'settingsData',
          'settingsHelp', 'notificationSettings', 'billingSettings',
          'unitConversions',
          // One saved thing, or something that was begun.
          'nameSlip', 'vendorKhata', 'vendorStatement', 'customerStatement',
          // Old addresses. They open another page, which has its door.
          'creditControl', 'warehouseZones',
        },
      );
    });

    test('what cannot do without another goes with it', () {
      const plan = CompanyPlan();
      for (final (base, id) in [
        ('suppliers', 'vendorScorecard'),
        ('stockIn', 'billPhotos'),
        ('closeDay', 'eveningMessage'),
        ('invoices', 'todayTile'),
        ('aiAssistant', 'novaVoice'),
        // One page under two names. With only one of them off it came back as the other.
        ('transactionHistory', 'activityTimeline'),
        ('stockHolds', 'release'),
      ]) {
        PlanCatalog.offFeatures = const {};
        expect(FeatureMap.needs(id), base);
        expect(FeatureMap.isInPlan(id, plan), isTrue);
        PlanCatalog.offFeatures = {base};
        expect(FeatureMap.isInPlan(id, plan), isFalse, reason: id);
        expect(FeatureMap.isSwitchedOff(id, plan), isTrue, reason: id);
        // One shop has it always. That does not help without the other.
        expect(
          FeatureMap.isInPlan(id, CompanyPlan(featureOverrides: {id: true})),
          isFalse,
          reason: id,
        );
      }
      for (final entry in FeatureMap.lockable) {
        final base = FeatureMap.needs(entry.id);
        if (base != null) expect(FeatureMap.getById(base), isNotNull);
      }
    });
  });

  test('"Order from suppliers" stands for the suppliers as well', () {
    final need = BusinessNeeds.byId('suppliers')!;
    const plan = CompanyPlan();
    expect(need.opensIn(plan), ['purchaseOrders', 'suppliers']);
    PlanCatalog.offFeatures = {'purchaseOrders'};
    expect(need.opensIn(plan), ['suppliers']);
    expect(need.isOpenIn(plan), isTrue);
    PlanCatalog.offFeatures = {'purchaseOrders', 'suppliers'};
    expect(need.isOpenIn(plan), isFalse);
    expect(need.isOpenIn(null), isTrue, reason: 'nobody has said anything');
  });

  test('without suppliers a shop keeps what it has chosen', () {
    final settings = _Settings();
    var said = 0;
    settings.addListener(() => said++);
    void says(PlatformConfig config) {
      PlanCatalog.offFeatures = config.offFeatures;
      settings.platformSaid(config);
    }

    says(const PlatformConfig());
    expect((settings.vendorsEnabled, settings.vendorsChosen), (true, true));
    said = 0;
    says(const PlatformConfig(offFeatures: {'suppliers'}));
    expect((settings.vendorsEnabled, settings.vendorsChosen), (false, true));
    expect(said, 1);
    // Whoever changes another switch saves the wish of the shop, not ours.
    expect(
      WorkspaceNeeds(settings, BillingSettingsProvider()).active,
      contains('suppliers'),
    );
    says(const PlatformConfig(offFeatures: {'suppliers'}));
    expect(said, 1, reason: 'nothing new was said');
    says(const PlatformConfig());
    expect(settings.vendorsEnabled, isTrue);
  });

  test('what was begun has no door before it, and what is new has one', () {
    const page = SizedBox();
    void expects(String route, Object? arguments, {required bool open}) {
      final behind = FeatureDoor.before(
        RouteSettings(name: route, arguments: arguments),
        page,
      );
      expect(
        behind,
        open ? same(page) : isA<FeatureDoor>(),
        reason: '$route with $arguments',
      );
    }

    final count = StockTakeModel(
      id: 'c1',
      name: 'Front shelf',
      status: StockTakeStatus.inProgress,
      startedAt: DateTime(2026),
    );
    for (final (route, arguments, open) in [
      // The camera that another page opens is a part of that page.
      (AppRoutes.barcodeScanner, null, false),
      (AppRoutes.barcodeScanner, const BarcodeScannerArgs(), false),
      (
        AppRoutes.barcodeScanner,
        const BarcodeScannerArgs(captureOnly: true),
        true,
      ),
      (AppRoutes.goodsIn, null, false),
      (AppRoutes.goodsIn, const GoodsInStart(vendorId: 'v'), false),
      (AppRoutes.goodsIn, const GoodsInStart(orderId: 'o'), false),
      (AppRoutes.goodsIn, const GoodsInStart(deliveryId: 'd'), true),
      (AppRoutes.goodsIn, const GoodsInStart(draftId: 'l'), true),
      (AppRoutes.createInvoice, {'customerId': 'c'}, false),
      (AppRoutes.createInvoice, {'draftId': ''}, false),
      (AppRoutes.createInvoice, {'draftId': 'b'}, true),
      (AppRoutes.giveBack, null, false),
      (AppRoutes.giveBack, 'supplier', true),
      (AppRoutes.supplierAnswer, 'order', true),
      (AppRoutes.stockTakeCount, null, false),
      (AppRoutes.stockTakeCount, count, true),
      (AppRoutes.createStockTake, null, false),
    ]) {
      expects(route, arguments, open: open);
    }
  });

  // Only this phone knows of a bill that the server did not take, and only at the counter
  // it can be looked at.
  testWidgets('a page opens for what is stuck behind it', (tester) async {
    PlanCatalog.offFeatures = {'fastPos'};
    final sync = _Sync();
    final settings = _Settings();
    late BuildContext context;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<PosSyncProvider>.value(value: sync),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (here) {
              context = here;
              return Column(
                children: [
                  Text(
                    pageIsOpen(here, AppRoutes.fastPos) ? 'a way' : 'no way',
                  ),
                  const Expanded(
                    child: FeatureDoor(
                      featureId: 'fastPos',
                      child: Text('the counter'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('no way'), findsOneWidget);
    expect(find.text('Switched off for now'), findsOneWidget);
    sync.stuck(1);
    await tester.pump();
    expect(find.text('a way'), findsOneWidget);
    expect(find.text('the counter'), findsOneWidget);
    expect(pageIsOpen(context, AppRoutes.fastPos, listen: false), isTrue);
    // For no other page.
    PlanCatalog.offFeatures = {'fastPos', 'quotations'};
    expect(pageIsOpen(context, AppRoutes.quotations, listen: false), isFalse);
    sync.stuck(0);
    await tester.pump();
    expect(find.text('no way'), findsOneWidget);
    // Whoever is inside may finish.
    expect(find.text('the counter'), findsOneWidget);
  });

  test('a row in the settings goes with the page it leads to', () {
    SettingsVisibilityContext context() => SettingsVisibilityContext(
      permissions: {for (final p in AppPermissions.all) p.key: true},
      gates: const FeatureGateState(billing: true),
      isWeb: false,
      plan: const CompanyPlan(),
    );
    bool seen(String id) =>
        isSettingVisible(SettingsCatalog.leafById(id)!, context());
    const rows = {
      'catalog.locations': 'categories',
      'notifications.tray': 'alerts',
      'notifications.types': 'alerts',
      'notifications.expiryWindow': 'expiryAlerts',
      'notifications.evening': 'eveningMessage',
    };
    for (final MapEntry(key: row, value: feature) in rows.entries) {
      PlanCatalog.offFeatures = const {};
      expect(seen(row), isTrue, reason: row);
      PlanCatalog.offFeatures = {feature};
      expect(seen(row), isFalse, reason: row);
    }
    // The evening message is not one of the alerts, but it closes the day.
    PlanCatalog.offFeatures = {'alerts'};
    expect(seen('notifications.evening'), isTrue);
    PlanCatalog.offFeatures = {'closeDay'};
    expect(seen('notifications.evening'), isFalse);
  });

  group('an open app', () {
    late FakeFirebaseFirestore db;
    late PlatformNewsProvider news;
    late _Settings settings;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = FakeFirebaseFirestore();
      news = PlatformNewsProvider(
        service: PlatformNewsService(firestore: db),
        build: () async => 0,
      );
      settings = _Settings();
    });

    Future<void> says(Map<String, Object?> what) =>
        db.doc('publicConfig/platform').set(what, SetOptions(merge: true));

    Future<void> open(WidgetTester tester, Widget page) async {
      await tester.runAsync(() async {
        news.start();
        await pumpEventQueue();
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
            ChangeNotifierProvider<PlatformNewsProvider>.value(value: news),
          ],
          child: MaterialApp(home: page),
        ),
      );
      await tester.pump();
    }

    Future<void> hear(WidgetTester tester, Map<String, Object?> what) async {
      await tester.runAsync(() async {
        await says(what);
        await pumpEventQueue();
      });
      await tester.pump();
    }

    testWidgets('loses it from its menus at once, and gets it back', (
      tester,
    ) async {
      var drawn = 0;
      await open(
        tester,
        Builder(
          builder: (context) {
            drawn++;
            final vis = FeatureVisibility.watch(context);
            return Text(
              [
                for (final id in ['quotations', 'aiAssistant', 'boms'])
                  if (vis.allowsId(id)) id,
              ].join(' '),
            );
          },
        ),
      );
      expect(find.text('quotations aiAssistant boms'), findsOneWidget);
      await hear(tester, {
        'features': {'quotations': false},
      });
      expect(find.text('aiAssistant boms'), findsOneWidget);
      await hear(tester, {
        'ai': {'on': false},
      });
      expect(find.text('boms'), findsOneWidget);
      // This shop alone has it all the same. Not the AI: that is for everybody.
      settings.set(
        const CompanyPlan(
          featureOverrides: {'quotations': true, 'aiAssistant': true},
        ),
      );
      await tester.pump();
      expect(find.text('quotations boms'), findsOneWidget);
      settings.set(const CompanyPlan());
      await hear(tester, {
        'features': {'quotations': FieldValue.delete()},
        'ai': {'on': true},
      });
      expect(find.text('quotations aiAssistant boms'), findsOneWidget);

      // Nothing is drawn anew for what is not about it.
      final before = drawn;
      await hear(tester, {
        'support': {'phone': '+91 90000 00000'},
      });
      expect(drawn, before);
    });

    const page = FeatureDoor(
      featureId: 'quotations',
      child: Scaffold(body: TextField()),
    );

    testWidgets('says why at a page that is off, and opens it by itself', (
      tester,
    ) async {
      await tester.runAsync(
        () => says({
          'features': {'quotations': false},
        }),
      );
      await open(tester, page);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Quotations'), findsOneWidget);
      expect(find.text('Switched off for now'), findsOneWidget);
      expect(find.textContaining('What you saved is safe.'), findsOneWidget);
      expect(find.text('Write an email'), findsOneWidget);
      await hear(tester, {
        'features': {'quotations': FieldValue.delete()},
      });
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('does not take away what somebody is typing', (tester) async {
      await open(tester, page);
      await tester.enterText(find.byType(TextField), 'For Ramesh');
      await hear(tester, {
        'features': {'quotations': false},
      });
      expect(find.text('For Ramesh'), findsOneWidget);
      // Whoever comes after that does not get in.
      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester, page);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('that opened before it knew anything does not stay open', (
      tester,
    ) async {
      settings.here = false;
      await open(tester, page);
      expect(find.byType(TextField), findsOneWidget);
      settings.here = true;
      settings.set(const CompanyPlan(featureOverrides: {'quotations': false}));
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Switched off for now'), findsOneWidget);
    });

    testWidgets('names the plan only once the plans count', (tester) async {
      PlanCatalog.hydrate(const [
        PlanDefinition(
          id: 'small',
          label: 'Small',
          description: '',
          lockedFeatures: {'quotations'},
        ),
      ]);
      addTearDown(PlanCatalog.resetToSeed);
      settings.now = const CompanyPlan(planId: 'small');
      await open(tester, page);
      expect(find.byType(TextField), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => says({'freeForAll': false}));
      await open(tester, page);
      expect(find.text('Not in your plan'), findsOneWidget);
    });
  });
}
