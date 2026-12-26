import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/screens/billing/invoice_detail_screen.dart';
import 'package:stock_management/widgets/upi_qr_view.dart';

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

class _FakeBillingSettings extends BillingSettingsProvider {
  _FakeBillingSettings(this._settings);
  final BillingSettings _settings;

  @override
  BillingSettings get settings => _settings;
}

InvoiceModel _invoice({
  InvoiceStatus status = InvoiceStatus.sent,
  double amountPaid = 0,
}) {
  final now = DateTime(2026, 4, 1);
  return InvoiceModel(
    id: 'inv-1',
    invoiceNumber: 'INV-1001',
    customerId: 'cust-1',
    customerName: 'Asha',
    customerPhone: '9876543210',
    status: status,
    grandTotal: 320,
    amountPaid: amountPaid,
    amountDue: 320 - amountPaid,
    invoiceDate: now,
    dueDate: now.add(const Duration(days: 5)),
    createdAt: now,
    updatedAt: now,
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required InvoiceModel invoice,
  required BillingSettings settings,
}) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuthProvider()),
        ChangeNotifierProvider<BillingSettingsProvider>.value(
          value: _FakeBillingSettings(settings),
        ),
        ChangeNotifierProvider<BillingProvider>.value(
          value: _FakeBillingProvider(invoice),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: InvoiceDetailScreen(invoiceId: invoice.id),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('unpaid invoice shows UPI QR, VPA and WhatsApp reminder', (
    tester,
  ) async {
    await _pump(
      tester,
      invoice: _invoice(),
      settings: const BillingSettings(
        businessName: 'Demo Shop',
        upiId: 'shop@okaxis',
      ),
    );

    expect(find.byKey(const Key('upi-payment-qr')), findsOneWidget);
    expect(find.byType(UpiQrView), findsOneWidget);
    expect(find.text('shop@okaxis'), findsOneWidget);
    expect(find.text('Remind on WhatsApp'), findsOneWidget);
    // With what is left to pay on it.
    expect(find.text('Scan to pay ₹320.00'), findsOneWidget);
  });

  testWidgets('unpaid invoice without UPI still offers a WhatsApp reminder', (
    tester,
  ) async {
    await _pump(
      tester,
      invoice: _invoice(),
      settings: const BillingSettings(businessName: 'Demo Shop'),
    );

    expect(find.byKey(const Key('upi-payment-qr')), findsNothing);
    expect(find.byType(UpiQrView), findsNothing);
    expect(find.text('Remind on WhatsApp'), findsOneWidget);
  });

  testWidgets('paid invoice hides the collect QR', (tester) async {
    await _pump(
      tester,
      invoice: _invoice(status: InvoiceStatus.paid, amountPaid: 320),
      settings: const BillingSettings(
        businessName: 'Demo Shop',
        upiId: 'shop@okaxis',
      ),
    );

    expect(find.byKey(const Key('upi-payment-qr')), findsNothing);
    expect(find.text('Remind on WhatsApp'), findsNothing);
  });
}
