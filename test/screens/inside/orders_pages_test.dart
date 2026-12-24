import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/landed_cost_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/quotation_model.dart';
import 'package:stock_management/models/requisition_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/shipment_model.dart';
import 'package:stock_management/screens/landed_costs/landed_cost_editor_screen.dart';
import 'package:stock_management/screens/landed_costs/landed_cost_list_screen.dart';
import 'package:stock_management/screens/orders/create_purchase_order_screen.dart';
import 'package:stock_management/screens/orders/create_sales_order_screen.dart';
import 'package:stock_management/screens/orders/purchase_order_detail_screen.dart';
import 'package:stock_management/screens/orders/purchase_order_list_screen.dart';
import 'package:stock_management/screens/orders/sales_order_detail_screen.dart';
import 'package:stock_management/screens/orders/sales_order_list_screen.dart';
import 'package:stock_management/screens/quotations/quotation_detail_screen.dart';
import 'package:stock_management/screens/quotations/quotation_editor_screen.dart';
import 'package:stock_management/screens/quotations/quotation_list_screen.dart';
import 'package:stock_management/screens/requisitions/create_requisition_screen.dart';
import 'package:stock_management/screens/requisitions/requisition_detail_screen.dart';
import 'package:stock_management/screens/returns/create_return_screen.dart';
import 'package:stock_management/screens/returns/return_detail_screen.dart';
import 'package:stock_management/screens/returns/returns_list_screen.dart';
import 'package:stock_management/screens/shipments/create_shipment_screen.dart';
import 'package:stock_management/screens/shipments/shipment_detail_screen.dart';
import 'package:stock_management/screens/shipments/shipment_list_screen.dart';
import 'package:stock_management/screens/transfers/create_transfer_order_screen.dart';
import 'package:stock_management/screens/transfers/transfer_order_detail_screen.dart';
import 'package:stock_management/screens/transfers/transfer_order_list_screen.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/record_card.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import 'orders_test_app.dart';

/// The field under [label], and what stands in it.
Finder field(String label) => find.widgetWithText(TextField, label);
String typed(WidgetTester tester, Finder field) =>
    tester.widget<TextField>(field).controller!.text;

Future<void> tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.pumpAndSettle();
  await tester.tap(what);
  await tester.pumpAndSettle();
}

/// The ones of [words] that end in dots, because there was no room for them.
List<String> cut(WidgetTester tester, List<String> words) => [
  for (final word in words)
    for (final text
        in tester
            .renderObjectList(find.text(word))
            .whereType<RenderParagraph>())
      if (text.didExceedMaxLines) word,
];

/// Shows [page] on a small and an ordinary phone, by day and by night, with
/// ordinary and with large letters. Nothing may overflow, and [words] are there.
Future<void> fits(
  WidgetTester tester,
  OrdersShop shop,
  Widget Function() page,
  List<String> words, {
  String? button,
}) async {
  for (final width in const [320.0, 390.0]) {
    for (final dark in const [false, true]) {
      for (final text in const [1.0, 1.4]) {
        await shop.show(
          tester,
          page(),
          size: Size(width, 4000),
          text: text,
          dark: dark,
        );
        final look =
            '${page().runtimeType} on $width px, letters x$text'
            '${dark ? ', by night' : ''}';
        expect(tester.takeException(), isNull, reason: look);
        for (final word in words) {
          expect(find.textContaining(word), findsWidgets, reason: look);
        }
        if (button != null) {
          expect(
            find.widgetWithText(ShimmerButton, button),
            findsOne,
            reason: look,
          );
        }
      }
    }
  }
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  group('fits a small phone and large letters:', () {
    testWidgets('the seven lists', (tester) async {
      final shop = OrdersShop.full();
      for (final (page, words) in [
        (
          () => const SalesOrderListScreen(),
          ['Asha Tea Stall', 'SO-S1V9SD', '₹1,368', 'Walk-in customer'],
        ),
        (
          () => const PurchaseOrderListScreen(),
          ['Metro Supplies', 'PO-NDCRGR', 'Some received', 'Unknown supplier'],
        ),
        (
          () => const ReturnsListScreen(),
          ['Asha Tea Stall', 'RET-VG7FXC', 'Refund', 'Unknown customer'],
        ),
        (
          () => const QuotationListScreen(),
          ['QT-2026-27/00014', 'Ordered', '3 days left', 'No customer'],
        ),
        (
          () => const ShipmentListScreen(),
          ['18 of 30', 'Dispatched', '2 open, 1 on the way'],
        ),
        (
          () => const TransferOrderListScreen(),
          ['Warehouse → Main Store', 'Shivam', '12 of 40 received', '20 miss'],
        ),
        (
          () => const LandedCostListScreen(),
          ['Metro Supplies', '+₹462.50', 'PO-NDCRGR'],
        ),
      ]) {
        await fits(tester, shop, page, words);
      }
    });

    testWidgets('the page of a record', (tester) async {
      final shop = OrdersShop.full();
      for (final (page, words, button) in [
        (
          () => const SalesOrderDetailScreen(orderId: 'longaaaaaa'),
          [longName, longProduct, '3 of 100000 sent', 'Cancel order'],
          'Dispatch',
        ),
        (
          () => const PurchaseOrderDetailScreen(orderId: 'longaaaaaa'),
          [longName, '3 of 30 received', 'Share on WhatsApp', 'Create bill'],
          'Receive items',
        ),
        (
          () => const ReturnDetailScreen(returnId: 'longaaaaaa'),
          [longName, 'Damaged', 'SO-39EUXW', '₹4,710.00'],
          null,
        ),
        (
          () => const QuotationDetailScreen(quotationId: 'q1'),
          [
            '30 pcs at ₹132, 2.5% off, 5% tax',
            '30 units',
            'What did the customer say?',
          ],
          'Yes',
        ),
        (
          () => const ShipmentDetailScreen(shipmentId: 's1'),
          ['18 of 30 picked', '12 left to pick', '12.5 kg'],
          'Record the pick',
        ),
        (
          () => const TransferOrderDetailScreen(orderId: 't1'),
          ['12 of 40 received', '28 on the way', 'Shivam Roadlines'],
          'Receive',
        ),
        (
          () => const RequisitionDetailScreen(requisitionId: 'r1'),
          ['Very urgent', '1L bottles only', '09:05 AM', 'Reject'],
          'Approve',
        ),
        (
          () => LandedCostEditorScreen(sheet: shop.sheets[1]),
          [longName, 'shared by price', 'shared equally', 'Undo the cost'],
          null,
        ),
      ]) {
        await fits(tester, shop, page, words, button: button);
        expect(cut(tester, [longName, longProduct]), isEmpty);
      }
    });

    testWidgets('the forms', (tester) async {
      final shop = OrdersShop.full();
      final quote = shop.quotes[1];
      for (final (page, words, button) in [
        (
          () => const CreatePurchaseOrderScreen(),
          ['Choose a supplier', 'Fill with low stock items', 'Save draft'],
          'Send',
        ),
        (
          () => const CreateReturnScreen(),
          ['From a customer', 'Choose an order', 'Add another item'],
          'Save return',
        ),
        (
          () => QuotationEditorScreen(quotation: quote),
          [longName, longProduct, 'Price of 1 cartons', 'Discount %'],
          'Save changes',
        ),
        (
          () => const CreateShipmentScreen(salesOrderId: 's1v9sdaaaa'),
          ['SO-S1V9SD', 'Ordered 30, 400 on the shelf', 'Weight (kg)'],
          'Create shipment',
        ),
        (
          () => CreateTransferOrderScreen(order: shop.transfers[2]),
          ['Main Store', '400 pcs in Main Store', 'Stock not known'],
          'Save changes',
        ),
        (
          () => CreateRequisitionScreen(requisition: shop.requests[1]),
          ['How urgent is it?', 'Cost of one, about', 'Save draft'],
          'Send for approval',
        ),
        (
          () => LandedCostEditorScreen(sheet: shop.sheets[0]),
          ['Metro Supplies', 'By price', 'Supplier\'s price of one'],
          'Apply to cost prices',
        ),
      ]) {
        await fits(tester, shop, page, words, button: button);
      }
      // The fields of an item come once a product is chosen.
      for (final page in const [
        CreateSalesOrderScreen(),
        CreatePurchaseOrderScreen(),
        CreateReturnScreen(),
      ]) {
        await shop.show(tester, page, size: const Size(320, 4000), text: 1.4);
        await tap(tester, find.text('Choose a product'));
        await tap(tester, find.text('Masala Chai 250g'));
        expect(tester.takeException(), isNull, reason: '$page');
        expect(field('How many'), findsOne);
        expect(field('Loose'), findsOne);
      }
      // The names of fields side by side can be read on every phone.
      for (final width in const [320.0, 360.0, 390.0, 412.0]) {
        for (final (page, names) in [
          (
            QuotationEditorScreen(quotation: shop.quotes[0]),
            ['How many', 'Price of 1 pcs', 'Discount %'],
          ),
          (
            LandedCostEditorScreen(sheet: shop.sheets[0]),
            ['Amount', 'By price', 'How many', 'Supplier\'s price of one'],
          ),
          (
            CreateRequisitionScreen(requisition: shop.requests[1]),
            ['How many', 'Cost of one, about'],
          ),
          (
            const CreateShipmentScreen(salesOrderId: 's1v9sdaaaa'),
            ['Picked', 'Packages', 'Weight (kg)'],
          ),
        ]) {
          await shop.show(tester, page, size: Size(width, 2400));
          expect(cut(tester, names), isEmpty, reason: '$page on $width px');
        }
      }
    });
  });

  testWidgets('a dialog fits a small phone with large letters', (tester) async {
    final shop = OrdersShop.full()
      ..returns.first = OrdersShop.full().returns.first.copyWith(
        status: ReturnStatus.approved,
      );
    for (final (page, opens, title, ends) in [
      (
        const SalesOrderDetailScreen(orderId: 'longaaaaaa'),
        'Dispatch',
        'Dispatch items',
        'Cancel',
      ),
      (
        const PurchaseOrderDetailScreen(orderId: 'ndcrgraaaa'),
        'Receive items',
        'left to come',
        'Cancel',
      ),
      (
        const ReturnDetailScreen(returnId: 'vg7fxcaaaa'),
        'Finish return',
        'Finish this return',
        'Cancel',
      ),
      (
        const QuotationDetailScreen(quotationId: 'q1'),
        'No',
        'They said no',
        'Cancel',
      ),
      (
        const ShipmentDetailScreen(shipmentId: 's1'),
        'Record the pick',
        'What was picked?',
        'Save pick',
      ),
      (
        const TransferOrderDetailScreen(orderId: 't1'),
        'Receive',
        'Receive into Main Store',
        'Receive 28 units',
      ),
    ]) {
      await shop.show(tester, page, size: const Size(320, 640), text: 1.4);
      await tester.tap(find.text(opens));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: title);
      expect(find.textContaining(title), findsWidgets);
      await tester.ensureVisible(find.text(ends));
      expect(find.text(ends).hitTestable(), findsOne, reason: title);
    }
  });

  testWidgets('everything that can be tapped has a name and room for a thumb', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final shop = OrdersShop.full()
      ..sales.add(OrdersShop.sale('draftaaaaa'))
      ..buying.add(OrdersShop.purchase('draftaaaaa'));
    // The clear button of the search comes with the first letter.
    for (final page in const [
      SalesOrderListScreen(),
      PurchaseOrderListScreen(),
      ReturnsListScreen(),
    ]) {
      await shop.show(tester, page);
      await tester.enterText(find.byType(TextField), 'a');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Clear search'), findsOne);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    }
    for (final page in [
      const SalesOrderDetailScreen(orderId: 'draftaaaaa'),
      const PurchaseOrderDetailScreen(orderId: 'draftaaaaa'),
      QuotationEditorScreen(quotation: shop.quotes[1]),
      CreateRequisitionScreen(requisition: shop.requests[1]),
      LandedCostEditorScreen(sheet: shop.sheets[0]),
      CreateTransferOrderScreen(order: shop.transfers[2]),
    ]) {
      await shop.show(tester, page);
      await expectLater(
        tester,
        meetsGuideline(labeledTapTargetGuideline),
        reason: '${page.runtimeType}',
      );
      await expectLater(
        tester,
        meetsGuideline(iOSTapTargetGuideline),
        reason: '${page.runtimeType}',
      );
    }
    handle.dispose();
  });

  testWidgets('an order is found by the number on its card', (tester) async {
    final shop = OrdersShop();
    for (final (page, number, id, route) in [
      (
        const SalesOrderListScreen(),
        'SO-S1V9SD',
        's1v9sdaaaa',
        AppRoutes.salesOrderDetail,
      ),
      (
        const PurchaseOrderListScreen(),
        'PO-NDCRGR',
        'ndcrgraaaa',
        AppRoutes.purchaseOrderDetail,
      ),
    ]) {
      await shop.show(tester, page);
      expect(find.byType(RecordCard), findsNWidgets(3));
      await tester.enterText(find.byType(TextField), number.toLowerCase());
      await tester.pumpAndSettle();
      expect(find.byType(RecordCard), findsOne);
      await tap(tester, find.textContaining(number));
      expect(shop.opened.last, (route, id));
    }
  });

  testWidgets('goods of a sales order are sent from its dialog', (
    tester,
  ) async {
    final shop = OrdersShop();
    await shop.show(
      tester,
      const SalesOrderDetailScreen(orderId: 's1v9sdaaaa'),
    );
    await tap(tester, find.text('Dispatch'));
    await tap(tester, find.text('Tap to select'));
    await tap(tester, find.text('Warehouse'));
    // Two boxes and a half are filled in; two of the six packs of salt wait.
    expect(find.text('2 box 6 pcs left to send'), findsOne);
    final send = find.widgetWithText(ElevatedButton, 'Dispatch').last;
    for (final label in ['Send now', '+ loose']) {
      await tester.enterText(field(label).first, '');
    }
    await tester.enterText(field('Send now').last, '');
    await tap(tester, send);
    final missing = find.text('Enter a quantity for at least one item.');
    expect(missing.hitTestable(), findsOne);
    await tester.enterText(field('Send now').first, '2');
    await tester.enterText(field('+ loose'), '6');
    await tester.enterText(field('Send now').last, '4');
    await tap(tester, send);
    expect(shop.done.single.toString(), '(Warehouse, {0: 30, 1: 4})');
    // Its text fields went once, and not while it was still closing.
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('goods of a purchase order are taken in from its dialog', (
    tester,
  ) async {
    final shop = OrdersShop();
    await shop.show(
      tester,
      const PurchaseOrderDetailScreen(orderId: 'ndcrgraaaa'),
    );
    await tap(tester, find.text('Receive items'));
    await tap(tester, find.text('Tap to select'));
    await tap(tester, find.text('Main Store'));
    // More than is open does not come in.
    await tester.enterText(field('Received').last, '900');
    await tap(tester, find.widgetWithText(ElevatedButton, 'Receive').last);
    expect(shop.done.single.toString(), '(Main Store, {0: 30, 1: 6})');
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a step that did not work says why', (tester) async {
    final shop = OrdersShop()
      ..sales = [OrdersShop.sale('draftaaaaa')]
      ..trouble = 'Not enough Masala Chai 250g to keep aside.';
    await shop.show(
      tester,
      const SalesOrderDetailScreen(orderId: 'draftaaaaa'),
    );
    await tap(tester, find.text('Confirm order'));
    expect(find.text(shop.trouble!), findsOne);
  });

  testWidgets('a cancelled order keeps its day and has nothing left to send', (
    tester,
  ) async {
    final shop = OrdersShop()
      ..buying = [OrdersShop.purchase('goneaaaaaa', status: POStatus.cancelled)]
      ..sales = [
        OrdersShop.sale('goneaaaaaa', status: SOStatus.cancelled, sent: 3),
      ];
    await shop.show(
      tester,
      const PurchaseOrderDetailScreen(orderId: 'goneaaaaaa'),
    );
    expect(find.text('Was due'), findsOne);
    await shop.show(
      tester,
      const SalesOrderDetailScreen(orderId: 'goneaaaaaa'),
    );
    expect(find.text('3 sent'), findsNWidgets(2));
    expect(find.textContaining('left to send'), findsNothing);
    // Before it is cancelled, the page tells what that does not undo.
    shop.sales = OrdersShop().sales;
    await shop.show(
      tester,
      const SalesOrderDetailScreen(orderId: 'longaaaaaa'),
    );
    await tap(tester, find.text('Cancel order'));
    expect(
      find.textContaining('The 3 units you already sent do not come back'),
      findsOne,
    );
  });

  testWidgets('a row that is removed takes its red words with it', (
    tester,
  ) async {
    final shop = OrdersShop();
    await shop.show(tester, const CreatePurchaseOrderScreen());
    await tap(tester, find.text('Choose a product'));
    await tap(tester, find.text('Tata Salt 1kg'));
    await tap(tester, find.text('Add another item'));
    await tap(tester, find.text('Choose a product'));
    await tap(tester, find.text(longProduct));
    expect(find.text('Total of 2 items'), findsOne);
    await tester.enterText(field('How many').last, '7');
    await tap(tester, find.text('Save draft'));
    expect(find.text('Required'), findsOne);
    await tap(tester, find.byTooltip('Remove').first);
    expect(find.text('Tata Salt 1kg'), findsNothing);
    expect(find.text('Required'), findsNothing);
    expect(typed(tester, field('How many')), '7');
    // Low stock comes after what was chosen by hand, and only once.
    await tap(tester, find.text('Fill with low stock items'));
    expect(find.text('Total of 3 items'), findsOne);
    expect(typed(tester, field('How many').first), '7');
    await tap(tester, find.text('Fill with low stock items'));
    expect(find.text('Total of 3 items'), findsOne);
  });

  testWidgets('a return shows what is on an order before it is chosen', (
    tester,
  ) async {
    final shop = OrdersShop();
    await shop.show(tester, const CreateReturnScreen());
    await tap(tester, find.text('Choose an order'));
    const goods = 'Masala Chai 250g ×30, Tata Salt 1kg ×6';
    await tap(tester, find.text(goods));
    expect(find.text('SO-S1V9SD: $goods'), findsOne);
    // It is the order of Asha, so the return is hers. With somebody else the
    // order goes: finishing the return would change it.
    await tap(tester, find.text('Asha Tea Stall'));
    await tap(tester, find.text(longName));
    expect(find.text('SO-S1V9SD: $goods'), findsNothing);
    await tap(tester, find.text(longName));
    await tap(tester, find.text('Asha Tea Stall'));
    await tap(tester, find.text('Choose an order'));
    await tap(tester, find.text(goods));
    await tap(tester, find.text('Choose a product'));
    await tap(tester, find.text('Tata Salt 1kg'));
    await tester.enterText(field('How many'), '2');
    await tap(tester, find.text('Save return'));
    final saved = shop.done.single! as ReturnModel;
    expect((saved.customerId, saved.relatedOrderId), ('asha', 's1v9sdaaaa'));
    // Saved in the old words, which old returns have too.
    expect(saved.relatedOrderSummary, contains('Total 1368.00'));
    expect(saved.relatedOrderSummary, endsWith('Document ID: s1v9sdaaaa'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a price in a quotation stays as it is typed', (tester) async {
    final shop = OrdersShop();
    await shop.show(
      tester,
      QuotationEditorScreen(
        quotation: QuotationModel(
          id: 'q1',
          lines: const [
            QuotationLine(
              productId: 'salt',
              productName: 'Tata Salt 1kg',
              unit: 'pcs',
              quantity: 3,
              unitPrice: 28,
            ),
          ],
          // It ended long ago: the calendar must open all the same.
          validUntil: day(40),
          createdAt: day(60),
          updatedAt: day(60),
        ),
      ),
    );
    final price = field('Price of 1 pcs');
    for (final text in ['2', '25', '25.', '25.5']) {
      await tester.enterText(price, text);
      await tester.pump();
      expect(typed(tester, price), text);
    }
    expect(find.text('₹76.50'), findsWidgets);
    // A customer with prices of his own still changes it.
    await tap(tester, find.text('Choose a customer'));
    await tap(tester, find.text('Asha Tea Stall'));
    expect(typed(tester, price), '35.00');

    await tap(tester, find.text('Valid until'));
    await tap(tester, find.text('OK'));
    await tap(tester, find.text('Save changes'));
    final saved = shop.done.single! as QuotationModel;
    expect(saved.lines.single.unitPrice, 35);
    // The offer stands until its last day is over.
    expect(saved.validUntil!.hour, 23);
  });

  testWidgets('what is typed in a landed cost sheet is what gets applied', (
    tester,
  ) async {
    LandedCostModel sheet({LandedCostStatus status = LandedCostStatus.draft}) =>
        LandedCostModel(
          id: 'l1',
          status: status,
          charges: const [LandedCostCharge(label: 'Tempo', amount: 450)],
          lines: const [
            LandedCostLine(
              productId: 'salt',
              productName: 'Tata Salt 1kg',
              quantity: 10,
              baseUnitCost: 100,
              allocatedAmount: 450,
            ),
          ],
          shipmentDate: day(3),
          createdAt: day(3),
          updatedAt: day(3),
        );
    final apply = find.widgetWithText(ElevatedButton, 'Apply');

    final shop = OrdersShop();
    await shop.show(tester, LandedCostEditorScreen(sheet: sheet()));
    expect(typed(tester, field('Amount')), '450');
    await tester.enterText(field('Amount'), '600');
    await tap(tester, find.text('Apply to cost prices'));
    expect(find.textContaining('₹600.00 is shared by 1 product'), findsOne);
    await tap(tester, apply);
    expect(shop.done, hasLength(2));
    final (first, saved) = shop.done.first! as (String, LandedCostModel);
    expect((first, saved.totalCharges), ('save', 600));
    expect(saved.lines.single.landedUnitCost, 160);
    expect((shop.done.last! as (String, LandedCostModel)).$1, 'apply');

    // Nothing typed: nothing to save.
    shop.done.clear();
    await shop.show(tester, LandedCostEditorScreen(sheet: sheet()));
    await tap(tester, find.text('Apply to cost prices'));
    await tap(tester, apply);
    expect((shop.done.single! as (String, LandedCostModel)).$1, 'apply');

    // Applied on another phone meanwhile: not made a draft again.
    shop.done.clear();
    shop.sheets = [sheet(status: LandedCostStatus.applied)];
    await shop.show(tester, LandedCostEditorScreen(sheet: sheet()));
    await tap(tester, find.text('Save draft'));
    expect(find.textContaining('This sheet is already applied'), findsOne);
    expect(shop.done, isEmpty);
  });

  testWidgets('a request that was needed last week can still be ordered', (
    tester,
  ) async {
    final shop = OrdersShop()
      ..requests = [
        RequisitionModel(
          id: 'r1',
          title: 'Salt is finished',
          status: RequisitionStatus.approved,
          lines: const [
            RequisitionLine(
              productId: 'salt',
              productName: 'Tata Salt 1kg',
              quantity: 6,
            ),
          ],
          neededBy: day(7),
          createdAt: day(9),
          updatedAt: day(9),
        ),
      ];
    await shop.show(tester, const RequisitionDetailScreen(requisitionId: 'r1'));
    await tap(tester, find.text('Make a purchase order'));
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('OK'));
    expect(shop.done.single, DateUtils.dateOnly(DateTime.now()));
  });

  testWidgets('a request is only turned down with a reason', (tester) async {
    final shop = OrdersShop.full();
    await shop.show(tester, const RequisitionDetailScreen(requisitionId: 'r1'));
    await tap(tester, find.text('Reject'));
    final reject = find.widgetWithText(ElevatedButton, 'Reject');
    expect(tester.widget<ElevatedButton>(reject).enabled, isFalse);
    await tester.enterText(field('Reason'), ' We still have two. ');
    await tester.pumpAndSettle();
    await tap(tester, reject);
    expect(shop.done.single, (false, 'We still have two.'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the numbers of a shipment follow the order and what is picked', (
    tester,
  ) async {
    final shop = OrdersShop.full()
      ..sales = [
        OrdersShop.sale('firstaaaaa', status: SOStatus.confirmed),
        OrdersShop.sale(
          'secondaaaa',
          status: SOStatus.confirmed,
          items: const [('chai', 'Masala Chai 250g', 6, 40)],
        ),
      ];
    await shop.show(
      tester,
      const CreateShipmentScreen(salesOrderId: 'firstaaaaa'),
    );
    expect(typed(tester, field('Picked').first), '30');
    await tap(tester, find.text('Asha Tea Stall'));
    await tap(tester, find.textContaining('SO-SECOND'));
    expect(typed(tester, field('Picked')), '6');

    await shop.show(tester, const ShipmentDetailScreen(shipmentId: 's1'));
    await tap(tester, find.text('Record the pick'));
    await tester.enterText(field('Picked'), '30');
    await tap(tester, find.text('Save pick'));
    final saved = shop.done.single! as ShipmentModel;
    expect(saved.lines.single.pickedQuantity, 30);
    expect(tester.takeException(), isNull);
  });

  test('the states say what they mean', () {
    expect(
      RequisitionModel.urgencyLabelOf(RequisitionUrgency.critical),
      'Very urgent',
    );
    expect(QuotationModel.statusLabelOf(QuotationStatus.converted), 'Ordered');
    // What is saved did not change.
    expect(
      RequisitionModel.urgencyToString(RequisitionUrgency.critical),
      'critical',
    );
    expect(
      QuotationModel.statusToString(QuotationStatus.converted),
      'converted',
    );
  });
}
