import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/batch_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/serial_model.dart';
import 'package:stock_management/models/stock_take_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/screens/batches/add_batch_screen.dart';
import 'package:stock_management/screens/batches/batch_list_screen.dart';
import 'package:stock_management/screens/batches/expiry_alerts_screen.dart';
import 'package:stock_management/screens/customers/add_edit_customer_screen.dart';
import 'package:stock_management/screens/customers/customer_detail_screen.dart';
import 'package:stock_management/screens/customers/customer_list_screen.dart';
import 'package:stock_management/screens/favorites/favorites_screen.dart';
import 'package:stock_management/screens/inventory/create_stock_take_screen.dart';
import 'package:stock_management/screens/inventory/stock_forecast_screen.dart';
import 'package:stock_management/screens/inventory/stock_take_count_screen.dart';
import 'package:stock_management/screens/inventory/stock_take_list_screen.dart';
import 'package:stock_management/screens/serials/serial_register_screen.dart';
import 'package:stock_management/screens/shelves/shelves_screen.dart';
import 'package:stock_management/screens/stock/low_stock_screen.dart';
import 'package:stock_management/screens/stock/transaction_history_screen.dart';
import 'package:stock_management/screens/vendors/add_edit_vendor_screen.dart';
import 'package:stock_management/screens/vendors/vendor_detail_screen.dart';
import 'package:stock_management/screens/vendors/vendor_list_screen.dart';
import 'package:stock_management/screens/warehouse/warehouse_zones_screen.dart';
import 'package:stock_management/services/last_opened.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/desk/record_pane.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/care_shop.dart' as care;
import '../inside/moves_test_app.dart' as moves;
import '../inside/people_test_app.dart' as people;

/// What a page has beside the menu: a small laptop, an ordinary one, a big
/// screen.
const _pages = [1028.0, 1216.0, 1696.0];

/// As in the app: with the menu beside it.
Widget _desk(Widget page) => DeskScope(menu: true, child: page);

/// Open beside a list.
Widget _pane(Widget page) => _desk(
  PaneScope(
    close: () {},
    child: PaneFirstPage(child: page),
  ),
);

final _now = DateTime.now();

care.CareShop _shop() => care.CareShop()
  ..products = [
    care.product(
      'nuts',
      'Salted Peanuts 200g',
      at: {'Main Store': 9, care.longPlace: 1},
    ),
    care.product(
      'soap',
      'Neem Soap 100g',
      left: 123456,
      limit: 200000,
      inPack: 12,
    ),
    care.product('gift', care.longName, left: 0, kind: 'Gifts'),
  ]
  ..batches = [
    care.batch('SP-2406', care.dayFromNow(-3)),
    care.batch('SP-2410', care.dayFromNow(5), of: care.longName),
    care.batch('', care.dayFromNow(400), of: '', productId: '', location: ''),
    care.batch('BACK-1', care.dayFromNow(20), status: BatchStatus.recalled),
  ]
  ..categories = [
    CategoryModel(id: 'a', name: 'Snacks', createdAt: _now),
    CategoryModel(
      id: 'b',
      name: care.longName,
      description: care.longPlace,
      createdAt: _now,
    ),
  ]
  ..serials = [
    care.serial('MG5-26-0118', warranty: care.dayFromNow(300)),
    care.serial(
      'EK15-A-VERY-LONG-NUMBER-0001',
      of: care.longName,
      at: care.longPlace,
      status: SerialStatus.sold,
    ),
    care.serial('', of: '', at: ''),
  ]
  ..vendors = [
    VendorModel(id: 'v', name: 'Zed Traders', createdAt: _now, updatedAt: _now),
  ]
  ..sold = [
    for (final (id, many) in const [
      ('nuts', 30),
      ('soap', 90000),
      ('gift', 60),
    ])
      StockTransactionModel(
        id: id,
        productId: id,
        type: TransactionType.stockOut,
        quantity: many,
        userId: 'u1',
        date: care.dayFromNow(-10),
      ),
  ]
  ..hearts = {'nuts', 'gift', 'soap'};

final _lines = [
  StockTakeItem(
    productId: 'nuts',
    productName: 'Salted Peanuts 200g',
    expectedQty: 24,
  ),
  StockTakeItem(productId: 'gift', productName: care.longName, expectedQty: 5),
  StockTakeItem(
    productId: 'soap',
    productName: 'Neem Soap 100g',
    expectedQty: 60,
  ),
  StockTakeItem(productId: 'gone', expectedQty: 5),
];

/// Each page of the goods, the headings over its table, what else must be there
/// to press, and what the database sends.
final _carePages =
    <(Widget, List<String>, List<String>, void Function(care.CareShop)?)>[
      (
        const BatchListScreen(),
        ['Product', 'Batch', 'Expires', 'State', 'How many'],
        ['Add batch', 'All', 'Still good', 'Expires soon', 'Expired'],
        null,
      ),
      (
        const ExpiryAlertsScreen(),
        ['Product', 'Expires', 'Time left'],
        ['7 days', '30 days', '90 days'],
        null,
      ),
      (
        const AddBatchScreen(),
        [],
        ['Batch number', 'Expiry date', 'Made on', 'Save'],
        null,
      ),
      (
        const SerialRegisterScreen(),
        ['Serial number', 'Product', 'State', 'Place', 'Warranty until'],
        ['Add serial numbers', 'All', 'In stock (2)', 'Sold (1)'],
        null,
      ),
      (
        const StockTakeListScreen(),
        ['Count', 'State', 'Begun on', 'Counted', 'Do not match'],
        ['Start a count', 'Still counting', 'Done'],
        (shop) => shop.store.sendTakes([
          care.take('Front shelf', items: _lines, at: 'Main Store'),
          care.take(
            care.longName,
            items: _lines,
            status: StockTakeStatus.completed,
          ),
          care.take('', items: const []),
        ]),
      ),
      (
        const CreateStockTakeScreen(),
        [],
        ['Where?', 'What?', '3 things to count', 'Start the count'],
        null,
      ),
      (
        StockTakeCountScreen(
          stockTake: care.take('Front shelf', items: _lines),
        ),
        ['Product', 'Should be', 'Counted', 'Difference'],
        [
          'Save what I counted',
          'Go on later',
          '0 of 4 counted',
          'Go to the next one not counted',
        ],
        null,
      ),
      (
        StockTakeCountScreen(
          stockTake: care.take(
            'Front shelf',
            items: [
              for (final i in _lines)
                i.copyWith(counted: true, countedQty: i.expectedQty),
            ],
            status: StockTakeStatus.completed,
          ),
        ),
        ['Product', 'Should be', 'Counted', 'Difference'],
        ['Everything matched'],
        null,
      ),
      (
        const StockForecastScreen(),
        ['Product', 'Sells', 'Left', 'Lasts'],
        ['To buy', 'Finished', 'All'],
        null,
      ),
      (
        const WarehouseZonesScreen(),
        ['Rack', 'Place', 'How full', 'Pieces'],
        ['New rack', '2 racks'],
        (shop) => shop.store.sendZones([
          care.zone('Front Shelf', about: 'What people see first.'),
          care.zone(care.longName, about: care.longPlace, holds: 2345678),
          care.zone('', at: '', bin: '', fits: 0, holds: 0, used: false),
        ]),
      ),
      (const ShelvesScreen(), ['Snacks'], ['New shelf'], null),
      (const FavoritesScreen(), ['Product', 'State', 'Left'], [], null),
    ];

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// From top to bottom.
List<String> _order(WidgetTester tester, List<String> names) =>
    names.toList()..sort(
      (a, b) => tester
          .getTopLeft(find.text(a).first)
          .dy
          .compareTo(tester.getTopLeft(find.text(b).first).dy),
    );

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  for (final width in _pages) {
    testWidgets('the pages of the goods fit in $width', (tester) async {
      for (final (page, heads, words, send) in _carePages) {
        for (final (text, dark) in const [(1.0, false), (1.3, true)]) {
          final reason = '${page.runtimeType}, letters x$text';
          final shop = _shop();
          await shop.pump(
            tester,
            _desk(page),
            size: Size(width, 832),
            text: text,
            dark: dark,
          );
          send?.call(shop);
          await _settle(tester);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: reason);
          if (text > 1) continue;
          for (final word in [...heads, ...words]) {
            expect(find.text(word), findsWidgets, reason: '$reason: $word');
          }
        }
      }
    });

    testWidgets('people, and what moved, fit in $width', (tester) async {
      final shop = people.PeopleShop();
      for (final (page, words) in <(Widget, List<String>)>[
        (
          const CustomerListScreen(),
          [
            // The third is hidden.
            'Customers (2)',
            'Customer',
            'Phone',
            'Bills',
            'Last bill',
            'Bought so far',
            'Left to pay',
            'Hidden',
            'Only those who bought',
            'Add customer',
          ],
        ),
        for (final id in ['c1', 'c2', 'c3'])
          (
            CustomerDetailScreen(customerId: id),
            ['You gave', 'You got', 'New bill', 'Customer'],
          ),
        (
          const AddEditCustomerScreen(),
          ['Name', 'Phone number', 'Add customer'],
        ),
        (
          const VendorListScreen(),
          [
            'Suppliers (2)',
            'Supplier',
            'Stars',
            'To bring',
            'Running low',
            'You owe',
            'Any number of stars',
            'Add supplier',
          ],
        ),
        for (final vendor in shop.vendors.list)
          (
            VendorDetailScreen(vendor: vendor),
            ['New bill', 'Choose', 'Supplier'],
          ),
        (const AddEditVendorScreen(), ['Name', 'Buying', 'Add supplier']),
      ]) {
        for (final (text, dark) in const [(1.0, false), (1.3, true)]) {
          final reason = '${page.runtimeType}, letters x$text';
          await shop.show(
            tester,
            _desk(page),
            width: width,
            height: 832,
            text: text,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: reason);
          if (text > 1) continue;
          for (final word in words) {
            expect(find.text(word), findsWidgets, reason: '$reason: $word');
          }
        }
      }
      final app = _movesShop();
      for (final (page, words) in <(Widget, List<String>)>[
        (
          const LowStockScreen(),
          [
            '1 finished, 2 running low',
            'Product',
            'Left',
            'Limit',
            'Sells',
            'Lasts',
            'Put on the list',
          ],
        ),
        (
          const TransactionHistoryScreen(),
          [
            '3 changes',
            'Put back',
            'Product',
            'When',
            'What happened',
            'How many',
            'Why',
            'Today',
            'Bill INV-0006',
          ],
        ),
      ]) {
        for (final (text, dark) in const [(1.0, false), (1.3, true)]) {
          await app.pump(
            tester,
            _desk(page),
            size: Size(width, 832),
            textScale: text,
            dark: dark,
            still: true,
          );
          final reason = '${page.runtimeType}, letters x$text';
          expect(tester.takeException(), isNull, reason: reason);
          if (text > 1) continue;
          for (final word in words) {
            expect(find.text(word), findsWidgets, reason: '$reason: $word');
          }
        }
      }
    });
  }

  testWidgets('a customer and a supplier in a pane look as on a phone', (
    tester,
  ) async {
    final shop = people.PeopleShop();
    for (final page in [
      const CustomerDetailScreen(customerId: 'c2'),
      VendorDetailScreen(vendor: shop.vendors.list[1]),
      AddEditCustomerScreen(customer: shop.customers.list[1]),
      AddEditVendorScreen(vendor: shop.vendors.list[1]),
    ]) {
      await shop.show(tester, _pane(page), width: 480, height: 832);
      expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
      expect(find.byTooltip('Close (Esc)'), findsOneWidget);
    }
    // It is the page of the khata, as on a phone.
    await shop.show(
      tester,
      _pane(const CustomerDetailScreen(customerId: 'c1')),
      width: 480,
      height: 832,
    );
    expect(find.text('Bill INV-0003'), findsOneWidget);
    expect(find.text('₹1,411.28'), findsOneWidget);
    expect(find.text('Take money'), findsOneWidget);
  });

  testWidgets('customers are sorted by a click on a heading, and chosen', (
    tester,
  ) async {
    final shop = people.PeopleShop();
    await shop.show(
      tester,
      _desk(const CustomerListScreen()),
      width: 1216,
      height: 832,
    );
    // One of the three is hidden, and comes when somebody asks who owes.
    expect(_order(tester, ['Cafe Aroma', 'No name']), [
      'No name',
      'Cafe Aroma',
    ]);
    expect(find.text(people.longName), findsNothing);
    await tester.tap(find.byKey(const Key('only-owing')));
    await tester.pumpAndSettle();
    expect(find.text('No name'), findsNothing);
    // Who owes the most.
    await tester.tap(find.text('Left to pay'));
    await tester.pumpAndSettle();
    expect(_order(tester, ['Cafe Aroma', people.longName]), [
      people.longName,
      'Cafe Aroma',
    ]);
    expect(find.text('₹1,411.28'), findsOneWidget);
    expect(find.byTooltip('Sort'), findsWidgets);
    expect(find.byTooltip('Filter'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Hidden'));
    await tester.pumpAndSettle();
    expect(find.text('Cafe Aroma'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.tap(find.text('Only those who bought'));
    await tester.pumpAndSettle();
    expect(find.text('No name'), findsNothing);
    await tester.tap(find.text('Cafe Aroma'));
    await tester.pumpAndSettle();
    expect(shop.opened.single, (AppRoutes.customerDetail, 'c1'));
  });

  testWidgets('on a big screen the first record is open beside its list', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await LastOpened.instance.load('c1');
    final shop = people.PeopleShop();
    final opened = <Object?>[];
    Future<void> show(double width) => shop.show(
      tester,
      _desk(
        RecordPaneHost(
          key: UniqueKey(),
          routeFor: (settings) {
            opened.add(settings.arguments);
            LastOpened.instance.opened(settings.name, settings.arguments);
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => CustomerDetailScreen(
                customerId: settings.arguments! as String,
              ),
            );
          },
          wholePage: (_) => false,
          child: const CustomerListScreen(),
        ),
      ),
      width: width,
      height: 1300,
    );
    // Not on a laptop: there the list has the whole width until one is chosen.
    await show(1216);
    expect(find.byType(CustomerDetailScreen), findsNothing);

    await show(2304);
    await tester.pumpAndSettle();
    expect(find.byType(CustomerDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Nobody asked for it: it is not what they had open last, and the way back
    // leaves the page.
    expect(LastOpened.instance.records, isEmpty);
    final host = tester.state<RecordPaneHostState>(find.byType(RecordPaneHost));
    expect(host.takesBack, isFalse);

    // Another one is opened as always, and closed for good.
    final first = opened.single;
    final other = shop.customers.list.firstWhere((c) => c.id != first);
    await tester.tap(find.text(other.name).first);
    await tester.pumpAndSettle();
    expect(opened.last, other.id);
    expect(LastOpened.instance.records.single.id, other.id);
    expect(host.takesBack, isTrue);
    await tester.tap(find.byTooltip('Close (Esc)'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerDetailScreen), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'a');
    await tester.pumpAndSettle();
    expect(find.byType(CustomerDetailScreen), findsNothing);
  });

  testWidgets('a customer opens beside the list', (tester) async {
    final shop = people.PeopleShop();
    await shop.show(
      tester,
      _desk(
        RecordPaneHost(
          routeFor: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => settings.name == AppRoutes.customerDetail
                ? CustomerDetailScreen(
                    customerId: settings.arguments! as String,
                  )
                : const Scaffold(body: Text('another page')),
          ),
          wholePage: (_) => false,
          child: const CustomerListScreen(),
        ),
      ),
      width: 1216,
      height: 832,
    );
    await tester.tap(find.text('Cafe Aroma'));
    await tester.pumpAndSettle();
    expect(shop.opened, isEmpty, reason: 'the list stays');
    expect(find.text('Customers (2)'), findsOneWidget);
    expect(find.text('Bill INV-0003'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // What they still owe is in view with a record open, on both sides.
    expect(find.text('₹1,411.28'), findsNWidgets(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Bill INV-0003'), findsNothing);
  });

  testWidgets('the khata of a customer is a page, with the button in view', (
    tester,
  ) async {
    final shop = people.PeopleShop();
    await shop.show(
      tester,
      _desk(const CustomerDetailScreen(customerId: 'c1')),
      width: 1216,
      height: 832,
    );
    expect(find.text('Orders (1)'), findsOneWidget);
    expect(find.byType(ShimmerButton).hitTestable(), findsOneWidget);
    expect(find.text('Take money'), findsOneWidget);
    expect(find.text('Remind').hitTestable(), findsOneWidget);
    // Who it is stands beside it.
    expect(find.text('FC Road, Shivajinagar, Pune 411005'), findsOneWidget);
    await tester.tap(find.text('Bill INV-0003'));
    await tester.pumpAndSettle();
    expect(shop.opened.single, (AppRoutes.invoiceDetail, '0003'));
  });

  testWidgets('a supplier: what is bought there, and beside it what is open', (
    tester,
  ) async {
    final shop = people.PeopleShop();
    await shop.show(
      tester,
      _desk(VendorDetailScreen(vendor: shop.vendors.list.first)),
      width: 1216,
      height: 832,
    );
    expect(find.text('What we buy here (3)'), findsOneWidget);
    for (final heading in ['Product', 'Left', 'Costs', 'Before', 'Came']) {
      expect(find.text(heading), findsWidgets, reason: heading);
    }
    expect(find.text('Bill PUR-0008'), findsOneWidget);
    await tester.tap(find.text('2 things to ask them for').hitTestable());
    await tester.pumpAndSettle();
    expect(shop.opened.last.$1, AppRoutes.buySlip);
    await shop.show(
      tester,
      _desk(VendorDetailScreen(vendor: shop.vendors.list.first)),
      width: 1216,
      height: 832,
    );
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Delete supplier'), findsOneWidget);
  });

  testWidgets('suppliers are sorted by what is owed', (tester) async {
    final shop = people.PeopleShop();
    await shop.show(
      tester,
      _desk(const VendorListScreen()),
      width: 1216,
      height: 832,
    );
    const names = ['Konkan Foods', 'No name'];
    expect(_order(tester, names), ['No name', 'Konkan Foods']);
    expect(find.text(people.longName), findsNothing, reason: 'hidden');
    await tester.tap(find.text('You owe'));
    await tester.pumpAndSettle();
    expect(_order(tester, names).first, 'Konkan Foods');
    await tester.tap(find.text('Any number of stars'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4 stars or more'));
    await tester.pumpAndSettle();
    expect(find.text('Konkan Foods'), findsNothing);
    expect(find.text('4 stars or more'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Hidden'));
    await tester.pumpAndSettle();
    expect(find.text(people.longName), findsWidgets);
  });

  testWidgets('a new customer without a name is not saved', (tester) async {
    final shop = people.PeopleShop();
    await shop.show(
      tester,
      _desk(const AddEditCustomerScreen()),
      width: 1216,
      height: 832,
    );
    await tester.tap(find.byType(ShimmerButton));
    await tester.pumpAndSettle();
    expect(find.text('Write their name'), findsOneWidget);
    expect(shop.customers.saved, isEmpty);
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Om');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Phone number'),
      '9811100009',
    );
    await tester.tap(find.byType(ShimmerButton));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(shop.customers.saved.single.name, 'Om');
    expect(shop.customers.saved.single.phone, '9811100009');
  });

  testWidgets('batches are sorted by when they expire', (tester) async {
    final shop = _shop();
    await shop.pump(
      tester,
      _desk(const BatchListScreen()),
      size: const Size(1216, 832),
    );
    const numbers = ['SP-2406', 'SP-2410', 'BACK-1'];
    await tester.tap(find.text('Batch'));
    await tester.pumpAndSettle();
    expect(_order(tester, numbers).first, 'BACK-1');
    await tester.tap(find.text('Expires'));
    await tester.pumpAndSettle();
    expect(_order(tester, numbers), numbers);
    await tester.tap(find.widgetWithText(FilterChip, 'Recalled'));
    await tester.pumpAndSettle();
    expect(find.text('SP-2406'), findsNothing);
    expect(find.text('BACK-1'), findsOneWidget);
  });

  testWidgets('counting: a number, Enter, and on the next line', (
    tester,
  ) async {
    final shop = _shop();
    final count = care.take('Shelf', at: 'Main Store', items: _lines);
    await shop.has(count);
    await shop.pump(
      tester,
      _desk(StockTakeCountScreen(stockTake: count)),
      size: const Size(1216, 832),
    );
    await tester.pumpAndSettle();
    Future<void> type(String number) async {
      // To whatever has the cursor, as on a keyboard.
      tester.testTextInput.enterText(number);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    // The cursor is in the first line already. There are nine in this place now,
    // whatever stood there when the list was made.
    await type('5');
    expect(find.text('4 missing'), findsNWidgets(2), reason: 'and at the side');
    expect(find.text('1 of 4 counted'), findsOneWidget);
    // Nothing on the shelf, and none was found.
    await type('0');
    expect(find.text('Right'), findsWidgets);
    // Boxes of twelve first, and then what is loose.
    await type('5');
    await type('3');
    expect(find.text('123393 missing'), findsNWidgets(2));
    // The last line, left out for now: Enter goes back to it.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('3 of 4 counted'), findsOneWidget);
    expect(find.text('Save what I counted'), findsOneWidget);
    expect(find.text('3 of 4'), findsOneWidget);
    await tester.tap(find.text('None').last);
    await tester.pumpAndSettle();
    expect(find.text('4 of 4 counted'), findsOneWidget);
    expect(find.text('Save the count'), findsOneWidget);

    // Kept as it was typed, without a button.
    await tester.pump(const Duration(seconds: 1));
    final kept = await shop.kept('Shelf');
    expect([for (final i in kept.items) i.countedQty], [5, 0, 63, 0]);
    expect([for (final i in kept.items) i.counted], everyElement(isTrue));

    await tester.tap(find.text('Save the count'));
    await tester.pumpAndSettle();
    // One more lies in the other place.
    expect(await shop.stock('nuts'), 6);
    expect(await shop.stock('soap'), 63);
    expect(find.text('Take it back'), findsOneWidget);
  });

  testWidgets('a zone opens its form, and has its menu', (tester) async {
    final shop = _shop();
    await shop.pump(
      tester,
      _desk(const WarehouseZonesScreen()),
      size: const Size(1216, 832),
    );
    shop.store.sendZones([
      care.zone('Front Shelf', holds: 20),
      care.zone('Tall Rack', holds: 90, at: 'Warehouse'),
    ]);
    await tester.pumpAndSettle();
    expect(_order(tester, ['Front Shelf', 'Tall Rack']).first, 'Front Shelf');
    await tester.tap(find.text('How full'));
    await tester.pumpAndSettle();
    expect(_order(tester, ['Front Shelf', 'Tall Rack']).first, 'Tall Rack');
    await tester.tap(find.byTooltip('Show menu').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tall Rack'));
    await tester.pumpAndSettle();
    expect(find.text('Edit rack'), findsOneWidget);
  });

  testWidgets('history: the bill behind a change opens, or its product', (
    tester,
  ) async {
    final app = _movesShop();
    Future<void> open(String name) async {
      app.opened.clear();
      await app.pump(
        tester,
        _desk(const TransactionHistoryScreen()),
        size: const Size(1216, 832),
        still: true,
      );
      await tester.tap(find.text(name).first);
      await tester.pumpAndSettle();
    }

    await open(_tea.name);
    expect(app.opened.single, (AppRoutes.invoiceDetail, 'id of INV-0006'));
    await open(_soap.name);
    expect(app.opened.single.$1, AppRoutes.productDetail);
  });
}

final _tea = moves.movesProduct('tea', 'Masala Chai 250g', aside: 26);
final _soap = moves.movesProduct('soap', 'Soap 100g', at: {'Main Store': 3});
final _gone = moves.movesProduct('gift', moves.longName, at: const {});

moves.MovesApp _movesShop() => moves.MovesApp(
  [_tea, _soap, _gone],
  rows: [
    moves.movesChange(
      '1',
      _tea,
      TransactionType.stockOut,
      2,
      reason: 'INV #INV-0006',
    ),
    moves.movesChange('2', _soap, TransactionType.adjustment, 4, delta: 4),
    moves.movesChange(
      '3',
      _gone,
      TransactionType.transfer,
      12,
      place: 'Main Store → ${moves.longPlace}',
      date: _now.subtract(const Duration(days: 2)),
    ),
  ],
  holds: [
    moves.movesHold('h1', _tea, 20, challan: 'CH-1'),
    moves.movesHold('h2', _soap, 1, place: 'Main Store', order: 'so1'),
    moves.movesHold('h3', _tea, 6),
  ],
  // While the orders load nobody can say that one is gone.
  ordersLoading: true,
);
