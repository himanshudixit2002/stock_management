import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/screens/billing/billing_reports_screen.dart';

import '../helpers/firebase_test_setup.dart';

class _FakeBillingProvider extends BillingProvider {
  _FakeBillingProvider(this._bills);
  final List<InvoiceModel> _bills;

  @override
  List<InvoiceModel> get invoices => _bills;

  @override
  bool get isLoading => false;
}

class _FakeBillingSettings extends BillingSettingsProvider {
  _FakeBillingSettings(this._symbol);
  final String _symbol;

  @override
  BillingSettings get settings => BillingSettings(currencySymbol: _symbol);
}

InvoiceModel _bill({
  required bool taxInclusive,
  required double price18,
  required double price5,
}) => InvoiceModel(
  id: 'inv-1',
  invoiceNumber: 'INV-1001',
  customerId: 'c1',
  customerName: 'Walk-in',
  status: InvoiceStatus.sent,
  items: [
    InvoiceItem(productId: 'a', quantity: 1, unitPrice: price18, taxRate: 18),
    InvoiceItem(productId: 'b', quantity: 1, unitPrice: price5, taxRate: 5),
  ],
  subtotal: price18 + price5,
  totalTax: 23,
  grandTotal: 223,
  taxInclusive: taxInclusive,
  invoiceDate: DateTime(2026, 1, 2),
  dueDate: DateTime(2026, 1, 2),
  createdAt: DateTime(2026, 1, 2),
  updatedAt: DateTime(2026, 1, 2),
);

void main() {
  setUpAll(setupFirebaseForTests);

  Future<void> pumpReport(
    WidgetTester tester,
    InvoiceModel bill, {
    String symbol = '₹',
  }) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _FakeBillingSettings(symbol),
          ),
          ChangeNotifierProvider<BillingProvider>.value(
            value: _FakeBillingProvider([bill]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const BillingReportsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
  }

  /// The amount shown on the row that starts with [label].
  String amountBeside(WidgetTester tester, Pattern label) {
    final row = find
        .ancestor(of: find.textContaining(label), matching: find.byType(Row))
        .first;
    return tester
        .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
        .last
        .data!;
  }

  testWidgets('inclusive prices are split by rate the way the bill was', (
    tester,
  ) async {
    await pumpReport(
      tester,
      _bill(taxInclusive: true, price18: 118, price5: 105),
    );
    expect(amountBeside(tester, '@ 18.0%'), endsWith('18.00'));
    expect(amountBeside(tester, '@ 5.0%'), endsWith('5.00'));
    expect(amountBeside(tester, 'Total Tax'), endsWith('23.00'));
  });

  testWidgets('exclusive prices are reported as before', (tester) async {
    await pumpReport(
      tester,
      _bill(taxInclusive: false, price18: 100, price5: 100),
    );
    expect(amountBeside(tester, '@ 18.0%'), endsWith('18.00'));
    expect(amountBeside(tester, '@ 5.0%'), endsWith('5.00'));
    expect(amountBeside(tester, 'Total Tax'), endsWith('23.00'));
  });

  testWidgets('a lakh and above is grouped for the shop currency', (
    tester,
  ) async {
    final bill = _bill(
      taxInclusive: false,
      price18: 100,
      price5: 100,
    ).copyWith(grandTotal: 328381.2, amountDue: 328381.2);

    await pumpReport(tester, bill);
    expect(find.text('₹3,28,381.20'), findsWidgets);
    expect(find.textContaining('328,381'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pumpReport(tester, bill, symbol: r'$');
    expect(find.text(r'$328,381.20'), findsWidgets);
    expect(find.textContaining('3,28,381'), findsNothing);
  });
}
