import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/screens/home/getting_started_card.dart';
import 'package:stock_management/screens/home/today_card.dart';

import '../../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  _Auth(this.user, this.people);
  final UserModel user;
  final int people;
  @override
  UserModel? get currentUser => user;
  @override
  Stream<List<UserModel>> getAllUsers() =>
      Stream.value(List.filled(people, user));
}

class _Settings extends SettingsProvider {
  @override
  String get companyId => 'c1';
}

class _Billing extends BillingProvider {
  _Billing(this.bills, {this.loaded = true});
  List<InvoiceModel> bills;
  final bool loaded;
  @override
  List<InvoiceModel> get invoices => bills;
  @override
  bool get hasLoaded => loaded;
  void sell(InvoiceModel bill) {
    bills = [...bills, bill];
    notifyListeners();
  }
}

class _BillingSettings extends BillingSettingsProvider {
  _BillingSettings(this.name);
  final String name;
  @override
  BillingSettings get settings => BillingSettings(businessName: name);
  @override
  bool get billingEnabled => true;
}

class _Products extends ProductProvider {
  _Products(this.count);
  final int count;
  @override
  int get totalProducts => count;
}

InvoiceModel _bill(
  String id,
  double amount, {
  int daysAgo = 0,
  double cost = 0,
  double due = 0,
}) {
  final at = DateTime.now().subtract(Duration(days: daysAgo));
  return InvoiceModel(
    id: id,
    invoiceNumber: id,
    customerId: '',
    customerName: '',
    status: due > 0 ? InvoiceStatus.sent : InvoiceStatus.paid,
    items: [
      InvoiceItem(
        productId: 'p',
        productName: 'Thing',
        quantity: 1,
        unitPrice: amount,
        unitCostAtSale: cost,
      ),
    ],
    subtotal: amount,
    grandTotal: amount,
    amountPaid: amount - due,
    amountDue: due,
    invoiceDate: at,
    dueDate: at,
    createdAt: at,
    updatedAt: at,
  );
}

UserModel _helper({bool reports = false}) => testOwner().copyWith(
  role: 'staff',
  roleId: 'staff',
  permissions: {
    for (final key in AppPermissions.allTrue().keys)
      key: key != AppPermissions.viewReports || reports,
  },
);

Future<List<String>> _show(
  WidgetTester tester,
  Widget card, {
  required _Billing billing,
  int products = 12,
  String shopName = 'Gupta Kirana',
  UserModel? user,
  int people = 1,
  double width = 390,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final opened = <String>[];
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => _Auth(user ?? testOwner(), people),
        ),
        ChangeNotifierProvider<SettingsProvider>(create: (_) => _Settings()),
        ChangeNotifierProvider<BillingProvider>.value(value: billing),
        ChangeNotifierProvider<BillingSettingsProvider>(
          create: (_) => _BillingSettings(shopName),
        ),
        ChangeNotifierProvider<ProductProvider>(
          create: (_) => _Products(products),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        onGenerateRoute: (settings) {
          if (settings.name != '/') opened.add(settings.name!);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => Scaffold(
              body: settings.name == '/'
                  ? SingleChildScrollView(child: card)
                  : const Text('opened'),
            ),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

void main() {
  setUpAll(setupFirebaseForTests);

  group('sold today', () {
    testWidgets('the amount, the bills, the credit and the profit', (
      tester,
    ) async {
      await _show(
        tester,
        const TodayCard(),
        billing: _Billing([
          _bill('a', 1200, cost: 1000),
          _bill('b', 40, cost: 30, due: 40),
          _bill('c', 500, daysAgo: 1),
        ]),
      );
      expect(find.text('₹1,240'), findsOneWidget);
      expect(find.text('2 bills · ₹40 on credit'), findsOneWidget);
      expect(find.text('You earned ₹210'), findsOneWidget);
      expect(find.text('Best day of the week so far'), findsOneWidget);
      expect(find.byKey(const Key('today-sell')), findsNothing);
    });

    testWidgets('does not promise a profit it cannot know', (tester) async {
      await _show(
        tester,
        const TodayCard(),
        billing: _Billing([_bill('a', 48)]),
      );
      expect(find.text('You earned up to ₹48'), findsOneWidget);
    });

    testWidgets('a helper sees the sale but not the profit', (tester) async {
      await _show(
        tester,
        const TodayCard(),
        billing: _Billing([_bill('a', 48, cost: 20)]),
        user: _helper(),
      );
      expect(find.text('₹48'), findsOneWidget);
      expect(find.textContaining('You earned'), findsNothing);
    });

    testWidgets('a quiet morning shows yesterday and a way to begin', (
      tester,
    ) async {
      final opened = await _show(
        tester,
        const TodayCard(),
        billing: _Billing([_bill('a', 500, daysAgo: 1)]),
      );
      expect(find.text('Yesterday ₹500'), findsOneWidget);
      await tester.tap(find.text('Make a bill'));
      await tester.pumpAndSettle();
      expect(opened, [AppRoutes.fastPos]);
    });

    testWidgets('says nothing before the bills have arrived', (tester) async {
      await _show(
        tester,
        const TodayCard(),
        billing: _Billing([], loaded: false),
      );
      expect(find.text('Sold today'), findsOneWidget);
      expect(find.text('No sale yet today'), findsNothing);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      await _show(
        tester,
        const TodayCard(),
        billing: _Billing([
          _bill('a', 12345678.5, cost: 100, due: 7654321),
          _bill('b', 99, daysAgo: 2),
        ]),
        width: 320,
        textScale: 1.6,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('first steps', () {
    testWidgets('lead to products, the first sale and the shop name', (
      tester,
    ) async {
      final opened = await _show(
        tester,
        const GettingStartedCard(),
        billing: _Billing([]),
        products: 2,
        shopName: '',
      );
      expect(find.text('3 steps left'), findsOneWidget);
      expect(find.text('2 of 10 so far'), findsOneWidget);
      expect(find.text('Only if somebody works with you'), findsOneWidget);
      await tester.tap(find.text('Make your first sale'));
      await tester.pumpAndSettle();
      expect(opened, [AppRoutes.fastPos]);
    });

    testWidgets('a one-person shop can finish, and is cheered once', (
      tester,
    ) async {
      final billing = _Billing([]);
      await _show(tester, const GettingStartedCard(), billing: billing);
      expect(find.text('One step left'), findsOneWidget);
      billing.sell(_bill('a', 48));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Your shop is up and running!'), findsOneWidget);
      expect(find.text('Get your shop going'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('a running shop never sees it, nor a cheer', (tester) async {
      await _show(
        tester,
        const GettingStartedCard(),
        billing: _Billing([_bill('a', 48)]),
      );
      expect(find.text('Get your shop going'), findsNothing);
      expect(find.text('Your shop is up and running!'), findsNothing);
    });

    testWidgets('waits until it knows whether there was a sale', (
      tester,
    ) async {
      await _show(
        tester,
        const GettingStartedCard(),
        billing: _Billing([], loaded: false),
      );
      expect(find.text('Get your shop going'), findsNothing);
    });

    testWidgets('does not ask to invite somebody who is already there', (
      tester,
    ) async {
      await _show(
        tester,
        const GettingStartedCard(),
        billing: _Billing([]),
        products: 2,
        people: 2,
      );
      expect(find.text('Invite a helper'), findsNothing);
    });
  });
}
