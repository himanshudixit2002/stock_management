import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/screens/credit/credit_control_screen.dart';
import 'package:stock_management/screens/reports/aging_screen.dart';

import '../helpers/firebase_test_setup.dart';

class _FakeAuthProvider extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _FakeBillingProvider extends BillingProvider {
  _FakeBillingProvider(this._invoices);
  final List<InvoiceModel> _invoices;

  @override
  List<InvoiceModel> get invoices => _invoices;
}

class _FakeCustomerProvider extends CustomerProvider {
  _FakeCustomerProvider(this._customers);
  final List<CustomerModel> _customers;

  @override
  List<CustomerModel> get customers => _customers;
}

InvoiceModel _overdueInvoice() {
  final now = DateTime(2026, 4, 20);
  return InvoiceModel(
    id: 'inv-1',
    invoiceNumber: 'INV-2002',
    customerId: 'c1',
    customerName: 'Asha',
    customerPhone: '9876543210',
    status: InvoiceStatus.overdue,
    grandTotal: 640,
    amountDue: 640,
    invoiceDate: now.subtract(const Duration(days: 20)),
    dueDate: now.subtract(const Duration(days: 10)),
    createdAt: now,
    updatedAt: now,
  );
}

class _Owner extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets(
    'credit control offers a WhatsApp reminder for outstanding credit',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final customer = CustomerModel(
        id: 'c1',
        name: 'Asha',
        phone: '9876543210',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(
              value: _FakeAuthProvider(),
            ),
            ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
            ChangeNotifierProvider<BillingProvider>.value(
              value: _FakeBillingProvider([_overdueInvoice()]),
            ),
            ChangeNotifierProvider<CustomerProvider>.value(
              value: _FakeCustomerProvider([customer]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CreditControlScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('WhatsApp Reminder'), findsOneWidget);
    },
  );

  testWidgets('ageing receivable rows offer invoice and customer reminders', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Owner()),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider<BillingProvider>.value(
            value: _FakeBillingProvider([_overdueInvoice()]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const AgingScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Asha'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byTooltip('Remind on WhatsApp'), findsOneWidget);
    expect(find.byTooltip('Remind about this bill'), findsOneWidget);
  });
}
