import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/screens/transfers/bring_screen.dart';
import 'package:stock_management/screens/transfers/send_parcel_screen.dart';
import 'package:stock_management/services/bring_list.dart';
import 'package:stock_management/services/bring_list_pdf.dart';
import 'package:stock_management/utils/bring_words.dart';
import 'package:stock_management/utils/parcel_way.dart';
import 'package:stock_management/utils/place_names.dart';
import 'package:stock_management/utils/shop_clock.dart';
import 'package:stock_management/utils/supplier_message.dart';

import '../../helpers/firebase_test_setup.dart';
import '../products/product_test_app.dart' show TestProducts, TestStock;

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class _Settings extends SettingsProvider {
  _Settings(this.places);
  List<String> places;

  /// Somebody gives a place another name, or closes it, on another phone.
  void hear(List<String> now, Map<String, dynamic> settings) {
    places = now;
    PlaceNames.now = PlaceNames.from({'locations': now, ...settings});
    notifyListeners();
  }

  @override
  String get companyId => 'c1';
  @override
  bool get isInitialized => true;
  @override
  List<String> get locations => places;
  @override
  String get startPlace => 'Shop';
}

class _Parcels extends TransferOrderProvider {
  _Parcels(this.list);
  final List<TransferOrderModel> list;
  @override
  List<TransferOrderModel> get orders => list;
  @override
  void initialize({required String companyId}) {}
}

final _now = DateTime(2026, 12, 25, 9);

ProductModel _product(
  String name,
  Map<String, int> at, {
  String? id,
  int box = 1,
  Map<String, String> racks = const {},
}) => ProductModel(
  id: id ?? name,
  name: name,
  categoryId: '',
  quantity: at.values.fold(0, (a, n) => a + n),
  locationQuantities: at,
  unitsPerPack: box,
  racks: racks,
  createdAt: DateTime(2026, 6),
  updatedAt: _now,
);

void main() {
  setUpAll(setupFirebaseForTests);

  final goods = [
    _product(
      'Parle-G 70 g',
      {'Shop': 2, 'Godown': 240},
      box: 12,
      racks: {'Godown': 'B2'},
    ),
    _product('Tata Salt', {'Godown': 60}, racks: {'Godown': 'A1'}),
    _product('Soap', {'Shop': 90, 'Godown': 90}),
    _product('Chalk', {'Shop 2': 30}),
  ];
  final history = [
    for (var ago = 1; ago <= 30; ago++)
      for (final (name, many) in [
        ('Parle-G 70 g', 4),
        ('Tata Salt', 1),
        ('Soap', 1),
        ('Chalk', 1),
        for (var i = 0; i < 12; i++) ('x$i', 30),
      ])
        StockTransactionModel(
          id: '$name$ago',
          productId: name,
          type: TransactionType.stockOut,
          quantity: many,
          location: 'Shop',
          userId: 'u',
          date: _now.subtract(Duration(days: ago)),
        ),
  ];
  final opened = <(String?, Object?)>[];

  Future<void> show(
    WidgetTester tester, {
    Widget page = const BringScreen(),
    List<String> places = const ['Shop', 'Godown', 'Shop 2'],
    List<ProductModel>? products,
    Set<String>? without,
    Size size = const Size(390, 844),
    double letters = 1,
    bool dark = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    ShopClock.pretend(() => _now);
    addTearDown(() => ShopClock.pretend(null));
    opened.clear();
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = letters;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final user = without == null
        ? testOwner()
        : testOwner().copyWith(
            role: 'staff',
            roleId: 'staff',
            permissions: {
              for (final key in AppPermissions.allTrue().keys)
                key: !without.contains(key),
            },
          );
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(places),
          ),
          ChangeNotifierProvider<ProductProvider>(
            create: (_) => TestProducts(products ?? goods),
          ),
          ChangeNotifierProvider<StockProvider>(
            create: (_) => TestStock(history),
          ),
          ChangeNotifierProvider<TransferOrderProvider>(
            create: (_) => _Parcels(const []),
          ),
          ChangeNotifierProvider(create: (_) => HomeCustomizationProvider()),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          onGenerateRoute: (route) {
            opened.add((route.name, route.arguments));
            return MaterialPageRoute<void>(
              settings: route,
              builder: (_) => const Scaffold(body: Text('another page')),
            );
          },
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  group('the page', () {
    testWidgets('each with what is left, what lies there, and how many', (
      tester,
    ) async {
      await show(tester);
      expect(
        find.text(
          '2 products are nearly finished in Shop, and Godown has them. The '
          'numbers are for about 10 days.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('2 pcs left, sells about 4 a day\n20 box in Godown, rack B2'),
        findsOneWidget,
      );
      expect(
        find.text('Finished, sells about 1 a day\n60 pcs in Godown, rack A1'),
        findsOneWidget,
      );
      // 38 are missing for ten days: four boxes of 12.
      expect(find.text('4 box'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.text('Soap'), findsNothing);
      expect(find.text('Pack these 2'), findsOneWidget);
    });

    testWidgets('one tap packs them, in the order they stand in', (
      tester,
    ) async {
      await show(tester);
      await tap(tester, find.byKey(const Key('bring-pack')));
      expect(opened.single.$1, AppRoutes.createTransferOrder);
      final start = opened.single.$2! as ParcelStart;
      expect((start.from, start.to), ('Godown', 'Shop'));
      expect(
        [for (final l in start.lines) (l.productId, l.quantity)],
        [('Tata Salt', 10), ('Parle-G 70 g', 48)],
      );
    });

    testWidgets('one is left out, of another more is brought', (tester) async {
      await show(tester);
      await tap(tester, find.byKey(const Key('bring-tick-Tata Salt')));
      expect(find.text('Pack it'), findsOneWidget);
      await tap(tester, find.byIcon(Icons.add_rounded).first);
      await tap(tester, find.byKey(const Key('bring-pack')));
      final start = opened.single.$2! as ParcelStart;
      expect(
        [for (final l in start.lines) (l.productId, l.quantity)],
        [('Parle-G 70 g', 60)],
      );
    });

    testWidgets('nothing ticked, nothing to pack', (tester) async {
      await show(tester);
      await tap(tester, find.byKey(const Key('bring-tick-Tata Salt')));
      await tap(tester, find.byKey(const Key('bring-tick-Parle-G 70 g')));
      await tap(tester, find.byKey(const Key('bring-pack')));
      expect(find.text('Tick something first'), findsOneWidget);
      expect(opened, isEmpty);
      // The number it had comes back with the tick.
      await tap(tester, find.byKey(const Key('bring-tick-Parle-G 70 g')));
      expect(find.text('4 box'), findsOneWidget);
    });

    testWidgets('from another place there is another list', (tester) async {
      await show(tester);
      await tap(tester, find.byKey(const Key('bring-from-Shop 2')));
      expect(
        find.textContaining('Chalk is finished in Shop, and Shop 2 has 30'),
        findsOneWidget,
      );
    });

    testWidgets('who may not move goods can send the list', (tester) async {
      await show(
        tester,
        without: {AppPermissions.transfer, AppPermissions.createTransferOrders},
      );
      expect(find.text('Send the list'), findsOneWidget);
      expect(find.byKey(const Key('bring-send')), findsNothing);
    });

    testWidgets('nothing to bring, and a shop with one place', (tester) async {
      await show(tester, products: [goods[2]]);
      expect(find.text('Nothing to bring now'), findsOneWidget);
      await show(tester, places: ['Shop']);
      expect(find.text('Your shop has one place'), findsOneWidget);
    });

    testWidgets('fits', (tester) async {
      const long = 'Godown near the old railway station';
      final many = [
        for (var i = 0; i < 12; i++)
          _product(
            'Extra long name of a thing in a gift box, number $i, 1 kg',
            {long: 24000},
            id: 'x$i',
            box: 24,
            racks: {long: 'Behind the big almirah'},
          ),
      ];
      for (final (size, letters, dark) in const [
        (Size(360, 640), 1.0, false),
        (Size(360, 640), 1.3, true),
        (Size(360, 640), 2.0, false),
        (Size(1028, 700), 1.0, true),
        (Size(1216, 800), 1.0, false),
        (Size(1696, 1000), 1.3, false),
      ]) {
        final reason = '$size $letters';
        for (final page in [
          const BringScreen(),
          const BringScreen(
            start: BringStart(to: 'Shop', from: 'Shop 2'),
          ),
        ]) {
          await show(
            tester,
            page: page,
            size: size,
            letters: letters,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: reason);
        }
        await show(
          tester,
          places: const ['Shop', long],
          products: many,
          size: size,
          letters: letters,
          dark: dark,
        );
        expect(tester.takeException(), isNull, reason: 'long $reason');
        if (letters == 1) {
          expect(find.textContaining('Extra long name'), findsWidgets);
        }
      }
    });
  });

  group('while the page is open, on another phone', () {
    setUp(() => PlaceNames.now = PlaceNames(const {}, const []));
    tearDown(() => PlaceNames.now = PlaceNames(const {}, const []));
    _Settings settings(WidgetTester tester) =>
        tester.element(find.byType(Scaffold).first).read<SettingsProvider>()
            as _Settings;
    const renamed = {
      'oldPlaceNames': {'Godown': 'Back room', 'Shop': 'Front'},
    };
    const closed = {
      'oldPlaceNames': {'Godown': 'Shop'},
      'closedPlaces': {
        'Godown': {'id': 'x', 'to': 'Shop'},
      },
    };

    testWidgets('both get another name: the list stays, numbers too', (
      tester,
    ) async {
      await show(
        tester,
        page: const BringScreen(
          start: BringStart(to: 'Shop', from: 'Godown'),
        ),
      );
      await tap(tester, find.byIcon(Icons.add_rounded).last);
      expect(find.text('5 box'), findsOneWidget);
      settings(tester).hear(['Front', 'Back room', 'Shop 2'], renamed);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('are nearly finished in Front, and Back room has'),
        findsOneWidget,
      );
      expect(find.text('5 box'), findsOneWidget);
      await tap(tester, find.byKey(const Key('bring-pack')));
      final start = opened.single.$2! as ParcelStart;
      expect((start.from, start.to), ('Back room', 'Front'));
    });

    testWidgets('the godown is closed: its goods are here', (tester) async {
      await show(tester, products: goods.take(3).toList());
      expect(find.text('Pack these 2'), findsOneWidget);
      settings(tester).hear(['Shop', 'Shop 2'], closed);
      await tester.pumpAndSettle();
      expect(find.text('Nothing to bring now'), findsOneWidget);
    });

    testWidgets('a parcel that is being packed goes on, or asks where to', (
      tester,
    ) async {
      final page = SendParcelScreen(
        start: ParcelStart(
          from: 'Godown',
          to: 'Shop',
          lines: asPacked([(product: goods[0], quantity: 48)], 'Godown'),
        ),
      );
      await show(tester, page: page);
      settings(tester).hear(['Front', 'Back room', 'Shop 2'], renamed);
      await tester.pumpAndSettle();
      expect(find.text('Send it to Front'), findsOneWidget);
      expect(find.text('20 box in Back room'), findsOneWidget);

      PlaceNames.now = PlaceNames(const {}, const []);
      await show(tester, page: page);
      settings(tester).hear(['Shop', 'Shop 2'], closed);
      await tester.pumpAndSettle();
      expect(find.text('4 box'), findsOneWidget);
      await tap(tester, find.byKey(const Key('send-parcel')));
      expect(find.text('Choose where it goes.'), findsOneWidget);
    });
  });

  testWidgets('the page for a parcel offers them, all with one tap', (
    tester,
  ) async {
    await show(tester, page: const SendParcelScreen());
    // It goes from the shop to the godown first, as nobody has sent any yet.
    final offer = find.byKey(const Key('put-in-bring'));
    if (offer.evaluate().isEmpty) {
      await tap(tester, find.byIcon(Icons.swap_horiz_rounded));
    }
    await tap(tester, find.text('Put them in'));
    expect(find.text('Parle-G 70 g'), findsOneWidget);
    expect(find.text('4 box'), findsOneWidget);
    expect(offer, findsNothing);
  });

  group('the list that is sent', () {
    final some = [
      (product: goods[0], quantity: 48),
      (product: goods[1], quantity: 10),
    ];
    String text(ListLanguage language) => bringText(
      from: 'Godown',
      to: 'Shop',
      goods: some,
      language: language,
      day: _now,
    );

    test('in three languages, rack by rack, with a number for each', () {
      expect(
        text(ListLanguage.english),
        'Bring from Godown to Shop, 25 Dec:\n'
        '1. Tata Salt - 10 pcs, rack A1\n'
        '2. Parle-G 70 g - 4 box (48 pcs), rack B2\n'
        '\n'
        'If something is not there, write back its number.',
      );
      expect(
        text(ListLanguage.hindi),
        'Godown से Shop लाना है, 25 दिसंबर:\n'
        '1. Tata Salt - 10 पीस, रैक A1\n'
        '2. Parle-G 70 g - 4 बॉक्स (48 पीस), रैक B2\n'
        '\n'
        'जो नहीं है, उसका नंबर लिख देना।',
      );
      expect(
        text(ListLanguage.hinglish).split('\n').first,
        'Godown se Shop lana hai, 25 Dec:',
      );
    });

    test('on paper, wide and narrow', () async {
      for (final width in [58.0, 80.0]) {
        final bytes = await BringListPdf.build(
          from: 'Godown',
          to: 'Shop',
          goods: some,
          day: _now,
          widthMm: width,
        );
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        expect(bytes.length, greaterThan(1500));
      }
    });
  });
}
