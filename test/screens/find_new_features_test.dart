import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/home_actions.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/screens/home/new_names_sheet.dart';
import 'package:stock_management/screens/home/whats_new_card.dart';
import 'package:stock_management/screens/products/widgets/add_products_ways.dart';
import 'package:stock_management/services/feature_usage.dart';

import '../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  _Auth(this.user);

  final UserModel user;

  @override
  UserModel? get currentUser => user;
}

class _Settings extends SettingsProvider {
  _Settings({this.hidden = const {}});

  final Set<String> hidden;

  @override
  String get companyId => 'c1';

  @override
  Set<String> get hiddenFeatures => hidden;
}

class _Products extends ProductProvider {
  _Products(this.count, this.oldest);

  final int count;
  final DateTime? oldest;

  @override
  int get totalProducts => count;

  @override
  List<ProductModel> get allProducts => [
    if (oldest case final day?)
      ProductModel(
        id: 'tea',
        name: 'Tea',
        categoryId: '',
        quantity: 1,
        createdAt: day,
        updatedAt: day,
      ),
  ];
}

/// Somebody with everything except [without].
UserModel _someoneWithout(Set<String> without) => testOwner().copyWith(
  role: 'staff',
  roleId: 'staff',
  permissions: {
    for (final key in AppPermissions.allTrue().keys)
      key: !without.contains(key),
  },
);

Future<List<String>> _show(
  WidgetTester tester,
  Widget child, {
  UserModel? user,
  int products = 12,
  DateTime? oldest,
  Set<String> hidden = const {},
}) async {
  final opened = <String>[];
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => _Auth(user ?? testOwner()),
        ),
        ChangeNotifierProvider<SettingsProvider>(
          create: (_) => _Settings(hidden: hidden),
        ),
        ChangeNotifierProvider<BillingSettingsProvider>(
          create: (_) => BillingSettingsProvider(),
        ),
        ChangeNotifierProvider<ProductProvider>(
          create: (_) => _Products(products, oldest),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        onGenerateRoute: (settings) {
          if (settings.name == '/') {
            return MaterialPageRoute<void>(
              builder: (_) =>
                  Scaffold(body: SingleChildScrollView(child: child)),
            );
          }
          opened.add(settings.name!);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('opened')),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

Widget _addButton() => Builder(
  builder: (context) => TextButton(
    onPressed: () => showAddProductsSheet(context),
    child: const Text('add'),
  ),
);

void main() {
  setUpAll(setupFirebaseForTests);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await FeatureUsage.instance.load('c1');
  });

  group('adding products', () {
    testWidgets('offers the video first, then the other ways', (tester) async {
      final opened = await _show(tester, _addButton());
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      final titles = [
        'Add products by video',
        'Photo of a supplier bill',
        'Bring your list',
        'Type it in',
      ];
      final tops = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
      expect(tops, [...tops]..sort());

      await tester.tap(find.text('Add products by video'));
      await tester.pumpAndSettle();
      expect(opened, [AppRoutes.shopScan]);

      // And the sheet is gone when they come back.
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.text('Type it in'), findsNothing);
    });

    testWidgets('typing is always there', (tester) async {
      final opened = await _show(tester, _addButton());
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Type it in'));
      await tester.pumpAndSettle();
      expect(opened, [AppRoutes.addProduct]);
    });

    testWidgets('leaves out what the owner switched off', (tester) async {
      await _show(tester, _addButton(), hidden: {'shopScan'});
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      expect(find.text('Add products by video'), findsNothing);
      expect(find.text('Bring your list'), findsOneWidget);
    });

    testWidgets('can be put among the quick actions', (tester) async {
      final action = HomeActionsRegistry.allActions.singleWhere(
        (a) => a.id == 'shopScan',
      );
      expect(action.route, AppRoutes.shopScan);
      expect(action.permissionKey, AppPermissions.addProducts);
    });
  });

  group('new for you', () {
    testWidgets('tells a running shop, and goes for good once closed', (
      tester,
    ) async {
      await _show(tester, const WhatsNewCard());
      expect(find.text('Add products by video'), findsOneWidget);
      expect(find.text('Aaj kitni bikri hui?'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('New for you'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await _show(tester, const WhatsNewCard());
      expect(find.text('New for you'), findsNothing);
    });

    testWidgets('does not repeat what has been tried', (tester) async {
      final opened = await _show(tester, const WhatsNewCard());
      await tester.tap(find.text('Add products by video'));
      await tester.pumpAndSettle();
      expect(opened, [AppRoutes.shopScan]);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.text('Add products by video'), findsNothing);
      expect(find.text('Aaj kitni bikri hui?'), findsOneWidget);
    });

    testWidgets('knows the video was already used from somewhere else', (
      tester,
    ) async {
      FeatureUsage.instance.opened(AppRoutes.shopScan);
      await _show(tester, const WhatsNewCard());
      expect(find.text('Add products by video'), findsNothing);
    });

    testWidgets('leaves a new shop to its setup list', (tester) async {
      await _show(tester, const WhatsNewCard(), products: 0);
      expect(find.text('New for you'), findsNothing);
    });

    testWidgets('never offers what someone may not do', (tester) async {
      await _show(
        tester,
        const WhatsNewCard(),
        user: _someoneWithout({AppPermissions.addProducts}),
      );
      expect(find.text('Add products by video'), findsNothing);
      expect(find.text('Aaj kitni bikri hui?'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await _show(
        tester,
        const WhatsNewCard(),
        user: _someoneWithout({
          AppPermissions.addProducts,
          AppPermissions.viewInvoices,
        }),
      );
      expect(find.text('New for you'), findsNothing);
    });

    final before = namesChanged.subtract(const Duration(days: 1));

    testWidgets('says which pages have new names, and opens them', (
      tester,
    ) async {
      // Also in a shop with a single product: it looks for "Stock In" too.
      final opened = await _show(
        tester,
        const WhatsNewCard(),
        products: 1,
        oldest: before,
      );
      expect(find.text('Add products by video'), findsNothing);
      await tester.tap(find.text('Some pages have new names'));
      await tester.pumpAndSettle();
      expect(find.text('Before: Stock In, Bulk Stock In'), findsOneWidget);
      await tester.tap(find.text('Goods came in'));
      await tester.pumpAndSettle();
      expect(opened, [AppRoutes.goodsIn]);

      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.text('New for you'), findsNothing);
    });

    test('every old name leads to a page that is there', () {
      final pages = pagesWithNewNames(
        FeatureVisibility(
          permissions: AppPermissions.allTrue(),
          gates: const FeatureGateState(
            billing: true,
            barcode: true,
            vendors: true,
            pricing: true,
            hiddenFeatures: {},
          ),
          tailored: true,
        ),
      );
      expect(pages, hasLength(15));
      // A name that did not change is no news.
      for (final (:page, :before) in pages) {
        expect(before.split(', '), isNot(contains(page.label)));
      }
    });

    testWidgets('who came later never knew the old names', (tester) async {
      await _show(tester, const WhatsNewCard(), oldest: namesChanged);
      expect(find.text('New for you'), findsOneWidget);
      expect(find.text('Some pages have new names'), findsNothing);
    });

    testWidgets('lists only pages they may open, on any phone', (tester) async {
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await _show(
        tester,
        const WhatsNewCard(),
        oldest: before,
        user: _someoneWithout({
          AppPermissions.stockIn,
          AppPermissions.bulkStockIn,
          AppPermissions.receivePurchaseOrders,
        }),
      );
      await tester.tap(find.text('Some pages have new names'));
      await tester.pumpAndSettle();
      expect(find.text('Goods went out'), findsOneWidget);
      expect(find.text('Goods came in'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('What people do'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Before: Roles'), findsOneWidget);
    });
  });
}
