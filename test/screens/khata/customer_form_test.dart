import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/screens/customers/add_edit_customer_screen.dart';
import 'package:stock_management/utils/desk.dart';

import '../../helpers/firebase_test_setup.dart';
import 'khata_shop.dart';

class _Customers extends CustomerProvider {
  _Customers(this.list);
  final List<CustomerModel> list;
  final saved = <CustomerModel>[];

  @override
  List<CustomerModel> get customers => list;

  @override
  Future<CustomerModel?> addCustomer(CustomerModel customer) async {
    saved.add(customer);
    return customer.copyWith(id: 'new');
  }

  @override
  Future<bool> updateCustomer(CustomerModel customer) async {
    saved.add(customer);
    return true;
  }
}

/// A customer is a name and a number.
void main() {
  setUpAll(setupFirebaseForTests);

  /// What the form closed with.
  Object? closed;

  Future<_Customers> open(
    WidgetTester tester, {
    KhataShop? shop,
    CustomerModel? customer,
    double width = 390,
    double height = 844,
    double text = 1,
    bool dark = false,
    bool desk = false,
  }) async {
    closed = null;
    final s =
        shop ??
        KhataShop(people: [person('sharma', 'Sharma ji', phone: '9876543210')]);
    await s.has([sale('1', 1650, daysAgo: 3)]);
    final customers = _Customers(s.people);
    Widget page(BuildContext _) =>
        ChangeNotifierProvider<CustomerProvider>.value(
          value: customers,
          child: desk
              ? DeskScope(
                  menu: true,
                  child: AddEditCustomerScreen(customer: customer),
                )
              : AddEditCustomerScreen(customer: customer),
        );
    await s.show(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => closed = await Navigator.push<Object?>(
              context,
              MaterialPageRoute<Object?>(builder: page),
            ),
            child: const Text('open'),
          ),
        ),
      ),
      width: width,
      height: height,
      text: text,
      dark: dark,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return customers;
  }

  Finder field(String key) => find.byKey(Key(key));

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(field('save-customer'));
    await tester.pumpAndSettle();
    await tester.tap(field('save-customer'));
    await tester.pumpAndSettle();
  }

  testWidgets('name, number, done', (tester) async {
    final customers = await open(tester);
    // Nothing else is asked.
    expect(find.byType(TextFormField), findsNWidgets(2));
    await tester.enterText(field('customer-name'), 'Asha Patil');
    await tester.enterText(field('customer-phone'), '+91 98111-00001');
    await tester.pumpAndSettle();
    await save(tester);
    expect(closed, 'new');
    final saved = customers.saved.single;
    expect((saved.name, saved.phone), ('Asha Patil', '9811100001'));
    expect(saved.createdByName, 'Owner');
  });

  testWidgets('whoever is here already is offered, with what they owe', (
    tester,
  ) async {
    final customers = await open(tester);
    await tester.enterText(field('customer-name'), 'Sharma General Store');
    await tester.enterText(field('customer-phone'), '098765 43210');
    await tester.pumpAndSettle();
    expect(find.text('Sharma ji is here already'), findsOneWidget);
    expect(find.text('9876543210, Owes ₹1,650'), findsOneWidget);
    await tester.tap(field('take-them'));
    await tester.pumpAndSettle();
    expect(closed, 'sharma');
    expect(customers.saved, isEmpty);
  });

  testWidgets('the same name is only a question', (tester) async {
    final customers = await open(tester);
    await tester.enterText(field('customer-name'), 'sharma');
    await tester.pumpAndSettle();
    expect(find.text('Is it this Sharma ji?'), findsOneWidget);
    await tester.tap(find.text('No, somebody else'));
    await tester.pumpAndSettle();
    expect(find.text('Is it this Sharma ji?'), findsNothing);
    // Without a number, said and allowed.
    expect(
      find.text('Without a number you cannot send them a bill.'),
      findsOneWidget,
    );
    await save(tester);
    expect(customers.saved.single.phone, '');
    expect(closed, 'new');
  });

  testWidgets('a half number or no name is not saved', (tester) async {
    final customers = await open(tester);
    await tester.enterText(field('customer-phone'), '98111');
    await save(tester);
    expect(find.text('Write their name'), findsOneWidget);
    expect(find.text('This phone number does not look right'), findsOneWidget);
    expect(customers.saved, isEmpty);
  });

  testWidgets('a wrong letter in the GST number shows, and gives the state', (
    tester,
  ) async {
    await open(
      tester,
      shop: KhataShop(
        settings: const BillingSettings(billingEnabled: true, enableTax: true),
      ),
    );
    await tester.tap(field('customer-more'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(field('customer-gstin'));
    await tester.enterText(field('customer-gstin'), '27AAPFU0939F1ZX');
    await tester.enterText(field('customer-name'), 'Asha');
    await save(tester);
    expect(
      find.text('One letter or number is not right. Check it once more.'),
      findsOneWidget,
    );
    await tester.ensureVisible(field('customer-gstin'));
    await tester.enterText(field('customer-gstin'), '27AAPFU0939F1ZV');
    await tester.pumpAndSettle();
    expect(find.text('From the GST number'), findsOneWidget);
    expect(find.text('27 - Maharashtra'), findsOneWidget);
  });

  testWidgets('GST is not asked in a shop that has none', (tester) async {
    await open(
      tester,
      shop: KhataShop(
        settings: const BillingSettings(billingEnabled: true, enableTax: false),
      ),
    );
    await tester.tap(field('customer-more'));
    await tester.pumpAndSettle();
    expect(find.text('Address (optional)'), findsOneWidget);
    expect(field('customer-gstin'), findsNothing);
  });

  testWidgets('a helper gives name and number, and no more', (tester) async {
    await open(tester, shop: KhataShop(user: withRole('staff')));
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(field('customer-more'), findsNothing);
    expect(
      withRole('staff').hasPermission(AppPermissions.addCustomers),
      isTrue,
    );
  });

  testWidgets('what nobody touched stays as it was', (tester) async {
    final was = person(
      'sharma',
      'Sharma ji',
      phone: '+91 98765 43210',
      address: 'Main Road',
      creditLimit: 5000.5,
    ).copyWith(payDay: 5);
    final customers = await open(tester, customer: was);
    // More is open, because there is more.
    expect(find.text('Main Road'), findsOneWidget);
    await tester.enterText(field('customer-name'), 'Sharma General Store');
    await save(tester);
    final saved = customers.saved.single;
    expect(saved.phone, '+91 98765 43210');
    expect((saved.creditLimit, saved.payDay), (5000.5, 5));
    expect(closed, 'sharma');
  });

  testWidgets('fits, and the button is over the keyboard of a small phone', (
    tester,
  ) async {
    for (final (width, height, text, dark, desk) in [
      (360.0, 640.0, 1.0, false, false),
      (360.0, 640.0, 1.3, true, false),
      (360.0, 640.0, 2.0, false, false),
      (1216.0, 860.0, 1.0, false, true),
      (1696.0, 1000.0, 1.0, true, true),
    ]) {
      await open(
        tester,
        width: width,
        height: height,
        text: text,
        dark: dark,
        desk: desk,
      );
      final where = '$width letters $text';
      expect(tester.takeException(), isNull, reason: where);
      if (text == 1.0 && !desk) {
        // At the bottom edge, and over the keyboard once somebody types.
        Rect button() => tester.getRect(field('save-customer'));
        expect(button().bottom, greaterThan(600), reason: where);
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(button().bottom, lessThanOrEqualTo(640 - 260), reason: where);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(field('customer-more'));
      await tester.pumpAndSettle();
      await tester.tap(field('customer-more'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$where, more');
    }
  });
}
