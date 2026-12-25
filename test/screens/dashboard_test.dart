import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/screens/dashboard/dashboard_screen.dart';
import 'package:stock_management/screens/dashboard/stock_moves.dart';
import 'package:stock_management/screens/dashboard/widgets/low_stock_sheet.dart';
import 'package:stock_management/screens/dashboard/widgets/moved_panel.dart';
import 'package:stock_management/screens/dashboard/widgets/shelf_scene.dart';
import 'package:stock_management/utils/date_formats.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/screen_shots.dart';
import 'products/product_test_app.dart';

const _longName =
    'Extra Long Product Name For Layout Testing Premium Assorted Dry Fruit '
    'Gift Box 1kg';

final _now = DateTime.now();

DateTime _day(int ago, [int hour = 10]) =>
    DateTime(_now.year, _now.month, _now.day - ago, hour, 5);

StockTransactionModel _change(
  String product,
  TransactionType type,
  int count, {
  int ago = 0,
  int hour = 10,
  String name = '',
  String place = 'Main Store',
  String by = 'Asha Kulkarni',
  String supplier = '',
}) => StockTransactionModel(
  id: '$product-${type.name}-$ago-$hour-$count',
  productId: product,
  productName: name,
  type: type,
  quantity: count,
  quantityDelta: -count,
  location: place,
  userId: 'u1',
  userName: by,
  vendorId: supplier,
  date: _day(ago, hour),
);

/// Of every kind of trouble one: running low, finished, all of it kept aside, a
/// name of three lines, a count of seven digits, and no category.
List<ProductModel> _goods() => [
  shopProduct(
    'chai',
    'Masala Chai 250g',
    at: {'Main Store': 40, 'Godown': 120},
  ),
  shopProduct('coffee', 'Filter Coffee Powder 500g', at: {'Main Store': 6}),
  shopProduct('mango', 'Mango Drink 1L', at: {'Main Store': 0}),
  shopProduct('held', 'Kept Aside Cola', at: {'Main Store': 30}, held: 30),
  shopProduct(
    'chips',
    'Potato Chips Classic 150g',
    category: 'snk',
    categoryName: 'Snacks',
    at: {'Main Store': 90, 'Godown': 200},
  ),
  shopProduct(
    'long',
    _longName,
    category: 'kit',
    categoryName: 'Kitchen & Appliances And Other Things For The Home',
    at: {'Second Warehouse Near The Station': 1234567},
  ),
  shopProduct(
    'fan',
    'Table Fan 400mm',
    category: 'ele',
    categoryName: 'Electronics',
    at: {'Main Store': 11},
  ),
  shopProduct('loose', 'Qwerty', category: '', at: {'Main Store': 3}, limit: 1),
];

List<StockTransactionModel> _changes() => [
  _change('chips', TransactionType.stockOut, 30, hour: 16),
  _change('chai', TransactionType.stockIn, 24, hour: 15, supplier: 'v1'),
  _change('chips', TransactionType.damage, 2, hour: 14),
  _change('chai', TransactionType.transfer, 10, hour: 13, place: 'Godown'),
  _change('chai', TransactionType.stockOut, 5, ago: 1),
  _change('long', TransactionType.stockOut, 1234567, ago: 2),
  _change(
    'gone',
    TransactionType.stockOut,
    7,
    ago: 3,
    name: 'A Product That Was Deleted Long Ago',
    by: 'Somebody With A Rather Long Name',
    place: 'Second Warehouse Near The Station',
  ),
  _change('coffee', TransactionType.adjustment, 3, ago: 4),
  _change('held', TransactionType.hold, 30, ago: 4),
  _change('chips', TransactionType.stockOut, 50, ago: 20),
  _change('chips', TransactionType.stockIn, 400, ago: 80, supplier: 'v1'),
];

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

/// Keeps the real choosing and adding up, over changes given by hand.
class _Stock extends StockProvider {
  _Stock(this.rows);
  final List<StockTransactionModel> rows;

  @override
  List<StockTransactionModel> get allTransactions => rows;

  @override
  List<StockTransactionModel> get recentTransactions => [
    for (final t in rows)
      if (filterVendorId.isEmpty || t.vendorId == filterVendorId) t,
  ];

  @override
  Map<TransactionType, int> get todayTransactions {
    final sums = <TransactionType, int>{};
    for (final t in rows) {
      if (t.date.isBefore(_day(0, 0))) continue;
      sums[t.type] = (sums[t.type] ?? 0) + t.quantity;
    }
    return sums;
  }
}

class _Vendors extends VendorProvider {
  _Vendors(this.names);
  final Map<String, String> names;
  @override
  List<VendorModel> get activeVendors => [
    for (final MapEntry(:key, :value) in names.entries)
      VendorModel(id: key, name: value, createdAt: _now, updatedAt: _now),
  ];
}

class _Shop {
  _Shop({
    List<ProductModel>? goods,
    ProductProvider? products,
    List<StockTransactionModel>? changes,
    this.suppliers = const {
      'v1': 'Konkan Foods Wholesale',
      'v2': 'Shree Ganesh Traders And Distributors Private Limited',
    },
    UserModel? user,
  }) : products = products ?? TestProducts(goods ?? _goods()),
       stock = _Stock(changes ?? _changes()),
       user = user ?? testOwner();

  final ProductProvider products;
  final _Stock stock;
  final Map<String, String> suppliers;
  final UserModel user;

  /// Routes opened, with what was handed over.
  final opened = <(String, Object?)>[];

  Future<void> pump(
    WidgetTester tester, {
    // High enough to have the whole page in view.
    Size size = const Size(390, 3200),
    double text = 1,
    bool dark = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<StockProvider>.value(value: stock),
          ChangeNotifierProvider<VendorProvider>(
            create: (_) => _Vendors(suppliers),
          ),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => CategoryProvider()),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text),
              disableAnimations: true,
            ),
            child: child!,
          ),
          onGenerateRoute: (route) {
            if (route.name == '/') {
              return MaterialPageRoute<void>(
                settings: route,
                builder: (_) => const DashboardScreen(),
              );
            }
            opened.add((route.name!, route.arguments));
            return MaterialPageRoute<void>(
              settings: route,
              builder: (_) => const Scaffold(body: Text('another page')),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

/// A shop like any other, for the pictures.
_Shop _ordinary() {
  final goods = [
    for (final (id, name, kind, count, limit) in const [
      ('chips', 'Potato Chips Classic 150g', 'Snacks', 543, 40),
      ('biscuit', 'Glucose Biscuits 100g', 'Snacks', 300, 48),
      ('wash', 'Dishwash Liquid 750ml', 'Household', 519, 15),
      ('paste', 'Toothpaste 150g', 'Personal Care', 295, 30),
      ('dal', 'Toor Dal 1kg', 'Grocery', 276, 10),
      ('chai', 'Masala Chai 250g', 'Beverages', 160, 20),
      ('coffee', 'Filter Coffee Powder 500g', 'Beverages', 16, 20),
      ('mango', 'Mango Drink 1L', 'Beverages', 0, 12),
      ('fan', 'Table Fan 400mm', 'Kitchen & Appliances', 61, 2),
    ])
      shopProduct(
        id,
        name,
        category: kind,
        categoryName: kind,
        at: {'Main Store': count ~/ 3, 'Warehouse': count - count ~/ 3},
        limit: limit,
      ),
  ];
  final changes = [
    for (var ago = 0; ago < 90; ago++)
      for (final (i, p) in goods.take(6).indexed) ...[
        _change(
          p.id,
          TransactionType.stockOut,
          5 + (ago * 7 + i * 13) % 31,
          ago: ago,
          hour: 9 + i,
        ),
        if ((ago + i) % 6 == 1)
          _change(p.id, TransactionType.stockIn, 40 + ago * 11 % 60, ago: ago),
        if ((ago + i) % 9 == 2)
          _change(p.id, TransactionType.damage, 1 + ago % 4, ago: ago, hour: 8),
      ],
  ]..sort((a, b) => b.date.compareTo(a.date));
  return _Shop(goods: goods, changes: changes);
}

/// The names and counts lie under the place to touch.
Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tapAt(tester.getCenter(find.text(text)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  group('the bars', () {
    final byDay = {
      AppDates.isoDay.format(_day(0)): {TransactionType.stockOut: 9},
      AppDates.isoDay.format(_day(6)): {
        TransactionType.stockIn: 4,
        TransactionType.damage: 1,
      },
      AppDates.isoDay.format(_day(7)): {TransactionType.stockOut: 100},
      AppDates.isoDay.format(_day(89)): {TransactionType.stockIn: 50},
      AppDates.isoDay.format(_day(90)): {TransactionType.stockIn: 1000},
    };

    test('are days for a week and for a month', () {
      final week = MovedBar.of(byDay, days: 7, now: _now);
      expect(week, hasLength(7));
      expect((week.last.went, week.last.isDay), (9, true));
      expect((week.first.came, week.first.damaged), (4, 1));
      expect(MovedBar.total(week).went, 9);
      expect(week.first.words, '4 came in, 1 damaged');

      final month = MovedBar.of(byDay, days: 30, now: _now);
      expect(month, hasLength(30));
      expect(MovedBar.total(month).went, 109);
    });

    test('are weeks for three months, and the newest is a full one', () {
      final bars = MovedBar.of(byDay, days: 90, now: _now);
      expect(bars, hasLength(13));
      final last = bars.last;
      expect((last.went, last.came, last.damaged), (9, 4, 1));
      expect(last.first, DateTime(_now.year, _now.month, _now.day - 6));
      expect(bars[11].went, 100);
      // What moved 90 days ago is one day too old.
      expect(MovedBar.total(bars).came, 54);
      final day = AppDates.of('d MMM');
      expect(last.name, '${day.format(_day(6))} to ${day.format(_day(0))}');
    });
  });

  test('what moves the most is added up by product, for these days', () {
    List<(String, int)> most(TransactionType type, int days) => [
      for (final moved in MovedProduct.most(
        _changes(),
        type: type,
        days: days,
        now: _now,
      ))
        (moved.productId, moved.count),
    ];
    expect(most(TransactionType.stockOut, 7), [
      ('long', 1234567),
      ('chips', 30),
      ('gone', 7),
      ('chai', 5),
    ]);
    expect(most(TransactionType.stockOut, 30)[1], ('chips', 80));
    expect(most(TransactionType.stockIn, 30), [('chai', 24)]);
  });

  group('the piles', () {
    test('are the categories, the biggest first', () {
      final piles = ShelfPile.sorted(_goods());
      expect(
        [for (final p in piles) (p.categoryId, p.pieces, p.products)],
        [
          ('kit', 1234567, 1),
          ('snk', 290, 1),
          ('bev', 196, 4),
          ('ele', 11, 1),
          ('', 3, 1),
        ],
      );
      expect(piles[1].toy, 'chips');
      expect(piles.last.name, 'No category');
      // Neither the category nor the product says what it is.
      expect(piles.last.toy, 'box');
    });

    test('are the products themselves where there is one category', () {
      final piles = ShelfPile.sorted(_goods().take(4).toList());
      expect(piles.first.name, 'Masala Chai 250g');
      expect(piles.first.categoryId, isNull);
      expect(piles.last.pieces, 0);
      expect(piles, hasLength(4));
    });
  });

  group('the page fits', () {
    for (final dark in [false, true]) {
      for (final text in [1.0, 1.4]) {
        testWidgets('${dark ? 'dark' : 'light'}, text x$text', (tester) async {
          for (final size in const [
            Size(320, 640),
            Size(390, 844),
            Size(700, 900),
            Size(1024, 768),
            Size(1280, 820),
            Size(1920, 1080),
          ]) {
            await _Shop().pump(tester, size: size, text: text, dark: dark);
            expect(tester.takeException(), isNull, reason: '$size');
            for (var i = 0; i < 5; i++) {
              await tester.drag(
                find.byType(SingleChildScrollView).first,
                const Offset(0, -600),
                warnIfMissed: false,
              );
              await tester.pump(const Duration(milliseconds: 300));
            }
            expect(tester.takeException(), isNull, reason: '$size, below');
            await tester.pumpWidget(const SizedBox());
          }
        });
      }
    }

    testWidgets('with little in it, and with nothing', (tester) async {
      for (final shop in [
        _Shop(changes: [], suppliers: {}),
        _Shop(goods: _goods().take(1).toList(), changes: []),
        _Shop(goods: _goods().sublist(2, 3), changes: []),
        _Shop(goods: [], changes: []),
        _Shop(goods: []),
        _Shop(products: ProductProvider(), changes: []),
      ]) {
        await shop.pump(tester, size: const Size(320, 640), text: 1.4);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('and so does what is low, over it', (tester) async {
      for (final dark in [false, true]) {
        await _Shop().pump(
          tester,
          size: const Size(320, 640),
          text: 1.4,
          dark: dark,
        );
        await tester.tap(find.byTooltip('Low stock'));
        await tester.pumpAndSettle();
        expect(find.byType(LowStockList), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('and is drawn, when a folder for pictures is given', (
      tester,
    ) async {
      if (shotsFolder.isEmpty) return;
      for (final (name, size, dark) in const [
        ('m', Size(390, 2700), false),
        ('k', Size(390, 2700), true),
        ('d', Size(1280, 1500), false),
        ('dk', Size(1280, 1500), true),
      ]) {
        await _ordinary().pump(tester, size: size, dark: dark);
        await shoot(tester, 'dashboard_$name');
        await tester.pumpWidget(const SizedBox());
      }
      await _ordinary().pump(tester, size: const Size(390, 844));
      await tester.tap(find.byTooltip('Low stock'));
      await tester.pumpAndSettle();
      await shoot(tester, 'dashboard_low');
    });
  });

  group('the page', () {
    testWidgets('says how the stock is doing', (tester) async {
      await _Shop().pump(tester);
      expect(find.text('My shelves'), findsOneWidget);
      expect(find.text('12,35,067 pieces'), findsOneWidget);
      expect(find.text('8 products of 4 kinds'), findsOneWidget);
      expect(
        find.text(
          'Today 24 came in, 30 went out, 10 moved, 2 damaged'.replaceAllMapped(
            RegExp(r'(\d+) (came|went|moved|damaged)( in| out)?'),
            (m) => m[0]!.replaceAll(' ', '\u00A0'),
          ),
        ),
        findsOneWidget,
      );
      for (final label in ['Fine', 'Running low', 'Finished']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(
        find.bySemanticsLabel('Beverages, 196 pieces, 4 products'),
        findsOneWidget,
      );
    });

    testWidgets('opens the goods of a pile, and nothing chosen before', (
      tester,
    ) async {
      final shop = _Shop();
      shop.products.filterByStockStatus('out_of_stock');
      await shop.pump(tester);
      await _tap(tester, 'Snacks');
      expect(shop.opened.single.$1, AppRoutes.productList);
      expect(shop.products.selectedCategoryId, 'snk');
      expect(shop.products.selectedStockStatus, isNull);
      expect(shop.products.products.single.id, 'chips');
    });

    testWidgets('opens a pile that is one product', (tester) async {
      final shop = _Shop(goods: _goods().take(3).toList());
      await shop.pump(tester);
      await _tap(tester, 'Mango Drink 1L');
      final (route, product) = shop.opened.single;
      expect(route, AppRoutes.productDetail);
      expect((product! as ProductModel).id, 'mango');
    });

    testWidgets('shows what is low over itself, and opens it from there', (
      tester,
    ) async {
      final shop = _Shop();
      await shop.pump(tester);
      await tester.tap(find.text('Running low'));
      await tester.pumpAndSettle();
      expect(find.text('2 finished, 1 running low'), findsOneWidget);
      expect(find.text('Mango Drink 1L'), findsOneWidget);
      expect(find.textContaining('30 pcs kept aside'), findsOneWidget);
      await tester.tap(find.text('Mango Drink 1L'));
      await tester.pumpAndSettle();
      expect(shop.opened.single.$1, AppRoutes.productDetail);
      expect(find.text('2 finished, 1 running low'), findsNothing);
    });

    testWidgets('has the same behind the button on top', (tester) async {
      await _Shop().pump(tester);
      await tester.tap(find.byTooltip('Low stock'));
      await tester.pumpAndSettle();
      expect(find.text('2 finished, 1 running low'), findsOneWidget);
    });

    testWidgets('opens what is finished as a list', (tester) async {
      final shop = _Shop();
      await shop.pump(tester);
      await tester.tap(find.text('Finished'));
      await tester.pumpAndSettle();
      expect(shop.opened.single.$1, AppRoutes.productList);
      expect(shop.products.selectedStockStatus, 'out_of_stock');
    });

    testWidgets('moves with the days', (tester) async {
      await _Shop().pump(tester);
      expect(find.text('What went out in the last 7 days'), findsOneWidget);
      expect(find.text('80'), findsNothing);
      await tester.tap(find.text('30 days'));
      await tester.pumpAndSettle();
      expect(find.text('What went out in the last 30 days'), findsOneWidget);
      // The 30 of today and the 50 of twenty days ago.
      expect(find.text('80'), findsOneWidget);
      await tester.tap(find.text('90 days'));
      await tester.pumpAndSettle();
      expect(find.textContaining('to see one week'), findsOneWidget);
    });

    testWidgets('keeps to one supplier until told otherwise', (tester) async {
      final shop = _Shop();
      await shop.pump(tester);
      final supplier = find.text('Konkan Foods Wholesale');
      await tester.ensureVisible(supplier);
      await tester.pumpAndSettle();
      await tester.tap(supplier);
      await tester.pumpAndSettle();
      expect(shop.stock.filterVendorId, 'v1');
      expect(shop.products.selectedVendorId, 'v1');
      expect(
        find.text('What came in from this supplier in the last 7 days'),
        findsOneWidget,
      );
      // What stands on the shelves is still everything.
      expect(find.text('12,35,067 pieces'), findsOneWidget);
      await tester.tap(supplier);
      await tester.pumpAndSettle();
      expect(shop.stock.filterVendorId, isEmpty);
      expect(shop.products.selectedVendorId, isNull);
    });

    testWidgets('forgets the supplier when it is closed', (tester) async {
      final shop = _Shop();
      await shop.pump(tester);
      final supplier = find.text('Konkan Foods Wholesale');
      await tester.ensureVisible(supplier);
      await tester.pumpAndSettle();
      await tester.tap(supplier);
      await tester.pumpAndSettle();
      expect(shop.stock.filterVendorId, 'v1');

      // The reports read the same changes, and would show one supplier only.
      final page = tester.element(find.byType(DashboardScreen));
      Navigator.pushReplacementNamed(page, '/reports');
      await tester.pumpAndSettle();
      expect(find.byType(DashboardScreen), findsNothing);
      expect(shop.stock.filterVendorId, isEmpty);
      expect(shop.products.selectedVendorId, isNull);
    });

    testWidgets('tells a day in words when its bar is touched', (tester) async {
      await _Shop().pump(tester);
      final today = AppDates.of('EEEE, d MMM').format(_now);
      final panel = tester.getRect(find.byType(MovedPanel));
      final bar = Offset(panel.right - 36, panel.bottom - 90);
      expect(find.text(today), findsNothing);
      await tester.tapAt(bar);
      await tester.pumpAndSettle();
      expect(find.text(today), findsOneWidget);
      // The bars have not moved under the finger.
      expect(tester.getRect(find.byType(MovedPanel)), panel);
      await tester.tapAt(bar);
      await tester.pumpAndSettle();
      expect(find.text(today), findsNothing);
    });

    testWidgets('only shows, to somebody who may not see products', (
      tester,
    ) async {
      final shop = _Shop(
        user: staffWithout({
          AppPermissions.viewProducts,
          AppPermissions.viewReports,
        }),
      );
      await shop.pump(tester);
      await _tap(tester, 'Snacks');
      await _tap(tester, 'Finished');
      await _tap(tester, 'Godown');
      expect(find.text('View All'), findsNothing);
      expect(shop.opened, isEmpty);
    });

    testWidgets('of a shop with nothing in it says how to begin', (
      tester,
    ) async {
      final shop = _Shop(goods: [], changes: []);
      await shop.pump(tester);
      expect(find.text('Your shelves are empty'), findsOneWidget);
      expect(find.text('7 days'), findsNothing);
      await tester.tap(find.text('Add a product'));
      await tester.pumpAndSettle();
      expect(shop.opened.single.$1, AppRoutes.addProduct);
    });

    testWidgets('does not say zero before the goods are here', (tester) async {
      await _Shop(products: ProductProvider(), changes: []).pump(tester);
      expect(find.text('On your shelves'), findsOneWidget);
      expect(find.text('Still counting'), findsOneWidget);
      expect(find.textContaining('pieces'), findsNothing);
      expect(find.text('Your shelves are empty'), findsNothing);
    });
  });
}
