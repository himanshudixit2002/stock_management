import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:stock_management/screens/categories/category_screen.dart';
import 'package:stock_management/screens/customers/add_edit_customer_screen.dart';
import 'package:stock_management/screens/customers/customer_detail_screen.dart';
import 'package:stock_management/screens/customers/customer_list_screen.dart';
import 'package:stock_management/screens/favorites/favorites_screen.dart';
import 'package:stock_management/screens/inventory/create_stock_take_screen.dart';
import 'package:stock_management/screens/inventory/reorder_suggestions_screen.dart';
import 'package:stock_management/screens/inventory/stock_forecast_screen.dart';
import 'package:stock_management/screens/inventory/stock_take_count_screen.dart';
import 'package:stock_management/screens/inventory/stock_take_list_screen.dart';
import 'package:stock_management/screens/serials/serial_register_screen.dart';
import 'package:stock_management/screens/stock/hold_list_screen.dart';
import 'package:stock_management/screens/stock/low_stock_screen.dart';
import 'package:stock_management/screens/stock/transaction_history_screen.dart';
import 'package:stock_management/screens/vendors/add_edit_vendor_screen.dart';
import 'package:stock_management/screens/vendors/vendor_detail_screen.dart';
import 'package:stock_management/screens/vendors/vendor_list_screen.dart';
import 'package:stock_management/screens/warehouse/warehouse_zones_screen.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/desk/record_pane.dart';
import 'package:stock_management/widgets/goods_table.dart';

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
        ['Batch number *', 'Expiry date *', 'Made on', 'Save batch'],
        null,
      ),
      (
        const SerialRegisterScreen(),
        ['Serial number', 'Product', 'State', 'Place', 'Warranty until'],
        ['Add units', 'All', 'In stock (2)', 'Sold (1)'],
        null,
      ),
      (
        const StockTakeListScreen(),
        ['Count', 'State', 'Begun on', 'Items', 'Do not match'],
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
        ['Location', 'Category', '3 items to count'],
        null,
      ),
      (
        StockTakeCountScreen(
          stockTake: care.take('Front shelf', items: _lines),
        ),
        ['Product', 'Should be', 'Counted', 'Difference'],
        [
          'Save and finish',
          'Save for later',
          '0 of 4 counted',
          'Go to the next one not counted',
        ],
        null,
      ),
      (
        StockTakeCountScreen(
          stockTake: care.take(
            'Front shelf',
            items: _lines,
            status: StockTakeStatus.completed,
          ),
        ),
        ['Product', 'Should be', 'Counted', 'Difference'],
        ['Everything matched'],
        null,
      ),
      (
        const ReorderSuggestionsScreen(),
        ['Product', 'Lasts', 'Left', 'Limit', 'Sells', 'To buy'],
        ['Select all', '3 items to buy', 'Gifts'],
        null,
      ),
      (
        const StockForecastScreen(),
        ['Product', 'Sells', 'Left', 'Lasts'],
        ['Buy again', 'Finished', 'All'],
        null,
      ),
      (
        const WarehouseZonesScreen(),
        ['Zone', 'Location', 'How full', 'Pieces'],
        ['Add zone', '2 zones'],
        (shop) => shop.store.sendZones([
          care.zone('Front Shelf', about: 'What people see first.'),
          care.zone(care.longName, about: care.longPlace, holds: 2345678),
          care.zone('', at: '', bin: '', fits: 0, holds: 0, used: false),
        ]),
      ),
      (
        const CategoryScreen(),
        ['Category', 'Products'],
        ['Add category'],
        null,
      ),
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
            'Customers (3)',
            'Customer',
            'Phone',
            'Bills',
            'Last bill',
            'Bought so far',
            'Left to pay',
            'Not active',
            'Only those who bought',
            'Add Customer',
          ],
        ),
        for (final id in ['c1', 'c2', 'c3'])
          (
            CustomerDetailScreen(customerId: id),
            ['Statement', 'New invoice', 'Left to pay', 'Bought so far'],
          ),
        (
          const AddEditCustomerScreen(),
          ['Name *', 'Selling on credit', 'Notes', 'Add Customer'],
        ),
        (
          const VendorListScreen(),
          [
            'Suppliers (3)',
            'Supplier',
            'Stars',
            'Comes in',
            'Running low',
            'You owe',
            'Any number of stars',
            'Add Supplier',
          ],
        ),
        for (final vendor in shop.vendors.list)
          (
            VendorDetailScreen(vendor: vendor),
            ['Statement', 'New bill', 'Choose', 'You owe', 'What came lately'],
          ),
        (
          const AddEditVendorScreen(),
          ['Name *', 'Buying', 'Active', 'Add Supplier'],
        ),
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
          const HoldListScreen(),
          [
            'Keep aside',
            'Free or send',
            'Product',
            'For',
            'Kept aside',
            'Free',
            'Send',
            'Open the order',
          ],
        ),
        (
          const LowStockScreen(),
          [
            '1 finished, 2 running low',
            'Product',
            'Left',
            'Limit',
            'Sells',
            'Lasts',
            'Stock In',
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
    // The bills are lines under each other, not a table without room.
    await shop.show(
      tester,
      _pane(const CustomerDetailScreen(customerId: 'c1')),
      width: 480,
      height: 832,
    );
    expect(find.text('Number'), findsNothing);
    expect(find.text('₹1,411.28 left to pay'), findsOneWidget);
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
    const names = ['Cafe Aroma', people.longName, 'No name'];
    expect(_order(tester, names), ['No name', 'Cafe Aroma', people.longName]);
    // Who owes the most.
    await tester.tap(find.text('Left to pay'));
    await tester.pumpAndSettle();
    expect(_order(tester, names).first, people.longName);
    expect(find.text('₹1,411'), findsOneWidget);
    expect(find.byTooltip('Sort'), findsWidgets);
    expect(find.byTooltip('Filter'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Not active'));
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
    expect(find.text('Customers (3)'), findsOneWidget);
    expect(find.text('FC Road, Shivajinagar, Pune 411005'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // What they still owe is in view with a record open.
    expect(find.text('₹1,411'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('FC Road, Shivajinagar, Pune 411005'), findsNothing);
  });

  testWidgets('the bills of a customer are a table, with the button in view', (
    tester,
  ) async {
    final shop = people.PeopleShop();
    await shop.show(
      tester,
      _desk(const CustomerDetailScreen(customerId: 'c1')),
      width: 1216,
      height: 832,
    );
    expect(find.text('Bills (2)'), findsOneWidget);
    expect(find.text('Orders (1)'), findsOneWidget);
    expect(find.byType(ShimmerButton).hitTestable(), findsOneWidget);
    expect(find.byTooltip('Edit'), findsOneWidget);
    expect(find.text('Ask for payment on WhatsApp'), findsOneWidget);
    expect(_order(tester, ['INV-0051', 'INV-0003']).first, 'INV-0051');
    await tester.tap(find.text('Number'));
    await tester.pumpAndSettle();
    expect(_order(tester, ['INV-0051', 'INV-0003']).first, 'INV-0003');
    await tester.tap(find.text('INV-0003'));
    await tester.pumpAndSettle();
    expect(shop.opened.single, (AppRoutes.invoiceDetail, '0003'));
  });

  testWidgets('a supplier shows what to order first, and how', (tester) async {
    final shop = people.PeopleShop();
    await shop.show(
      tester,
      _desk(VendorDetailScreen(vendor: shop.vendors.list.first)),
      width: 1216,
      height: 832,
    );
    expect(find.text('Time to order (2)'), findsOneWidget);
    expect(find.text('Order on WhatsApp').hitTestable(), findsOneWidget);
    expect(find.text('Save the list as a file'), findsOneWidget);
    expect(find.text('PUR-0008'), findsOneWidget);
    expect(find.text('You buy from them (3)'), findsOneWidget);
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
    const names = ['Konkan Foods', people.longName];
    expect(_order(tester, names).first, 'Konkan Foods');
    await tester.tap(find.text('You owe'));
    await tester.pumpAndSettle();
    expect(_order(tester, names).first, people.longName);
    await tester.tap(find.text('Any number of stars'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4 stars or more'));
    await tester.pumpAndSettle();
    expect(find.text('Konkan Foods'), findsNothing);
    expect(find.text('4 stars or more'), findsOneWidget);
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
    expect(find.text('Name is required'), findsOneWidget);
    expect(shop.customers.saved, isEmpty);
    await tester.enterText(find.widgetWithText(TextFormField, 'Name *'), 'Om');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Phone *'),
      '9811100009',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Credit limit'),
      '500',
    );
    await tester.tap(find.byType(ShimmerButton));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(shop.customers.saved.single.name, 'Om');
    expect(shop.customers.saved.single.creditLimit, 500);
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
    await shop.pump(
      tester,
      _desk(
        StockTakeCountScreen(
          stockTake: care.take('Shelf', at: 'Main Store', items: _lines),
        ),
      ),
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

    // The cursor is in the first line already.
    await type('20');
    expect(find.text('4 missing'), findsNWidgets(2), reason: 'and at the side');
    expect(find.text('1 of 4 counted'), findsOneWidget);
    await type('5');
    expect(find.text('Matches'), findsOneWidget);
    // Boxes of twelve first, and then what is loose.
    await type('5');
    await type('3');
    expect(find.text('3 too many'), findsNWidgets(2));
    // The last line, left out for now: Enter goes back to it.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as Zero').last);
    await tester.pumpAndSettle();
    expect(find.text('4 of 4 counted'), findsOneWidget);
    expect(find.text('3 do not match'), findsOneWidget);

    await tester.tap(find.text('Save for later'));
    await _settle(tester);
    expect(
      [for (final i in shop.store.savedTakes.single.items) i.countedQty],
      [20, 5, 63, 0],
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('Buy again: type how many, Enter, and order at the top', (
    tester,
  ) async {
    final shop = _shop();
    await shop.pump(
      tester,
      _desk(const ReorderSuggestionsScreen()),
      size: const Size(1216, 832),
    );
    expect(find.textContaining('Order '), findsNothing);
    final fields = find.byType(GoodsField);
    expect(fields, findsNWidgets(3));
    // What finishes first is at the top: the gift box, then the peanuts.
    await tester.tap(fields.first);
    await tester.pump();
    tester.testTextInput.enterText('7');
    await tester.pumpAndSettle();
    expect(find.text('Order 1 item'), findsOneWidget);
    expect(find.text('1 chosen, ₹280'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('50');
    await tester.pumpAndSettle();
    expect(find.text('2 chosen, ₹2,280'), findsOneWidget);

    // Back to what was suggested, and not this one after all.
    final undo = find.byIcon(Icons.undo_rounded);
    expect(undo, findsNWidgets(2));
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order 1 item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zed Traders'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make the order'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(shop.orders.single.items.single.productId, 'gift');
    expect(shop.orders.single.items.single.quantity, 7);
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
      care.zone('Rack', holds: 90, at: 'Warehouse'),
    ]);
    await tester.pumpAndSettle();
    expect(_order(tester, ['Front Shelf', 'Rack']).first, 'Front Shelf');
    await tester.tap(find.text('How full'));
    await tester.pumpAndSettle();
    expect(_order(tester, ['Front Shelf', 'Rack']).first, 'Rack');
    await tester.tap(find.byTooltip('Show menu').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rack'));
    await tester.pumpAndSettle();
    expect(find.text('Edit zone'), findsOneWidget);
  });

  testWidgets('kept aside: free, send, and the order it is for', (
    tester,
  ) async {
    final app = _movesShop();
    await app.pump(
      tester,
      _desk(const HoldListScreen()),
      size: const Size(1216, 832),
      still: true,
    );
    expect(find.text('CH-1'), findsOneWidget);
    await tester.tap(find.text('Send').first);
    await tester.pumpAndSettle();
    expect(app.opened.single.$1, AppRoutes.stockOut);
    await app.pump(
      tester,
      _desk(const HoldListScreen()),
      size: const Size(1216, 832),
      still: true,
    );
    await tester.tap(find.text('Free').first);
    await tester.pumpAndSettle();
    expect(find.text('How many to free'), findsOneWidget);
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
