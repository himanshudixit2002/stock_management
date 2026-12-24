import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/screens/billing/invoice_detail_screen.dart';

import '../helpers/firebase_test_setup.dart';

class _FakeAuthProvider extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _FakeBillingProvider extends BillingProvider {
  _FakeBillingProvider(this.invoice);
  final InvoiceModel invoice;

  @override
  InvoiceModel? getInvoiceById(String id) => invoice.id == id ? invoice : null;

  @override
  bool get isLoading => false;
}

void main() {
  setUpAll(setupFirebaseForTests);

  final invoice = InvoiceModel(
    id: 'inv-1',
    invoiceNumber: 'INV-1001',
    customerId: 'cust-1',
    customerName: 'Walk-in',
    invoiceDate: DateTime(2026, 1, 2),
    dueDate: DateTime(2026, 1, 2),
    createdAt: DateTime(2026, 1, 2),
    updatedAt: DateTime(2026, 1, 2),
    grandTotal: 120,
    amountDue: 120,
  );

  Future<void> open(WidgetTester tester, InvoiceModel bill) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: _FakeAuthProvider(),
          ),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider<BillingProvider>.value(
            value: _FakeBillingProvider(bill),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: InvoiceDetailScreen(key: UniqueKey(), invoiceId: bill.id),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('Print and Share PDF are visible beside WhatsApp', (
    tester,
  ) async {
    await open(tester, invoice);

    expect(find.byTooltip('Print Invoice'), findsOneWidget);
    expect(find.byTooltip('Share PDF'), findsOneWidget);
    expect(find.byTooltip('Share on WhatsApp'), findsOneWidget);
  });

  testWidgets('a draft offers no payment, a bill that is sent does', (
    tester,
  ) async {
    // The database takes no payment on a draft, so the button ended in an error.
    await open(tester, invoice.copyWith(status: InvoiceStatus.draft));
    expect(find.textContaining('Record payment'), findsNothing);
    await tester.tap(find.byTooltip('Invoice actions'));
    await tester.pumpAndSettle();
    expect(find.text('Record Payment'), findsNothing);

    await open(tester, invoice.copyWith(status: InvoiceStatus.sent));
    expect(find.textContaining('Record payment'), findsOneWidget);
  });
}
