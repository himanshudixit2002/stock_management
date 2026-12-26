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
import 'package:stock_management/guide/understanding.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/screens/products/widgets/add_products_ways.dart';
import 'package:stock_management/services/feature_usage.dart';
import 'package:stock_management/widgets/guide/new_names_sheet.dart';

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

  group('new names', () {
    Widget button() => Builder(
      builder: (context) => TextButton(
        onPressed: () => showNewNames(context),
        child: const Text('names'),
      ),
    );

    testWidgets('says which pages have new names, and opens them', (
      tester,
    ) async {
      final opened = await _show(tester, button());
      await tester.tap(find.text('names'));
      await tester.pumpAndSettle();
      expect(find.text('Before: Stock In, Bulk Stock In'), findsOneWidget);
      await tester.tap(find.text('Goods came in'));
      await tester.pumpAndSettle();
      expect(opened, [AppRoutes.goodsIn]);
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
        // Chiku knows the old one as well, and goes there without asking.
        for (final old in before.split(', ')) {
          final got = Understanding.of(old);
          expect(got.sure, isTrue, reason: old);
          expect(got.topics.first.isPage, isTrue, reason: old);
        }
      }
    });

    test('who came later never knew the old names', () {
      final before = namesChanged.subtract(const Duration(days: 1));
      final soon = namesChanged.add(const Duration(days: 9));
      expect(looksForOldNames(before, now: soon), isTrue);
      expect(looksForOldNames(namesChanged, now: soon), isFalse);
      expect(looksForOldNames(null, now: soon), isFalse);
      final later = namesChanged.add(const Duration(days: 90));
      expect(looksForOldNames(before, now: later), isFalse);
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
        button(),
        user: _someoneWithout({
          AppPermissions.stockIn,
          AppPermissions.bulkStockIn,
          AppPermissions.receivePurchaseOrders,
        }),
      );
      await tester.tap(find.text('names'));
      await tester.pumpAndSettle();
      expect(find.text('Goods went out'), findsOneWidget);
      expect(find.text('Goods came in'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('What people do'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Before: Roles'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
