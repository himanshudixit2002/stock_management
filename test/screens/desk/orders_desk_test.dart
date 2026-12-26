import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/models/landed_cost_model.dart';
import 'package:stock_management/models/quotation_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/shipment_model.dart';
import 'package:stock_management/screens/landed_costs/landed_cost_editor_screen.dart';
import 'package:stock_management/screens/landed_costs/landed_cost_list_screen.dart';
import 'package:stock_management/screens/orders/create_sales_order_screen.dart';
import 'package:stock_management/screens/buying/sent_list_screen.dart';
import 'package:stock_management/screens/orders/purchase_order_list_screen.dart';
import 'package:stock_management/screens/orders/sales_order_detail_screen.dart';
import 'package:stock_management/screens/orders/sales_order_list_screen.dart';
import 'package:stock_management/screens/orders/widgets/order_kit.dart';
import 'package:stock_management/screens/billing/widgets/bill_paper.dart';
import 'package:stock_management/screens/quotations/quotation_detail_screen.dart';
import 'package:stock_management/screens/quotations/quotation_editor_screen.dart';
import 'package:stock_management/screens/quotations/quotation_list_screen.dart';
import 'package:stock_management/screens/requisitions/create_requisition_screen.dart';
import 'package:stock_management/screens/requisitions/requisition_detail_screen.dart';
import 'package:stock_management/screens/requisitions/requisition_list_screen.dart';
import 'package:stock_management/screens/returns/create_return_screen.dart';
import 'package:stock_management/screens/returns/return_detail_screen.dart';
import 'package:stock_management/screens/returns/returns_list_screen.dart';
import 'package:stock_management/screens/shipments/create_shipment_screen.dart';
import 'package:stock_management/screens/shipments/shipment_detail_screen.dart';
import 'package:stock_management/screens/shipments/shipment_list_screen.dart';
import 'package:stock_management/screens/transfers/parcel_list_screen.dart';
import 'package:stock_management/screens/transfers/parcel_screen.dart';
import 'package:stock_management/screens/transfers/send_parcel_screen.dart';
import 'package:stock_management/screens/transfers/widgets/parcel_opening.dart';
import 'package:stock_management/screens/transfers/widgets/parcel_road.dart';
import 'package:stock_management/utils/desk.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/bottom_action_bar.dart';
import 'package:stock_management/widgets/buying/slip_paper.dart';
import 'package:stock_management/widgets/goods_table.dart';
import 'package:stock_management/widgets/record_card.dart';
import 'package:stock_management/widgets/records.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/orders_test_app.dart';

/// Beside the menu of a computer: a window of 1100, of 1440 and of 1920.
const widths = [1028.0, 1216.0, 1696.0];

Future<void> show(
  WidgetTester tester,
  OrdersShop shop,
  Widget page, {
  double width = 1216,
  double text = 1,
  bool dark = false,
  bool pane = false,
}) => shop.show(
  tester,
  DeskScope(
    menu: true,
    child: pane ? PaneScope(close: () {}, child: page) : page,
  ),
  size: Size(width, 900),
  text: text,
  dark: dark,
);

Future<void> tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

/// Types into whatever has the cursor, as a keyboard does.
Future<void> type(WidgetTester tester, String words) async {
  tester.testTextInput.enterText(words);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

final goodsSearch = find.byKey(const Key('goods-search'));

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  testWidgets('a list is a table with headings', (tester) async {
    final shop = OrdersShop.full();
    // The headings of a wide window, and one that is always there.
    for (final (page, headings, always) in const [
      (
        PurchaseOrderListScreen(),
        ['Supplier', 'Number', 'Asked on', 'Should come', 'Came', 'Asked by'],
        'About',
      ),
      (
        SalesOrderListScreen(),
        ['Customer', 'Number', 'Ordered', 'Kept aside', 'Sent', 'Amount'],
        'State',
      ),
      (
        QuotationListScreen(),
        ['Customer', 'Number', 'Phone', 'Made on', 'Valid until', 'State'],
        'Amount',
      ),
      (
        ReturnsListScreen(),
        ['Customer', 'Number', 'Items', 'Reason', 'Order', 'Date', 'Refund'],
        'State',
      ),
      (
        ShipmentListScreen(),
        ['Customer', 'Number', 'Order', 'From', 'Sent', 'Carrier', 'State'],
        'Picked',
      ),
      (
        ParcelListScreen(),
        ['What is in it', 'From', 'To', 'Number', 'When', 'Who takes it'],
        'How many',
      ),
      (
        LandedCostListScreen(),
        ['Supplier', 'Number', 'Came on', 'Goods', 'More', 'State'],
        'Charges',
      ),
    ]) {
      for (final width in const [706.0, ...widths]) {
        for (final (text, dark) in const [(1.0, false), (1.3, true)]) {
          await show(tester, shop, page, width: width, text: text, dark: dark);
          final look = '${page.runtimeType} on $width px, letters x$text';
          expect(tester.takeException(), isNull, reason: look);
          expect(find.byType(RecordCard), findsNothing, reason: look);
          expect(find.byType(NameCell), findsWidgets, reason: look);
          expect(find.text(always), findsWidgets, reason: look);
          if (width < widths.last || text > 1) continue;
          for (final heading in headings) {
            expect(find.text(heading), findsWidgets, reason: look);
          }
        }
      }
    }
  });

  testWidgets('requests are a table too', (tester) async {
    final shop = OrdersShop.full();
    for (final width in const [706.0, ...widths]) {
      await show(tester, shop, const RequisitionListScreen(), width: width);
      await tap(tester, find.text('All (3)'));
      expect(tester.takeException(), isNull, reason: '$width');
      expect(find.byType(NameCell), findsNWidgets(3));
      for (final heading in ['Request', 'Needed by', 'State', 'About']) {
        expect(find.text(heading), findsOne, reason: '$heading on $width');
      }
    }
    expect(find.text('Asked by'), findsOne);
    expect(find.text('Very urgent'), findsOne);
  });

  testWidgets('a click on a heading puts the records in order', (tester) async {
    final shop = OrdersShop();
    await show(tester, shop, const PurchaseOrderListScreen());
    List<String> names() => [
      for (final cell in tester.widgetList<NameCell>(find.byType(NameCell)))
        cell.name,
    ];
    // The open one stands on "To buy", not here.
    expect(names(), ['Metro Supplies', longName]);
    await tap(tester, find.text('Supplier'));
    await tap(tester, find.text('Supplier'));
    expect(names(), [longName, 'Metro Supplies']);
    // Of amounts one looks for the largest.
    await tap(tester, find.text('About'));
    expect(names(), hasLength(2));
    await tap(tester, find.text('Metro Supplies'));
    expect(shop.opened.last, (AppRoutes.purchaseOrderDetail, 'ndcrgraaaa'));
  });

  testWidgets('a list keeps its search, its choices and its button', (
    tester,
  ) async {
    final shop = OrdersShop.full();
    for (final (page, button, words) in const [
      (
        SalesOrderListScreen(),
        'New order',
        ['Draft', 'Confirmed', 'Sent', 'Delivered', 'Cancelled'],
      ),
      (
        ReturnsListScreen(),
        'New return',
        ['Waiting', 'Approved', 'Done', 'Rejected', 'To suppliers'],
      ),
      (
        QuotationListScreen(),
        'New quotation',
        ['Not sent yet', 'Said no', 'Taken', 'Open quotations', 'Said yes'],
      ),
      (
        ShipmentListScreen(),
        'New shipment',
        ['Picking', 'Packed', 'To pick', 'Ready to go'],
      ),
      (
        ParcelListScreen(),
        'Send something',
        ['On the way', 'Packed', 'Arrived'],
      ),
      (
        LandedCostListScreen(),
        'New freight bill',
        ['Charges added', 'Still a draft'],
      ),
    ]) {
      await show(tester, shop, page, width: 1696);
      final create = find.widgetWithText(FloatingActionButton, button);
      expect(create, findsOne, reason: '${page.runtimeType}');
      // In the head, not in the corner under the list.
      expect(tester.getCenter(create).dy, lessThan(68));
      for (final word in words) {
        expect(find.text(word), findsWidgets, reason: '$word on $page');
      }
      await tester.enterText(find.byType(TextField), 'no such thing');
      await tester.pumpAndSettle();
      expect(find.byType(NameCell), findsNothing, reason: '$page');
      await tap(tester, find.byTooltip('Clear search'));
      expect(find.byType(NameCell), findsWidgets, reason: '$page');
    }
  });

  testWidgets('a search of the computer hides nothing on a phone', (
    tester,
  ) async {
    final shop = OrdersShop.full();
    // Without a menu around it the page asks the width of the window.
    await shop.show(
      tester,
      const QuotationListScreen(),
      size: const Size(1216, 900),
    );
    await tester.enterText(find.byType(TextField), 'asha');
    await tester.pumpAndSettle();
    expect(find.byType(NameCell), findsOne);
    tester.view.physicalSize = const Size(390, 900);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(RecordCard), findsNWidgets(3));
  });

  testWidgets('a draft sheet of costs opens to be written on', (tester) async {
    final shop = OrdersShop.full();
    await show(tester, shop, const LandedCostListScreen());
    await tap(tester, find.text('Metro Supplies'));
    final (route, sheet) = shop.opened.last;
    expect(route, AppRoutes.landedCostEditor);
    expect((sheet! as LandedCostModel).id, 'l1');
  });

  /// Every page of one record, words that must be on it, and its next step.
  List<(Widget, List<String>, String?)> records(OrdersShop shop) => [
    (
      const SentListScreen(orderId: 'longaaaaaa'),
      ['Write down their bill', 'Call it off', 'Send it again', 'As a PDF'],
      'The rest came',
    ),
    (
      const SalesOrderDetailScreen(orderId: 'longaaaaaa'),
      ['3 of 100000 sent', 'Pick and pack', 'Make the bill', 'Cancel order'],
      'Send',
    ),
    (
      const QuotationDetailScreen(quotationId: 'q1'),
      ['30 pcs at ₹132', '2.5% off', 'GST', 'Sunita Pawar', 'WhatsApp'],
      'Make the bill',
    ),
    (
      const ReturnDetailScreen(returnId: 'vg7fxcaaaa'),
      ['Reject', 'Sent more than asked', 'Damaged', 'SO-39EUXW'],
      'Approve',
    ),
    (
      const ShipmentDetailScreen(shipmentId: 's1'),
      ['18 of 30 picked', 'Mark packed', 'Cancel shipment', '12.5 kg'],
      'Record the pick',
    ),
    (
      const ParcelScreen(parcelId: 't1'),
      ['Count it', 'Shivam Roadlines', 'On the way'],
      'All of it is there',
    ),
    (
      const RequisitionDetailScreen(requisitionId: 'r1'),
      ['Reject', '1L bottles only', 'Cancel request'],
      'Approve',
    ),
    (
      LandedCostEditorScreen(sheet: shop.sheets[1]),
      ['Undo the cost changes', 'BOE-778812/2026', 'Full cost'],
      null,
    ),
  ];

  testWidgets('the page of a record has the goods beside its next step', (
    tester,
  ) async {
    final shop = OrdersShop.full();
    for (final (page, words, button) in records(shop)) {
      for (final width in widths) {
        for (final (text, dark) in const [(1.0, false), (1.3, true)]) {
          await show(tester, shop, page, width: width, text: text, dark: dark);
          final look = '${page.runtimeType} on $width px, letters x$text';
          expect(tester.takeException(), isNull, reason: look);
          expect(find.byType(BottomActionBar), findsNothing, reason: look);
          // A parcel is counted along, line by line, and is no table.
          // Nor is a paper slip.
          final (goods, beside) = switch (page) {
            ParcelScreen() => (
              find.byType(OpenParcelLines),
              find.byType(ParcelRoad),
            ),
            SentListScreen() => (
              find.byType(SlipLines),
              find.byType(ShimmerButton),
            ),
            // The same paper as a bill.
            QuotationDetailScreen() => (
              find.byType(BillPaper),
              find.byType(ShimmerButton),
            ),
            _ => (find.byType(GoodsTable), find.byType(OrderHead)),
          };
          expect(goods, findsOne, reason: look);
          if (text > 1) continue;
          for (final word in words) {
            expect(
              find.textContaining(word, skipOffstage: false),
              findsWidgets,
              reason: '$word: $look',
            );
          }
          expect(
            tester.getTopLeft(goods).dx,
            lessThan(tester.getTopLeft(beside).dx),
            reason: look,
          );
          if (button == null) continue;
          expect(
            find.widgetWithText(ShimmerButton, button).hitTestable(),
            findsOne,
            reason: look,
          );
        }
      }
    }
  });

  testWidgets('beside a list a record is as on a phone', (tester) async {
    final shop = OrdersShop.full();
    for (final (page, words, button) in records(shop)) {
      for (final width in const [440.0, 480.0, 620.0]) {
        await show(tester, shop, page, width: width, pane: true);
        final look = '${page.runtimeType} on $width px';
        expect(tester.takeException(), isNull, reason: look);
        expect(find.byType(GoodsTable), findsNothing, reason: look);
        for (final word in words) {
          expect(
            find.textContaining(word, skipOffstage: false),
            findsWidgets,
            reason: '$word: $look',
          );
        }
        if (button == null) continue;
        // The next step waits under it.
        expect(
          find
              .descendant(
                of: find.byType(BottomActionBar),
                matching: find.widgetWithText(ShimmerButton, button),
              )
              .hitTestable(),
          findsOne,
          reason: look,
        );
      }
    }
  });

  testWidgets('whoever approves a request sees how much there still is', (
    tester,
  ) async {
    final shop = OrdersShop.full();
    const page = RequisitionDetailScreen(requisitionId: 'r1');
    await show(tester, shop, page);
    expect(find.text('In stock'), findsOne);
    expect(find.text('480'), findsOne);
    await show(tester, shop, page, width: 505, pane: true);
    expect(find.textContaining('480 in stock'), findsOne);
  });

  testWidgets('beside its list a record stays open when a step is done', (
    tester,
  ) async {
    for (final pane in [true, false]) {
      final shop = OrdersShop()..sales = [OrdersShop.sale('draftaaaaa')];
      const page = SalesOrderDetailScreen(orderId: 'draftaaaaa');
      await show(
        tester,
        shop,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    pane ? PaneScope(close: () {}, child: page) : page,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tap(tester, find.text('open'));
      await tap(tester, find.text('Confirm order'));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(shop.done, hasLength(1));
      expect(
        find.byType(SalesOrderDetailScreen),
        pane ? findsOne : findsNothing,
      );
    }
  });

  testWidgets('"It came" opens the page for goods here too', (tester) async {
    final shop = OrdersShop();
    await shop.show(
      tester,
      const SentListScreen(orderId: 'ndcrgraaaa'),
      size: const Size(1216, 900),
    );
    await tap(tester, find.text('It came'));
    final (page, start) = shop.opened.single;
    expect(page, AppRoutes.goodsIn);
    expect((start! as GoodsInStart).orderId, 'ndcrgraaaa');
  });

  testWidgets('a form has its button in view, and nothing is missing', (
    tester,
  ) async {
    final shop = OrdersShop.full();
    for (final (page, words, button) in [
      (
        const CreateSalesOrderScreen(),
        ['Customer', 'Notes (optional)', 'Save draft'],
        'Save',
      ),
      (
        QuotationEditorScreen(quotation: shop.quotes[1]),
        [
          'Customer',
          'Valid until',
          'Quotation number (optional)',
          'Notes (optional)',
          'Terms shown on the quotation (optional)',
          'Before tax',
        ],
        'Save',
      ),
      (
        const CreateReturnScreen(),
        [
          'Does it go back to a supplier?',
          'Order it came from (optional)',
          'Notes (optional)',
        ],
        'Save',
      ),
      (
        const CreateShipmentScreen(salesOrderId: 's1v9sdaaaa'),
        [
          'Customer order',
          'Picking from',
          'On the shelf',
          'Packages',
          'Weight (kg)',
          'Carrier (optional)',
          'Tracking number (optional)',
          'Shipment number (optional)',
          'Notes (optional)',
        ],
        'Save',
      ),
      (
        SendParcelScreen(parcel: shop.transfers[2]),
        [
          'From',
          'To',
          'It goes now',
          'It is there already',
          'Who takes it? (optional)',
          'Not in your products now',
        ],
        'Send it to Main Store',
      ),
      (
        CreateRequisitionScreen(requisition: shop.requests[1]),
        [
          'Title',
          'How urgent is it?',
          'Needed by',
          'Supplier (optional)',
          'Your own number (optional)',
          'Department (optional)',
          'Why you need it',
          'Save draft',
        ],
        'Send for approval',
      ),
      (
        LandedCostEditorScreen(sheet: shop.sheets[0]),
        [
          'Which list was it? (optional)',
          'Came on',
          'Add another charge',
          'Reference (optional)',
          'Notes (optional)',
          'Full cost',
          'Save draft',
        ],
        'Apply to cost prices',
      ),
    ]) {
      for (final width in const [876.0, ...widths]) {
        for (final (text, dark) in const [(1.0, false), (1.3, true)]) {
          await show(tester, shop, page, width: width, text: text, dark: dark);
          final look = '${page.runtimeType} on $width px, letters x$text';
          expect(tester.takeException(), isNull, reason: look);
          if (text > 1) continue;
          final marigold = find.widgetWithText(ShimmerButton, button);
          expect(marigold.hitTestable(), findsOne, reason: look);
          expect(tester.getRect(marigold).bottom, lessThan(880), reason: look);
          for (final word in words) {
            expect(
              find.text(word, skipOffstage: false),
              findsWidgets,
              reason: '$word: $look',
            );
          }
        }
      }
    }
  });

  testWidgets('goods in boxes keep room for their names', (tester) async {
    final shop = OrdersShop.full();
    for (final page in const [
      CreateSalesOrderScreen(),
      CreateReturnScreen(),
      SendParcelScreen(),
      CreateRequisitionScreen(),
      QuotationEditorScreen(),
    ]) {
      for (final width in const [876.0, ...widths]) {
        final look = '${page.runtimeType} on $width px';
        await show(tester, shop, page, width: width);
        // The open list of names lies over the goods.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        for (final words in ['chai', 'extra long']) {
          await tester.tap(goodsSearch);
          await tester.pumpAndSettle();
          await type(tester, words);
          await enter(tester);
        }
        expect(tester.takeException(), isNull, reason: look);
        expect(find.byType(GoodsName), findsNWidgets(2), reason: look);
        expect(
          tester.getSize(find.byType(GoodsName).first).width,
          greaterThan(110),
          reason: look,
        );
      }
    }
  });

  testWidgets('nobody is sent to make a customer while those are off', (
    tester,
  ) async {
    addTearDown(() => PlanCatalog.offFeatures = const {});
    for (final off in [
      const <String>{},
      {'customers'},
    ]) {
      PlanCatalog.offFeatures = off;
      for (final page in const [
        CreateSalesOrderScreen(),
        CreateReturnScreen(),
      ]) {
        await show(tester, OrdersShop(), page);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(find.text('Asha Tea Stall'), findsWidgets, reason: '$page');
        expect(
          find.text('Add a customer'),
          off.isEmpty ? findsOne : findsNothing,
          reason: '$page, $off',
        );
      }
    }
  });

  testWidgets('a customer order is written without the mouse', (tester) async {
    final shop = OrdersShop();
    await show(tester, shop, const CreateSalesOrderScreen());
    // The cursor stands in the customer. The list lay over a page that nobody had
    // looked at yet, so it waits for a letter or the arrow down.
    expect(find.text('Add a customer'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('Add a customer'), findsOne);
    await type(tester, 'ash');
    expect(find.text(longName), findsNothing);
    await enter(tester);
    expect(find.widgetWithText(TextField, 'Asha Tea Stall'), findsOne);
    expect(find.text('9811100001'), findsOne);
    // Now in the goods: a product, two boxes of it, and Enter back.
    await type(tester, 'masala');
    await enter(tester);
    await type(tester, '2');
    await enter(tester);
    await type(tester, 'salt');
    await enter(tester);
    await type(tester, '6');
    await enter(tester);
    // The same once more is one more of it, and no second line.
    await type(tester, 'salt');
    await enter(tester);
    expect(find.byType(GoodsName), findsNWidgets(2));
    expect(find.widgetWithText(GoodsField, '7'), findsOne);
    // 24 at 40 and 7 at 28.
    expect(find.text('₹1,156.00'), findsOne);
    // More than there is: the line says so, and it is not saved.
    await type(tester, '700');
    expect(find.textContaining('Only 480'), findsOne);
    await tap(tester, find.text('Save'));
    expect(find.textContaining('Check how many'), findsOne);
  });

  testWidgets('a name is found by typing, and not lost by it', (tester) async {
    final shop = OrdersShop();
    await show(tester, shop, const CreateSalesOrderScreen());
    await type(tester, 'ash');
    await enter(tester);
    final chosen = find.widgetWithText(TextField, 'Asha Tea Stall');
    expect(chosen, findsOne);
    // Half a name, and then away: the one that was chosen still stands.
    await tester.tap(chosen);
    await tester.pumpAndSettle();
    await type(tester, 'shr');
    await tester.tap(goodsSearch);
    await tester.pumpAndSettle();
    expect(chosen, findsOne);
    // The whole list is back, and Enter keeps who is there.
    await tester.tap(chosen);
    await tester.pumpAndSettle();
    expect(find.text(longName), findsOne);
    await enter(tester);
    expect(chosen, findsOne);
    expect(find.text(longName), findsNothing);
    // Nobody of that name: then it is a new one.
    await tester.tap(chosen);
    await tester.pumpAndSettle();
    await type(tester, 'nobody');
    await enter(tester);
    expect(shop.opened.last.$1, AppRoutes.addCustomer);
  });

  testWidgets('a quotation is typed and saved', (tester) async {
    final shop = OrdersShop.full();
    await show(
      tester,
      shop,
      QuotationEditorScreen(quotation: shop.quotes.first),
    );
    // The point stays while the price is typed.
    await tester.enterText(find.widgetWithText(GoodsField, '132'), '25.');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(GoodsField, '25.'), '25.5');
    await tester.pumpAndSettle();
    // Two boxes and six. Fifteen loose ones do not jump to a box and three.
    await tester.enterText(find.widgetWithText(GoodsField, '6'), '15');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(GoodsField, '15'), findsOne);
    await tap(tester, find.text('Save'));
    final saved = (shop.done.single! as QuotationModel).lines.single;
    expect(
      (saved.quantity, saved.unitPrice, saved.discountPercent),
      (39, 25.5, 2.5),
    );
  });

  testWidgets('another customer has other prices', (tester) async {
    final shop = OrdersShop();
    await show(tester, shop, const QuotationEditorScreen());
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(goodsSearch);
    await tester.pumpAndSettle();
    // Twice the same is two of it.
    for (var i = 0; i < 2; i++) {
      await type(tester, 'salt');
      await enter(tester);
      if (i == 0) await enter(tester);
    }
    expect(find.widgetWithText(GoodsField, '2'), findsOne);
    expect(find.widgetWithText(GoodsField, '28'), findsOne);
    await tester.tap(find.byType(OrderFindField));
    await tester.pumpAndSettle();
    await type(tester, 'asha');
    await enter(tester);
    expect(find.widgetWithText(GoodsField, '35'), findsOne);
  });

  testWidgets('a return takes its goods from the order', (tester) async {
    final shop = OrdersShop();
    await show(tester, shop, const CreateReturnScreen());
    await type(tester, 'asha');
    await enter(tester);
    await tester.tap(find.byType(OrderFindField).last);
    await tester.pumpAndSettle();
    // Only what is hers.
    expect(find.textContaining('SO-S1V9SD'), findsOne);
    expect(find.textContaining('SO-LONGAA'), findsNothing);
    await enter(tester);
    expect(find.textContaining('SO-S1V9SD: Masala Chai 250g ×30'), findsOne);
    await tap(tester, find.widgetWithText(ActionChip, 'Tata Salt 1kg'));
    await type(tester, '2');
    await tester.enterText(
      find.descendant(
        of: find.byType(OrderWordsCell),
        matching: find.byType(TextField),
      ),
      'Torn',
    );
    await tap(tester, find.text('Good'));
    expect(find.text('Good, goes back to stock'), findsOne);
    await tap(tester, find.text('Damaged').last);
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Save'));
    final saved = shop.done.single! as ReturnModel;
    expect((saved.customerId, saved.relatedOrderId), ('asha', 's1v9sdaaaa'));
    final item = saved.items.single;
    expect(
      (item.productId, item.quantity, item.reason, item.condition),
      ('salt', 2, 'Torn', 'damaged'),
    );
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a shipment is picked down its list', (tester) async {
    final shop = OrdersShop.full()
      ..sales = [OrdersShop.sale('firstaaaaa', status: SOStatus.confirmed)];
    await show(tester, shop, const CreateShipmentScreen());
    await type(tester, 'asha');
    await enter(tester);
    // The cursor is in the first line, and with Enter in the next.
    await type(tester, '18');
    expect(find.text('24 of 36'), findsOne);
    await enter(tester);
    await type(tester, '5');
    expect(find.text('23 of 36'), findsOne);
    await tap(tester, find.text('Save'));
    final saved = shop.done.single! as ShipmentModel;
    expect(saved.lines.map((l) => l.pickedQuantity), [18, 5]);
    expect(saved.location, 'Main Store');
  });

  testWidgets('a transfer says when there is too little', (tester) async {
    final shop = OrdersShop.full();
    await show(tester, shop, SendParcelScreen(parcel: shop.transfers[2]));
    // The way is known, so only the goods are typed.
    await tap(tester, goodsSearch);
    await type(tester, 'salt');
    await enter(tester);
    await type(tester, '900');
    expect(find.text('Only 400 pcs in Main Store'), findsOne);
  });

  testWidgets('a request goes from its title to its goods', (tester) async {
    final shop = OrdersShop.full();
    await show(tester, shop, const CreateRequisitionScreen());
    await type(tester, 'Salt is finished');
    await enter(tester);
    await type(tester, 'salt');
    await enter(tester);
    await type(tester, '10');
    // Ten at 22.40.
    expect(find.text('₹224.00'), findsNWidgets(2));
    expect(find.text('10 pieces'), findsOne);
  });

  testWidgets('a landed cost shows the full cost as it is typed', (
    tester,
  ) async {
    final shop = OrdersShop();
    await show(tester, shop, const LandedCostEditorScreen());
    await type(tester, 'metro');
    await enter(tester);
    expect(find.byType(GoodsName), findsNWidgets(2));
    // The cursor waits on the button for a charge.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await type(tester, 'Tempo');
    await enter(tester);
    await type(tester, '109.2');
    // 960 of chai and 132 of salt: a tenth more on each.
    expect(find.text('10.0%'), findsWidgets);
    expect(find.text('₹35.20'), findsOne);
    expect(find.text('₹1,201.20'), findsOne);
    // Without the charge there is only the supplier's price.
    await tap(tester, find.byTooltip('Remove').first);
    expect(find.text('₹35.20'), findsNothing);
    expect(find.text('₹1,092.00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
