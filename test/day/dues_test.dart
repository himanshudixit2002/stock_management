import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/app_notification_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/screens/credit/who_owes_screen.dart';
import 'package:stock_management/screens/home/day_list_card.dart';
import 'package:stock_management/screens/home/desk_home.dart';
import 'package:stock_management/screens/notifications/notifications_screen.dart';
import 'package:stock_management/screens/reports/reports_screen.dart';
import 'package:stock_management/services/notification_engine.dart';

import '../helpers/firebase_test_setup.dart';
import 'day_test_app.dart';

/// What people owe is one number, wherever it stands: with the balance of the old
/// book, and less what they gave before.
void main() {
  setUpAll(setupFirebaseForTests);

  /// The words that went to WhatsApp.
  late List<String> chats;
  setUp(() {
    chats = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            if (call.method == 'launch') {
              chats.add(
                Uri.decodeFull((call.arguments as Map)['url'] as String),
              );
            }
            return true;
          },
        );
  });

  /// Sharma ji owes 900 of the old book, 383.25 and 650, and has given 50 before.
  /// Imran gave more than he owes. Sita has only the old balance.
  DayShop shop() => DayShop()
    ..bills = [
      for (final bill in _bills()) bill.copyWith(customerPhone: '9811100003'),
    ]
    ..khatas = _khatas();

  testWidgets('Home, the reports and "Who owes" say the same', (tester) async {
    final day = shop();
    await day.show(tester, const WhoOwesScreen(), size: const Size(390, 1400));
    expect(find.text('₹1,883.25'), findsOneWidget);
    expect(find.text('₹75.50'), findsOneWidget);
    expect(find.text('₹1,958.75'), findsOneWidget);
    expect(find.text('Imran'), findsNothing);

    await day.show(
      tester,
      const Scaffold(body: SingleChildScrollView(child: ToCollect())),
      size: const Size(900, 700),
    );
    expect(find.text('₹1,883.25'), findsOneWidget);
    expect(find.text('2 days late'), findsOneWidget);
    expect(find.text('₹75.50'), findsOneWidget);
    expect(find.text('Imran'), findsNothing);
    await tester.tap(find.text('Sita'));
    await tester.pumpAndSettle();
    expect(day.opened.last, (AppRoutes.customerDetail, 'Sita'));

    // The tiles of the reports are all in whole rupees.
    await day.show(tester, const ReportsScreen(), size: const Size(390, 3000));
    expect(find.text('₹1,959'), findsOneWidget);
    expect(find.text('From 2 customers'), findsOneWidget);
  });

  testWidgets('a reminder from Home asks for all of it, and is remembered', (
    tester,
  ) async {
    final day = shop();
    await day.show(
      tester,
      const Scaffold(body: SingleChildScrollView(child: DayListCard())),
      now: DayShop.at(9),
    );
    SharedPreferences.setMockInitialValues({
      'whatsapp_share_language': 'english',
    });
    await tester.pumpAndSettle();
    expect(find.text('Sita said they pay today, ₹75.50'), findsOneWidget);
    expect(
      find.text('Sharma ji has ₹1,883.25 left to pay, 2 days late'),
      findsOneWidget,
    );
    await tester.tap(find.text('Remind').last);
    await tester.pumpAndSettle();
    await _answer(tester);
    expect(chats.single, contains('₹1,883.25 is left to pay in your khata'));
    expect(day.saved, ['asked Sharma ji']);
  });

  testWidgets('and so does one from an alert about a bill', (tester) async {
    final day = shop()
      ..alerts = [
        AppNotificationModel(
          id: 'n',
          type: AlertType.invoiceOverdue,
          title: 'Sharma ji has ₹383.25 left to pay',
          entityType: 'invoice',
          entityId: 'B-1',
          timestamp: DayShop.at(9),
        ),
      ];
    await day.show(tester, const NotificationsScreen());
    SharedPreferences.setMockInitialValues({
      'whatsapp_share_language': 'english',
    });
    await tester.tap(find.text('Remind on WhatsApp'));
    await tester.pumpAndSettle();
    await _answer(tester);
    expect(chats.single, contains('₹1,883.25 is left to pay in your khata'));
    expect(day.saved, ['asked Sharma ji']);
  });
}

List<InvoiceModel> _bills() => [
  DayShop.bill(
    'B-1',
    383.25,
    on: DayShop.at(11, 0, 12),
    payBy: DayShop.at(0, 0, 2),
    ways: const {},
    customer: 'Sharma ji',
  ),
  DayShop.bill(
    'B-2',
    650,
    on: DayShop.at(11, 0, 1),
    ways: const {},
    customer: 'Sharma ji',
  ),
  DayShop.bill(
    'B-3',
    100,
    on: DayShop.at(11, 0, 4),
    ways: const {},
    customer: 'Imran',
  ),
  DayShop.bill(
    'P-1',
    7000,
    ways: const {},
    customer: 'Gupta Traders',
    type: InvoiceType.purchase,
  ),
];

List<KhataModel> _khatas() => [
  KhataModel(
    partyId: 'Sharma ji',
    partyName: 'Sharma ji',
    old: 900,
    oldLeft: 900,
    oldDate: DayShop.at(9, 0, 60),
    kept: 50,
  ),
  const KhataModel(partyId: 'Imran', partyName: 'Imran', kept: 250),
  KhataModel(
    partyId: 'Sita',
    partyName: 'Sita',
    old: 75.5,
    oldLeft: 75.5,
    promisedOn: DayShop.at(0),
  ),
];

/// At night it asks first, and the first time in which language.
Future<void> _answer(WidgetTester tester) async {
  for (final words in ['Write now', 'English']) {
    if (find.text(words).evaluate().isEmpty) continue;
    await tester.tap(find.text(words).last);
    await tester.pumpAndSettle();
  }
}
