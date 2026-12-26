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
import 'package:stock_management/utils/invoice_print_format.dart';
import 'package:stock_management/widgets/invoice_print_format_sheet.dart';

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
    invoiceDate: DateTime(2026, 1, 2, 11, 15),
    dueDate: DateTime(2026, 1, 2),
    createdAt: DateTime(2026, 1, 2),
    updatedAt: DateTime(2026, 1, 2),
    grandTotal: 120,
    amountDue: 120,
  );

  Future<void> pumpInvoice(WidgetTester tester) async {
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

  testWidgets('invoice print opens A4, 58mm, and 80mm format choices', (
    tester,
  ) async {
    await pumpInvoice(tester);

    await tester.ensureVisible(find.text('Print'));
    await tester.tap(find.text('Print'));
    await tester.pumpAndSettle();

    expect(find.text('Print format'), findsOneWidget);
    expect(find.text('A4 bill'), findsOneWidget);
    expect(find.text('Small roll, 58 mm'), findsOneWidget);
    expect(find.text('Roll, 80 mm'), findsOneWidget);
    expect(find.byKey(const Key('print-format-a4')), findsOneWidget);
    expect(find.byKey(const Key('print-format-thermal58')), findsOneWidget);
    expect(find.byKey(const Key('print-format-thermal80')), findsOneWidget);
  });

  testWidgets('selecting 58mm thermal returns that format from the sheet', (
    tester,
  ) async {
    InvoicePrintFormat? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await showInvoicePrintFormatSheet(
                  context,
                  selected: InvoicePrintFormat.a4,
                );
              },
              child: const Text('Open print formats'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open print formats'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('print-format-thermal58')));
    await tester.pumpAndSettle();

    expect(picked, InvoicePrintFormat.thermal58);
  });
}
