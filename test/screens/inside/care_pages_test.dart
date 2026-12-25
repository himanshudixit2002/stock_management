import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/batch_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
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
import 'package:stock_management/screens/categories/category_screen.dart';
import 'package:stock_management/screens/favorites/favorites_screen.dart';
import 'package:stock_management/screens/inventory/create_stock_take_screen.dart';
import 'package:stock_management/screens/inventory/reorder_suggestions_screen.dart';
import 'package:stock_management/screens/inventory/stock_take_count_screen.dart';
import 'package:stock_management/screens/inventory/stock_take_list_screen.dart';
import 'package:stock_management/screens/labels/label_print_screen.dart';
import 'package:stock_management/screens/serials/serial_register_screen.dart';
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
  ),
  StockTakeItem(
    productId: 'gift',
    productName: longName,
    expectedQty: 123456,
    countedQty: 3,
    variance: -123453,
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
  (const CreateStockTakeScreen(), '3 items to count', null),
  (
    StockTakeCountScreen(stockTake: take(longName, items: _items)),
    'Save and finish',
    null,
  ),
  (const ReorderSuggestionsScreen(), 'Select all', null),
  (
    const WarehouseZonesScreen(),
    '2 zones',
    (shop) => shop.store.sendZones([
      zone('Front Shelf', about: 'What people see first.'),
      zone(longName, bin: 'W-A-01-0001', about: longPlace, holds: 2345678),
      zone('', at: '', bin: '', fits: 0, holds: 0, used: false),
    ]),
  ),
  (const CategoryScreen(), 'Snacks', null),
  (const FavoritesScreen(), 'Salted Peanuts 200g', null),
  (const LabelPrintScreen(), 'Add product', null),
  (
    LabelPrintScreen(initialProduct: _fullShop().products.last),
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
    );
    for (final (page, words) in <(Widget, List<String>)>[
      (const BatchListScreen(), ['Batch RP-1201, 54 pieces, $place', day]),
      (const SerialRegisterScreen(), ['Warranty until $day']),
      (const StockTakeListScreen(), ['did not match']),
      (
        StockTakeCountScreen(
          stockTake: take('Front shelf', items: [line, line]),
        ),
        ['34', 'missing'],
      ),
      (
        StockTakeCountScreen(
          stockTake: take(
            'Front shelf',
            items: [line, line],
            status: StockTakeStatus.completed,
          ),
        ),
        ['Should be 54, you counted 20', 'missing'],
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
        final cards = find.byType(RecordCard);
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
      expect(find.text('No zones yet'), findsNothing);

      shop.store.breakZones();
      await _settle(tester);
      expect(find.text('The zones did not load'), findsOneWidget);
      expect(find.text('Could not load the zones.'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(shop.store.zonesAsked, 2);
      shop.store.sendZones([zone('Front Shelf'), zone('Rack', holds: 80)]);
      await _settle(tester);
      expect(find.text('Front Shelf'), findsOneWidget);
      expect(find.text('60% full, room for 80 more'), findsOneWidget);
      expect(
        find.text('120 of 200 pieces. 2 zones in 1 location.'),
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
      final save = find.widgetWithText(ShimmerButton, 'Add zone').last;
      Future<void> rackA() async {
        await tester.tap(find.text('Add zone'));
        await tester.pumpAndSettle();
        await tester.tap(save);
        await _settle(tester);
        expect(_seen('Select a location'), findsOneWidget);
        expect(_seen('Enter zone name'), findsOneWidget);
        await tester.tap(find.text('Tap to choose'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Main Store').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Zone name *'),
          'Rack A',
        );
        await tester.tap(save);
        await _settle(tester);
      }

      shop.store.refuses = StateError('no');
      await rackA();
      expect(_seen('Could not add the zone.'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('The zones did not load'), findsNothing);
      expect(find.text('No zones yet'), findsOneWidget);

      shop.store.refuses = null;
      await rackA();
      expect(shop.store.savedZones.single.zoneName, 'Rack A');
      expect(shop.store.savedZones.single.locationName, 'Main Store');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Select a location'), findsNothing, reason: 'closed');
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
      expect(_seen('Could not delete the zone.'), findsOneWidget);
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

      expect(await under('Expired'), ['-3', '-1', '0', 'marked']);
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
      final save = find.text('Save batch');

      await tester.tap(save);
      await _settle(tester);
      expect(find.text('Required'), findsNWidgets(2));

      await tester.enterText(field('Batch number *'), 'SP-2406');
      await tester.enterText(field('Quantity *'), '15');
      await tester.tap(save);
      await _settle(tester);
      expect(_seen('Choose the product first.'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'peanut');
      await _settle(tester);
      await tester.tap(find.text('Salted Peanuts 200g'));
      await _settle(tester);
      expect(find.text('24 pcs in stock'), findsOneWidget);
      await tester.tap(find.text('Expiry date *'));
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
      expect(find.text('2 items to count'), findsOneWidget);
      // The peanuts lie in two places, so a count of all places could not be
      // written down at its end.
      expect(find.textContaining('One of them is in more'), findsOneWidget);
      expect(find.text('Start the count'), findsNothing);
      await tester.tap(find.text('Choose a place'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Main Store'));
      await tester.pumpAndSettle();
      expect(find.text('1 item to count'), findsOneWidget);
      await tester.tap(find.text('Start the count'));
      await _settle(tester);
      expect(find.text('Count started with 1 item'), findsOneWidget);
      final made = shop.store.savedTakes.single;
      expect(made.locationFilter, 'Main Store');
      expect(made.items.single.expectedQty, 10);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('go by what is typed, and ask before the rest becomes 0', (
      tester,
    ) async {
      final shop = CareShop();
      await shop.pump(
        tester,
        StockTakeCountScreen(
          stockTake: take(
            'Front shelf',
            at: 'Main Store',
            items: [
              for (final (id, name, there) in const [
                ('nuts', 'Salted Peanuts 200g', 24),
                ('mixer', 'Mixer Grinder 500W', 3),
                ('gift', 'Gift box', 5),
              ])
                StockTakeItem(
                  productId: id,
                  productName: name,
                  expectedQty: there,
                ),
            ],
          ),
        ),
      );
      final first = find.byType(TextField).first;
      await tester.tap(first);
      await tester.enterText(first, '2');
      await tester.pump();
      expect(
        tester.state<EditableTextState>(find.byType(EditableText).first),
        isA<EditableTextState>().having(
          (field) => field.widget.focusNode.hasFocus,
          'keeps the keyboard after the first digit',
          isTrue,
        ),
      );
      await tester.enterText(first, '20');
      await tester.pump();
      expect(
        _on(tester, _card('Salted Peanuts 200g')),
        containsAllInOrder(['Should be 24', '4', 'missing']),
      );
      expect(find.text('2 left to count, 1 does not match'), findsOneWidget);
      await tester.tap(find.text('Mark as Zero').at(1));
      await tester.pump();
      expect(find.text('1 left to count, 2 do not match'), findsOneWidget);

      // Back asks while there is something to lose, and then no more.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save for later'));
      await _settle(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsNothing);
      expect(
        [for (final i in shop.store.savedTakes.single.items) i.countedQty],
        [20, 0, 0],
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save and finish'));
      await tester.pumpAndSettle();
      expect(
        find.text('1 item is not counted yet. It will be saved as 0.'),
        findsOneWidget,
      );
      expect(shop.store.savedTakes, hasLength(1));
      await tester.tap(find.text('Save anyway'));
      await _settle(tester);
      expect(shop.store.savedTakes.last.status, StockTakeStatus.completed);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('write a number once, also when they stop halfway', (
      tester,
    ) async {
      final shop = CareShop();
      shop.store.stuck = 'mixer';
      final count = take(
        'Front shelf',
        at: 'Main Store',
        items: [
          for (final (id, name) in const [
            ('nuts', 'Salted Peanuts 200g'),
            ('mixer', 'Mixer Grinder 500W'),
          ])
            StockTakeItem(
              productId: id,
              productName: name,
              expectedQty: 24,
              countedQty: 20,
            ),
        ],
      );
      await shop.pump(tester, StockTakeCountScreen(stockTake: count));
      final finish = find.text('Save and finish');
      // The database sends back what is saved in it, as the real one does.
      Future<void> press() async {
        await tester.tap(finish);
        await tester.pump();
        if (shop.store.savedTakes.lastOrNull case final saved?) {
          shop.store.sendTakes([saved]);
        }
        await _settle(tester);
      }

      shop.store.sendTakes([count]);
      await press();
      expect(_seen('Mixer Grinder 500W is in two places.'), findsOneWidget);
      expect(shop.store.putRight, [('nuts', 20)]);

      shop.store.stuck = null;
      await press();
      expect(shop.store.putRight, [('nuts', 20), ('mixer', 20)]);
      expect(shop.store.savedTakes.last.status, StockTakeStatus.completed);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('are listed, and what is still to count is not wrong', (
      tester,
    ) async {
      final shop = CareShop();
      await shop.pump(tester, const StockTakeListScreen());
      shop.store.breakTakes();
      await _settle(tester);
      expect(find.text('The counts did not load'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await _settle(tester);

      // Saved for later after 2 of 4: the others are kept as 0, and 0 is not
      // what should be there.
      final saved = [
        for (final i in _items)
          i.copyWith(variance: i.countedQty - i.expectedQty),
      ];
      shop.store.sendTakes([
        take('Front shelf', items: saved),
        take('Back shelf', items: saved, status: StockTakeStatus.completed),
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
      await tester.tap(find.text('Front shelf'));
      await tester.pumpAndSettle();
      expect(shop.opened.single.$1, AppRoutes.stockTakeCount);
    });

    test('are called counts, also when something goes wrong', () async {
      final store = PretendStore()..refuses = StateError('no');
      final counts = StockTakeProvider(databaseService: store)
        ..initialize(companyId: 'c1');
      addTearDown(counts.dispose);
      final said = <String?>[];
      store.breakTakes();
      await Future<void>.delayed(Duration.zero);
      said.add(counts.loadError);
      await counts.addStockTake(take('A'));
      said.add(counts.errorMessage);
      await counts.updateStockTake(take('A'));
      said.add(counts.errorMessage);
      await counts.completeStockTake(
        stockTake: take('A', at: 'Main Store'),
        userId: 'u1',
        userName: 'Owner',
      );
      said.add(counts.errorMessage);
      expect(said, [
        'Could not load the counts.',
        'Could not start the count.',
        'Could not save the count.',
        'Could not finish the count.',
      ]);
    });
  });

  testWidgets('Buy again says why, and orders as many as you say', (
    tester,
  ) async {
    final shop = CareShop()
      ..products = [
        product('nuts', 'Salted Peanuts 200g', left: 4, cost: 40),
        product('soap', 'Neem Soap 100g', left: 90),
      ]
      ..sold = [_sold('nuts', 20)]
      ..vendors = [
        VendorModel(
          id: 'v',
          name: 'Ganesh Traders',
          createdAt: _now,
          updatedAt: _now,
        ),
      ];
    await shop.pump(tester, const ReorderSuggestionsScreen());
    expect(find.text('1 item to buy'), findsOneWidget);
    expect(find.text('4 left, limit 10. Sells about 2 a day.'), findsOneWidget);

    await tester.tap(find.text('to buy'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '50');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Order 1 item'), findsNothing);
    await tester.tap(find.text('Salted Peanuts 200g'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order 1 item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ganesh Traders'));
    await tester.pumpAndSettle();
    expect(find.text('₹2,000.00'), findsOneWidget);
    expect(shop.orders, isEmpty, reason: 'not before the question is answered');
    await tester.tap(find.text('Make the order'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(shop.orders.single.vendorId, 'v');
    expect(shop.orders.single.items.single.quantity, 50);
    expect(shop.opened.single, (AppRoutes.purchaseOrderDetail, 'po-1'));
  });

  testWidgets('Buy again does not wait for the limit, nor buy twice', (
    tester,
  ) async {
    List<StockTransactionModel> everyDay(String id, int pieces) => [
      for (var ago = 1; ago <= 60; ago++)
        StockTransactionModel(
          id: '$id$ago',
          productId: id,
          type: TransactionType.stockOut,
          quantity: pieces,
          userId: 'u1',
          date: dayFromNow(-ago),
        ),
    ];
    final shop = CareShop()
      ..products = [
        product('nuts', 'Salted Peanuts 200g', left: 60),
        product('soap', 'Neem Soap 100g', left: 60),
        product('mixer', 'Mixer Grinder 500W', left: 3),
      ]
      ..sold = [...everyDay('nuts', 20), ...everyDay('soap', 20)];
    shop.orders.add(
      PurchaseOrderModel(
        id: 'o',
        vendorId: 'v',
        status: POStatus.sent,
        items: [POItem(productId: 'soap', quantity: 500)],
        expectedDate: _now,
        createdAt: _now,
        updatedAt: _now,
      ),
    );
    await shop.pump(tester, const ReorderSuggestionsScreen());
    // Sixty are far above the limit of ten, and gone in three days. The mixer
    // is under it, but nobody wants one.
    expect(find.text('1 item to buy'), findsOneWidget);
    expect(find.text('60 left. Sells about 20 a day.'), findsOneWidget);
    expect(find.text('Lasts 3 days'), findsOneWidget);
    expect(find.text('Neem Soap 100g'), findsNothing, reason: 'on its way');
    expect(
      find.text('Going by what you sold, and how long the supplier takes.'),
      findsOneWidget,
    );

    shop.products = [shop.products.last];
    await shop.pump(tester, const ReorderSuggestionsScreen());
    expect(
      find.text('What you have will last until the supplier can come.'),
      findsOneWidget,
    );
  });

  group('Serial numbers', () {
    testWidgets('are added, and a missing product is told in the sheet', (
      tester,
    ) async {
      final shop = CareShop()..serials = [serial('MG5-26-0118')];
      await shop.pump(tester, const SerialRegisterScreen());
      await tester.tap(find.text('Add units'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'A1\na1, B2');
      await tester.pumpAndSettle();
      expect(find.text('2 different numbers ready'), findsOneWidget);
      await tester.tap(find.text('Add 2 units'));
      await _settle(tester);
      expect(_seen('Choose a product first.'), findsOneWidget);
      expect(shop.serialList.saved, isEmpty);

      await tester.tap(find.text('Product'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mixer Grinder 500W').last);
      await tester.pumpAndSettle();
      expect(find.text('Choose a product first.'), findsNothing);
      await tester.tap(find.text('Add 2 units'));
      await tester.pumpAndSettle();
      expect(
        [for (final s in shop.serialList.saved) (s.serialNumber, s.productId)],
        [('A1', 'mixer'), ('B2', 'mixer')],
      );
      expect(_seen('2 units added.'), findsOneWidget);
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
      expect(find.textContaining('Print '), findsNothing);
      await tester.tap(find.text('Add low stock'));
      await _settle(tester);
      // The mixer and the gift box; there are enough peanuts.
      expect(find.text('Print 2 labels'), findsOneWidget);
      await tester.tap(find.byTooltip('One more').first);
      await _settle(tester);
      expect(find.text('3 labels on 1 page'), findsOneWidget);
      await tester.tap(find.byTooltip('One fewer').last);
      await _settle(tester);
      expect(find.text(longName), findsNothing);
      expect(find.text('Print 2 labels'), findsOneWidget);
    },
  );

  testWidgets('Categories: a name only once, and deleting asks first', (
    tester,
  ) async {
    final shop = CareShop()
      ..categories = [CategoryModel(id: 'a', name: 'Snacks', createdAt: _now)];
    await shop.pump(tester, const CategoryScreen());
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    final add = find.widgetWithText(ElevatedButton, 'Add');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    final name = find.widgetWithText(TextFormField, 'Name *');
    await tester.enterText(name, 'Snacks');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(
      find.text('A category with this name already exists'),
      findsOneWidget,
    );
    await tester.enterText(name, 'Soap');
    await tester.tap(add);
    await _settle(tester);
    expect(find.text('Added!'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Categories (2)'), findsOneWidget);

    await tester.tap(find.byTooltip('Show menu').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete "Soap"?'), findsOneWidget);
    expect(shop.categories, hasLength(2));
    await tester.tap(find.text('Delete'));
    await _settle(tester);
    expect(shop.categories.single.name, 'Snacks');
    await tester.pump(const Duration(seconds: 2));
  });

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
