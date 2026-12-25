import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/app_notification_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/screens/home/desk_home.dart';
import 'package:stock_management/screens/home/home_sections.dart';
import 'package:stock_management/screens/notifications/notifications_screen.dart';
import 'package:stock_management/services/notification_engine.dart';
import 'package:stock_management/widgets/records.dart';

import '../helpers/firebase_test_setup.dart';
import 'day_test_app.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('orders to send and orders to come each open their own list', (
    tester,
  ) async {
    SalesOrderModel send(String id) => SalesOrderModel(
      id: id,
      customerId: 'c',
      status: SOStatus.confirmed,
      createdAt: DayShop.at(9),
      updatedAt: DayShop.at(9),
    );
    PurchaseOrderModel come(String id) => PurchaseOrderModel(
      id: id,
      vendorId: 'v',
      status: POStatus.sent,
      expectedDate: DayShop.at(9),
      createdAt: DayShop.at(9),
      updatedAt: DayShop.at(9),
    );
    final shop = DayShop()
      ..toSend = [send('s1')]
      ..toCome = [come('p1'), come('p2'), come('p3')];
    await shop.show(tester, const Scaffold(body: QuickStats()));
    await tester.pumpAndSettle();
    expect(find.text('Orders waiting'), findsNothing);
    await tester.tap(find.text('Orders to come'));
    await tester.pumpAndSettle();
    expect(shop.opened.single.$1, AppRoutes.purchaseOrders);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Orders to send'));
    await tester.pumpAndSettle();
    expect(shop.opened.last.$1, AppRoutes.salesOrders);

    // Nothing to send: then there is no zero in the way.
    shop.toSend = [];
    await shop.show(tester, const Scaffold(body: QuickStats()));
    expect(find.text('Orders to send'), findsNothing);
    expect(find.text('Orders to come'), findsOneWidget);
  });

  testWidgets('the last bills are what was sold, and nothing else', (
    tester,
  ) async {
    final shop = DayShop()
      ..bills = [
        DayShop.bill('INV-1', 120, customer: 'Ramesh'),
        DayShop.bill(
          'PUR-1',
          5000,
          customer: 'Gupta Traders',
          type: InvoiceType.purchase,
        ),
        DayShop.bill('CN-1', 40, type: InvoiceType.creditNote),
      ];
    await shop.show(
      tester,
      const Scaffold(body: SingleChildScrollView(child: LastBills())),
      size: const Size(900, 800),
    );
    expect(find.text('Ramesh'), findsOneWidget);
    expect(find.text('Gupta Traders'), findsNothing);
    expect(find.text('₹40'), findsNothing);
  });

  group('an alert offers what helps', () {
    AppNotificationModel late(String bill) => AppNotificationModel(
      id: 'n-$bill',
      type: AlertType.invoiceOverdue,
      title: bill.isEmpty ? '7 bills are late' : bill,
      entityType: bill.isEmpty ? 'invoice_list' : 'invoice',
      entityId: bill,
      timestamp: DayShop.at(20),
    );
    DayShop shop() => DayShop()
      ..bills = [
        DayShop.bill('get', 500, ways: const {}, customer: 'Ramesh'),
        DayShop.bill(
          'give',
          5000,
          ways: const {},
          customer: 'Gupta Traders',
          type: InvoiceType.purchase,
        ),
        DayShop.bill('done', 90),
      ];

    testWidgets('and never asks a supplier for the money the shop owes them', (
      tester,
    ) async {
      final day = shop()..alerts = [late('give')];
      await day.show(tester, const NotificationsScreen());
      expect(find.textContaining('WhatsApp'), findsNothing);
      await tester.tap(find.text('I have paid'));
      await tester.pumpAndSettle();
      // The sheet of their khata, the way round it is with a supplier.
      expect(find.text('Money for Gupta Traders'), findsOneWidget);
      expect(find.text('How much do you pay?'), findsOneWidget);
      expect(find.text('All ₹5,000'), findsOneWidget);
      expect(find.textContaining('WhatsApp'), findsNothing);
    });

    testWidgets('a customer can be reminded, and one who has paid cannot', (
      tester,
    ) async {
      final day = shop()..alerts = [late('get'), late('done'), late('')];
      await day.show(tester, const NotificationsScreen());
      expect(find.text('Remind on WhatsApp'), findsOneWidget);
      expect(find.text('I have paid'), findsNothing);
    });

    testWidgets('on a computer too', (tester) async {
      final day = shop()..alerts = [late('get'), late('give')];
      await day.show(
        tester,
        const NotificationsScreen(),
        size: const Size(1440, 900),
      );
      expect(find.byType(Records<AppNotificationModel>), findsOneWidget);
      expect(find.text('Remind on WhatsApp'), findsOneWidget);
      expect(find.text('I have paid'), findsOneWidget);
    });

    testWidgets('a late list opens the late payments', (tester) async {
      final day = shop()..alerts = [late('')];
      await day.show(tester, const NotificationsScreen());
      await tester.tap(find.text('7 bills are late'));
      await tester.pumpAndSettle();
      expect(day.opened.last.$1, AppRoutes.aging);
    });
  });
}
