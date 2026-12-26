import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/batch_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/serial_model.dart';
import 'package:stock_management/models/service_job_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/stock_take_provider.dart';
import 'package:stock_management/screens/batches/add_batch_screen.dart';
import 'package:stock_management/screens/batches/batch_card.dart';
import 'package:stock_management/screens/batches/batch_list_screen.dart';
import 'package:stock_management/screens/batches/expiry_alerts_screen.dart';
import 'package:stock_management/screens/favorites/favorites_screen.dart';
import 'package:stock_management/screens/inventory/create_stock_take_screen.dart';
import 'package:stock_management/screens/inventory/stock_take_count_screen.dart';
import 'package:stock_management/screens/inventory/stock_take_list_screen.dart';
import 'package:stock_management/screens/inventory/widgets/count_line.dart';
import 'package:stock_management/screens/labels/label_print_screen.dart';
import 'package:stock_management/screens/serials/serial_register_screen.dart';
import 'package:stock_management/screens/shelves/shelves_screen.dart';
import 'package:stock_management/screens/warehouse/warehouse_zones_screen.dart';
import 'package:stock_management/utils/date_formats.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/record_card.dart';
import 'package:stock_management/widgets/shimmer_loading.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'care_shop.dart';

final _now = DateTime.now();

StockTransactionModel _sold(String id, int pieces) => StockTransactionModel(
  id: id,
  productId: id,
  type: TransactionType.stockOut,
  quantity: pieces,
  userId: 'u1',
  date: dayFromNow(-10),
);

/// A shop with ordinary things, very long ones, and some with nothing filled in.
CareShop _fullShop() => CareShop()
  ..products = [
    product('nuts', 'Salted Peanuts 200g', at: {'Main Store': 9, longPlace: 1}),
    product('soap', 'Neem Soap 100g', left: 123456, limit: 200000, inPack: 12),
    product('gift', longName, left: 0, kind: 'A kind with quite a long name'),
  ]
  ..batches = [
    batch('SP-2406', dayFromNow(-3)),
    batch('SP-2410-A-VERY-LONG-NUMBER-0001', dayFromNow(5), of: longName),
    batch('', dayFromNow(400), of: '', productId: '', location: ''),
  ]
  ..categories = [
    CategoryModel(id: 'a', name: 'Snacks', createdAt: _now),
    CategoryModel(
      id: 'b',
      name: longName,
      description: longPlace,
      createdAt: _now,
    ),
  ]
  ..serials = [
    serial('MG5-26-0118', warranty: dayFromNow(300)),
    serial('MG5-26-0119-A-VERY-LONG-NUMBER-0001', of: longName, at: longPlace),
    serial('', of: '', at: ''),
  ]
  ..vendors = [
    VendorModel(
      id: 'v',
      name: longName,
      contactName: longPlace,
      createdAt: _now,
      updatedAt: _now,
    ),
  ]
  ..sold = [_sold('nuts', 30), _sold('soap', 90000), _sold('gift', 60)]
  ..hearts = {'nuts', 'gift', 'soap'};

final _items = [
  StockTakeItem(
    productId: 'nuts',
    productName: 'Salted Peanuts 200g',
    expectedQty: 24,
    countedQty: 24,
    counted: true,
  ),
  StockTakeItem(
    productId: 'gift',
    productName: longName,
    expectedQty: 123456,
    countedQty: 3,
    variance: -123453,
    counted: true,
  ),
  StockTakeItem(
    productId: 'soap',
    productName: 'Neem Soap 100g',
    expectedQty: 60,
  ),
  StockTakeItem(productId: 'gone', expectedQty: 5),
];

/// Each page, the words that must be on it, and what the database sends.
final _pages = <(Widget, String, void Function(CareShop)?)>[
  (const BatchListScreen(), 'Still good', null),
  (const ExpiryAlertsScreen(), '30 days', null),
  (const AddBatchScreen(), 'Which product?', null),
  (
    const StockTakeListScreen(),
    'Still counting',
    (shop) => shop.store.sendTakes([
      take('Front shelf', items: _items, at: 'Main Store'),
      take(
        longName,
        items: _items,
        at: longPlace,
        status: StockTakeStatus.completed,
      ),
      take('', items: const []),
    ]),
  ),
  (const CreateStockTakeScreen(), '3 things to count', null),
  (
    StockTakeCountScreen(stockTake: take(longName, items: _items)),
    'Save what I counted',
    null,
  ),
  (
    StockTakeCountScreen(
      stockTake: take(
        longName,
        items: _items,
        at: longPlace,
        status: StockTakeStatus.completed,
      ),
    ),
    '1 number was wrong, and was put right',
    null,
  ),
  (
    const WarehouseZonesScreen(),
    '2 racks',
    (shop) => shop.store.sendZones([
      zone('Front Shelf', about: 'What people see first.'),
      zone(longName, bin: 'W-A-01-0001', about: longPlace, holds: 2345678),
      zone('', at: '', bin: '', fits: 0, holds: 0, used: false),
    ]),
  ),
  (const ShelvesScreen(), 'Snacks', null),
  (const FavoritesScreen(), 'Salted Peanuts 200g', null),
  (const LabelPrintScreen(), 'Add product', null),
  (
    LabelPrintScreen(initialProducts: [_fullShop().products.last]),
    'Print 1 label',
    null,
  ),
  (const SerialRegisterScreen(), 'MG5-26-0118', null),
];

/// Whether any of the words of [text] were left out for want of room.
bool _cut(WidgetTester tester, Finder text) => tester
    .renderObjectList<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    )
    .any((words) => words.didExceedMaxLines);

/// Seen by a person: on the screen, and with nothing in front of it.
Finder _seen(String words) => find.text(words).hitTestable();

Finder _card(String words) =>
    find.ancestor(of: find.text(words), matching: find.byType(RecordCard));

/// The words on a card, one after the other.
List<String> _on(WidgetTester tester, Finder card) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(of: card, matching: find.byType(Text)),
  ))
    ?text.data,
];

/// Buttons show all their words and are big enough for a thumb, and what is
/// only a picture says what it does.
void _checkButtons(WidgetTester tester, String reason) {
  for (final button in find.bySubtype<ButtonStyleButton>().evaluate()) {
    expect(button.size!.height, greaterThanOrEqualTo(44), reason: reason);
    expect(
      _cut(tester, find.byWidget(button.widget)),
      isFalse,
      reason: '$reason: the words of a button',
    );
  }
  for (final button in tester.widgetList<IconButton>(find.byType(IconButton))) {
    expect(button.tooltip, isNotNull, reason: '$reason: ${button.icon}');
  }
  for (final button in tester.widgetList<FloatingActionButton>(
    find.byType(FloatingActionButton),
  )) {
    expect(button.tooltip ?? button.isExtended, isNot(false), reason: reason);
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  group('every page fits', () {
    for (final (width, looks) in const [
      (320.0, [(1.0, false), (1.4, true)]),
      (390.0, [(1.0, true), (1.4, false)]),
    ]) {
      testWidgets('on a phone $width wide', (tester) async {
        for (final (page, words, send) in _pages) {
          for (final (scale, dark) in looks) {
            final reason = '${page.runtimeType}, "$words", letters x$scale';
            final shop = _fullShop();
            await shop.pump(
              tester,
              page,
              size: Size(width, 720),
              text: scale,
              dark: dark,
            );
            send?.call(shop);
            await _settle(tester);
            expect(find.text(words), findsWidgets, reason: reason);
            // Down to the end: what is below is only drawn there.
            final list = find
                .byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                )
                .first;
            for (var i = 0; i < 4; i++) {
              await tester.drag(
                list,
                const Offset(0, -600),
                warnIfMissed: false,
              );
              await tester.pump(const Duration(milliseconds: 100));
            }
            _checkButtons(tester, reason);
            expect(tester.takeException(), isNull, reason: reason);
          }
        }
      });
    }
  });

  // Most pages stand in a column that ends at 1600. The room at their sides was
  // worked out from the window, so on a big screen it took the list away.
  for (final width in const [1920.0, 2560.0]) {
    testWidgets('every page keeps its width on a screen $width wide', (
      tester,
    ) async {
      for (final (page, words, send) in _pages) {
        final reason = '${page.runtimeType}, "$words"';
        final shop = _fullShop();
        await shop.pump(tester, page, size: Size(width, 1400));
        send?.call(shop);
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: reason);
        expect(_seen(words), findsWidgets, reason: reason);
        for (final card in find.byType(RecordCard).evaluate()) {
          expect(card.size!.width, greaterThan(700), reason: reason);
        }
      }
    });
  }

  // "Roasted Masala Pean..." is not enough to tell two packs apart, and how
  // many there are, where, and until when must not be cut off either.
  testWidgets('cards leave nothing out, on any phone', (tester) async {
    const name = 'Roasted Masala Peanuts 200g';
    const place = 'Warehouse';
    final ends = dayFromNow(1500);
    final day = AppDates.day.format(ends);
    final line = StockTakeItem(
      productId: 'gone',
      productName: name,
      expectedQty: 54,
      countedQty: 20,
      variance: -34,
      counted: true,
    );
    for (final (page, words) in <(Widget, List<String>)>[
      (const BatchListScreen(), ['Batch RP-1201, 54 pieces, $place', day]),
      (const SerialRegisterScreen(), ['Warranty until $day']),
      (const StockTakeListScreen(), ['did not match']),
      (
        StockTakeCountScreen(
          stockTake: take('Front shelf', items: [line, line]),
        ),
        ['34 missing, should be 54', '20'],
      ),
      (
        StockTakeCountScreen(
          stockTake: take(
            'Front shelf',
            items: [line, line],
            status: StockTakeStatus.completed,
          ),
        ),
        ['Should be 54, counted 20', '34 missing'],
      ),
    ]) {
      for (final (width, scale) in const [
        (320.0, 1.0),
        (320.0, 1.4),
        (360.0, 1.0),
        (360.0, 1.15),
        (390.0, 1.0),
        (390.0, 1.4),
      ]) {
        final shop = CareShop()
          ..batches = [
            batch(
              'RP-1201',
              ends,
              of: name,
              productId: 'gone',
              quantity: 54,
              location: place,
            ),
          ]
          ..serials = [
            serial('MG5-26-0118', of: name, at: place, warranty: ends),
          ];
        await shop.pump(tester, page, size: Size(width, 800), text: scale);
        shop.store.sendTakes([
          take(
            'Front shelf, this week',
            at: place,
            items: [line, line],
            status: StockTakeStatus.completed,
          ),
        ]);
        await _settle(tester);
        final reason = '${page.runtimeType}, $width wide, letters x$scale';
        final cards = find.byWidgetPredicate(
          (w) => w is RecordCard || w is CountLine,
        );
        expect(_cut(tester, cards), isFalse, reason: reason);
        final said = _on(tester, cards).join(' ');
        for (final word in words) {
          expect(said, contains(word), reason: reason);
        }
      }
    }
  });

  group('Zones', () {
    testWidgets('load by themselves, and again after an error', (tester) async {
      final shop = CareShop();
      await shop.pump(tester, const WarehouseZonesScreen());
      expect(shop.store.zonesAsked, 1, reason: 'the page asks for its list');
      expect(find.byType(ShimmerLoading), findsOneWidget);
      expect(find.text('No racks yet'), findsNothing);

      shop.store.breakZones();
      await _settle(tester);
      expect(find.text('The racks did not load'), findsOneWidget);
      expect(find.text('Could not load the racks.'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(shop.store.zonesAsked, 2);
      shop.store.sendZones([zone('Front Shelf'), zone('Rack', holds: 80)]);
      await _settle(tester);
      expect(find.text('Front Shelf'), findsOneWidget);
      expect(find.text('60% full, room for 80 more'), findsOneWidget);
      expect(
        find.text('120 of 200 pieces. 2 racks in 1 place.'),
        findsOneWidget,
      );
    });

    testWidgets('a zone that is refused is not a list that did not load', (
      tester,
    ) async {
      final shop = CareShop();
      await shop.pump(tester, const WarehouseZonesScreen());
      shop.store.sendZones([]);
      await _settle(tester);
      final save = find.widgetWithText(ShimmerButton, 'New rack').last;
      Future<void> rackA() async {
        await tester.tap(find.text('New rack'));
        await tester.pumpAndSettle();
        await tester.tap(save);
        await _settle(tester);
        expect(_seen('Choose a place'), findsOneWidget);
        expect(_seen('Write the name of the rack'), findsOneWidget);
        await tester.tap(find.text('Choose'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Main Store').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Name of the rack'),
          'Rack A',
        );
        await tester.tap(save);
        await _settle(tester);
      }

      shop.store.refuses = StateError('no');
      await rackA();
      expect(_seen('Could not add the rack.'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('The racks did not load'), findsNothing);
      expect(find.text('No racks yet'), findsOneWidget);

      shop.store.refuses = null;
      await rackA();
      expect(shop.store.savedZones.single.zoneName, 'Rack A');
      expect(shop.store.savedZones.single.locationName, 'Main Store');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Choose a place'), findsNothing, reason: 'closed');
    });

    testWidgets('deleting asks first, and tells when it did not work', (
      tester,
    ) async {
      final shop = CareShop();
      await shop.pump(tester, const WarehouseZonesScreen());
      shop.store.sendZones([zone('Front Shelf')]);
      await _settle(tester);

      Future<void> delete() async {
        await tester.tap(find.byTooltip('Show menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(find.text('Delete "Front Shelf"?'), findsOneWidget);
        expect(shop.store.gone, isEmpty);
        await tester.tap(find.text('Delete'));
        await _settle(tester);
      }

      shop.store.refuses = StateError('no');
      await delete();
      expect(_seen('Could not delete the rack.'), findsOneWidget);
      expect(find.text('Front Shelf'), findsOneWidget);
      shop.store.refuses = null;
      await delete();
      expect(shop.store.gone, ['Front Shelf']);
    });
  });

  group('Batches', () {
    testWidgets('count days on the calendar, and call them by the same words', (
      tester,
    ) async {
      // From a date picker comes the start of a day, from a file any time.
      final shop = CareShop()
        ..batches = [
          for (final (days, hour) in const [
            (-3, 0),
            (-1, 23),
            (0, 0),
            (1, 0),
            (5, 0),
            (6, 23),
            (30, 0),
            (31, 0),
            (240, 23),
          ])
            batch(
              '$days',
              dayFromNow(days).copyWith(hour: hour, minute: hour),
              quantity: 1,
            ),
          batch('marked', dayFromNow(-9), status: BatchStatus.expired),
          batch('back', dayFromNow(-2), status: BatchStatus.recalled),
        ];
      // High enough to have them all on the screen.
      await shop.pump(
        tester,
        const BatchListScreen(),
        size: const Size(390, 2400),
      );

      String said(String number) => _on(
        tester,
        _card('Batch $number, 1 pcs, Main Store'),
      ).skip(3).join(', ');
      expect(said('-3'), contains('3 days ago'));
      expect(said('-1'), contains('yesterday'));
      expect(said('0'), contains('today'));
      expect(said('1'), contains('tomorrow'));
      expect(said('5'), contains('in 5 days'));
      expect(said('6'), contains('in 6 days'));
      expect(said('30'), contains('in 30 days'));
      expect(said('240'), contains('in 8 months'));

      Future<List<String>> under(String filter) async {
        final chip = find.widgetWithText(FilterChip, filter);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await _settle(tester);
        return [
          for (final b in tester.widgetList<BatchCard>(find.byType(BatchCard)))
            b.batch.batchNumber,
        ];
      }

      expect(await under('Expired'), ['0', '-1', '-3', 'marked']);
      expect(find.text('Expired').evaluate().length, 1 + 4);
      expect(await under('Expires soon'), ['1', '5', '6', '30']);
      expect(find.text('Expires soon').evaluate().length, 1 + 4);
      expect(await under('Still good'), ['1', '5', '6', '30', '31', '240']);
      expect(await under('Recalled'), ['back']);
    });

    testWidgets('that did not load are not "all good"', (tester) async {
      for (final page in const [BatchListScreen(), ExpiryAlertsScreen()]) {
        final shop = CareShop()
          ..batches = [batch('SP-2406', dayFromNow(5))]
          ..problem = 'You are not allowed to do this.';
        await shop.pump(tester, page);
        expect(find.text('The batches did not load'), findsOneWidget);
        expect(find.text('You are not allowed to do this.'), findsOneWidget);
        await tester.tap(find.text('Try again'));
        await _settle(tester);
        expect(shop.batchList.loads, 1);
        expect(find.byType(BatchCard), findsOneWidget);
      }
    });

    testWidgets('are added from the pack, and say what is missing', (
      tester,
    ) async {
      final shop = CareShop();
      await shop.pump(
        tester,
        const AddBatchScreen(),
        size: const Size(390, 1200),
      );
      Finder field(String label) => find.widgetWithText(TextFormField, label);
      final save = find.text('Save');

      await tester.tap(save);
      await _settle(tester);
      expect(find.text('Required'), findsNWidgets(2));

      await tester.enterText(field('Batch number'), 'SP-2406');
      await tester.enterText(field('Quantity'), '15');
      await tester.tap(save);
      await _settle(tester);
      expect(_seen('Choose the product first.'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'peanut');
      await _settle(tester);
      await tester.tap(find.text('Salted Peanuts 200g'));
      await _settle(tester);
      expect(find.text('24 pcs in stock'), findsOneWidget);
      await tester.tap(find.text('Expiry date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      shop.batchList.refuses = 'Could not add batch.';
      await tester.tap(save);
      await _settle(tester);
      expect(shop.batchList.errorMessage, isNull, reason: 'told here already');
      shop.batchList.refuses = null;
      await tester.tap(save);
      await _settle(tester);
      final saved = shop.batchList.saved.single;
      expect(saved.productId, 'nuts');
      expect(saved.quantity, 15);
      expect(saved.daysLeft, 90);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('Counts', () {
    StockTakeModel three({String at = 'Main Store'}) => take(
      'Front shelf',
      at: at,
      items: [
        for (final (id, name, there) in const [
          ('nuts', 'Salted Peanuts 200g', 24),
          ('mixer', 'Mixer Grinder 500W', 3),
          ('gift', 'Gift box', 5),
        ])
          StockTakeItem(productId: id, productName: name, expectedQty: there),
      ],
    );
    CareShop threeOf() => CareShop()
      ..products = [
        product('nuts', 'Salted Peanuts 200g'),
        product('mixer', 'Mixer Grinder 500W', left: 3),
        product('gift', 'Gift box', left: 5),
        product('soap', 'Neem Soap 100g', left: 8),
      ];

    testWidgets('of one place expect what is in that place', (tester) async {
      final shop = CareShop()
        ..products = [
          product(
            'nuts',
            'Salted Peanuts 200g',
            at: {'Main Store': 10, longPlace: 40},
          ),
          product('mixer', 'Mixer Grinder 500W', at: {longPlace: 3}),
        ];
      await shop.pump(tester, const CreateStockTakeScreen());
      // The first place is chosen already, and gives the count its name.
      expect(find.text('1 thing to count'), findsOneWidget);
      expect(find.textContaining('Main Store, '), findsOneWidget);
      await tester.tap(find.text('$longPlace 2'));
      await tester.pumpAndSettle();
      expect(find.text('2 things to count'), findsOneWidget);
      expect(find.textContaining('$longPlace, '), findsOneWidget);
      await tester.tap(find.text('Main Store 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start the count'));
      await _settle(tester);
      // Straight to the shelf.
      final (route, made as StockTakeModel) = shop.opened.single;
      expect(route, AppRoutes.stockTakeCount);
      final kept = await shop.kept(made.id);
      expect(kept.locationFilter, 'Main Store');
      expect(kept.items.single.expectedQty, 10);
      expect(kept.items.single.counted, isFalse);
    });

    testWidgets('of one kind, and of a shop where nothing has a number yet', (
      tester,
    ) async {
      final shop = CareShop()
        ..products = [
          product('nuts', 'Salted Peanuts 200g', at: {}),
          product('mixer', 'Mixer Grinder 500W', at: {}, kind: 'Kitchen'),
        ];
      await shop.pump(tester, const CreateStockTakeScreen());
      expect(find.text('2 things to count'), findsOneWidget);
      // A name of their own stays, whatever is chosen after it.
      await tester.tap(find.text('Kitchen 1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Kitchen corner');
      await tester.tap(find.text('Snacks 1'));
      await tester.pumpAndSettle();
      expect(find.text('Kitchen corner'), findsOneWidget);
      await tester.tap(find.text('Start the count'));
      await _settle(tester);
      final made = shop.opened.single.$2! as StockTakeModel;
      expect(made.categoryFilter, 'Snacks');
      expect(made.items.single.productId, 'nuts');
      expect(made.items.single.expectedQty, 0);
    });

    testWidgets('the tick is a button of its own for whoever hears the page', (
      tester,
    ) async {
      final heard = tester.ensureSemantics();
      final shop = threeOf();
      await shop.has(three());
      await shop.pump(tester, StockTakeCountScreen(stockTake: three()));
      await _settle(tester);
      final tick = find.semantics.byLabel(
        RegExp(r'^24 pcs is right, Salted Peanuts 200g$'),
      );
      expect(tick, findsOne);
      tester.semantics.tap(tick);
      await _settle(tester);
      expect(find.text('1 of 3 counted'), findsOneWidget);
      heard.dispose();
    });

    testWidgets('a tick, a number, and what was left out stays as it is', (
      tester,
    ) async {
      final shop = threeOf();
      await shop.has(three());
      await shop.pump(tester, StockTakeCountScreen(stockTake: three()));
      await _settle(tester);
      expect(find.text('24 pcs should be here'), findsOneWidget);
      expect(find.text('Nothing yet'), findsOneWidget);
      // One tap for what is right.
      await tester.tap(find.byIcon(Icons.check_rounded).at(1));
      await _settle(tester);
      expect(find.text('1 of 3 counted'), findsOneWidget);
      // The others by hand: the first one opens, and keeps the keyboard.
      await tester.tap(find.text('Salted Peanuts 200g'));
      await tester.pumpAndSettle();
      final number = find.byType(TextField).at(1);
      await tester.enterText(number, '2');
      await tester.pump();
      expect(
        tester.widget<TextField>(number).focusNode!.hasFocus,
        isTrue,
        reason: 'keeps the keyboard after the first digit',
      );
      await tester.enterText(number, '20');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(find.text('4 missing, should be 24 pcs'), findsOneWidget);
      // On to the next one nobody has counted, over the one that is done.
      expect(find.text('None left'), findsOneWidget);
      expect(find.text('2 of 3 counted'), findsOneWidget);
      expect(
        find.text('1 will be put right. 1 not counted stays as it is.'),
        findsOneWidget,
      );
      expect(find.text('2 of 3'), findsOneWidget);

      // The shop sells two peanuts meanwhile.
      await shop.col('products').doc('nuts').update({
        'quantity': 22,
        'locationQuantities': {'Main Store': 22},
      });
      await _settle(tester);
      expect(find.text('2 went out since'), findsOneWidget);

      await tester.tap(find.text('Save what I counted'));
      await tester.pumpAndSettle();
      expect(find.text('Not everything is counted'), findsNothing);
      expect(await shop.stock('nuts'), 18);
      expect(await shop.stock('mixer'), 3);
      expect(await shop.stock('gift'), 5);
      final kept = await shop.kept('Front shelf');
      expect(kept.isDone, isTrue);
      expect([for (final i in kept.items) i.counted], [true, true, false]);

      // What came of it, and the way back.
      expect(
        find.text('1 number was wrong, and was put right'),
        findsOneWidget,
      );
      expect(
        _on(tester, _card('Gift box')),
        contains('Not counted, left as it was'),
      );
      expect(find.text('Count the other 1'), findsOneWidget);
      expect(find.text('Missing goods cost you ₹160.00.'), findsOneWidget);
      await tester.tap(find.text('Take it back'));
      await tester.pumpAndSettle();
      expect(await shop.stock('nuts'), 22);
      expect(find.text('2 of 3 counted'), findsOneWidget);
      expect(find.text('4 missing, should be 24 pcs'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('leaving is no matter: it is all still there', (tester) async {
      final shop = threeOf();
      await shop.has(three());
      await shop.pump(tester, StockTakeCountScreen(stockTake: three()));
      await _settle(tester);
      await tester.tap(find.text('Gift box'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('None left'));
      await tester.pumpAndSettle();
      expect(find.text('5 missing, should be 5 pcs'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      final kept = await shop.kept('Front shelf');
      expect([for (final i in kept.items) i.counted], [false, false, true]);
      expect(kept.items.last.countedQty, 0);
      // An app from before finds it too.
      final stored = (await shop.col('stockTakes').doc('Front shelf').get())
          .data()!;
      expect((stored['items'] as List).last['counted'], isTrue);
      await shop.pump(tester, StockTakeCountScreen(stockTake: kept));
      await _settle(tester);
      expect(find.text('1 of 3 counted'), findsOneWidget);
      expect(find.text('5 missing, should be 5 pcs'), findsOneWidget);
    });

    testWidgets('find a product, also one that is not on the list', (
      tester,
    ) async {
      final shop = threeOf();
      await shop.has(three());
      await shop.pump(tester, StockTakeCountScreen(stockTake: three()));
      await _settle(tester);
      final search = find.byKey(const Key('count-search'));
      await tester.enterText(search, 'mix');
      await tester.pumpAndSettle();
      expect(find.text('Mixer Grinder 500W'), findsOneWidget);
      expect(find.text('Salted Peanuts 200g'), findsNothing);
      await tester.enterText(search, 'neem');
      await tester.pumpAndSettle();
      expect(find.text('Not on this list'), findsOneWidget);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('0 of 4 counted'), findsOneWidget);
      expect(find.text('8 pcs should be here'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(1), '9');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Do not match 1'));
      await tester.pumpAndSettle();
      expect(find.text('1 too many, should be 8 pcs'), findsOneWidget);
      expect(find.text('Gift box'), findsNothing);
      await tester.tap(find.text('Save what I counted'));
      await tester.pumpAndSettle();
      expect(await shop.stock('soap'), 9);
      expect(await shop.stock('gift'), 5);
    });

    testWidgets('say what could not be saved, and save the rest', (
      tester,
    ) async {
      final shop = threeOf();
      shop.products[1] = shop.products[1].copyWith(
        heldQuantity: 2,
        heldLocationQuantities: {'Main Store': 2},
      );
      await shop.has(three());
      await shop.pump(tester, StockTakeCountScreen(stockTake: three()));
      await _settle(tester);
      expect(find.text('2 of them kept aside, count them too'), findsOneWidget);
      Future<void> write(String name, String count) async {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(1), count);
        await tester.pump();
      }

      await write('Salted Peanuts 200g', '20');
      await write('Mixer Grinder 500W', '1');
      await tester.tap(find.text('Save what I counted'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 pcs are kept aside'), findsOneWidget);
      expect(await shop.stock('nuts'), 20);
      expect(await shop.stock('mixer'), 3);

      await write('Mixer Grinder 500W', '2');
      expect(find.textContaining('2 pcs are kept aside'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save what I counted'));
      await tester.pumpAndSettle();
      expect(await shop.stock('mixer'), 2);
      expect(await shop.stock('nuts'), 20);
      expect((await shop.kept('Front shelf')).isDone, isTrue);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a helper counts, and somebody else saves', (tester) async {
      final shop = threeOf();
      await shop.has(three());
      await shop.pump(
        tester,
        StockTakeCountScreen(stockTake: three()),
        without: {
          for (final key in AppPermissions.allTrue().keys)
            if (key != AppPermissions.manageStockTakes) key,
        },
      );
      await _settle(tester);
      await tester.tap(find.byIcon(Icons.check_rounded).first);
      await _settle(tester);
      expect(find.text('Save what I counted'), findsNothing);
      await tester.tap(find.text('I am done counting'));
      await _settle(tester);
      final kept = await shop.kept('Front shelf');
      expect(kept.isDone, isFalse);
      expect(kept.countedItems, 1);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('are listed, and what is still to count is not wrong', (
      tester,
    ) async {
      final shop = CareShop();
      await shop.pump(tester, const StockTakeListScreen());
      await _settle(tester);
      shop.store.breakTakes();
      await _settle(tester);
      expect(find.text('The counts did not load'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await _settle(tester);

      // As an app from before kept it after 2 of 4: the others stand as 0, and 0
      // is not what should be there.
      StockTakeModel old(String name, String status) => StockTakeModel.fromMap({
        'name': name,
        'status': status,
        'items': [
          for (final i in _items)
            {
              'productId': i.productId,
              'productName': i.productName,
              'expectedQty': i.expectedQty,
              'countedQty': i.countedQty,
              'variance': i.countedQty - i.expectedQty,
            },
        ],
      }, name);
      shop.store.sendTakes([
        old('Front shelf', 'inProgress'),
        old('Back shelf', 'completed'),
      ]);
      await _settle(tester);
      expect(
        _on(tester, _card('Front shelf')),
        containsAllInOrder(['Still counting', '1', 'does not match']),
      );
      expect(
        _on(tester, _card('Back shelf')),
        containsAllInOrder(['Done', '3', 'did not match']),
      );
      expect(
        _on(tester, _card('Front shelf')).join(' '),
        contains('2 of 4 counted'),
      );
      // A finished one opens too, and shows what was missing.
      await tester.tap(find.text('Back shelf'));
      await tester.pumpAndSettle();
      expect(shop.opened.single.$1, AppRoutes.stockTakeCount);
      expect((shop.opened.single.$2! as StockTakeModel).isDone, isTrue);
    });

    test('are called counts, also when something goes wrong', () async {
      final store = PretendStore();
      final counts = StockTakeProvider(databaseService: store)
        ..initialize(companyId: 'c1')
        ..open('c1');
      addTearDown(counts.dispose);
      store.breakTakes();
      await Future<void>.delayed(Duration.zero);
      expect(counts.loadError, 'Could not load the counts.');
      expect(
        await counts.finish(
          take('A', at: 'Main Store'),
          usualPlace: 'Shop',
          userId: 'u1',
          userName: 'Owner',
        ),
        isNull,
      );
      expect(counts.errorMessage, 'This count was deleted.');
    });
  });

  group('Serial numbers', () {
    testWidgets('are added, and a missing product is told in the sheet', (
      tester,
    ) async {
      final shop = CareShop()..serials = [serial('MG5-26-0118')];
      await shop.pump(tester, const SerialRegisterScreen());
      await tester.tap(find.text('Add serial numbers'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'A1\na1, B2');
      await tester.pumpAndSettle();
      expect(find.text('2 different numbers ready'), findsOneWidget);
      await tester.tap(find.text('Add 2 serial numbers'));
      await _settle(tester);
      expect(_seen('Choose a product first.'), findsOneWidget);
      expect(shop.serialList.saved, isEmpty);

      await tester.tap(find.text('Product'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mixer Grinder 500W').last);
      await tester.pumpAndSettle();
      expect(find.text('Choose a product first.'), findsNothing);
      await tester.tap(find.text('Add 2 serial numbers'));
      await tester.pumpAndSettle();
      expect(
        [for (final s in shop.serialList.saved) (s.serialNumber, s.productId)],
        [('A1', 'mixer'), ('B2', 'mixer')],
      );
      expect(_seen('2 pieces added.'), findsOneWidget);
    });

    testWidgets('open, and are marked with a note', (tester) async {
      final shop = CareShop()
        ..serials = [serial('MG5-26-0118', warranty: dayFromNow(300))]
        ..jobs = [
          ServiceJobModel(
            id: 'j1',
            jobNumber: 'JOB-0001',
            faultDescription: 'Does not turn on',
            receivedAt: _now,
            createdAt: _now,
            updatedAt: _now,
          ),
        ];
      await shop.pump(tester, const SerialRegisterScreen());
      Future<void> sell() async {
        await tester.tap(find.widgetWithText(OutlinedButton, 'Sold'));
        await tester.pumpAndSettle();
        expect(find.text('Mark as sold'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'Bill 12');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('MG5-26-0118'));
      await tester.pumpAndSettle();
      shop.serialList.refuses = 'no';
      await sell();
      expect(_seen('Could not save. Try again.'), findsOneWidget);
      shop.serialList.refuses = null;
      await sell();
      expect(find.text('Could not save. Try again.'), findsNothing);
      expect(shop.serialList.marked, [(SerialStatus.sold, 'Bill 12')]);
      await tester.tap(find.text('Does not turn on'));
      await tester.pumpAndSettle();
      expect(shop.opened.single, (AppRoutes.serviceJobDetail, 'j1'));
    });
  });

  testWidgets(
    'Labels: what is low, how many of each, and the button to print',
    (tester) async {
      await CareShop().pump(tester, const LabelPrintScreen());
      expect(find.textContaining(RegExp(r'^Print \d')), findsNothing);
      await tester.tap(find.text('Add low stock'));
      await _settle(tester);
      // The mixer and the gift box; there are enough peanuts.
      expect(find.text('Print 2 labels'), findsOneWidget);
      await tester.tap(find.byTooltip(RegExp('^One more ')).first);
      await _settle(tester);
      expect(find.text('3 labels on 1 page'), findsOneWidget);
      // The last label of a product: the minus is a bin.
      await tester.tap(find.byTooltip(RegExp('^Remove ')).last);
      await _settle(tester);
      expect(find.text(longName), findsNothing);
      expect(find.text('Print 2 labels'), findsOneWidget);
    },
  );

  testWidgets('Favorites wait for the products before they say "none"', (
    tester,
  ) async {
    final shop = CareShop()
      ..hearts = {'nuts'}
      ..products = []
      ..productsLoading = true;
    await shop.pump(tester, const FavoritesScreen());
    expect(find.text('No favorites yet'), findsNothing);

    shop
      ..products = [product('nuts', 'Salted Peanuts 200g')]
      ..productsLoading = false;
    await shop.pump(tester, const FavoritesScreen());
    expect(find.text('In stock, 24 pcs'), findsOneWidget);
    await tester.tap(find.text('Salted Peanuts 200g'));
    await tester.pumpAndSettle();
    expect(shop.opened.single.$1, AppRoutes.productDetail);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from favorites'));
    await _settle(tester);
    expect(find.text('No favorites yet'), findsOneWidget);
  });
}
